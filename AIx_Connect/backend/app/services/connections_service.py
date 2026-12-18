from datetime import datetime, timezone
import re
from typing import Any, Awaitable, Callable, Dict, List, Optional, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorClientSession, AsyncIOMotorDatabase
from pymongo import DESCENDING
from pymongo.errors import DuplicateKeyError, OperationFailure

from app.models.connection import (
    REQUEST_STATUS_ACCEPTED,
    REQUEST_STATUS_CANCELLED,
    REQUEST_STATUS_PENDING,
    REQUEST_STATUS_REJECTED,
    REQUEST_STATUS_REMOVED,
    canonical_user_pair,
    new_connection_document,
    new_connection_request_document,
    serialize_id,
)
from app.models.notification import (
    NOTIFICATION_TYPE_CONNECTION_ACCEPTED,
    NOTIFICATION_TYPE_CONNECTION_REJECTED,
    NOTIFICATION_TYPE_CONNECTION_REQUEST,
)
from app.models.user import serialize_user_document
from app.schemas.connection import (
    ConnectionItem,
    ConnectionRequestActionResponse,
    ConnectionRequestItem,
    ConnectionRequestListResponse,
    ConnectionsListResponse,
    ConnectionsSummaryResponse,
    DiscoverUsersResponse,
    PublicUserProfile,
)
from app.services.notifications_service import NotificationsService
from app.services.realtime_hub import realtime_hub


async def _run_with_optional_transaction(
    db: AsyncIOMotorDatabase,
    fn: Callable[[Optional[AsyncIOMotorClientSession]], Awaitable[Any]],
) -> Any:
    """
    Execute multi-document writes inside a MongoDB transaction when supported
    (e.g. Atlas replica set), falling back cleanly on standalone local mongod.
    """
    try:
        async with await db.client.start_session() as session:
            try:
                async with session.start_transaction():
                    return await fn(session)
            except OperationFailure as exc:
                # Standalone mongod returns code 20 ("Transaction numbers are only allowed on a replica set")
                if exc.code in (20, 263) or "replica set" in str(exc).lower():
                    return await fn(None)
                raise
    except OperationFailure as exc:
        if exc.code in (20, 263) or "replica set" in str(exc).lower():
            return await fn(None)
        raise


