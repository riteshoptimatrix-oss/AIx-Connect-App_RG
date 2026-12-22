import asyncio
import re
from typing import Any, Dict, List, Optional, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import APIRouter, Depends, File, HTTPException, Query, Response, UploadFile, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pydantic import BaseModel
from pymongo import DESCENDING

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.models.contact import serialize_contact_document
from app.schemas.auth import MessageResponse, UserResponse
from app.schemas.scan_card import (
    ScannedContactCreate,
    ScannedContactResponse,
    ScannedContactUpdate,
)
from app.services.contact_io_service import (
    ImportContactsResponse,
    export_contacts_bytes,
    import_contacts_from_bytes,
)
from app.services.location_migration import enrich_contacts_locations
from app.services.scan_card_service import ScanCardService

router = APIRouter(prefix="/contacts", tags=["Contacts"])


class ContactsListResponse(BaseModel):
    items: List[ScannedContactResponse]


@router.get(
    "",
    response_model=ContactsListResponse,
    status_code=status.HTTP_200_OK,
    summary="List all saved and scanned contacts for the authenticated user",
)
async def list_contacts(
    q: Optional[str] = Query(default=None, max_length=100),
    area: Optional[str] = Query(default=None, max_length=150),
    plot_no: Optional[str] = Query(default=None, max_length=80),
    lead_source: Optional[str] = Query(default=None, max_length=50),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ContactsListResponse:
    current_user, _ = session
    query_filter: Dict[str, Any] = {"user_id": current_user.id}

    and_clauses: List[Dict[str, Any]] = []
    if q and q.strip():
        escaped = re.escape(q.strip())
        regex = {"$regex": escaped, "$options": "i"}
        and_clauses.append(
            {
                "$or": [
                    {"full_name": regex},
                    {"company": regex},
                    {"designation": regex},
                    {"lead_category": regex},
                    {"email": regex},
                    {"phone_numbers": regex},
                    {"address": regex},
                    {"area": regex},
                    {"plot_no": regex},
                ]
            }
        )
    if area and area.strip():
        area_regex = {"$regex": re.escape(area.strip()), "$options": "i"}
        and_clauses.append({"$or": [{"area": area_regex}, {"address": area_regex}]})
    if plot_no and plot_no.strip():
        plot_regex = {"$regex": re.escape(plot_no.strip()), "$options": "i"}
        and_clauses.append({"$or": [{"plot_no": plot_regex}, {"address": plot_regex}]})
    if lead_source and lead_source.strip() and lead_source.strip().lower() != "all":
        src = lead_source.strip().lower()
        if src == "scanned_card":
            and_clauses.append(
                {
                    "$or": [
                        {"lead_source": "scanned_card"},
                        {"lead_source": {"$in": ["", None]}, "is_scanned_card": True},
                        {"lead_source": {"$exists": False}, "is_scanned_card": True},
                    ]
                }
            )
        elif src == "manual":
            and_clauses.append(
                {
                    "$or": [
                        {"lead_source": "manual"},
                        {"lead_source": {"$in": ["", None]}, "is_scanned_card": False},
                        {"lead_source": {"$exists": False}, "is_scanned_card": False},
                    ]
                }
            )
        else:
            and_clauses.append(
                {
                    "$or": [
                        {"lead_source": src},
                        {"lead_sources": src},
                    ]
                }
            )

    if and_clauses:
        query_filter["$and"] = and_clauses

    cursor = db["contacts"].find(query_filter).sort("created_at", DESCENDING)
    items: List[ScannedContactResponse] = []
    async for doc in cursor:
        items.append(ScannedContactResponse(**serialize_contact_document(doc)))
    return ContactsListResponse(items=items)


@router.post(
    "",
    response_model=ScannedContactResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Manually create a contact with automatic area/plot extraction and geocoding",
)
async def create_manual_contact(
    payload: ScannedContactCreate,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ScannedContactResponse:
    current_user, _ = session
    service = ScanCardService(db)
    return await service.save_contact(
        user_id=current_user.id,
        payload=payload,
        is_scanned_card=False,
    )


@router.put(
    "/{contact_id}",
    response_model=ScannedContactResponse,
    status_code=status.HTTP_200_OK,
    summary="Update a contact owned by the authenticated user",
)
async def update_contact(
    contact_id: str,
    payload: ScannedContactUpdate,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ScannedContactResponse:
    current_user, _ = session
    service = ScanCardService(db)
    return await service.update_contact(
        user_id=current_user.id,
        contact_id=contact_id,
        payload=payload,
    )


@router.delete(
    "/{contact_id}",
    response_model=MessageResponse,
    status_code=status.HTTP_200_OK,
    summary="Delete a saved contact owned by the authenticated user",
)
async def delete_contact(
    contact_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    current_user, _ = session
    try:
        object_id = ObjectId(contact_id)
    except InvalidId as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid contact ID format.",
        ) from exc

    result = await db["contacts"].delete_one(
        {"_id": object_id, "user_id": current_user.id}
    )
    if result.deleted_count == 0:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Contact not found.",
        )
    return MessageResponse(message="Contact deleted successfully.")


@router.post(
    "/import",
    response_model=ImportContactsResponse,
    status_code=status.HTTP_200_OK,
    summary="Import contacts from a CSV or Excel (.xlsx) file for the authenticated user",
)
async def import_contacts(
    file: UploadFile = File(...),
    skip_duplicates: bool = Query(default=True),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ImportContactsResponse:
    current_user, _ = session
    content = await file.read()
    if not content:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file is empty.",
        )
    if len(content) > 10 * 1024 * 1024:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail="File size must be under 10 MB.",
        )

    try:
        result = await import_contacts_from_bytes(
            db,
            user_id=current_user.id,
            filename=file.filename or "contacts.csv",
            content=content,
            skip_duplicates=skip_duplicates,
        )
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(exc),
        ) from exc

    if result.imported_count > 0:
        try:
            asyncio.create_task(
                enrich_contacts_locations(
                    db,
                    user_id=current_user.id,
                    run_nominatim=True,
                    run_playwright=False,
                    limit=min(50, result.imported_count),
                )
            )
        except RuntimeError:
            pass

    return result


@router.get(
    "/export",
    status_code=status.HTTP_200_OK,
    summary="Export all contacts for the authenticated user as CSV or Excel (.xlsx)",
)
async def export_contacts(
    format: str = Query(default="csv", pattern="^(csv|xlsx)$"),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> Response:
    current_user, _ = session
    payload, media_type, filename = await export_contacts_bytes(
        db,
        user_id=current_user.id,
        export_format=format,
    )
    return Response(
        content=payload,
        media_type=media_type,
        headers={
            "Content-Disposition": f'attachment; filename="{filename}"',
        },
    )
