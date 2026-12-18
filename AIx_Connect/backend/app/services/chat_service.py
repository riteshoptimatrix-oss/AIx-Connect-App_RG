import asyncio
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import ASCENDING, DESCENDING, ReturnDocument
from pymongo.errors import DuplicateKeyError

from app.models.connection import (
    canonical_user_pair,
    new_conversation_document,
    new_message_document,
    serialize_id,
)
from app.models.notification import NOTIFICATION_TYPE_NEW_MESSAGE
from app.models.user import serialize_user_document
from app.schemas.connection import (
    ChatConversationResponse,
    ChatConversationsListResponse,
    ChatMessageItem,
    ChatMessagesResponse,
    PublicUserProfile,
)
from app.services.notifications_service import NotificationsService
from app.services.realtime_hub import realtime_hub


class ChatService:
    """Handles private 1:1 conversations and messages gated on ACCEPTED connections."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.connections = db["connections"]
        self.conversations = db["conversations"]
        self.messages = db["messages"]

    @staticmethod
    def _parse_object_id(raw_id: str, label: str = "ID") -> ObjectId:
        try:
            return ObjectId(raw_id.strip())
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid {label} format.",
            ) from exc

    async def _require_active_connection(self, user_a: str, user_b: str) -> str:
        u1, u2 = canonical_user_pair(user_a, user_b)
        conn_doc = await self.connections.find_one({"user_one_id": u1, "user_two_id": u2})
        if conn_doc is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Private messaging is only allowed between accepted connections.",
            )
        return serialize_id(conn_doc["_id"])

    async def _load_other_profile(
        self, other_user_id: str, connection_id: str | None = None
    ) -> PublicUserProfile:
        oid = self._parse_object_id(other_user_id, "user ID")
        udoc = await self.users.find_one({"_id": oid})
        if udoc is None:
            return PublicUserProfile(id=other_user_id, full_name="Unknown User")
        s = serialize_user_document(udoc)
        return PublicUserProfile(
            id=s["id"],
            full_name=s["full_name"],
            username=s["username"],
            email=s["email"],
            headline=s["headline"],
            company=s["company"],
            avatar_url=s["avatar_url"],
            relationship_status="CONNECTED" if connection_id else "NONE",
            connection_id=connection_id,
        )

    @staticmethod
    def _profile_from_user_doc(
        udoc: Dict[str, Any] | None, *, fallback_id: str, connection_id: str | None
    ) -> PublicUserProfile:
        if udoc is None:
            return PublicUserProfile(id=fallback_id, full_name="Unknown User")
        s = serialize_user_document(udoc)
        return PublicUserProfile(
            id=s["id"],
            full_name=s["full_name"],
            username=s["username"],
            email=s["email"],
            headline=s["headline"],
            company=s["company"],
            avatar_url=s["avatar_url"],
            relationship_status="CONNECTED" if connection_id else "NONE",
            connection_id=connection_id,
        )

    async def _serialize_conversation(
        self,
        conv_doc: Dict[str, Any],
        *,
        current_user_id: str,
        known_conn_id: Optional[str] = None,
        other_profile: Optional[PublicUserProfile] = None,
        known_unread_count: Optional[int] = None,
    ) -> ChatConversationResponse:
        participants = [str(p) for p in conv_doc.get("participants") or []]
        other_id = next((p for p in participants if p != current_user_id), current_user_id)
        conv_id = serialize_id(conv_doc["_id"])

        if other_profile is None:
            oid = self._parse_object_id(other_id, "user ID")
            if known_conn_id is None:
                u1, u2 = canonical_user_pair(current_user_id, other_id)
                udoc, conn_doc = await asyncio.gather(
                    self.users.find_one({"_id": oid}),
                    self.connections.find_one({"user_one_id": u1, "user_two_id": u2}),
                )
                conn_id = serialize_id(conn_doc["_id"]) if conn_doc is not None else None
            else:
                udoc = await self.users.find_one({"_id": oid})
                conn_id = known_conn_id
            other_profile = self._profile_from_user_doc(
                udoc, fallback_id=other_id, connection_id=conn_id
            )

        unread_count = (
            known_unread_count
            if known_unread_count is not None
            else await self.messages.count_documents(
                {
                    "conversation_id": conv_id,
                    "receiver_id": current_user_id,
                    "read_at": None,
                }
            )
        )
        return ChatConversationResponse(
            id=conv_id,
            participants=participants,
            other_user=other_profile,
            last_message_text=str(conv_doc.get("last_message_text") or ""),
            last_message_sender_id=str(conv_doc.get("last_message_sender_id") or ""),
            last_message_at=conv_doc.get("last_message_at"),
            unread_count=unread_count,
            created_at=conv_doc["created_at"],
            updated_at=conv_doc["updated_at"],
        )

    async def get_or_create_conversation(
        self, *, current_user_id: str, other_user_id: str
    ) -> ChatConversationResponse:
        target_id = other_user_id.strip()
        if target_id == current_user_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot start a conversation with yourself.",
            )
        target_oid = self._parse_object_id(target_id, "user ID")
        p1, p2 = canonical_user_pair(current_user_id, target_id)

        user_doc, conn_doc, existing = await asyncio.gather(
            self.users.find_one({"_id": target_oid, "is_active": True}),
            self.connections.find_one({"user_one_id": p1, "user_two_id": p2}),
            self.conversations.find_one({"participant_one_id": p1, "participant_two_id": p2}),
        )

        if user_doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )
        if conn_doc is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Private messaging is only allowed between accepted connections.",
            )

        conn_id = serialize_id(conn_doc["_id"])
        other_profile = self._profile_from_user_doc(
            user_doc, fallback_id=target_id, connection_id=conn_id
        )
        if existing is not None:
            return await self._serialize_conversation(
                existing,
                current_user_id=current_user_id,
                other_profile=other_profile,
            )

        conv_doc = new_conversation_document(p1, p2)
        try:
            res = await self.conversations.insert_one(conv_doc)
            conv_doc["_id"] = res.inserted_id
            unread_hint: Optional[int] = 0
        except DuplicateKeyError:
            conv_doc = await self.conversations.find_one(
                {"participant_one_id": p1, "participant_two_id": p2}
            )
            if conv_doc is None:
                raise
            unread_hint = None
        return await self._serialize_conversation(
            conv_doc,
            current_user_id=current_user_id,
            other_profile=other_profile,
            known_unread_count=unread_hint,
        )

    async def list_conversations(self, *, current_user_id: str) -> ChatConversationsListResponse:
        docs = (
            await self.conversations.find({"participants": current_user_id})
            .sort("updated_at", DESCENDING)
            .to_list(length=100)
        )
        items: List[ChatConversationResponse] = []
        for doc in docs:
            participants = [str(p) for p in doc.get("participants") or []]
            other_id = next((p for p in participants if p != current_user_id), "")
            if not other_id:
                continue
            u1, u2 = canonical_user_pair(current_user_id, other_id)
            if await self.connections.find_one({"user_one_id": u1, "user_two_id": u2}, {"_id": 1}) is None:
                continue
            items.append(await self._serialize_conversation(doc, current_user_id=current_user_id))
        return ChatConversationsListResponse(items=items)

    async def _get_authorized_conversation(
        self, *, conversation_id: str, current_user_id: str
    ) -> Tuple[Dict[str, Any], str, str]:
        conv_oid = self._parse_object_id(conversation_id, "conversation ID")
        conv_doc = await self.conversations.find_one({"_id": conv_oid})
        if conv_doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found.",
            )
        participants = [str(p) for p in conv_doc.get("participants") or []]
        if current_user_id not in participants:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You do not have access to this conversation.",
            )
        other_id = next((p for p in participants if p != current_user_id), "")
        conn_id = await self._require_active_connection(current_user_id, other_id)
        return conv_doc, other_id, conn_id

    async def list_messages(
        self,
        *,
        conversation_id: str,
        current_user_id: str,
        limit: int = 100,
    ) -> ChatMessagesResponse:
        conv_doc, _, conn_id = await self._get_authorized_conversation(
            conversation_id=conversation_id,
            current_user_id=current_user_id,
        )
        conv_id = serialize_id(conv_doc["_id"])
        # Mark incoming messages read when opening/syncing
        now = datetime.now(timezone.utc)
        await self.messages.update_many(
            {"conversation_id": conv_id, "receiver_id": current_user_id, "read_at": None},
            {"$set": {"read_at": now}},
        )

        msg_docs = (
            await self.messages.find({"conversation_id": conv_id})
            .sort("created_at", ASCENDING)
            .limit(limit)
            .to_list(length=limit)
        )
        items = [
            ChatMessageItem(
                id=serialize_id(m["_id"]),
                conversation_id=m["conversation_id"],
                sender_id=m["sender_id"],
                receiver_id=m["receiver_id"],
                content=m["content"],
                created_at=m["created_at"],
                read_at=m.get("read_at"),
            )
            for m in msg_docs
        ]
        conv_summary = await self._serialize_conversation(
            conv_doc,
            current_user_id=current_user_id,
            known_conn_id=conn_id,
            known_unread_count=0,
        )
        return ChatMessagesResponse(conversation=conv_summary, items=items)

    async def send_message(
        self,
        *,
        conversation_id: str,
        current_user_id: str,
        content: str,
    ) -> ChatMessageItem:
        cleaned = " ".join((content or "").split()).strip()
        if not cleaned:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="Message content cannot be empty.",
            )

        conv_doc, other_id, _ = await self._get_authorized_conversation(
            conversation_id=conversation_id,
            current_user_id=current_user_id,
        )
        conv_id = serialize_id(conv_doc["_id"])
        msg_doc = new_message_document(
            conversation_id=conv_id,
            sender_id=current_user_id,
            receiver_id=other_id,
            content=cleaned,
        )
        res = await self.messages.insert_one(msg_doc)
        msg_id = serialize_id(res.inserted_id)
        now = msg_doc["created_at"]

        await self.conversations.find_one_and_update(
            {"_id": conv_doc["_id"]},
            {
                "$set": {
                    "last_message_text": cleaned[:200],
                    "last_message_sender_id": current_user_id,
                    "last_message_at": now,
                    "updated_at": now,
                }
            },
            return_document=ReturnDocument.AFTER,
        )

        item = ChatMessageItem(
            id=msg_id,
            conversation_id=conv_id,
            sender_id=current_user_id,
            receiver_id=other_id,
            content=cleaned,
            created_at=now,
            read_at=None,
        )
        await realtime_hub.emit_to_users(
            [current_user_id, other_id],
            "chat_message",
            {
                "id": item.id,
                "conversation_id": conv_id,
                "sender_id": current_user_id,
                "receiver_id": other_id,
                "content": cleaned,
                "created_at": now.isoformat(),
            },
        )
        sender_doc = await self.users.find_one({"_id": self._parse_object_id(current_user_id, "user ID")})
        sender_name = str((sender_doc or {}).get("full_name") or "Someone")
        await NotificationsService(self.db).create_and_emit_notification(
            recipient_id=other_id,
            sender_id=current_user_id,
            notif_type=NOTIFICATION_TYPE_NEW_MESSAGE,
            title=f"New message from {sender_name}",
            message_preview=cleaned[:160],
            dedupe_key=f"msg:{msg_id}",
            conversation_id=conv_id,
            sender_doc=sender_doc,
        )
        return item
