from io import BytesIO
from pathlib import Path
from typing import Any, Set, Tuple

from fastapi import HTTPException, UploadFile, status
from PIL import Image, UnidentifiedImageError

_BLOCKED_EXTENSIONS: Set[str] = {
    ".html", ".htm", ".xhtml", ".svg", ".svgz",
    ".js", ".mjs", ".cjs", ".ts", ".jsx", ".tsx",
    ".exe", ".dll", ".so", ".dylib", ".msi", ".apk", ".ipa",
    ".bat", ".cmd", ".sh", ".bash", ".ps1", ".vbs", ".vbe",
    ".php", ".phtml", ".jsp", ".asp", ".aspx", ".py", ".rb", ".pl",
    ".jar", ".war", ".hta", ".swf",
}

_ALLOWED_MEDIA_EXTENSIONS: Set[str] = {
    # Documents
    ".pdf", ".doc", ".docx", ".xls", ".xlsx", ".ppt", ".pptx",
    ".txt", ".csv", ".rtf", ".odt", ".ods", ".odp", ".md",
    # Images
    ".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".tiff", ".tif",
    # Videos
    ".mp4", ".mov", ".webm", ".mkv", ".avi", ".m4v",
    # Audio / Archives
    ".mp3", ".wav", ".m4a", ".ogg", ".zip",
}

_SAFE_INLINE_CONTENT_TYPES: Set[str] = {
    "image/jpeg",
    "image/png",
    "image/webp",
    "image/gif",
    "application/pdf",
    "video/mp4",
    "video/webm",
}

_PIL_FORMAT_TO_MIME = {
    "JPEG": "image/jpeg",
    "PNG": "image/png",
    "WEBP": "image/webp",
    "GIF": "image/gif",
    "BMP": "image/bmp",
    "TIFF": "image/tiff",
}


async def read_upload_with_limit(
    upload: UploadFile,
    *,
    max_bytes: int,
    label: str = "File",
) -> bytes:
    """Read an UploadFile in bounded chunks, aborting immediately on size overflow."""
    chunks: list[bytes] = []
    total = 0
    chunk_size = 64 * 1024
    while True:
        chunk = await upload.read(chunk_size)
        if not chunk:
            break
        total += len(chunk)
        if total > max_bytes:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail=f"{label} exceeds the maximum allowed size.",
            )
        chunks.append(chunk)
    raw_bytes = b"".join(chunks)
    if not raw_bytes:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Uploaded {label.lower()} is empty.",
        )
    return raw_bytes


def validate_image_bytes(
    raw_bytes: bytes,
    *,
    allowed_formats: Set[str] = frozenset({"JPEG", "PNG", "WEBP", "GIF"}),
    label: str = "image",
) -> str:
    """Verify image magic bytes & structure via Pillow and return canonical MIME type."""
    try:
        with Image.open(BytesIO(raw_bytes)) as img:
            fmt = (img.format or "").upper()
            img.verify()
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid or corrupted {label} file.",
        ) from exc

    if fmt not in allowed_formats:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail=f"Unsupported {label} format '{fmt}'.",
        )
    return _PIL_FORMAT_TO_MIME[fmt]


_IMAGE_MAGIC_PREFIXES = (
    b"\xff\xd8\xff",  # JPEG
    b"\x89PNG\r\n\x1a\n",  # PNG
    b"GIF87a",  # GIF
    b"GIF89a",  # GIF
    b"BM",  # BMP
    b"II*\x00",  # TIFF little-endian
    b"MM\x00*",  # TIFF big-endian
)


def _has_image_magic_bytes(raw_bytes: bytes) -> bool:
    if raw_bytes.startswith(_IMAGE_MAGIC_PREFIXES):
        return True
    if len(raw_bytes) >= 12 and raw_bytes[:4] == b"RIFF" and raw_bytes[8:12] == b"WEBP":
        return True
    return False


def validate_company_media_upload(
    *,
    filename: str,
    content_type: str,
    raw_bytes: bytes,
) -> Tuple[str, str]:
    """Validate uploaded company media against dangerous types and verify image headers."""
    clean_name = Path((filename or "upload").strip()).name or "upload"
    ext = Path(clean_name).suffix.lower()
    clean_ct = (content_type or "application/octet-stream").split(";")[0].strip().lower()
    if clean_ct == "image/jpg":
        clean_ct = "image/jpeg"

    if ext in _BLOCKED_EXTENSIONS or clean_ct in {
        "text/html",
        "application/xhtml+xml",
        "image/svg+xml",
        "application/javascript",
        "text/javascript",
        "application/x-sh",
        "application/x-msdownload",
    }:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail="This file type is not permitted for security reasons.",
        )

    if ext and ext not in _ALLOWED_MEDIA_EXTENSIONS:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail=f"Unsupported file extension '{ext}'.",
        )

    head_lower = raw_bytes[:512].lstrip().lower()
    if head_lower.startswith((b"<html", b"<!doctype html", b"<svg", b"<script")):
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail="Active HTML/SVG/script content is not permitted.",
        )

    if clean_ct.startswith("image/") or ext in {
        ".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".tiff", ".tif"
    }:
        if not _has_image_magic_bytes(raw_bytes):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid or corrupted image file.",
            )

    return clean_name, clean_ct


def is_safe_inline_content_type(content_type: str) -> bool:
    """Only allow inline rendering for safe raster images, PDF, and MP4/WebM."""
    clean = (content_type or "").split(";")[0].strip().lower()
    return clean in _SAFE_INLINE_CONTENT_TYPES


def sanitize_spreadsheet_cell(value: Any) -> Any:
    """Neutralize CSV/Excel formula injection (CWE-1236)."""
    if not isinstance(value, str):
        return value
    stripped = value.lstrip()
    if stripped and stripped[0] in ("=", "+", "-", "@", "\t", "\r"):
        return "'" + value
    return value
