from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, Query, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import UserResponse
from app.schemas.notification import (
    NotificationMarkAllReadResponse,
    NotificationMarkReadResponse,
    NotificationsListResponse,
    UnreadCountResponse,
)
from app.services.notifications_service import NotificationsService

router = APIRouter(prefix="/notifications", tags=["Notifications"])


def _service(db: AsyncIOMotorDatabase) -> NotificationsService:
    return NotificationsService(db)


@router.get(
    "",
    response_model=NotificationsListResponse,
    status_code=status.HTTP_200_OK,
    summary="List persistent notifications for the authenticated user",
)
async def list_notifications(
    unread_only: bool = Query(default=False),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> NotificationsListResponse:
    current_user, _ = session
    return await _service(db).list_notifications(
        current_user_id=current_user.id,
        unread_only=unread_only,
        limit=limit,
        offset=offset,
    )


@router.get(
    "/unread-count",
    response_model=UnreadCountResponse,
    status_code=status.HTTP_200_OK,
    summary="Get unread notification count for the authenticated user",
)
async def get_unread_notification_count(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UnreadCountResponse:
    current_user, _ = session
    return await _service(db).get_unread_count(current_user_id=current_user.id)


@router.post(
    "/read-all",
    response_model=NotificationMarkAllReadResponse,
    status_code=status.HTTP_200_OK,
    summary="Mark all unread notifications as read for the authenticated user",
)
async def mark_all_notifications_read(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> NotificationMarkAllReadResponse:
    current_user, _ = session
    return await _service(db).mark_all_as_read(current_user_id=current_user.id)


@router.post(
    "/{notification_id}/read",
    response_model=NotificationMarkReadResponse,
    status_code=status.HTTP_200_OK,
    summary="Mark a single notification as read",
)
async def mark_single_notification_read(
    notification_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> NotificationMarkReadResponse:
    current_user, _ = session
    return await _service(db).mark_as_read(
        notification_id=notification_id,
        current_user_id=current_user.id,
    )
