from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import DESCENDING, ReturnDocument
from pymongo.errors import DuplicateKeyError

from app.models.connection import serialize_id
from app.models.notification import new_notification_document
from app.models.user import serialize_user_document
from app.schemas.notification import (
    NotificationItem,
    NotificationMarkAllReadResponse,
    NotificationMarkReadResponse,
    NotificationsListResponse,
    UnreadCountResponse,
)
from app.services.realtime_hub import realtime_hub


class NotificationsService:
    """Manages persistent message & connection notifications with real-time WS push."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.notifications = db["notifications"]
        self.users = db["users"]

    @staticmethod
    def _parse_object_id(raw_id: str, label: str = "notification ID") -> ObjectId:
        try:
            return ObjectId(raw_id.strip())
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid {label} format.",
            ) from exc

    @staticmethod
    def _serialize(
        doc: Dict[str, Any], *, sender_override: Optional[Dict[str, Any]] = None
    ) -> NotificationItem:
        sender_name = str(doc.get("sender_name") or "").strip()
        sender_username = str(doc.get("sender_username") or "").strip()
        sender_avatar = str(doc.get("sender_avatar_url") or "").strip()
        if sender_override is not None:
            sender_name = str(sender_override.get("full_name") or sender_name).strip()
            sender_username = str(
                sender_override.get("username") or sender_username
            ).strip()
            sender_avatar = str(
                sender_override.get("avatar_url") or sender_avatar
            ).strip()

        return NotificationItem(
            id=serialize_id(doc["_id"]),
            recipient_id=str(doc["recipient_id"]),
            sender_id=str(doc["sender_id"]),
            sender_name=sender_name or "User",
            sender_username=sender_username,
            sender_avatar_url=sender_avatar,
            type=str(doc["type"]),
            title=str(doc.get("title") or ""),
            message_preview=str(doc.get("message_preview") or ""),
            conversation_id=doc.get("conversation_id"),
            request_id=doc.get("request_id"),
            connection_id=doc.get("connection_id"),
            event_id=doc.get("event_id"),
            event_title=str(doc.get("event_title") or ""),
            event_location=str(doc.get("event_location") or ""),
            event_cover_url=str(doc.get("event_cover_url") or ""),
            meeting_id=doc.get("meeting_id"),
            meeting_title=str(doc.get("meeting_title") or ""),
            meeting_scheduled_at=doc.get("meeting_scheduled_at"),
            meeting_duration_minutes=doc.get("meeting_duration_minutes"),
            meeting_location_or_link=str(doc.get("meeting_location_or_link") or ""),
            meeting_type=str(doc.get("meeting_type") or ""),
            is_read=bool(doc.get("is_read", False)),
            read_at=doc.get("read_at"),
            created_at=doc["created_at"],
        )

    async def create_and_emit_notification(
        self,
        *,
        recipient_id: str,
        sender_id: str,
        notif_type: str,
        title: str,
        message_preview: str = "",
        dedupe_key: str,
        conversation_id: Optional[str] = None,
        request_id: Optional[str] = None,
        connection_id: Optional[str] = None,
        event_id: Optional[str] = None,
        event_title: str = "",
        event_location: str = "",
        event_cover_url: str = "",
        meeting_id: Optional[str] = None,
        meeting_title: str = "",
        meeting_scheduled_at: Optional[datetime] = None,
        meeting_duration_minutes: Optional[int] = None,
        meeting_location_or_link: str = "",
        meeting_type: str = "",
        sender_doc: Optional[Dict[str, Any]] = None,
    ) -> Optional[NotificationItem]:
        """Persist a deduplicated notification and emit immediately to the recipient."""
        if not recipient_id or recipient_id == sender_id:
            return None

        resolved_sender = sender_doc
        if resolved_sender is None:
            try:
                resolved_sender = await self.users.find_one(
                    {"_id": ObjectId(sender_id)}
                )
            except Exception:
                resolved_sender = None

        sender_serialized = (
            serialize_user_document(resolved_sender)
            if resolved_sender is not None
            else {}
        )
        sender_name = str(sender_serialized.get("full_name") or "User")
        sender_username = str(sender_serialized.get("username") or "")
        sender_avatar = str(sender_serialized.get("avatar_url") or "")

        doc = new_notification_document(
            recipient_id=recipient_id,
            sender_id=sender_id,
            sender_name=sender_name,
            sender_username=sender_username,
            sender_avatar_url=sender_avatar,
            notif_type=notif_type,
            title=title,
            message_preview=message_preview,
            dedupe_key=dedupe_key,
            conversation_id=conversation_id,
            request_id=request_id,
            connection_id=connection_id,
            event_id=event_id,
            event_title=event_title,
            event_location=event_location,
            event_cover_url=event_cover_url,
            meeting_id=meeting_id,
            meeting_title=meeting_title,
            meeting_scheduled_at=meeting_scheduled_at,
            meeting_duration_minutes=meeting_duration_minutes,
            meeting_location_or_link=meeting_location_or_link,
            meeting_type=meeting_type,
        )

        try:
            res = await self.notifications.insert_one(doc)
            doc["_id"] = res.inserted_id
        except DuplicateKeyError:
            return None

        item = self._serialize(doc)
        unread_count = await self.notifications.count_documents(
            {"recipient_id": recipient_id, "is_read": False}
        )
        await realtime_hub.emit_to_users(
            [recipient_id],
            "notification_created",
            {
                "notification": item.model_dump(mode="json"),
                "unread_count": unread_count,
            },
        )
        return item

    async def list_notifications(
        self,
        *,
        current_user_id: str,
        unread_only: bool = False,
        limit: int = 50,
        offset: int = 0,
    ) -> NotificationsListResponse:
        query: Dict[str, Any] = {"recipient_id": current_user_id}
        if unread_only:
            query["is_read"] = False

        total_count = await self.notifications.count_documents(query)
        unread_count = await self.notifications.count_documents(
            {"recipient_id": current_user_id, "is_read": False}
        )
        docs = (
            await self.notifications.find(query)
            .sort("created_at", DESCENDING)
            .skip(offset)
            .limit(limit)
            .to_list(length=limit)
        )

        sender_oids: List[ObjectId] = []
        for d in docs:
            try:
                sender_oids.append(ObjectId(str(d["sender_id"])))
            except Exception:
                pass

        senders_by_id: Dict[str, Dict[str, Any]] = {}
        if sender_oids:
            async for udoc in self.users.find({"_id": {"$in": sender_oids}}):
                s = serialize_user_document(udoc)
                senders_by_id[s["id"]] = s

        items = [
            self._serialize(doc, sender_override=senders_by_id.get(str(doc["sender_id"])))
            for doc in docs
        ]
        return NotificationsListResponse(
            items=items,
            unread_count=unread_count,
            total_count=total_count,
        )

    async def get_unread_count(self, *, current_user_id: str) -> UnreadCountResponse:
        count = await self.notifications.count_documents(
            {"recipient_id": current_user_id, "is_read": False}
        )
        return UnreadCountResponse(unread_count=count)

    async def mark_as_read(
        self, *, notification_id: str, current_user_id: str
    ) -> NotificationMarkReadResponse:
        notif_oid = self._parse_object_id(notification_id, "notification ID")
        existing = await self.notifications.find_one({"_id": notif_oid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Notification not found.",
            )
        if str(existing["recipient_id"]) != current_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You do not have permission to update this notification.",
            )

        now = datetime.now(timezone.utc)
        if existing.get("is_read"):
            updated = existing
        else:
            updated = await self.notifications.find_one_and_update(
                {"_id": notif_oid, "recipient_id": current_user_id},
                {"$set": {"is_read": True, "read_at": now}},
                return_document=ReturnDocument.AFTER,
            )

        unread_count = await self.notifications.count_documents(
            {"recipient_id": current_user_id, "is_read": False}
        )
        item = self._serialize(updated)
        await realtime_hub.emit_to_users(
            [current_user_id],
            "notification_read",
            {
                "notification_id": item.id,
                "unread_count": unread_count,
            },
        )
        return NotificationMarkReadResponse(notification=item, unread_count=unread_count)

    async def mark_all_as_read(
        self, *, current_user_id: str
    ) -> NotificationMarkAllReadResponse:
        now = datetime.now(timezone.utc)
        res = await self.notifications.update_many(
            {"recipient_id": current_user_id, "is_read": False},
            {"$set": {"is_read": True, "read_at": now}},
        )
        await realtime_hub.emit_to_users(
            [current_user_id],
            "notifications_all_read",
            {"unread_count": 0},
        )
        return NotificationMarkAllReadResponse(
            marked_count=res.modified_count,
            unread_count=0,
        )
