from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import UserResponse
from app.schemas.leadfinder import (
    DashboardLeadsFeedResponse,
    UserLeadFinderStatusResponse,
    UserLeadFinderSyncResponse,
)
from app.services.leadfinder_service import LeadFinderService

router = APIRouter(tags=["LeadFinderAgent Integration"])


def _svc(db: AsyncIOMotorDatabase) -> LeadFinderService:
    return LeadFinderService(db)


@router.get(
    "/integrations/leadfinder/status",
    response_model=UserLeadFinderStatusResponse,
    status_code=status.HTTP_200_OK,
    summary="Check whether LeadFinderAgent integration is active and authorized for the current user",
)
async def get_leadfinder_user_status(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UserLeadFinderStatusResponse:
    current_user, _ = session
    return await _svc(db).get_user_status(current_user)


@router.post(
    "/integrations/leadfinder/sync",
    response_model=UserLeadFinderSyncResponse,
    status_code=status.HTTP_200_OK,
    summary="Fetch authorized LeadFinderAgent leads via backend proxy and sync them into Contacts & Map",
)
async def sync_leadfinder_leads(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UserLeadFinderSyncResponse:
    current_user, _ = session
    return await _svc(db).sync_for_user(current_user)


@router.get(
    "/leads/feed",
    response_model=DashboardLeadsFeedResponse,
    status_code=status.HTTP_200_OK,
    summary="Return synced LeadFinderAgent leads for the Home Dashboard feed",
)
async def get_leads_feed(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> DashboardLeadsFeedResponse:
    current_user, _ = session
    return await _svc(db).get_dashboard_leads_feed(current_user)
