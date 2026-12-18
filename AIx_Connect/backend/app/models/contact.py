from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from bson import ObjectId


def new_contact_document(
    user_id: str,
    full_name: str,
    company: str = "",
    designation: str = "",
    phone_numbers: Optional[List[str]] = None,
    email: str = "",
    website: str = "",
    address: str = "",
    other_info: str = "",
    raw_front_text: str = "",
    raw_back_text: str = "",
    client_request_id: Optional[str] = None,
) -> Dict[str, Any]:
    """Construct a MongoDB document for a saved/scanned contact."""
    now = datetime.now(timezone.utc)
    return {
        "user_id": user_id,
        "full_name": full_name.strip(),
        "company": company.strip(),
        "designation": designation.strip(),
        "phone_numbers": [p.strip() for p in (phone_numbers or []) if p.strip()],
        "email": email.strip().lower(),
        "website": website.strip(),
        "address": address.strip(),
        "other_info": other_info.strip(),
        "raw_front_text": raw_front_text.strip(),
        "raw_back_text": raw_back_text.strip(),
        "is_scanned_card": True,
        "client_request_id": client_request_id,
        "created_at": now,
        "updated_at": now,
    }


def serialize_contact_document(doc: Dict[str, Any]) -> Dict[str, Any]:
    """Convert a MongoDB contact document into an API-safe dictionary."""
    contact_id = doc["_id"]
    return {
        "id": str(contact_id) if isinstance(contact_id, ObjectId) else str(contact_id),
        "user_id": str(doc["user_id"]),
        "full_name": doc.get("full_name", ""),
        "company": doc.get("company", ""),
        "designation": doc.get("designation", ""),
        "phone_numbers": list(doc.get("phone_numbers", [])),
        "email": doc.get("email", ""),
        "website": doc.get("website", ""),
        "address": doc.get("address", ""),
        "other_info": doc.get("other_info", ""),
        "raw_front_text": doc.get("raw_front_text", ""),
        "raw_back_text": doc.get("raw_back_text", ""),
        "is_scanned_card": bool(doc.get("is_scanned_card", True)),
        "created_at": doc["created_at"],
        "updated_at": doc["updated_at"],
    }
