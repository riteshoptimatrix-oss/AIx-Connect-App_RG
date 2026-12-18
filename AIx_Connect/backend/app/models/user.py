from datetime import datetime, timezone
import re
from typing import Any, Dict

from bson import ObjectId


def normalize_username(raw: str) -> str:
    """Normalize a username slug to lowercase alphanumeric/underscore/dot."""
    cleaned = re.sub(r"[^a-z0-9._]+", "_", (raw or "").strip().lower()).strip("._")
    return cleaned[:40]


def generate_username_candidate(full_name: str, email: str) -> str:
    """Derive a clean base username from email local part or full name."""
    local_part = (email or "").split("@")[0]
    cand = normalize_username(local_part)
    if len(cand) >= 3:
        return cand[:32]
    fallback = normalize_username(full_name)
    if len(fallback) >= 3:
        return fallback[:32]
    return "user"


def new_user_document(
    full_name: str,
    email: str,
    password_hash: str,
    *,
    username: str = "",
    headline: str = "",
    company: str = "",
    avatar_url: str = "",
) -> Dict[str, Any]:
    """Construct a MongoDB document for a newly registered user."""
    now = datetime.now(timezone.utc)
    resolved_username = normalize_username(username) or generate_username_candidate(
        full_name, email
    )
    return {
        "full_name": full_name.strip(),
        "email": email.strip().lower(),
        "username": resolved_username,
        "headline": headline.strip(),
        "company": company.strip(),
        "avatar_url": avatar_url.strip(),
        "password_hash": password_hash,
        "is_active": True,
        "created_at": now,
        "updated_at": now,
    }


def serialize_user_document(doc: Dict[str, Any]) -> Dict[str, Any]:
    """Convert a MongoDB user document into an API-safe dictionary (no password_hash)."""
    user_id = doc["_id"]
    fallback_username = generate_username_candidate(
        str(doc.get("full_name") or ""),
        str(doc.get("email") or ""),
    )
    return {
        "id": str(user_id) if isinstance(user_id, ObjectId) else str(user_id),
        "full_name": doc["full_name"],
        "email": doc["email"],
        "username": str(doc.get("username") or fallback_username),
        "headline": str(doc.get("headline") or ""),
        "company": str(doc.get("company") or ""),
        "avatar_url": str(doc.get("avatar_url") or ""),
        "is_active": bool(doc.get("is_active", True)),
        "created_at": doc["created_at"],
        "updated_at": doc["updated_at"],
    }
