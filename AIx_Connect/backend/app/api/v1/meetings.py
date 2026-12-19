from datetime import datetime, timezone
from typing import Any, Dict, Tuple

from fastapi import APIRouter, BackgroundTasks, Depends, Query, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.models.notification import (
    NOTIFICATION_TYPE_MEETING_CANCELLED,
    NOTIFICATION_TYPE_MEETING_INVITE,
    NOTIFICATION_TYPE_MEETING_UPDATED,
)
from app.schemas.auth import UserResponse
from app.schemas.meeting import (
    MeetingCreateRequest,
    MeetingInviteMoreRequest,
    MeetingItemResponse,
    MeetingRespondRequest,
    MeetingsListResponse,
    MeetingUpdateRequest,
    UpcomingDashboardMeetingsResponse,
)
from app.services.meetings_service import MeetingsService

router = APIRouter(prefix="/meetings", tags=["Meetings & Invitations"])


def _service(db: AsyncIOMotorDatabase) -> MeetingsService:
    return MeetingsService(db)


@router.post(
    "",
    response_model=MeetingItemResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Schedule a new meeting and invite selected or all eligible connections",
)
async def create_meeting(
    payload: MeetingCreateRequest,
    background_tasks: BackgroundTasks,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MeetingItemResponse:
    current_user, _ = session
    svc = _service(db)
    item, doc, newly_invited = await svc.create_meeting(
        host_id=current_user.id,
        payload=payload,
    )
    if newly_invited:
        background_tasks.add_task(
            svc.notify_meeting_users,
            meeting_doc=doc,
            recipient_ids=newly_invited,
            notif_type=NOTIFICATION_TYPE_MEETING_INVITE,
            message_template="{host} has invited you to join a meeting.",
            dedupe_suffix="invite",
        )
    return item


@router.get(
    "",
    response_model=MeetingsListResponse,
    status_code=status.HTTP_200_OK,
    summary="List meetings hosted by or inviting the authenticated user",
)
async def list_meetings(
    limit: int = Query(default=100, ge=1, le=200),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MeetingsListResponse:
    current_user, _ = session
    return await _service(db).list_meetings(viewer_id=current_user.id, limit=limit)


@router.get(
    "/upcoming",
    response_model=UpcomingDashboardMeetingsResponse,
    status_code=status.HTTP_200_OK,
    summary="Return upcoming meetings for the Home Dashboard",
)
async def get_upcoming_meetings(
    limit: int = Query(default=10, ge=1, le=50),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UpcomingDashboardMeetingsResponse:
    current_user, _ = session
    return await _service(db).list_upcoming_for_dashboard(
        viewer_id=current_user.id, limit=limit
    )


@router.get(
    "/{meeting_id}",
    response_model=MeetingItemResponse,
    status_code=status.HTTP_200_OK,
    summary="Return full meeting details and participant invitation statuses",
)
async def get_meeting_detail(
    meeting_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MeetingItemResponse:
    current_user, _ = session
    return await _service(db).get_meeting_detail(
        meeting_id=meeting_id, viewer_id=current_user.id
    )


@router.post(
    "/{meeting_id}/invite",
    response_model=MeetingItemResponse,
    status_code=status.HTTP_200_OK,
    summary="Invite additional eligible connections to an existing meeting",
)
async def invite_more_participants(
    meeting_id: str,
    payload: MeetingInviteMoreRequest,
    background_tasks: BackgroundTasks,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MeetingItemResponse:
    current_user, _ = session
    svc = _service(db)
    item, doc, newly_invited = await svc.invite_more(
        meeting_id=meeting_id,
        host_id=current_user.id,
        invited_user_ids=payload.invited_user_ids,
        invite_all_connections=payload.invite_all_connections,
    )
    if newly_invited:
        background_tasks.add_task(
            svc.notify_meeting_users,
            meeting_doc=doc,
            recipient_ids=newly_invited,
            notif_type=NOTIFICATION_TYPE_MEETING_INVITE,
            message_template="{host} has invited you to join a meeting.",
            dedupe_suffix="invite",
        )
    return item


@router.post(
    "/{meeting_id}/respond",
    response_model=MeetingItemResponse,
    status_code=status.HTTP_200_OK,
    summary="Accept or decline a meeting invitation",
)
async def respond_to_meeting(
    meeting_id: str,
    payload: MeetingRespondRequest,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MeetingItemResponse:
    current_user, _ = session
    return await _service(db).respond_to_invitation(
        meeting_id=meeting_id,
        user_id=current_user.id,
        new_status=payload.status,
    )


@router.patch(
    "/{meeting_id}",
    response_model=MeetingItemResponse,
    status_code=status.HTTP_200_OK,
    summary="Reschedule or update a meeting and notify participants",
)
async def update_meeting(
    meeting_id: str,
    payload: MeetingUpdateRequest,
    background_tasks: BackgroundTasks,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MeetingItemResponse:
    current_user, _ = session
    svc = _service(db)
    item, doc, recipients = await svc.update_meeting(
        meeting_id=meeting_id,
        host_id=current_user.id,
        payload=payload,
    )
    if recipients:
        suffix = str(int(datetime.now(timezone.utc).timestamp()))
        background_tasks.add_task(
            svc.notify_meeting_users,
            meeting_doc=doc,
            recipient_ids=recipients,
            notif_type=NOTIFICATION_TYPE_MEETING_UPDATED,
            message_template="{host} updated the meeting schedule for {title}.",
            dedupe_suffix=f"upd:{suffix}",
        )
    return item


@router.post(
    "/{meeting_id}/cancel",
    response_model=MeetingItemResponse,
    status_code=status.HTTP_200_OK,
    summary="Cancel a meeting and notify participants",
)
async def cancel_meeting(
    meeting_id: str,
    background_tasks: BackgroundTasks,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MeetingItemResponse:
    current_user, _ = session
    svc = _service(db)
    item, doc, recipients = await svc.cancel_meeting(
        meeting_id=meeting_id,
        host_id=current_user.id,
    )
    if recipients:
        background_tasks.add_task(
            svc.notify_meeting_users,
            meeting_doc=doc,
            recipient_ids=recipients,
            notif_type=NOTIFICATION_TYPE_MEETING_CANCELLED,
            message_template="{host} cancelled the meeting: {title}.",
            dedupe_suffix="cancelled",
        )
    return item
