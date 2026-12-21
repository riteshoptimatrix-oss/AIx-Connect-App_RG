from typing import Any, Dict, List, Tuple

from fastapi import APIRouter, Depends, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pydantic import BaseModel
from pymongo import DESCENDING

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.models.contact import LEAD_SOURCE_LEADFINDER
from app.schemas.auth import UserResponse
from app.services.meetings_service import MeetingsService

router = APIRouter(tags=["Dashboard & Contacts"])


class DashboardSummaryResponse(BaseModel):
    total_contacts: int
    new_leads: int
    todays_meetings: int


class RecentContactItemResponse(BaseModel):
    id: str
    name: str
    business_or_profession: str
    added_at: str
    is_scanned_card: bool


class RecentContactsListResponse(BaseModel):
    items: List[RecentContactItemResponse]


@router.get(
    "/dashboard/summary",
    response_model=DashboardSummaryResponse,
    status_code=status.HTTP_200_OK,
    summary="Return real dashboard summary counts for the authenticated user",
)
async def get_dashboard_summary(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> DashboardSummaryResponse:
    current_user, _ = session
    total_contacts = await db["contacts"].count_documents({"user_id": current_user.id})
    new_leads = await db["contacts"].count_documents(
        {"user_id": current_user.id, "lead_source": LEAD_SOURCE_LEADFINDER}
    )
    todays_meetings = await MeetingsService(db).count_todays_meetings(
        viewer_id=current_user.id
    )
    return DashboardSummaryResponse(
        total_contacts=total_contacts,
        new_leads=new_leads,
        todays_meetings=todays_meetings,
    )


@router.get(
    "/contacts/recent",
    response_model=RecentContactsListResponse,
    status_code=status.HTTP_200_OK,
    summary="Return recently saved or scanned contacts for the authenticated user",
)
async def get_recent_contacts(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> RecentContactsListResponse:
    current_user, _ = session
    cursor = (
        db["contacts"]
        .find({"user_id": current_user.id})
        .sort("created_at", DESCENDING)
        .limit(10)
    )
    items: List[RecentContactItemResponse] = []
    async for doc in cursor:
        profession = doc.get("designation") or doc.get("company") or "Contact"
        items.append(
            RecentContactItemResponse(
                id=str(doc["_id"]),
                name=doc.get("full_name", ""),
                business_or_profession=profession,
                added_at=doc["created_at"].isoformat(),
                is_scanned_card=bool(doc.get("is_scanned_card", True)),
            )
        )
    return RecentContactsListResponse(items=items)
