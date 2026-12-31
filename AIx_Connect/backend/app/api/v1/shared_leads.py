import html
from typing import Any, Dict, List, Optional, Tuple

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.responses import HTMLResponse
from motor.motor_asyncio import AsyncIOMotorDatabase
from pydantic import BaseModel, Field
from pymongo.errors import DuplicateKeyError

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.models.contact import (
    LEAD_SOURCE_SHARED_QR,
    build_lead_share_url,
    new_contact_document,
    serialize_contact_document,
)
from app.schemas.auth import UserResponse
from app.schemas.scan_card import ScannedContactResponse

router = APIRouter(tags=["Shared QR Leads"])


class SharedLeadResponse(BaseModel):
    """Public share-safe representation of a lead resolved from a card QR token."""

    id: str
    full_name: str
    company: str = ""
    designation: str = ""
    phone_numbers: List[str] = Field(default_factory=list)
    email: str = ""
    website: str = ""
    address: str = ""
    other_info: str = ""
    area: str = ""
    plot_no: str = ""
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    map_url: str = ""
    location_precision: str = ""
    location_source: str = ""
    share_token: str
    share_url: str


def _serialize_shared_lead(doc: Dict[str, Any]) -> SharedLeadResponse:
    serialized = serialize_contact_document(doc)
    token = str(serialized.get("share_token") or "")
    return SharedLeadResponse(
        id=serialized["id"],
        full_name=serialized["full_name"],
        company=serialized["company"],
        designation=serialized["designation"],
        phone_numbers=serialized["phone_numbers"],
        email=serialized["email"],
        website=serialized["website"],
        address=serialized["address"],
        other_info=serialized["other_info"],
        area=serialized["area"],
        plot_no=serialized["plot_no"],
        latitude=serialized["latitude"],
        longitude=serialized["longitude"],
        map_url=serialized["map_url"],
        location_precision=serialized["location_precision"],
        location_source=serialized["location_source"],
        share_token=token,
        share_url=build_lead_share_url(token),
    )


@router.get(
    "/leads/shared/{share_token}",
    response_model=SharedLeadResponse,
    status_code=status.HTTP_200_OK,
    summary="Fetch a shared contact/lead by its unique QR share token",
)
async def get_shared_lead(
    share_token: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> SharedLeadResponse:
    token = share_token.strip()
    if not token:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Shared lead not found.",
        )
    doc = await db["contacts"].find_one({"share_token": token})
    if doc is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Shared lead not found or expired.",
        )
    return _serialize_shared_lead(doc)


@router.post(
    "/leads/shared/{share_token}/save",
    response_model=ScannedContactResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Save a scanned QR shared lead into the authenticated user's contacts",
)
async def save_shared_lead_to_contacts(
    share_token: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ScannedContactResponse:
    current_user, _ = session
    token = share_token.strip()
    source_doc = await db["contacts"].find_one({"share_token": token})
    if source_doc is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Shared lead not found.",
        )

    if str(source_doc.get("user_id") or "") == current_user.id:
        return ScannedContactResponse(**serialize_contact_document(source_doc))

    import_request_id = f"shared:{token}"
    existing = await db["contacts"].find_one(
        {"user_id": current_user.id, "client_request_id": import_request_id}
    )
    if existing is not None:
        return ScannedContactResponse(**serialize_contact_document(existing))

    new_doc = new_contact_document(
        user_id=current_user.id,
        full_name=str(source_doc.get("full_name") or ""),
        company=str(source_doc.get("company") or ""),
        designation=str(source_doc.get("designation") or ""),
        phone_numbers=list(source_doc.get("phone_numbers") or []),
        email=str(source_doc.get("email") or ""),
        website=str(source_doc.get("website") or ""),
        address=str(source_doc.get("address") or ""),
        other_info=str(source_doc.get("other_info") or ""),
        area=str(source_doc.get("area") or ""),
        plot_no=str(source_doc.get("plot_no") or ""),
        latitude=source_doc.get("latitude"),
        longitude=source_doc.get("longitude"),
        map_url=str(source_doc.get("map_url") or ""),
        location_precision=str(source_doc.get("location_precision") or ""),
        location_source=str(source_doc.get("location_source") or ""),
        is_scanned_card=True,
        lead_source=LEAD_SOURCE_SHARED_QR,
        client_request_id=import_request_id,
    )
    try:
        result = await db["contacts"].insert_one(new_doc)
        new_doc["_id"] = result.inserted_id
    except DuplicateKeyError:
        existing = await db["contacts"].find_one(
            {"user_id": current_user.id, "client_request_id": import_request_id}
        )
        if existing is not None:
            return ScannedContactResponse(**serialize_contact_document(existing))
        raise

    return ScannedContactResponse(**serialize_contact_document(new_doc))


