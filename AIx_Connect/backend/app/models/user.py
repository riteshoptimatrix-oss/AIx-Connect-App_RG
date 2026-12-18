from datetime import datetime, timezone
from typing import Any, Dict

from bson import ObjectId


def new_user_document(
    full_name: str,
    email: str,
    password_hash: str,
) -> Dict[str, Any]:
    """Construct a MongoDB document for a newly registered user."""
    now = datetime.now(timezone.utc)
    return {
        "full_name": full_name.strip(),
        "email": email.strip().lower(),
        "password_hash": password_hash,
        "is_active": True,
        "created_at": now,
        "updated_at": now,
    }


def serialize_user_document(doc: Dict[str, Any]) -> Dict[str, Any]:
    """Convert a MongoDB user document into an API-safe dictionary (no password_hash)."""
    user_id = doc["_id"]
    return {
        "id": str(user_id) if isinstance(user_id, ObjectId) else str(user_id),
        "full_name": doc["full_name"],
        "email": doc["email"],
        "is_active": bool(doc.get("is_active", True)),
        "created_at": doc["created_at"],
        "updated_at": doc["updated_at"],
    }
