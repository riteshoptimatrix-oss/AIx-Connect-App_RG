from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import UserResponse
from app.schemas.leadfinder import (
    UserLeadFinderStatusResponse,
    UserLeadFinderSyncResponse,
)
from app.services.easyadserver_service import EasyAdServerService

router = APIRouter(tags=["EasyAdServer Integration"])


def _svc(db: AsyncIOMotorDatabase) -> EasyAdServerService:
    return EasyAdServerService(db)


@router.get(
    "/integrations/easyadserver/status",
    response_model=UserLeadFinderStatusResponse,
    status_code=status.HTTP_200_OK,
    summary="Check whether EasyAdServer integration is active and authorized for the current user",
)
async def get_easyadserver_user_status(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UserLeadFinderStatusResponse:
    current_user, _ = session
    return await _svc(db).get_user_status(current_user)


@router.post(
    "/integrations/easyadserver/sync",
    response_model=UserLeadFinderSyncResponse,
    status_code=status.HTTP_200_OK,
    summary="Fetch authorized EasyAdServer leads via backend proxy and sync them into Contacts & Map",
)
async def sync_easyadserver_leads(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UserLeadFinderSyncResponse:
    current_user, _ = session
    return await _svc(db).sync_for_user(current_user)
