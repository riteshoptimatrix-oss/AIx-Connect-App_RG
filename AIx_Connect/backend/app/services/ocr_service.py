import asyncio
from io import BytesIO
import os
from pathlib import Path
import re
import tempfile
from typing import Any, Dict, List, Optional, Tuple

from fastapi import HTTPException, UploadFile, status
from PIL import Image, UnidentifiedImageError

from app.schemas.scan_card import ScanCardExtractResponse
from app.services.ai_card_parser import parse_with_gemini_api
from app.services.location_service import extract_plot_and_area

MAX_IMAGE_BYTES = 10 * 1024 * 1024  # 10 MB per image
ALLOWED_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".tiff", ".tif"}
ALLOWED_CONTENT_TYPES = {
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
    "image/bmp",
    "image/tiff",
}

_EMAIL_RE = re.compile(r"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}")
_URL_RE = re.compile(
    r"(?:https?://)?(?:www\.)?[A-Za-z0-9\-]+\.[A-Za-z]{2,}(?:/[^\s,;]*)?",
    re.IGNORECASE,
)
_PHONE_RE = re.compile(
    r"(?:\+?\d{1,3}[\s.\-]?)?(?:\(?\d{2,5}\)?[\s.\-]?)?\d{3,5}[\s.\-]?\d{3,5}"
)

_VALID_TLDS = {
    "com", "in", "org", "net", "co", "io", "ai", "info", "biz", "edu", "gov",
    "me", "us", "uk", "dev", "app", "xyz", "tech", "online", "store", "site",
    "cloud", "pro", "agency", "studio", "solutions", "digital", "name",
}


def _split_camel_case(text: str) -> str:
    """Insert spaces at camelCase boundaries (e.g. VishalShah -> Vishal Shah)."""
    spaced = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", text)
    spaced = re.sub(r",(?=\S)", ", ", spaced)
    return " ".join(spaced.split())


def _is_valid_website_candidate(candidate: str) -> bool:
    lower = candidate.lower()
    if lower.startswith(("http://", "https://", "www.")):
        return True
    host = lower.split("/", 1)[0]
    if "." not in host:
        return False
    tld = host.rsplit(".", 1)[-1]
    return tld in _VALID_TLDS


_DESIGNATION_KEYWORDS = (
    "ceo",
    "cto",
    "cfo",
    "coo",
    "founder",
    "co-founder",
    "director",
    "manager",
    "engineer",
    "developer",
    "architect",
    "consultant",
    "partner",
    "president",
    "vice president",
    "vp",
    "head",
    "lead",
    "designer",
    "analyst",
    "officer",
    "coordinator",
    "specialist",
    "executive",
    "owner",
    "proprietor",
    "advocate",
    "doctor",
    "dr.",
    "professor",
    "sales",
    "marketing",
    "entrepreneur",
    "business owner",
    "businessman",
    "industrialist",
    "trader",
    "manufacturer",
    "exporter",
    "importer",
    "dealer",
    "distributor",
    "contractor",
    "freelancer",
    "advisor",
    "broker",
)

_COMPANY_KEYWORDS = (
    "pvt",
    "ltd",
    "llc",
    "inc",
    "corp",
    "llp",
    "solutions",
    "technologies",
    "technology",
    "tech",
    "systems",
    "group",
    "enterprises",
    "enterprise",
    "studio",
    "labs",
    "agency",
    "associates",
    "consultancy",
    "consulting",
    "services",
    "industries",
    "ventures",
    "digital",
    "connect",
    "matrix",
    "infotech",
    "software",
    "works",
    "traders",
    "exports",
    "imports",
    "pharma",
    "textiles",
    "plastics",
    "engineering",
)

_ADDRESS_KEYWORDS = (
    "road",
    "rd",
    "street",
    "st",
    "ave",
    "avenue",
    "floor",
    "flr",
    "suite",
    "plot",
    "sector",
    "block",
    "phase",
    "nagar",
    "park",
    "plaza",
    "tower",
    "building",
    "bldg",
    "complex",
    "near",
    "opp",
    "opposite",
    "dist",
    "pin",
    "india",
    "usa",
    "uk",
)

_ocr_engine: Any = None


def _get_ocr_engine() -> Any:
    """Lazy-initialize the tuned RapidOCR engine once per process."""
    global _ocr_engine
    if _ocr_engine is None:
        from rapidocr_onnxruntime import RapidOCR

        _ocr_engine = RapidOCR(
            det_model_path=None,
            rec_model_path=None,
            cls_model_path=None,
            use_angle_cls=False,
            det_limit_type="max",
            det_limit_side_len=736,
            det_use_dilation=False,
            rec_batch_num=16,
        )
    return _ocr_engine


