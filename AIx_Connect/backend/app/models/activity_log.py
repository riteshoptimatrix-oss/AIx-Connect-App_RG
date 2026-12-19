from datetime import datetime, timezone
from typing import Any, Dict, Optional

from bson import ObjectId


def new_activity_log_document(
    *,
    action: str,
    module: str,
    status: str = "success",
    user_id: Optional[str] = None,
    user_email: str = "",
    user_name: str = "",
    detail: str = "",
    metadata: Optional[Dict[str, Any]] = None,
    ip_address: str = "",
) -> Dict[str, Any]:
    """Create a MongoDB document for user or admin audit logs."""
    return {
        "user_id": (user_id or "").strip() or None,
        "user_email": (user_email or "").strip().lower(),
        "user_name": (user_name or "").strip(),
        "action": action.strip().upper(),
        "module": module.strip().lower(),
        "status": status.strip().lower() if status else "success",
        "detail": (detail or "").strip()[:500],
        "metadata": metadata if isinstance(metadata, dict) else {},
        "ip_address": (ip_address or "").strip()[:64],
        "created_at": datetime.now(timezone.utc),
    }


def serialize_activity_log(doc: Dict[str, Any]) -> Dict[str, Any]:
    raw_id = doc.get("_id")
    return {
        "id": str(raw_id) if isinstance(raw_id, ObjectId) else str(raw_id or ""),
        "user_id": doc.get("user_id"),
        "user_email": str(doc.get("user_email") or ""),
        "user_name": str(doc.get("user_name") or ""),
        "action": str(doc.get("action") or ""),
        "module": str(doc.get("module") or ""),
        "status": str(doc.get("status") or "success"),
        "detail": str(doc.get("detail") or ""),
        "metadata": doc.get("metadata") if isinstance(doc.get("metadata"), dict) else {},
        "ip_address": str(doc.get("ip_address") or ""),
        "created_at": doc["created_at"],
    }
