from typing import Optional, Tuple

import cv2
import numpy as np
from fastapi import HTTPException, status


def _order_points(pts: np.ndarray) -> np.ndarray:
    """Order 4 contour points as: top-left, top-right, bottom-right, bottom-left."""
    rect = np.zeros((4, 2), dtype="float32")
    s = pts.sum(axis=1)
    rect[0] = pts[np.argmin(s)]
    rect[2] = pts[np.argmax(s)]
    diff = np.diff(pts, axis=1)
    rect[1] = pts[np.argmin(diff)]
    rect[3] = pts[np.argmax(diff)]
    return rect


def _four_point_transform(image: np.ndarray, pts: np.ndarray) -> np.ndarray:
    """Apply perspective transform to obtain a top-down view of the card."""
    rect = _order_points(pts)
    (tl, tr, br, bl) = rect

    width_a = np.linalg.norm(br - bl)
    width_b = np.linalg.norm(tr - tl)
    max_width = max(int(width_a), int(width_b))

    height_a = np.linalg.norm(tr - br)
    height_b = np.linalg.norm(tl - bl)
    max_height = max(int(height_a), int(height_b))

    if max_width < 100 or max_height < 60:
        return image

    dst = np.array(
        [
            [0, 0],
            [max_width - 1, 0],
            [max_width - 1, max_height - 1],
            [0, max_height - 1],
        ],
        dtype="float32",
    )

    matrix = cv2.getPerspectiveTransform(rect, dst)
    warped = cv2.warpPerspective(image, matrix, (max_width, max_height))
    return warped


def validate_and_preprocess_card_image(
    raw_bytes: bytes,
    *,
    auto_crop: bool = False,
) -> bytes:
    """Validate resolution, brightness, and sharpness; optionally crop & warp card."""
    np_arr = np.frombuffer(raw_bytes, np.uint8)
    image = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
    if image is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Unable to decode image for processing.",
        )

    height, width = image.shape[:2]
    if width < 200 or height < 120:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Image resolution is too low. Please move closer to the card.",
        )

    gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    mean_brightness = float(np.mean(gray))
    if mean_brightness < 35.0:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Image is too dark. Please improve lighting and try again.",
        )

    if auto_crop:
        laplacian_var = float(cv2.Laplacian(gray, cv2.CV_64F).var())
        if laplacian_var < 25.0:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail="Image is blurry. Please hold the card steady.",
            )

        warped = _detect_and_warp_card(image, gray)
        if warped is not None:
            image = warped

        # Subtle CLAHE contrast enhancement on luminance channel for OCR readability
        lab = cv2.cvtColor(image, cv2.COLOR_BGR2LAB)
        l_ch, a_ch, b_ch = cv2.split(lab)
        clahe = cv2.createCLAHE(clipLimit=1.8, tileGridSize=(8, 8))
        cl = clahe.apply(l_ch)
        enhanced = cv2.merge((cl, a_ch, b_ch))
        image = cv2.cvtColor(enhanced, cv2.COLOR_LAB2BGR)

    success, encoded = cv2.imencode(".png", image)
    if not success:
        return raw_bytes
    return encoded.tobytes()


def _detect_and_warp_card(
    image: np.ndarray,
    gray: np.ndarray,
) -> Optional[np.ndarray]:
    """Find the largest 4-corner card contour and perspective-warp it."""
    img_area = float(image.shape[0] * image.shape[1])
    blurred = cv2.GaussianBlur(gray, (5, 5), 0)
    edged = cv2.Canny(blurred, 50, 150)
    edged = cv2.dilate(edged, np.ones((3, 3), np.uint8), iterations=1)

    contours, _ = cv2.findContours(
        edged, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE
    )
    contours = sorted(contours, key=cv2.contourArea, reverse=True)[:5]

    for contour in contours:
        area = cv2.contourArea(contour)
        if area < img_area * 0.18 or area > img_area * 0.96:
            continue
        peri = cv2.arcLength(contour, True)
        approx = cv2.approxPolyDP(contour, 0.02 * peri, True)
        if len(approx) == 4:
            pts = approx.reshape(4, 2).astype("float32")
            rect = _order_points(pts)
            w = float(np.linalg.norm(rect[1] - rect[0]))
            h = float(np.linalg.norm(rect[3] - rect[0]))
            if w > 0 and h > 0:
                ratio = max(w, h) / min(w, h)
                if 1.25 <= ratio <= 2.35:
                    return _four_point_transform(image, pts)
    return None