class ConnectionsService:
    """Manages LinkedIn-style user discovery, requests, and bidirectional connections."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.requests = db["connection_requests"]
        self.connections = db["connections"]

    @staticmethod
    def _parse_object_id(raw_id: str, label: str = "ID") -> ObjectId:
        try:
            return ObjectId(raw_id.strip())
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid {label} format.",
            ) from exc

    @staticmethod
    def _to_public_profile(
        user_doc: Dict[str, Any],
        *,
        relationship_status: str = "NONE",
        request_id: Optional[str] = None,
        connection_id: Optional[str] = None,
    ) -> PublicUserProfile:
        serialized = serialize_user_document(user_doc)
        return PublicUserProfile(
            id=serialized["id"],
            full_name=serialized["full_name"],
            username=serialized["username"],
            email=serialized["email"],
            headline=serialized["headline"],
            company=serialized["company"],
            avatar_url=serialized["avatar_url"],
            relationship_status=relationship_status,
            request_id=request_id,
            connection_id=connection_id,
        )

    async def _build_relationship_map(
        self, current_user_id: str
    ) -> Tuple[Dict[str, str], Dict[str, Tuple[str, str]]]:
        """Return `(connected_user_id -> connection_id, pending_user_id -> (status, request_id))`."""
        conn_map: Dict[str, str] = {}
        async for doc in self.connections.find(
            {"$or": [{"user_one_id": current_user_id}, {"user_two_id": current_user_id}]}
        ):
            other_id = (
                doc["user_two_id"]
                if doc["user_one_id"] == current_user_id
                else doc["user_one_id"]
            )
            conn_map[str(other_id)] = serialize_id(doc["_id"])

        pending_map: Dict[str, Tuple[str, str]] = {}
        async for req in self.requests.find(
            {
                "status": REQUEST_STATUS_PENDING,
                "$or": [{"sender_id": current_user_id}, {"receiver_id": current_user_id}],
            }
        ):
            req_id = serialize_id(req["_id"])
            if req["sender_id"] == current_user_id:
                pending_map[str(req["receiver_id"])] = ("PENDING_SENT", req_id)
            else:
                pending_map[str(req["sender_id"])] = ("PENDING_RECEIVED", req_id)

        return conn_map, pending_map

    async def get_relationship_status_for_user(
        self, current_user_id: str, target_user_doc: Dict[str, Any]
    ) -> PublicUserProfile:
        target_id = serialize_id(target_user_doc["_id"])
        u1, u2 = canonical_user_pair(current_user_id, target_id)
        conn_doc = await self.connections.find_one({"user_one_id": u1, "user_two_id": u2})
        if conn_doc is not None:
            return self._to_public_profile(
                target_user_doc,
                relationship_status="CONNECTED",
                connection_id=serialize_id(conn_doc["_id"]),
            )

        sent_req = await self.requests.find_one(
            {
                "sender_id": current_user_id,
                "receiver_id": target_id,
                "status": REQUEST_STATUS_PENDING,
            }
        )
        if sent_req is not None:
            return self._to_public_profile(
                target_user_doc,
                relationship_status="PENDING_SENT",
                request_id=serialize_id(sent_req["_id"]),
            )

        recv_req = await self.requests.find_one(
            {
                "sender_id": target_id,
                "receiver_id": current_user_id,
                "status": REQUEST_STATUS_PENDING,
            }
        )
        if recv_req is not None:
            return self._to_public_profile(
                target_user_doc,
                relationship_status="PENDING_RECEIVED",
                request_id=serialize_id(recv_req["_id"]),
            )

        return self._to_public_profile(target_user_doc, relationship_status="NONE")

    async def discover_users(
        self,
        *,
        current_user_id: str,
        q: str = "",
        limit: int = 20,
        offset: int = 0,
    ) -> DiscoverUsersResponse:
        current_oid = self._parse_object_id(current_user_id, "user ID")
        query_filter: Dict[str, Any] = {
            "_id": {"$ne": current_oid},
            "is_active": True,
        }
        cleaned_q = (q or "").strip()
        if cleaned_q:
            escaped = re.escape(cleaned_q)
            regex = {"$regex": escaped, "$options": "i"}
            query_filter["$or"] = [
                {"full_name": regex},
                {"username": regex},
                {"email": regex},
                {"company": regex},
                {"headline": regex},
            ]

        total_count = await self.users.count_documents(query_filter)
        cursor = (
            self.users.find(query_filter)
            .sort("created_at", DESCENDING)
            .skip(offset)
            .limit(limit)
        )
        user_docs = await cursor.to_list(length=limit)
        if not user_docs:
            return DiscoverUsersResponse(items=[], total_count=total_count, has_more=False)

        conn_map, pending_map = await self._build_relationship_map(current_user_id)
        items: List[PublicUserProfile] = []
        for udoc in user_docs:
            uid = serialize_id(udoc["_id"])
            if uid in conn_map:
                items.append(
                    self._to_public_profile(
                        udoc,
                        relationship_status="CONNECTED",
                        connection_id=conn_map[uid],
                    )
                )
            elif uid in pending_map:
                rel_status, req_id = pending_map[uid]
                items.append(
                    self._to_public_profile(
                        udoc,
                        relationship_status=rel_status,
                        request_id=req_id,
                    )
                )
            else:
                items.append(
                    self._to_public_profile(udoc, relationship_status="NONE")
                )

        return DiscoverUsersResponse(
            items=items,
            total_count=total_count,
            has_more=(offset + len(items)) < total_count,
        )

    async def get_summary(self, current_user_id: str) -> ConnectionsSummaryResponse:
        connections_count = await self.connections.count_documents(
            {"$or": [{"user_one_id": current_user_id}, {"user_two_id": current_user_id}]}
        )
        received_pending_count = await self.requests.count_documents(
            {"receiver_id": current_user_id, "status": REQUEST_STATUS_PENDING}
        )
        sent_pending_count = await self.requests.count_documents(
            {"sender_id": current_user_id, "status": REQUEST_STATUS_PENDING}
        )
        return ConnectionsSummaryResponse(
            connections_count=connections_count,
            received_pending_count=received_pending_count,
            sent_pending_count=sent_pending_count,
        )

    async def send_connection_request(
        self,
        *,
        sender_id: str,
        receiver_id: str,
    ) -> ConnectionRequestActionResponse:
        target_id = receiver_id.strip()
        if target_id == sender_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="You cannot send a connection request to yourself.",
            )

        target_oid = self._parse_object_id(target_id, "receiver ID")
        target_doc = await self.users.find_one({"_id": target_oid, "is_active": True})
        if target_doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Target user not found.",
            )

        u1, u2 = canonical_user_pair(sender_id, target_id)
        existing_conn = await self.connections.find_one(
            {"user_one_id": u1, "user_two_id": u2}
        )
        if existing_conn is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="You are already connected with this user.",
            )

        existing_outgoing = await self.requests.find_one(
            {
                "sender_id": sender_id,
                "receiver_id": target_id,
                "status": REQUEST_STATUS_PENDING,
            }
        )
        if existing_outgoing is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Connection request is already pending.",
            )

        # Intelligent reverse-request handling: if target already sent a PENDING request to sender, accept it!
        reverse_pending = await self.requests.find_one(
            {
                "sender_id": target_id,
                "receiver_id": sender_id,
                "status": REQUEST_STATUS_PENDING,
            }
        )
        if reverse_pending is not None:
            return await self.accept_request(
                request_id=serialize_id(reverse_pending["_id"]),
                current_user_id=sender_id,
            )

        req_doc = new_connection_request_document(sender_id, target_id)
        try:
            res = await self.requests.insert_one(req_doc)
        except DuplicateKeyError as exc:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Connection request is already pending.",
            ) from exc

        req_id = serialize_id(res.inserted_id)
        sender_doc = await self.users.find_one(
            {"_id": self._parse_object_id(sender_id, "sender ID")}
        )
        sender_name = str((sender_doc or {}).get("full_name") or "Someone")
        sender_handle = str((sender_doc or {}).get("username") or "").strip()
        preview_suffix = f" (@{sender_handle})" if sender_handle else ""
        await realtime_hub.emit_to_users(
            [target_id, sender_id],
            "connection_request_received",
            {
                "request_id": req_id,
                "sender_id": sender_id,
                "receiver_id": target_id,
            },
        )
        await NotificationsService(self.db).create_and_emit_notification(
            recipient_id=target_id,
            sender_id=sender_id,
            notif_type=NOTIFICATION_TYPE_CONNECTION_REQUEST,
            title=f"Connection request from {sender_name}",
            message_preview=f"{sender_name}{preview_suffix} wants to connect with you.",
            dedupe_key=f"conn_req:{req_id}",
            request_id=req_id,
            sender_doc=sender_doc,
        )

        return ConnectionRequestActionResponse(
            message="Connection request sent.",
            status=REQUEST_STATUS_PENDING,
            request_id=req_id,
            user=self._to_public_profile(
                target_doc,
                relationship_status="PENDING_SENT",
                request_id=req_id,
            ),
        )

    async def accept_request(
        self,
        *,
        request_id: str,
        current_user_id: str,
    ) -> ConnectionRequestActionResponse:
        req_oid = self._parse_object_id(request_id, "request ID")
        req_doc = await self.requests.find_one({"_id": req_oid})
        if req_doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Connection request not found.",
            )
        if str(req_doc["receiver_id"]) != current_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the recipient can accept a connection request.",
            )
        if req_doc["status"] != REQUEST_STATUS_PENDING:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Cannot accept a request with status {req_doc['status']}.",
            )

        sender_id = str(req_doc["sender_id"])
        u1, u2 = canonical_user_pair(sender_id, current_user_id)
        now = datetime.now(timezone.utc)

        async def _tx_work(session: Optional[AsyncIOMotorClientSession]) -> str:
            updated = await self.requests.find_one_and_update(
                {
                    "_id": req_oid,
                    "receiver_id": current_user_id,
                    "status": REQUEST_STATUS_PENDING,
                },
                {"$set": {"status": REQUEST_STATUS_ACCEPTED, "updated_at": now}},
                session=session,
                return_document=True,
            )
            if updated is None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Connection request is no longer pending.",
                )

            existing_conn = await self.connections.find_one(
                {"user_one_id": u1, "user_two_id": u2},
                session=session,
            )
            if existing_conn is not None:
                return serialize_id(existing_conn["_id"])

            conn_doc = new_connection_document(u1, u2)
            try:
                ins = await self.connections.insert_one(conn_doc, session=session)
                return serialize_id(ins.inserted_id)
            except DuplicateKeyError:
                again = await self.connections.find_one(
                    {"user_one_id": u1, "user_two_id": u2},
                    session=session,
                )
                return serialize_id(again["_id"]) if again is not None else ""

        connection_id = await _run_with_optional_transaction(self.db, _tx_work)

        sender_oid = self._parse_object_id(sender_id, "sender ID")
        sender_doc = await self.users.find_one({"_id": sender_oid})
        profile = (
            self._to_public_profile(
                sender_doc,
                relationship_status="CONNECTED",
                connection_id=connection_id,
            )
            if sender_doc is not None
            else None
        )

        req_id_str = serialize_id(req_oid)
        acceptor_doc = await self.users.find_one(
            {"_id": self._parse_object_id(current_user_id, "acceptor ID")}
        )
        acceptor_name = str((acceptor_doc or {}).get("full_name") or "Someone")
        await realtime_hub.emit_to_users(
            [sender_id, current_user_id],
            "connection_accepted",
            {
                "request_id": req_id_str,
                "connection_id": connection_id,
                "sender_id": sender_id,
                "receiver_id": current_user_id,
            },
        )
        await NotificationsService(self.db).create_and_emit_notification(
            recipient_id=sender_id,
            sender_id=current_user_id,
            notif_type=NOTIFICATION_TYPE_CONNECTION_ACCEPTED,
            title=f"{acceptor_name} accepted your connection request",
            message_preview="You are now connected and can start a private chat.",
            dedupe_key=f"conn_acc:{req_id_str}",
            request_id=req_id_str,
            connection_id=connection_id,
            sender_doc=acceptor_doc,
        )

        return ConnectionRequestActionResponse(
            message="Connection request accepted.",
            status=REQUEST_STATUS_ACCEPTED,
            request_id=serialize_id(req_oid),
            connection_id=connection_id,
            user=profile,
        )

    async def reject_request(
        self,
        *,
        request_id: str,
        current_user_id: str,
    ) -> ConnectionRequestActionResponse:
        req_oid = self._parse_object_id(request_id, "request ID")
        req_doc = await self.requests.find_one({"_id": req_oid})
        if req_doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Connection request not found.",
            )
        if str(req_doc["receiver_id"]) != current_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the recipient can reject a connection request.",
            )
        if req_doc["status"] != REQUEST_STATUS_PENDING:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Cannot reject a request with status {req_doc['status']}.",
            )

        now = datetime.now(timezone.utc)
        await self.requests.update_one(
            {"_id": req_oid, "status": REQUEST_STATUS_PENDING},
            {"$set": {"status": REQUEST_STATUS_REJECTED, "updated_at": now}},
        )

        sender_id = str(req_doc["sender_id"])
        req_id_str = serialize_id(req_oid)
        decliner_doc = await self.users.find_one(
            {"_id": self._parse_object_id(current_user_id, "receiver ID")}
        )
        decliner_name = str((decliner_doc or {}).get("full_name") or "Someone")
        await realtime_hub.emit_to_users(
            [sender_id, current_user_id],
            "connection_rejected",
            {
                "request_id": req_id_str,
                "sender_id": sender_id,
                "receiver_id": current_user_id,
            },
        )
        await NotificationsService(self.db).create_and_emit_notification(
            recipient_id=sender_id,
            sender_id=current_user_id,
            notif_type=NOTIFICATION_TYPE_CONNECTION_REJECTED,
            title=f"{decliner_name} declined your connection request",
            message_preview="Your connection request was declined.",
            dedupe_key=f"conn_rej:{req_id_str}",
            request_id=req_id_str,
            sender_doc=decliner_doc,
        )

        return ConnectionRequestActionResponse(
            message="Connection request rejected.",
            status=REQUEST_STATUS_REJECTED,
            request_id=serialize_id(req_oid),
        )

    async def cancel_request(
        self,
        *,
        request_id: str,
        current_user_id: str,
    ) -> ConnectionRequestActionResponse:
        req_oid = self._parse_object_id(request_id, "request ID")
        req_doc = await self.requests.find_one({"_id": req_oid})
        if req_doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Connection request not found.",
            )
        if str(req_doc["sender_id"]) != current_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the sender can cancel a sent connection request.",
            )
        if req_doc["status"] != REQUEST_STATUS_PENDING:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Cannot cancel a request with status {req_doc['status']}.",
            )

        now = datetime.now(timezone.utc)
        await self.requests.update_one(
            {"_id": req_oid, "status": REQUEST_STATUS_PENDING},
            {"$set": {"status": REQUEST_STATUS_CANCELLED, "updated_at": now}},
        )

        receiver_id = str(req_doc["receiver_id"])
        await realtime_hub.emit_to_users(
            [receiver_id, current_user_id],
            "connection_cancelled",
            {
                "request_id": serialize_id(req_oid),
                "sender_id": current_user_id,
                "receiver_id": receiver_id,
            },
        )

        return ConnectionRequestActionResponse(
            message="Connection request cancelled.",
            status=REQUEST_STATUS_CANCELLED,
            request_id=serialize_id(req_oid),
        )

    async def list_received_requests(
        self, *, current_user_id: str, limit: int = 50, offset: int = 0
    ) -> ConnectionRequestListResponse:
        query = {"receiver_id": current_user_id, "status": REQUEST_STATUS_PENDING}
        total_count = await self.requests.count_documents(query)
        docs = (
            await self.requests.find(query)
            .sort("created_at", DESCENDING)
            .skip(offset)
            .limit(limit)
            .to_list(length=limit)
        )
        sender_oids = []
        for d in docs:
            try:
                sender_oids.append(ObjectId(d["sender_id"]))
            except InvalidId:
                pass

        users_by_id: Dict[str, Dict[str, Any]] = {}
        if sender_oids:
            async for udoc in self.users.find({"_id": {"$in": sender_oids}}):
                users_by_id[serialize_id(udoc["_id"])] = udoc

        items: List[ConnectionRequestItem] = []
        for req in docs:
            udoc = users_by_id.get(str(req["sender_id"]))
            if udoc is None:
                continue
            req_id = serialize_id(req["_id"])
            items.append(
                ConnectionRequestItem(
                    id=req_id,
                    sender_id=str(req["sender_id"]),
                    receiver_id=str(req["receiver_id"]),
                    status=req["status"],
                    created_at=req["created_at"],
                    updated_at=req["updated_at"],
                    user=self._to_public_profile(
                        udoc,
                        relationship_status="PENDING_RECEIVED",
                        request_id=req_id,
                    ),
                )
            )
        return ConnectionRequestListResponse(items=items, total_count=total_count)

    async def list_sent_requests(
        self, *, current_user_id: str, limit: int = 50, offset: int = 0
    ) -> ConnectionRequestListResponse:
        query = {"sender_id": current_user_id, "status": REQUEST_STATUS_PENDING}
        total_count = await self.requests.count_documents(query)
        docs = (
            await self.requests.find(query)
            .sort("created_at", DESCENDING)
            .skip(offset)
            .limit(limit)
            .to_list(length=limit)
        )
        receiver_oids = []
        for d in docs:
            try:
                receiver_oids.append(ObjectId(d["receiver_id"]))
            except InvalidId:
                pass

        users_by_id: Dict[str, Dict[str, Any]] = {}
        if receiver_oids:
            async for udoc in self.users.find({"_id": {"$in": receiver_oids}}):
                users_by_id[serialize_id(udoc["_id"])] = udoc

        items: List[ConnectionRequestItem] = []
        for req in docs:
            udoc = users_by_id.get(str(req["receiver_id"]))
            if udoc is None:
                continue
            req_id = serialize_id(req["_id"])
            items.append(
                ConnectionRequestItem(
                    id=req_id,
                    sender_id=str(req["sender_id"]),
                    receiver_id=str(req["receiver_id"]),
                    status=req["status"],
                    created_at=req["created_at"],
                    updated_at=req["updated_at"],
                    user=self._to_public_profile(
                        udoc,
                        relationship_status="PENDING_SENT",
                        request_id=req_id,
                    ),
                )
            )
        return ConnectionRequestListResponse(items=items, total_count=total_count)

    async def list_connections(
        self, *, current_user_id: str, q: str = "", limit: int = 50, offset: int = 0
    ) -> ConnectionsListResponse:
        docs = (
            await self.connections.find(
                {"$or": [{"user_one_id": current_user_id}, {"user_two_id": current_user_id}]}
            )
            .sort("created_at", DESCENDING)
            .to_list(length=500)
        )
        if not docs:
            return ConnectionsListResponse(items=[], total_count=0)

        other_oids = []
        for d in docs:
            other_id = (
                d["user_two_id"] if d["user_one_id"] == current_user_id else d["user_one_id"]
            )
            try:
                other_oids.append(ObjectId(other_id))
            except InvalidId:
                pass

        users_by_id: Dict[str, Dict[str, Any]] = {}
        if other_oids:
            async for udoc in self.users.find({"_id": {"$in": other_oids}, "is_active": True}):
                users_by_id[serialize_id(udoc["_id"])] = udoc

        q_lower = (q or "").strip().lower()
        filtered: List[ConnectionItem] = []
        for d in docs:
            other_id = (
                d["user_two_id"] if d["user_one_id"] == current_user_id else d["user_one_id"]
            )
            udoc = users_by_id.get(str(other_id))
            if udoc is None:
                continue
            if q_lower:
                haystack = " ".join(
                    [
                        str(udoc.get("full_name") or ""),
                        str(udoc.get("username") or ""),
                        str(udoc.get("email") or ""),
                        str(udoc.get("company") or ""),
                        str(udoc.get("headline") or ""),
                    ]
                ).lower()
                if q_lower not in haystack:
                    continue
            conn_id = serialize_id(d["_id"])
            filtered.append(
                ConnectionItem(
                    id=conn_id,
                    connected_at=d["created_at"],
                    user=self._to_public_profile(
                        udoc,
                        relationship_status="CONNECTED",
                        connection_id=conn_id,
                    ),
                )
            )

        sliced = filtered[offset : offset + limit]
        return ConnectionsListResponse(items=sliced, total_count=len(filtered))

    async def remove_connection(
        self,
        *,
        other_user_id: str,
        current_user_id: str,
    ) -> None:
        target_id = other_user_id.strip()
        if target_id == current_user_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot remove connection with yourself.",
            )
        self._parse_object_id(target_id, "user ID")
        u1, u2 = canonical_user_pair(current_user_id, target_id)
        now = datetime.now(timezone.utc)

        async def _tx_work(session: Optional[AsyncIOMotorClientSession]) -> int:
            del_res = await self.connections.delete_one(
                {"user_one_id": u1, "user_two_id": u2},
                session=session,
            )
            await self.requests.update_many(
                {
                    "$or": [
                        {"sender_id": current_user_id, "receiver_id": target_id},
                        {"sender_id": target_id, "receiver_id": current_user_id},
                    ],
                    "status": REQUEST_STATUS_ACCEPTED,
                },
                {"$set": {"status": REQUEST_STATUS_REMOVED, "updated_at": now}},
                session=session,
            )
            return del_res.deleted_count

        deleted_count = await _run_with_optional_transaction(self.db, _tx_work)
        if deleted_count == 0:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Active connection not found.",
            )

        await realtime_hub.emit_to_users(
            [target_id, current_user_id],
            "connection_removed",
            {
                "removed_by": current_user_id,
                "other_user_id": target_id,
            },
        )
