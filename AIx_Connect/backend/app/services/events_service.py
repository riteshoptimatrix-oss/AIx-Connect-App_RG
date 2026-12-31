from datetime import datetime, timezone
import logging
from typing import Any, AsyncIterator, Dict, List, Optional, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, UploadFile, status
from motor.motor_asyncio import AsyncIOMotorDatabase, AsyncIOMotorGridFSBucket
from pymongo import DESCENDING, ReturnDocument

from app.core.upload_security import read_upload_with_limit, validate_image_bytes
from app.models.connection import serialize_id
from app.models.event import (
    EVENT_STATUS_DRAFT,
    EVENT_STATUS_PUBLISHED,
    EVENT_VISIBILITY_CONNECTIONS,
    EVENT_VISIBILITY_PUBLIC,
    new_event_document,
)
from app.models.notification import NOTIFICATION_TYPE_NEW_EVENT
from app.models.user import serialize_user_document
from app.schemas.event import EventItem, EventsListResponse
from app.services.location_service import (
    extract_coords_from_text,
    extract_plot_and_area,
    geocode_with_nominatim_detailed,
)
from app.services.notifications_service import NotificationsService

logger = logging.getLogger("aix_connect.events")

MAX_EVENT_COVER_BYTES = 8 * 1024 * 1024  # 8 MB
ALLOWED_IMAGE_CONTENT_TYPES = {
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
    "image/gif",
}