async def validate_and_read_image(upload: UploadFile, field_name: str) -> Tuple[bytes, str]:
    """Validate uploaded image format, size, and integrity."""
    filename = (upload.filename or "").strip()
    ext = Path(filename).suffix.lower()
    content_type = (upload.content_type or "").lower().split(";")[0].strip()

    if ext and ext not in ALLOWED_EXTENSIONS:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail=f"Unsupported file format for {field_name}. Allowed: JPG, JPEG, PNG, WEBP, BMP, TIFF.",
        )

    if content_type and content_type not in ALLOWED_CONTENT_TYPES:
        # Allow octet-stream when extension is valid (common on mobile/desktop pickers)
        if not (content_type == "application/octet-stream" and ext in ALLOWED_EXTENSIONS):
            raise HTTPException(
                status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                detail=f"Unsupported media type '{content_type}' for {field_name}.",
            )

    raw_bytes = await upload.read()
    if not raw_bytes:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Uploaded {field_name} is empty.",
        )

    if len(raw_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail=f"{field_name} exceeds the 10 MB size limit.",
        )

    try:
        with Image.open(BytesIO(raw_bytes)) as img:
            img.verify()
        with Image.open(BytesIO(raw_bytes)) as img:
            img.convert("RGB")
    except (UnidentifiedImageError, OSError, SyntaxError) as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"{field_name} is corrupted or not a valid image file.",
        ) from exc

    safe_ext = ext if ext in ALLOWED_EXTENSIONS else ".png"
    return raw_bytes, safe_ext


def _run_ocr_on_array(image_bgr: Any) -> List[str]:
    """Run RapidOCR directly on an in-memory OpenCV BGR numpy array."""
    if image_bgr is None:
        return []
    engine = _get_ocr_engine()
    result, _ = engine(image_bgr, use_cls=False)
    if not result:
        return []

    lines: List[str] = []
    for item in result:
        if isinstance(item, (list, tuple)) and len(item) >= 2:
            text = str(item[1]).strip()
            if text:
                lines.append(text)
    return lines


def _run_ocr_on_bytes(raw_bytes: bytes, ext: str) -> List[str]:
    """Decode bytes in memory (with temp-file fallback) and run RapidOCR."""
    try:
        import cv2
        import numpy as np

        np_arr = np.frombuffer(raw_bytes, np.uint8)
        decoded = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
        if decoded is not None:
            return _run_ocr_on_array(decoded)
    except Exception:
        pass

    temp_path: Optional[str] = None
    try:
        with tempfile.NamedTemporaryFile(delete=False, suffix=ext) as tmp:
            tmp.write(raw_bytes)
            temp_path = tmp.name

        engine = _get_ocr_engine()
        result, _ = engine(temp_path, use_cls=False)
        if not result:
            return []

        lines: List[str] = []
        for item in result:
            if isinstance(item, (list, tuple)) and len(item) >= 2:
                text = str(item[1]).strip()
                if text:
                    lines.append(text)
        return lines
    finally:
        if temp_path and os.path.exists(temp_path):
            try:
                os.remove(temp_path)
            except OSError:
                pass


