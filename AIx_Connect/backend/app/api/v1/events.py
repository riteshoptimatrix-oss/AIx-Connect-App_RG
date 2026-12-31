from datetime import datetime
from typing import Any, Dict, Optional, Tuple

from fastapi import (
    APIRouter,
    BackgroundTasks,
    Depends,
    File,
    Form,
    Header,
    Query,
    UploadFile,
    status,
)
from fastapi.responses import StreamingResponse
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import MessageResponse, UserResponse
from app.schemas.event import EventItem, EventsListResponse
from app.services.auth_service import AuthService
from app.services.events_service import EventsService

router = APIRouter(prefix="/events", tags=["Events & Discovery"])


def _service(db: AsyncIOMotorDatabase) -> EventsService:
    return EventsService(db)


def _parse_iso_dt(raw: str) -> Optional[datetime]:
    trimmed = (raw or "").strip()
    if not trimmed:
        return None
    try:
        return datetime.fromisoformat(trimmed.replace("Z", "+00:00"))
    except ValueError:
        return None


@router.post(
    "",
    response_model=EventItem,
    status_code=status.HTTP_201_CREATED,
    summary="Create and optionally publish an event with an optional cover image",
)
async def create_event(
    background_tasks: BackgroundTasks,
    title: str = Form(...),
    description: str = Form(default=""),
    location_text: str = Form(default=""),
    latitude: Optional[float] = Form(default=None),
    longitude: Optional[float] = Form(default=None),
    start_at: str = Form(default=""),
    end_at: str = Form(default=""),
    visibility: str = Form(default="connections"),
    publish: bool = Form(default=True),
    cover_image: Optional[UploadFile] = File(default=None),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> EventItem:
    current_user, _ = session
    svc = _service(db)
    item, notify_doc = await svc.create_event(
        creator_id=current_user.id,
        title=title,
        description=description,
        location_text=location_text,
        latitude=latitude,
        longitude=longitude,
        start_at=_parse_iso_dt(start_at),
        end_at=_parse_iso_dt(end_at),
        visibility=visibility,
        publish=publish,
        cover_file=cover_image,
    )
    if notify_doc is not None:
        background_tasks.add_task(
            svc.notify_connections_for_event,
            event_doc=notify_doc,
        )
    return item


@router.get(
    "",
    response_model=EventsListResponse,
    status_code=status.HTTP_200_OK,
    summary="List discoverable events for the authenticated user",
)
async def list_events(
    map_only: bool = Query(default=False),
    limit: int = Query(default=100, ge=1, le=200),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> EventsListResponse:
    current_user, _ = session
    return await _service(db).list_discoverable_events(
        viewer_id=current_user.id,
        has_coordinates_only=map_only,
        limit=limit,
    )


@router.get(
    "/alerts",
    status_code=status.HTTP_200_OK,
    summary="List event alerts for the Home Dashboard",
)
async def list_event_alerts(
    limit: int = Query(default=10, ge=1, le=50),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> Dict[str, Any]:
    current_user, _ = session
    res = await _service(db).list_discoverable_events(
        viewer_id=current_user.id,
        has_coordinates_only=False,
        limit=limit,
    )
    items = []
    for ev in res.items:
        date_label = (
            ev.start_at.strftime("%Y-%m-%d %H:%M")
            if ev.start_at is not None
            else None
        )
        items.append(
            {
                "id": ev.id,
                "title": ev.title,
                "category": "event",
                "description": ev.description or ev.location_text or f"By {ev.creator_name}",
                "date_label": date_label,
            }
        )
    return {"items": items}


@router.get(
    "/{event_id}",
    response_model=EventItem,
    status_code=status.HTTP_200_OK,
    summary="Fetch details for a single event",
)
async def get_event_detail(
    event_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> EventItem:
    current_user, _ = session
    return await _service(db).get_event(
        event_id=event_id,
        viewer_id=current_user.id,
    )


async def _resolve_optional_viewer_id(
    authorization: Optional[str] = Header(default=None),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> Optional[str]:
    if not authorization or not authorization.lower().startswith("bearer "):
        return None
    raw_token = authorization[7:].strip()
    if not raw_token:
        return None
    user, _ = await AuthService(db).verify_token_and_get_user(raw_token)
    return user.id


@router.get(
    "/{event_id}/cover",
    status_code=status.HTTP_200_OK,
    summary="Stream an event cover image from GridFS",
)
async def get_event_cover(
    event_id: str,
    viewer_id: Optional[str] = Depends(_resolve_optional_viewer_id),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> StreamingResponse:
    stream, content_type = await _service(db).open_cover_stream(
        event_id=event_id,
        viewer_id=viewer_id,
    )
    return StreamingResponse(
        stream,
        media_type=content_type,
        headers={"Cache-Control": "private, max-age=3600"},
    )


@router.delete(
    "/{event_id}",
    response_model=MessageResponse,
    status_code=status.HTTP_200_OK,
    summary="Delete an event created by the authenticated user",
)
async def delete_event(
    event_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    current_user, _ = session
    await _service(db).delete_event(event_id=event_id, viewer_id=current_user.id)
    return MessageResponse(message="Event deleted successfully.")