class EventsService:
    """Manages event creation, GridFS cover images, map discovery, and connection notifications."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.events = db["events"]
        self.users = db["users"]
        self.connections = db["connections"]
        self.cover_bucket = AsyncIOMotorGridFSBucket(db, bucket_name="event_covers")

    @staticmethod
    def _parse_object_id(raw_id: str, label: str = "event ID") -> ObjectId:
        try:
            return ObjectId(raw_id.strip())
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid {label} format.",
            ) from exc

    async def _get_connected_user_ids(self, user_id: str) -> List[str]:
        connected: List[str] = []
        async for doc in self.connections.find(
            {"$or": [{"user_one_id": user_id}, {"user_two_id": user_id}]}
        ):
            other = (
                str(doc["user_two_id"])
                if str(doc["user_one_id"]) == user_id
                else str(doc["user_one_id"])
            )
            if other and other != user_id:
                connected.append(other)
        return list(dict.fromkeys(connected))

    async def _can_view_event(self, doc: Dict[str, Any], viewer_id: str) -> bool:
        creator_id = str(doc.get("creator_id") or "")
        if creator_id == viewer_id:
            return True
        if doc.get("status") != EVENT_STATUS_PUBLISHED:
            return False
        if doc.get("visibility") == EVENT_VISIBILITY_PUBLIC:
            return True
        # connections-only event
        connected_ids = await self._get_connected_user_ids(viewer_id)
        return creator_id in connected_ids

    async def _serialize(
        self,
        doc: Dict[str, Any],
        *,
        creator_override: Optional[Dict[str, Any]] = None,
    ) -> EventItem:
        creator = creator_override
        if creator is None:
            try:
                udoc = await self.users.find_one({"_id": ObjectId(str(doc["creator_id"]))})
                if udoc is not None:
                    creator = serialize_user_document(udoc)
            except Exception:
                creator = None

        return EventItem(
            id=serialize_id(doc["_id"]),
            creator_id=str(doc.get("creator_id") or ""),
            creator_name=str((creator or {}).get("full_name") or "User"),
            creator_username=str((creator or {}).get("username") or ""),
            creator_avatar_url=str((creator or {}).get("avatar_url") or ""),
            title=str(doc.get("title") or ""),
            description=str(doc.get("description") or ""),
            location_text=str(doc.get("location_text") or ""),
            area=str(doc.get("area") or ""),
            latitude=doc.get("latitude"),
            longitude=doc.get("longitude"),
            start_at=doc.get("start_at"),
            end_at=doc.get("end_at"),
            cover_image_url=str(doc.get("cover_image_url") or ""),
            visibility=str(doc.get("visibility") or EVENT_VISIBILITY_CONNECTIONS),
            status=str(doc.get("status") or EVENT_STATUS_PUBLISHED),
            published_at=doc.get("published_at"),
            created_at=doc["created_at"],
            updated_at=doc["updated_at"],
        )

    async def _resolve_location(
        self,
        *,
        location_text: str,
        latitude: Optional[float],
        longitude: Optional[float],
    ) -> Tuple[str, Optional[float], Optional[float]]:
        area, _ = extract_plot_and_area(address=location_text)
        lat = latitude
        lng = longitude
        if (lat is None or lng is None) and location_text.strip():
            coords = extract_coords_from_text(location_text)
            if coords is None:
                try:
                    geo = await geocode_with_nominatim_detailed(
                        address=location_text,
                        area=area,
                        company="",
                    )
                    if geo is not None:
                        coords = (geo[0], geo[1])
                except Exception:
                    coords = None
            if coords is not None:
                lat, lng = coords[0], coords[1]
        return area, lat, lng

    async def notify_connections_for_event(self, *, event_doc: Dict[str, Any]) -> None:
        """Non-blocking fan-out to all eligible connections with deduplication."""
        try:
            event_id = serialize_id(event_doc["_id"])
            creator_id = str(event_doc.get("creator_id") or "")
            if not creator_id or event_doc.get("status") != EVENT_STATUS_PUBLISHED:
                return

            recipient_ids = await self._get_connected_user_ids(creator_id)
            if not recipient_ids:
                return

            creator_doc = await self.users.find_one({"_id": ObjectId(creator_id)})
            creator_name = (
                str(serialize_user_document(creator_doc).get("full_name") or "Someone")
                if creator_doc is not None
                else "Someone"
            )
            title = str(event_doc.get("title") or "New Event")
            location_text = str(event_doc.get("location_text") or "")
            cover_url = str(event_doc.get("cover_image_url") or "")
            notif_service = NotificationsService(self.db)

            for recipient_id in recipient_ids:
                try:
                    await notif_service.create_and_emit_notification(
                        recipient_id=recipient_id,
                        sender_id=creator_id,
                        notif_type=NOTIFICATION_TYPE_NEW_EVENT,
                        title=title,
                        message_preview=f"{creator_name} just posted a new event near you!",
                        dedupe_key=f"event_published:{event_id}:{recipient_id}",
                        event_id=event_id,
                        event_title=title,
                        event_location=location_text,
                        event_cover_url=cover_url,
                        sender_doc=creator_doc,
                    )
                except Exception as exc:
                    logger.warning(
                        "Failed to notify user %s for event %s: %s",
                        recipient_id,
                        event_id,
                        exc,
                    )

            await self.events.update_one(
                {"_id": event_doc["_id"]},
                {"$set": {"notifications_sent_at": datetime.now(timezone.utc)}},
            )
        except Exception as exc:
            logger.exception("Event notification fan-out failed: %s", exc)

    async def create_event(
        self,
        *,
        creator_id: str,
        title: str,
        description: str = "",
        location_text: str = "",
        latitude: Optional[float] = None,
        longitude: Optional[float] = None,
        start_at: Optional[datetime] = None,
        end_at: Optional[datetime] = None,
        visibility: str = EVENT_VISIBILITY_CONNECTIONS,
        publish: bool = True,
        cover_file: Optional[UploadFile] = None,
    ) -> Tuple[EventItem, Optional[Dict[str, Any]]]:
        clean_title = (title or "").strip()
        if len(clean_title) < 2:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Event title must be at least 2 characters.",
            )

        area, resolved_lat, resolved_lng = await self._resolve_location(
            location_text=location_text,
            latitude=latitude,
            longitude=longitude,
        )

        event_status = EVENT_STATUS_PUBLISHED if publish else EVENT_STATUS_DRAFT
        doc = new_event_document(
            creator_id=creator_id,
            title=clean_title,
            description=description,
            location_text=location_text,
            area=area,
            latitude=resolved_lat,
            longitude=resolved_lng,
            start_at=start_at,
            end_at=end_at,
            visibility=visibility,
            status=event_status,
        )

        cover_bytes: Optional[bytes] = None
        cover_type = "image/jpeg"
        cover_filename = "cover.jpg"
        if cover_file is not None and cover_file.filename:
            raw_ct = (cover_file.content_type or "image/jpeg").strip().lower()
            if raw_ct == "image/jpg":
                raw_ct = "image/jpeg"
            if raw_ct not in ALLOWED_IMAGE_CONTENT_TYPES:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Unsupported cover image format. Use JPG, PNG, WebP, or GIF.",
                )
            cover_bytes = await read_upload_with_limit(
                cover_file,
                max_bytes=MAX_EVENT_COVER_BYTES,
                label="Event cover image",
            )
            cover_type = validate_image_bytes(
                cover_bytes,
                allowed_formats={"JPEG", "PNG", "WEBP", "GIF"},
                label="event cover image",
            )
            cover_filename = (cover_file.filename or "cover.jpg").strip() or "cover.jpg"

        res = await self.events.insert_one(doc)
        doc["_id"] = res.inserted_id
        event_id = serialize_id(res.inserted_id)

        if cover_bytes:
            file_id = await self.cover_bucket.upload_from_stream(
                cover_filename,
                cover_bytes,
                metadata={"event_id": event_id, "content_type": cover_type},
            )
            now = datetime.now(timezone.utc)
            cover_url = f"/api/v1/events/{event_id}/cover?v={int(now.timestamp())}"
            doc = await self.events.find_one_and_update(
                {"_id": res.inserted_id},
                {
                    "$set": {
                        "cover_image_file_id": file_id,
                        "cover_image_url": cover_url,
                        "updated_at": now,
                    }
                },
                return_document=ReturnDocument.AFTER,
            )

        item = await self._serialize(doc)
        notify_doc = doc if event_status == EVENT_STATUS_PUBLISHED else None
        return item, notify_doc

    async def list_discoverable_events(
        self,
        *,
        viewer_id: str,
        has_coordinates_only: bool = False,
        limit: int = 100,
    ) -> EventsListResponse:
        connected_ids = await self._get_connected_user_ids(viewer_id)
        or_clauses: List[Dict[str, Any]] = [
            {"creator_id": viewer_id},
            {"status": EVENT_STATUS_PUBLISHED, "visibility": EVENT_VISIBILITY_PUBLIC},
        ]
        if connected_ids:
            or_clauses.append(
                {
                    "status": EVENT_STATUS_PUBLISHED,
                    "visibility": EVENT_VISIBILITY_CONNECTIONS,
                    "creator_id": {"$in": connected_ids},
                }
            )

        query: Dict[str, Any] = {"$or": or_clauses}
        if has_coordinates_only:
            query["status"] = EVENT_STATUS_PUBLISHED
            query["latitude"] = {"$ne": None}
            query["longitude"] = {"$ne": None}

        bounded_limit = max(1, min(limit, 200))
        docs = (
            await self.events.find(query)
            .sort([("published_at", DESCENDING), ("created_at", DESCENDING)])
            .limit(bounded_limit)
            .to_list(length=bounded_limit)
        )

        creator_oids: List[ObjectId] = []
        for d in docs:
            try:
                creator_oids.append(ObjectId(str(d["creator_id"])))
            except Exception:
                pass

        creators_by_id: Dict[str, Dict[str, Any]] = {}
        if creator_oids:
            async for udoc in self.users.find({"_id": {"$in": creator_oids}}):
                s = serialize_user_document(udoc)
                creators_by_id[s["id"]] = s

        items = [
            await self._serialize(
                doc, creator_override=creators_by_id.get(str(doc["creator_id"]))
            )
            for doc in docs
        ]
        return EventsListResponse(items=items, total_count=len(items))

    async def get_event(self, *, event_id: str, viewer_id: str) -> EventItem:
        oid = self._parse_object_id(event_id, "event ID")
        doc = await self.events.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Event not found.",
            )
        if not await self._can_view_event(doc, viewer_id):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You do not have permission to view this event.",
            )
        return await self._serialize(doc)

    async def open_cover_stream(
        self, *, event_id: str, viewer_id: Optional[str] = None
    ) -> Tuple[AsyncIterator[bytes], str]:
        oid = self._parse_object_id(event_id, "event ID")
        doc = await self.events.find_one(
            {"_id": oid},
            {"cover_image_file_id": 1, "creator_id": 1, "status": 1, "visibility": 1},
        )
        if doc is None or not doc.get("cover_image_file_id"):
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Event cover image not found.",
            )

        is_public_published = (
            doc.get("status") == EVENT_STATUS_PUBLISHED
            and doc.get("visibility") == EVENT_VISIBILITY_PUBLIC
        )
        if not is_public_published:
            if not viewer_id:
                raise HTTPException(
                    status_code=status.HTTP_401_UNAUTHORIZED,
                    detail="Authentication required to view this event cover.",
                    headers={"WWW-Authenticate": "Bearer"},
                )
            if not await self._can_view_event(doc, viewer_id):
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="You do not have permission to view this event cover.",
                )

        raw_file_id = doc["cover_image_file_id"]
        file_oid = (
            raw_file_id
            if isinstance(raw_file_id, ObjectId)
            else ObjectId(str(raw_file_id))
        )
        try:
            grid_out = await self.cover_bucket.open_download_stream(file_oid)
        except Exception as exc:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Event cover image not found.",
            ) from exc

        metadata = grid_out.metadata or {}
        content_type = str(metadata.get("content_type") or "image/jpeg")

        async def _iter_chunks() -> AsyncIterator[bytes]:
            while True:
                chunk = await grid_out.readchunk()
                if not chunk:
                    break
                yield chunk

        return _iter_chunks(), content_type

    async def delete_event(self, *, event_id: str, viewer_id: str) -> None:
        oid = self._parse_object_id(event_id, "event ID")
        doc = await self.events.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Event not found.",
            )
        if str(doc.get("creator_id") or "") != viewer_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the event creator can delete this event.",
            )
        file_id = doc.get("cover_image_file_id")
        if file_id:
            try:
                await self.cover_bucket.delete(
                    file_id if isinstance(file_id, ObjectId) else ObjectId(str(file_id))
                )
            except Exception:
                pass
        await self.events.delete_one({"_id": oid})
