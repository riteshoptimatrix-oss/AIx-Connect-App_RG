from datetime import datetime, timezone
import re
from typing import Any, Dict, List, Optional

from bson import ObjectId

USER_TYPE_EXPLORER = "explorer"
USER_TYPE_BUSINESS_OWNER = "business_owner"
VALID_USER_TYPES = {USER_TYPE_EXPLORER, USER_TYPE_BUSINESS_OWNER}

ROLE_USER = "user"
ROLE_ADMIN = "admin"
VALID_ROLES = {ROLE_USER, ROLE_ADMIN}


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
    user_type: Optional[str] = None,
    business_profile_completed: bool = False,
    business_profile: Optional[Dict[str, Any]] = None,
    role: str = ROLE_USER,
) -> Dict[str, Any]:
    """Construct a MongoDB document for a newly registered user."""
    now = datetime.now(timezone.utc)
    resolved_username = normalize_username(username) or generate_username_candidate(
        full_name, email
    )
    resolved_role = role if role in VALID_ROLES else ROLE_USER
    return {
        "full_name": full_name.strip(),
        "email": email.strip().lower(),
        "username": resolved_username,
        "headline": headline.strip(),
        "company": company.strip(),
        "avatar_url": avatar_url.strip(),
        "role": resolved_role,
        "user_type": user_type,
        "business_profile_completed": bool(business_profile_completed),
        "business_profile": business_profile,
        "password_hash": password_hash,
        "token_version": 0,
        "is_active": True,
        "created_at": now,
        "updated_at": now,
    }


def serialize_business_profile(raw: Any) -> Optional[Dict[str, Any]]:
    """Normalize persisted business profile data safely."""
    if not isinstance(raw, dict):
        return None
    raw_categories = raw.get("business_categories")
    categories: List[str] = []
    if isinstance(raw_categories, list):
        categories = [str(c).strip() for c in raw_categories if str(c).strip()]
    primary_cat = str(raw.get("business_category") or "").strip()
    if not categories and primary_cat:
        categories = [primary_cat]
    raw_extra = raw.get("additional_mobile_numbers")
    extra_numbers: List[str] = (
        [str(n).strip() for n in raw_extra if str(n).strip()]
        if isinstance(raw_extra, list)
        else []
    )
    raw_lat = raw.get("latitude")
    raw_lng = raw.get("longitude")
    return {
        "full_name": str(raw.get("full_name") or "").strip(),
        "business_name": str(raw.get("business_name") or "").strip(),
        "mobile_number": str(raw.get("mobile_number") or "").strip(),
        "additional_mobile_numbers": extra_numbers,
        "business_address": str(raw.get("business_address") or "").strip(),
        "website": str(raw.get("website") or "").strip(),
        "email_address": str(raw.get("email_address") or "").strip().lower(),
        "google_maps_link": str(raw.get("google_maps_link") or "").strip(),
        "business_categories": categories,
        "area": str(raw.get("area") or "").strip(),
        "plot_no": str(raw.get("plot_no") or "").strip(),
        "latitude": float(raw_lat) if isinstance(raw_lat, (int, float)) else None,
        "longitude": float(raw_lng) if isinstance(raw_lng, (int, float)) else None,
        "updated_at": raw.get("updated_at"),
    }


def serialize_user_document(doc: Dict[str, Any]) -> Dict[str, Any]:
    """Convert a MongoDB user document into an API-safe dictionary (no password_hash)."""
    user_id = doc["_id"]
    fallback_username = generate_username_candidate(
        str(doc.get("full_name") or ""),
        str(doc.get("email") or ""),
    )
    raw_user_type = doc.get("user_type")
    user_type = (
        str(raw_user_type).strip().lower()
        if isinstance(raw_user_type, str) and raw_user_type.strip().lower() in VALID_USER_TYPES
        else None
    )
    business_profile = serialize_business_profile(doc.get("business_profile"))
    completed = bool(doc.get("business_profile_completed", False)) and business_profile is not None
    raw_role = doc.get("role")
    role = (
        str(raw_role).strip().lower()
        if isinstance(raw_role, str) and raw_role.strip().lower() in VALID_ROLES
        else ROLE_USER
    )
    return {
        "id": str(user_id) if isinstance(user_id, ObjectId) else str(user_id),
        "full_name": doc["full_name"],
        "email": doc["email"],
        "username": str(doc.get("username") or fallback_username),
        "headline": str(doc.get("headline") or ""),
        "company": str(doc.get("company") or ""),
        "avatar_url": str(doc.get("avatar_url") or ""),
        "role": role,
        "user_type": user_type,
        "business_profile_completed": completed,
        "business_profile": business_profile,
        "is_active": bool(doc.get("is_active", True)),
        "created_at": doc["created_at"],
        "updated_at": doc["updated_at"],
    }
