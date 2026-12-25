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
    warped = cv2.warpPerspective(
        image, matrix, (max_width, max_height), flags=cv2.INTER_CUBIC
    )
    return warped


def validate_and_prepare_card_array(
    raw_bytes: bytes,
    *,
    auto_crop: bool = False,
    already_cropped: bool = False,
    max_ocr_side: int = 1024,
) -> np.ndarray:
    """Validate resolution, brightness, sharpness and return preprocessed BGR array."""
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

        if not already_cropped:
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

    # Cap max OCR side to keep inference fast while preserving card readability
    cur_h, cur_w = image.shape[:2]
    if max(cur_h, cur_w) > max_ocr_side:
        scale = float(max_ocr_side) / float(max(cur_h, cur_w))
        image = cv2.resize(
            image,
            (max(1, int(cur_w * scale)), max(1, int(cur_h * scale))),
            interpolation=cv2.INTER_AREA,
        )

    return image


def validate_and_preprocess_card_image(
    raw_bytes: bytes,
    *,
    auto_crop: bool = False,
    already_cropped: bool = False,
) -> bytes:
    """Validate resolution, brightness, and sharpness; optionally crop & warp card."""
    image = validate_and_prepare_card_array(
        raw_bytes,
        auto_crop=auto_crop,
        already_cropped=already_cropped,
    )
    success, encoded = cv2.imencode(".jpg", image, [int(cv2.IMWRITE_JPEG_QUALITY), 90])
    if not success:
        return raw_bytes
    return encoded.tobytes()


def _detect_and_warp_card(
    image: np.ndarray,
    gray: np.ndarray,
) -> Optional[np.ndarray]:
    """Find the largest 4-corner card contour via multi-cue edge/color detection."""
    h, w = gray.shape[:2]
    scale = 1.0
    if max(h, w) > 800:
        scale = 800.0 / float(max(h, w))
        work = cv2.resize(
            image, (int(w * scale), int(h * scale)), interpolation=cv2.INTER_AREA
        )
        work_gray = cv2.cvtColor(work, cv2.COLOR_BGR2GRAY)
    else:
        work = image
        work_gray = gray

    wh, ww = work_gray.shape[:2]
    img_area = float(wh * ww)

    # Multi-cue edge maps: bilateral-filtered Canny + adaptive threshold + border color distance
    filtered = cv2.bilateralFilter(work_gray, 9, 75, 75)
    edges_canny = cv2.Canny(filtered, 40, 140)
    edges_canny = cv2.dilate(edges_canny, np.ones((3, 3), np.uint8), iterations=2)

    # Border-color distance mask (separates card from table even with subtle edges)
    pad_x = max(2, int(ww * 0.03))
    pad_y = max(2, int(wh * 0.03))
    border_samples = np.concatenate(
        [
            work[:pad_y, :].reshape(-1, 3),
            work[wh - pad_y :, :].reshape(-1, 3),
            work[:, :pad_x].reshape(-1, 3),
            work[:, ww - pad_x :].reshape(-1, 3),
        ],
        axis=0,
    )
    bg_median = np.median(border_samples, axis=0).astype("float32")
    color_dist = np.linalg.norm(work.astype("float32") - bg_median, axis=2)
    color_dist_u8 = np.clip(color_dist, 0, 255).astype("uint8")
    _, color_mask = cv2.threshold(
        color_dist_u8, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU
    )
    color_mask = cv2.morphologyEx(
        color_mask, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8)
    )

    grad_mag = cv2.Sobel(filtered, cv2.CV_32F, 1, 0, ksize=3) ** 2 + (
        cv2.Sobel(filtered, cv2.CV_32F, 0, 1, ksize=3) ** 2
    )
    total_grad = float(np.sum(grad_mag)) + 1e-6

    best_pts: Optional[np.ndarray] = None
    best_score = -1.0

    for binary in (edges_canny, color_mask):
        contours, _ = cv2.findContours(
            binary, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE
        )
        contours = sorted(contours, key=cv2.contourArea, reverse=True)[:5]

        for contour in contours:
            area = cv2.contourArea(contour)
            if area < img_area * 0.16 or area > img_area * 0.94:
                continue

            hull = cv2.convexHull(contour)
            peri = cv2.arcLength(hull, True)
            pts: Optional[np.ndarray] = None
            for eps in (0.02, 0.035, 0.05):
                approx = cv2.approxPolyDP(hull, eps * peri, True)
                if len(approx) == 4:
                    pts = approx.reshape(4, 2).astype("float32")
                    break
            if pts is None:
                box = cv2.boxPoints(cv2.minAreaRect(hull))
                pts = box.astype("float32")

            rect = _order_points(pts)
            rw = float(np.linalg.norm(rect[1] - rect[0]))
            rh = float(np.linalg.norm(rect[3] - rect[0]))
            if rw <= 10 or rh <= 10:
                continue
            ratio = max(rw, rh) / min(rw, rh)
            if not (1.20 <= ratio <= 2.35):
                continue

            # Ensure we don't chop off a card that already fills the frame (guard inner logos)
            mask = np.zeros((wh, ww), dtype=np.uint8)
            cv2.fillConvexPoly(mask, rect.astype(np.int32), 255)
            inside_grad = float(np.sum(grad_mag[mask == 255]))
            if inside_grad / total_grad < 0.78:
                continue

            score = (inside_grad / total_grad) * (area / img_area)
            if score > best_score:
                best_score = score
                best_pts = rect

    if best_pts is None:
        return None

    full_pts = best_pts / scale
    return _four_point_transform(image, full_pts)
