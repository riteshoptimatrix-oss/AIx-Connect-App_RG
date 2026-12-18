from datetime import datetime, timezone
import os
from typing import Any, Dict, Optional

MEDIA_TYPE_DOCUMENT = "document"
MEDIA_TYPE_IMAGE = "image"
MEDIA_TYPE_VIDEO = "video"
MEDIA_TYPE_OTHER = "other"
VALID_MEDIA_TYPES = {
    MEDIA_TYPE_DOCUMENT,
    MEDIA_TYPE_IMAGE,
    MEDIA_TYPE_VIDEO,
    MEDIA_TYPE_OTHER,
}

VISIBILITY_NETWORK = "network"
VISIBILITY_PRIVATE = "private"
VALID_VISIBILITIES = {VISIBILITY_NETWORK, VISIBILITY_PRIVATE}

_IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".heic"}
_VIDEO_EXTS = {".mp4", ".mov", ".webm", ".mkv", ".avi", ".m4v", ".3gp"}
_DOC_EXTS = {
    ".pdf",
    ".doc",
    ".docx",
    ".xls",
    ".xlsx",
    ".ppt",
    ".pptx",
    ".txt",
    ".csv",
    ".rtf",
    ".odt",
    ".ods",
}


def detect_media_type(filename: str, content_type: str = "", explicit: str = "") -> str:
    """Classify an uploaded asset as document, image, video, or other."""
    cleaned_explicit = (explicit or "").strip().lower()
    if cleaned_explicit in VALID_MEDIA_TYPES:
        return cleaned_explicit

    ctype = (content_type or "").strip().lower()
    ext = os.path.splitext((filename or "").strip().lower())[1]

    if ctype.startswith("image/") or ext in _IMAGE_EXTS:
        return MEDIA_TYPE_IMAGE
    if ctype.startswith("video/") or ext in _VIDEO_EXTS:
        return MEDIA_TYPE_VIDEO
    if (
        ctype == "application/pdf"
        or "officedocument" in ctype
        or "msword" in ctype
        or "excel" in ctype
        or "powerpoint" in ctype
        or ctype.startswith("text/")
        or ext in _DOC_EXTS
    ):
        return MEDIA_TYPE_DOCUMENT
    return MEDIA_TYPE_OTHER


def new_company_media_document(
    *,
    owner_user_id: str,
    title: str,
    description: str,
    media_type: str,
    filename: str,
    content_type: str,
    file_size: int,
    gridfs_id: str,
    visibility: str = VISIBILITY_NETWORK,
    contact_id: Optional[str] = None,
) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    return {
        "owner_user_id": owner_user_id,
        "contact_id": contact_id.strip() if isinstance(contact_id, str) and contact_id.strip() else None,
        "title": title.strip() or filename.strip() or "Untitled File",
        "description": description.strip(),
        "media_type": media_type if media_type in VALID_MEDIA_TYPES else MEDIA_TYPE_OTHER,
        "filename": filename.strip() or "file",
        "content_type": content_type.strip() or "application/octet-stream",
        "file_size": int(file_size),
        "gridfs_id": str(gridfs_id),
        "visibility": visibility if visibility in VALID_VISIBILITIES else VISIBILITY_NETWORK,
        "created_at": now,
        "updated_at": now,
    }