def parse_business_card_lines(
    front_lines: List[str],
    back_lines: Optional[List[str]] = None,
) -> ScanCardExtractResponse:
    """Combine and parse OCR lines from front and optional back card sides."""
    back_lines = back_lines or []
    all_lines = [*front_lines, *back_lines]

    emails: List[str] = []
    seen_emails: set[str] = set()
    websites: List[str] = []
    seen_websites: set[str] = set()
    phones: List[str] = []
    seen_phone_digits: set[str] = set()

    remaining_lines: List[str] = []

    for line in all_lines:
        cleaned_line = " ".join(line.split())
        if not cleaned_line:
            continue

        line_consumed = False

        # Extract emails
        for match in _EMAIL_RE.findall(cleaned_line):
            lower_email = match.lower()
            if lower_email not in seen_emails:
                seen_emails.add(lower_email)
                emails.append(lower_email)
            line_consumed = True

        # Extract websites (ignore substrings of already-extracted emails and non-TLD dots like Opp.SeemaHall)
        line_without_emails = _EMAIL_RE.sub(" ", cleaned_line)
        for match in _URL_RE.findall(line_without_emails):
            candidate = match.strip(".,;)")
            if "@" in candidate or len(candidate) < 4:
                continue
            if not _is_valid_website_candidate(candidate):
                continue
            normalized = candidate.lower()
            if not normalized.startswith(("http://", "https://")):
                normalized_key = normalized.removeprefix("www.")
            else:
                normalized_key = normalized.split("://", 1)[1].removeprefix("www.")
            if normalized_key not in seen_websites:
                seen_websites.add(normalized_key)
                websites.append(candidate)
            line_consumed = True

        # Extract phone numbers
        for match in _PHONE_RE.findall(cleaned_line):
            candidate = match.strip()
            digits = "".join(ch for ch in candidate if ch.isdigit())
            # Business card phones typically have 7..15 digits
            if 7 <= len(digits) <= 15:
                if digits not in seen_phone_digits:
                    seen_phone_digits.add(digits)
                    phones.append(candidate)
                line_consumed = True

        if not line_consumed:
            remaining_lines.append(cleaned_line)

    designation = ""
    company = ""
    full_name = ""
    address_parts: List[str] = []
    other_parts: List[str] = []

    unmatched_lines: List[str] = []

    for line in remaining_lines:
        normalized_line = _split_camel_case(line)
        lower = normalized_line.lower()

        # Check address indicators or 6-digit PIN / 5-digit ZIP with comma
        has_address_kw = any(
            re.search(rf"\b{re.escape(kw)}\b", lower) for kw in _ADDRESS_KEYWORDS
        )
        has_postal_code = bool(re.search(r"\b\d{5,6}\b", normalized_line)) and (
            "," in normalized_line or len(normalized_line.split()) >= 3
        )
        if has_address_kw or has_postal_code:
            cleaned_addr = normalized_line.rstrip(",").strip()
            if cleaned_addr and cleaned_addr not in address_parts:
                address_parts.append(cleaned_addr)
            continue

        # Check designation
        if not designation and any(
            re.search(rf"\b{re.escape(kw)}\b", lower)
            for kw in _DESIGNATION_KEYWORDS
        ):
            designation = normalized_line
            continue

        # Check company keywords
        if not company and any(
            re.search(rf"\b{re.escape(kw)}\b", lower) for kw in _COMPANY_KEYWORDS
        ):
            company = normalized_line
            continue

        # Candidate for full name: 2..4 alphabetic words (including split CamelCase like VishalShah)
        words = [w for w in re.split(r"\s+", normalized_line) if w]
        alpha_words = [w for w in words if re.match(r"^[A-Za-z.\-']+$", w)]
        if (
            not full_name
            and 2 <= len(words) <= 4
            and len(alpha_words) == len(words)
            and not any(ch.isdigit() for ch in normalized_line)
        ):
            full_name = normalized_line
            continue

        if normalized_line not in unmatched_lines:
            unmatched_lines.append(normalized_line)

    joined_address = ", ".join(address_parts)
    joined_address_lower = joined_address.lower()

    for line in unmatched_lines:
        if joined_address_lower and line.lower() in joined_address_lower:
            continue
        if (
            not company
            and len(line) <= 45
            and not any(ch.isdigit() for ch in line)
        ):
            company = line
            continue
        if line not in other_parts:
            other_parts.append(line)

    if not full_name and company:
        full_name = company

    extracted_area, extracted_plot = extract_plot_and_area(address=joined_address)

    return ScanCardExtractResponse(
        full_name=full_name,
        company=company,
        designation=designation,
        phone_numbers=phones,
        email=emails[0] if emails else "",
        website=websites[0] if websites else "",
        address=joined_address,
        other_info="\n".join(other_parts),
        area=extracted_area,
        plot_no=extracted_plot,
        raw_front_text="\n".join(front_lines),
        raw_back_text="\n".join(back_lines),
    )


async def extract_card_information(
    front_bytes: bytes = b"",
    front_ext: str = ".jpg",
    back_bytes: Optional[bytes] = None,
    back_ext: Optional[str] = None,
    front_array: Any = None,
    back_array: Any = None,
) -> ScanCardExtractResponse:
    """Run OCR on front and optional back card images concurrently."""
    try:
        if front_array is not None:
            tasks = [asyncio.to_thread(_run_ocr_on_array, front_array)]
            if back_array is not None:
                tasks.append(asyncio.to_thread(_run_ocr_on_array, back_array))
        else:
            tasks = [asyncio.to_thread(_run_ocr_on_bytes, front_bytes, front_ext)]
            if back_bytes is not None and back_ext is not None:
                tasks.append(asyncio.to_thread(_run_ocr_on_bytes, back_bytes, back_ext))

        ocr_results = await asyncio.gather(*tasks)
        front_lines = ocr_results[0]
        back_lines: List[str] = ocr_results[1] if len(ocr_results) > 1 else []
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="OCR processing failed while analyzing the card image.",
        ) from exc

    if not front_lines and not back_lines:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="No readable text found on the provided business card image(s).",
        )

    ai_result = await parse_with_gemini_api(front_lines, back_lines)
    if ai_result is not None:
        return ai_result

    return parse_business_card_lines(front_lines, back_lines)
