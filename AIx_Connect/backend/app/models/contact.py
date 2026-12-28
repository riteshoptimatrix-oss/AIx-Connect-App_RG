from datetime import datetime, timezone
import secrets
from typing import Any, Dict, List, Optional

from bson import ObjectId

from app.core.config import get_settings

LEAD_SOURCE_SCANNED_CARD = "scanned_card"
LEAD_SOURCE_MANUAL = "manual"
LEAD_SOURCE_CSV_IMPORT = "csv_import"
LEAD_SOURCE_SHARED_QR = "shared_qr"
LEAD_SOURCE_LEADFINDER = "leadfinder_agent"
LEAD_SOURCE_EASYADSERVER = "easyadserver"


def generate_share_token() -> str:
    """Generate a URL-safe unique token for card-wise QR lead sharing."""
    return secrets.token_urlsafe(12)


def build_lead_share_url(share_token: str) -> str:
    """Build the canonical shareable URL encoded into a contact's QR code."""
    token = (share_token or "").strip()
    if not token:
        return ""
    base = get_settings().PUBLIC_APP_BASE_URL.rstrip("/")
    return f"{base}/lead/{token}"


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
    area: str = "",
    plot_no: str = "",
    latitude: Optional[float] = None,
    longitude: Optional[float] = None,
    map_url: str = "",
    location_precision: str = "",
    location_source: str = "",
    raw_front_text: str = "",
    raw_back_text: str = "",
    card_image_gridfs_id: str = "",
    is_scanned_card: bool = True,
    client_request_id: Optional[str] = None,
    share_token: Optional[str] = None,
    lead_source: str = "",
    external_lead_id: str = "",
    external_source_user_id: str = "",
    lead_category: str = "",
    external_lead_hash: str = "",
    synced_at: Optional[datetime] = None,
) -> Dict[str, Any]:
    """Construct a MongoDB document for a saved/scanned contact."""
    now = datetime.now(timezone.utc)
    resolved_token = (share_token or "").strip() or generate_share_token()
    resolved_req_id = (
        client_request_id.strip()
        if isinstance(client_request_id, str) and client_request_id.strip()
        else f"auto-{secrets.token_hex(8)}"
    )
    resolved_source = (lead_source or "").strip().lower() or (
        LEAD_SOURCE_SCANNED_CARD if is_scanned_card else LEAD_SOURCE_MANUAL
    )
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
        "area": area.strip(),
        "plot_no": plot_no.strip(),
        "latitude": latitude,
        "longitude": longitude,
        "map_url": map_url.strip(),
        "location_precision": location_precision.strip().lower(),
        "location_source": location_source.strip().lower(),
        "raw_front_text": raw_front_text.strip(),
        "raw_back_text": raw_back_text.strip(),
        "card_image_gridfs_id": (card_image_gridfs_id or "").strip(),
        "is_scanned_card": is_scanned_card,
        "lead_source": resolved_source,
        "lead_sources": [resolved_source],
        "external_lead_id": (external_lead_id or "").strip(),
        "external_source_user_id": (external_source_user_id or "").strip(),
        "lead_category": (lead_category or "").strip(),
        "external_lead_hash": (external_lead_hash or "").strip(),
        "synced_at": synced_at,
        "client_request_id": resolved_req_id,
        "share_token": resolved_token,
        "created_at": now,
        "updated_at": now,
    }


def serialize_contact_document(doc: Dict[str, Any]) -> Dict[str, Any]:
    """Convert a MongoDB contact document into an API-safe dictionary."""
    contact_id = doc["_id"]
    raw_lat = doc.get("latitude")
    raw_lng = doc.get("longitude")
    share_token = str(doc.get("share_token") or "").strip()
    is_scanned = bool(doc.get("is_scanned_card", True))
    raw_source = str(doc.get("lead_source") or "").strip().lower()
    if not raw_source:
        raw_source = LEAD_SOURCE_SCANNED_CARD if is_scanned else LEAD_SOURCE_MANUAL
    card_gridfs_id = str(doc.get("card_image_gridfs_id") or "").strip()
    id_str = str(contact_id) if isinstance(contact_id, ObjectId) else str(contact_id)
    card_image_url = (
        f"/api/v1/scan-card/{id_str}/card-image" if card_gridfs_id else ""
    )
    return {
        "id": id_str,
        "user_id": str(doc["user_id"]),
        "card_image_url": card_image_url,
        "full_name": doc.get("full_name", ""),
        "company": doc.get("company", ""),
        "designation": doc.get("designation", ""),
        "phone_numbers": list(doc.get("phone_numbers", [])),
        "email": doc.get("email", ""),
        "website": doc.get("website", ""),
        "address": doc.get("address", ""),
        "other_info": doc.get("other_info", ""),
        "area": doc.get("area") or "",
        "plot_no": doc.get("plot_no") or "",
        "latitude": float(raw_lat) if isinstance(raw_lat, (int, float)) else None,
        "longitude": float(raw_lng) if isinstance(raw_lng, (int, float)) else None,
        "map_url": doc.get("map_url") or "",
        "location_precision": doc.get("location_precision") or "",
        "location_source": doc.get("location_source") or "",
        "raw_front_text": doc.get("raw_front_text", ""),
        "raw_back_text": doc.get("raw_back_text", ""),
        "is_scanned_card": is_scanned,
        "lead_source": raw_source,
        "external_lead_id": str(doc.get("external_lead_id") or ""),
        "lead_category": str(doc.get("lead_category") or ""),
        "synced_at": doc.get("synced_at"),
        "share_token": share_token,
        "share_url": build_lead_share_url(share_token),
        "created_at": doc["created_at"],
        "updated_at": doc["updated_at"],
    }