def render_shared_lead_html(doc: Dict[str, Any]) -> HTMLResponse:
    """Render a clean mobile web fallback card when QR URL is opened in a browser."""
    lead = _serialize_shared_lead(doc)
    name = html.escape(lead.full_name)
    company_line = html.escape(
        " • ".join(p for p in (lead.company, lead.designation) if p)
    )
    plot_area = html.escape(" • ".join(p for p in (lead.plot_no, lead.area) if p))
    address = html.escape(lead.address)
    phone = lead.phone_numbers[0] if lead.phone_numbers else ""
    safe_phone = html.escape(phone)
    deep_link = f"aixconnect://lead/{html.escape(lead.share_token)}"

    maps_href = ""
    if lead.map_url and lead.map_url.lower().startswith(("http://", "https://")):
        maps_href = html.escape(lead.map_url)
    elif lead.latitude is not None and lead.longitude is not None:
        maps_href = f"https://www.google.com/maps/search/?api=1&query={lead.latitude},{lead.longitude}"

    maps_btn = (
        f'<a class="btn secondary" href="{maps_href}" target="_blank" rel="noopener">Open in Google Maps</a>'
        if maps_href
        else ""
    )
    call_btn = (
        f'<a class="btn secondary" href="tel:{safe_phone}">Call {safe_phone}</a>'
        if safe_phone
        else ""
    )

    body = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>{name} — AIx Connect</title>
  <style>
    body {{ font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; margin: 0; background: #f4f6fb; color: #161b26; display: flex; min-height: 100vh; align-items: center; justify-content: center; padding: 20px; }}
    .card {{ background: #fff; border-radius: 20px; max-width: 420px; width: 100%; padding: 24px; box-shadow: 0 10px 30px rgba(24, 34, 68, 0.10); }}
    .badge {{ display: inline-block; font-size: 12px; font-weight: 600; color: #3949ab; background: #e8eaf6; padding: 4px 10px; border-radius: 999px; margin-bottom: 12px; }}
    h1 {{ margin: 0 0 6px; font-size: 22px; }}
    .sub {{ margin: 0 0 12px; color: #5a6478; font-size: 14px; }}
    .meta {{ background: #f7f9fc; border-radius: 12px; padding: 12px; font-size: 13.5px; color: #334155; margin-bottom: 16px; line-height: 1.5; }}
    .btn {{ display: block; text-align: center; text-decoration: none; padding: 12px 16px; border-radius: 12px; font-weight: 600; margin-top: 10px; font-size: 14px; }}
    .primary {{ background: #3949ab; color: #fff; }}
    .secondary {{ background: #eef2ff; color: #283593; }}
  </style>
</head>
<body>
  <div class="card">
    <span class="badge">AIx Connect Shared Lead</span>
    <h1>{name}</h1>
    {f'<p class="sub">{company_line}</p>' if company_line else ''}
    <div class="meta">
      {f'<div><strong>Plot / Area:</strong> {plot_area}</div>' if plot_area else ''}
      {f'<div><strong>Address:</strong> {address}</div>' if address else ''}
      {f'<div><strong>Phone:</strong> {safe_phone}</div>' if safe_phone else ''}
    </div>
    <a class="btn primary" href="{deep_link}">Open in AIx Connect Map</a>
    {maps_btn}
    {call_btn}
  </div>
</body>
</html>"""
    return HTMLResponse(content=body, status_code=200)
