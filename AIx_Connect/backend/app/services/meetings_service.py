from datetime import datetime, timezone
import logging
from typing import Any, Dict, List, Optional, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import ASCENDING, ReturnDocument
from pymongo.errors import DuplicateKeyError

from app.models.connection import serialize_id
from app.models.meeting import (
    INVITE_STATUS_ACCEPTED,
    INVITE_STATUS_DECLINED,
    INVITE_STATUS_PENDING,
    MEETING_STATUS_CANCELLED,
    MEETING_STATUS_RESCHEDULED,
    VALID_MEETING_TYPES,
    new_meeting_document,
    new_meeting_invitation_document,
)
from app.models.notification import (
    NOTIFICATION_TYPE_MEETING_CANCELLED,
    NOTIFICATION_TYPE_MEETING_INVITE,
    NOTIFICATION_TYPE_MEETING_RSVP,
    NOTIFICATION_TYPE_MEETING_UPDATED,
)
from app.models.user import serialize_user_document
from app.schemas.meeting import (
    MeetingCreateRequest,
    MeetingItemResponse,
    MeetingParticipantItem,
    MeetingsListResponse,
    MeetingUpdateRequest,
    UpcomingDashboardMeetingItem,
    UpcomingDashboardMeetingsResponse,
)
from app.services.notifications_service import NotificationsService
from app.services.realtime_hub import realtime_hub

logger = logging.getLogger("aix_connect.meetings")


class MeetingsService:
    """Manages meeting scheduling, connection-based invitations, RSVPs, and notifications."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.meetings = db["meetings"]
        self.invitations = db["meeting_invitations"]
        self.connections = db["connections"]
        self.users = db["users"]

    @staticmethod
    def _parse_object_id(raw_id: str, label: str = "meeting ID") -> ObjectId:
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

    async def _load_users_map(self, user_ids: List[str]) -> Dict[str, Dict[str, Any]]:
        oids: List[ObjectId] = []
        for uid in set(user_ids):
            try:
                oids.append(ObjectId(uid))
            except Exception:
                pass
        result: Dict[str, Dict[str, Any]] = {}
        if not oids:
            return result
        async for udoc in self.users.find({"_id": {"$in": oids}}):
            s = serialize_user_document(udoc)
            result[s["id"]] = s
        return result

    async def _serialize_meeting(
        self,
        doc: Dict[str, Any],
        *,
        viewer_id: str,
        include_participants: bool = True,
    ) -> MeetingItemResponse:
        meeting_id = serialize_id(doc["_id"])
        host_id = str(doc.get("host_id") or "")

        inv_docs = await self.invitations.find({"meeting_id": meeting_id}).to_list(
            length=1000
        )

        pending_count = 0
        accepted_count = 0
        declined_count = 0
        my_status: Optional[str] = None
        for inv in inv_docs:
            st = str(inv.get("status") or INVITE_STATUS_PENDING)
            if st == INVITE_STATUS_ACCEPTED:
                accepted_count += 1
            elif st == INVITE_STATUS_DECLINED:
                declined_count += 1
            else:
                pending_count += 1
            if str(inv.get("user_id") or "") == viewer_id:
                my_status = st

        user_ids_to_load = [host_id]
        if include_participants:
            user_ids_to_load.extend(str(inv["user_id"]) for inv in inv_docs)
        users_map = await self._load_users_map(user_ids_to_load)
        host = users_map.get(host_id) or {}

        participants: List[MeetingParticipantItem] = []
        if include_participants:
            for inv in inv_docs:
                uid = str(inv.get("user_id") or "")
                u = users_map.get(uid) or {}
                participants.append(
                    MeetingParticipantItem(
                        user_id=uid,
                        full_name=str(u.get("full_name") or "User"),
                        username=str(u.get("username") or ""),
                        avatar_url=str(u.get("avatar_url") or ""),
                        status=str(inv.get("status") or INVITE_STATUS_PENDING),
                        responded_at=inv.get("responded_at"),
                    )
                )

        return MeetingItemResponse(
            id=meeting_id,
            host_id=host_id,
            host_name=str(host.get("full_name") or "User"),
            host_username=str(host.get("username") or ""),
            host_avatar_url=str(host.get("avatar_url") or ""),
            title=str(doc.get("title") or ""),
            description=str(doc.get("description") or ""),
            meeting_type=str(doc.get("meeting_type") or "online"),
            location_or_link=str(doc.get("location_or_link") or ""),
            scheduled_at=doc["scheduled_at"],
            duration_minutes=int(doc.get("duration_minutes") or 30),
            max_participants=doc.get("max_participants"),
            status=str(doc.get("status") or "scheduled"),
            is_host=(host_id == viewer_id),
            my_invitation_status=my_status,
            pending_count=pending_count,
            accepted_count=accepted_count,
            declined_count=declined_count,
            participants=participants,
            created_at=doc["created_at"],
            updated_at=doc["updated_at"],
        )

    async def _create_invitations_for_eligible(
        self,
        *,
        meeting_id: str,
        host_id: str,
        requested_user_ids: List[str],
        invite_all_connections: bool,
    ) -> List[str]:
        eligible_set = set(await self._get_connected_user_ids(host_id))
        if invite_all_connections:
            target_ids = sorted(eligible_set)
        else:
            target_ids = [
                uid
                for uid in dict.fromkeys(requested_user_ids)
                if uid and uid != host_id and uid in eligible_set
            ]

        newly_invited: List[str] = []
        for uid in target_ids:
            inv_doc = new_meeting_invitation_document(
                meeting_id=meeting_id,
                host_id=host_id,
                user_id=uid,
            )
            try:
                await self.invitations.insert_one(inv_doc)
                newly_invited.append(uid)
            except DuplicateKeyError:
                continue
        return newly_invited

    async def notify_meeting_users(
        self,
        *,
        meeting_doc: Dict[str, Any],
        recipient_ids: List[str],
        notif_type: str,
        message_template: str,
        dedupe_suffix: str,
    ) -> None:
        """Non-blocking fan-out so meeting creation/updates never fail on notifications."""
        if not recipient_ids:
            return
        try:
            meeting_id = serialize_id(meeting_doc["_id"])
            host_id = str(meeting_doc.get("host_id") or "")
            host_doc = await self.users.find_one({"_id": ObjectId(host_id)})
            host_name = (
                str(serialize_user_document(host_doc).get("full_name") or "Someone")
                if host_doc is not None
                else "Someone"
            )
            title = str(meeting_doc.get("title") or "Meeting")
            preview = message_template.format(host=host_name, title=title)
            notif_service = NotificationsService(self.db)

            for recipient_id in recipient_ids:
                if recipient_id == host_id:
                    continue
                try:
                    await notif_service.create_and_emit_notification(
                        recipient_id=recipient_id,
                        sender_id=host_id,
                        notif_type=notif_type,
                        title=title,
                        message_preview=preview,
                        dedupe_key=f"{notif_type}:{meeting_id}:{recipient_id}:{dedupe_suffix}",
                        meeting_id=meeting_id,
                        meeting_title=title,
                        meeting_scheduled_at=meeting_doc.get("scheduled_at"),
                        meeting_duration_minutes=meeting_doc.get("duration_minutes"),
                        meeting_location_or_link=str(
                            meeting_doc.get("location_or_link") or ""
                        ),
                        meeting_type=str(meeting_doc.get("meeting_type") or ""),
                        sender_doc=host_doc,
                    )
                except Exception as exc:
                    logger.warning(
                        "Failed to send %s notification to %s for meeting %s: %s",
                        notif_type,
                        recipient_id,
                        meeting_id,
                        exc,
                    )
        except Exception as exc:
            logger.exception("Meeting notification fan-out failed: %s", exc)

    async def create_meeting(
        self, *, host_id: str, payload: MeetingCreateRequest
    ) -> Tuple[MeetingItemResponse, Dict[str, Any], List[str]]:
        doc = new_meeting_document(
            host_id=host_id,
            title=payload.title,
            description=payload.description,
            meeting_type=payload.meeting_type,
            location_or_link=payload.location_or_link,
            scheduled_at=payload.scheduled_at,
            duration_minutes=payload.duration_minutes,
            max_participants=payload.max_participants,
        )
        res = await self.meetings.insert_one(doc)
        doc["_id"] = res.inserted_id
        meeting_id = serialize_id(res.inserted_id)

        newly_invited = await self._create_invitations_for_eligible(
            meeting_id=meeting_id,
            host_id=host_id,
            requested_user_ids=payload.invited_user_ids,
            invite_all_connections=payload.invite_all_connections,
        )
        item = await self._serialize_meeting(doc, viewer_id=host_id)
        return item, doc, newly_invited

    async def list_meetings(
        self, *, viewer_id: str, limit: int = 100
    ) -> MeetingsListResponse:
        invited_cursor = self.invitations.find(
            {"user_id": viewer_id}, {"meeting_id": 1}
        )
        invited_oids: List[ObjectId] = []
        async for inv in invited_cursor:
            try:
                invited_oids.append(ObjectId(str(inv["meeting_id"])))
            except Exception:
                pass

        or_clauses: List[Dict[str, Any]] = [{"host_id": viewer_id}]
        if invited_oids:
            or_clauses.append({"_id": {"$in": invited_oids}})

        bounded = max(1, min(limit, 200))
        docs = (
            await self.meetings.find({"$or": or_clauses})
            .sort("scheduled_at", ASCENDING)
            .limit(bounded)
            .to_list(length=bounded)
        )
        items = [
            await self._serialize_meeting(
                doc, viewer_id=viewer_id, include_participants=False
            )
            for doc in docs
        ]
        return MeetingsListResponse(items=items, total_count=len(items))

    async def list_upcoming_for_dashboard(
        self, *, viewer_id: str, limit: int = 10
    ) -> UpcomingDashboardMeetingsResponse:
        now = datetime.now(timezone.utc)
        invited_cursor = self.invitations.find(
            {
                "user_id": viewer_id,
                "status": {"$in": [INVITE_STATUS_PENDING, INVITE_STATUS_ACCEPTED]},
            },
            {"meeting_id": 1},
        )
        invited_oids: List[ObjectId] = []
        async for inv in invited_cursor:
            try:
                invited_oids.append(ObjectId(str(inv["meeting_id"])))
            except Exception:
                pass

        or_clauses: List[Dict[str, Any]] = [{"host_id": viewer_id}]
        if invited_oids:
            or_clauses.append({"_id": {"$in": invited_oids}})

        docs = (
            await self.meetings.find(
                {
                    "$or": or_clauses,
                    "status": {"$ne": MEETING_STATUS_CANCELLED},
                    "scheduled_at": {"$gte": now},
                }
            )
            .sort("scheduled_at", ASCENDING)
            .limit(limit)
            .to_list(length=limit)
        )
        host_map = await self._load_users_map([str(d["host_id"]) for d in docs])
        items = [
            UpcomingDashboardMeetingItem(
                id=serialize_id(d["_id"]),
                title=str(d.get("title") or ""),
                scheduled_at=d["scheduled_at"],
                contact_name=str(
                    (host_map.get(str(d["host_id"])) or {}).get("full_name") or ""
                ),
                contact_detail=str(d.get("location_or_link") or ""),
                is_reminder=False,
            )
            for d in docs
        ]
        return UpcomingDashboardMeetingsResponse(items=items)

    async def count_todays_meetings(self, *, viewer_id: str) -> int:
        now = datetime.now(timezone.utc)
        start_of_day = now.replace(hour=0, minute=0, second=0, microsecond=0)
        end_of_day = now.replace(hour=23, minute=59, second=59, microsecond=999999)
        invited_oids: List[ObjectId] = []
        async for inv in self.invitations.find(
            {
                "user_id": viewer_id,
                "status": {"$in": [INVITE_STATUS_PENDING, INVITE_STATUS_ACCEPTED]},
            },
            {"meeting_id": 1},
        ):
            try:
                invited_oids.append(ObjectId(str(inv["meeting_id"])))
            except Exception:
                pass
        or_clauses: List[Dict[str, Any]] = [{"host_id": viewer_id}]
        if invited_oids:
            or_clauses.append({"_id": {"$in": invited_oids}})
        return await self.meetings.count_documents(
            {
                "$or": or_clauses,
                "status": {"$ne": MEETING_STATUS_CANCELLED},
                "scheduled_at": {"$gte": start_of_day, "$lte": end_of_day},
            }
        )

    async def get_meeting_detail(
        self, *, meeting_id: str, viewer_id: str
    ) -> MeetingItemResponse:
        oid = self._parse_object_id(meeting_id)
        doc = await self.meetings.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Meeting not found.",
            )
        host_id = str(doc.get("host_id") or "")
        if host_id != viewer_id:
            inv = await self.invitations.find_one(
                {"meeting_id": serialize_id(oid), "user_id": viewer_id}
            )
            if inv is None:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="You do not have access to this meeting.",
                )
        return await self._serialize_meeting(
            doc, viewer_id=viewer_id, include_participants=True
        )

    async def invite_more(
        self,
        *,
        meeting_id: str,
        host_id: str,
        invited_user_ids: List[str],
        invite_all_connections: bool,
    ) -> Tuple[MeetingItemResponse, Dict[str, Any], List[str]]:
        oid = self._parse_object_id(meeting_id)
        doc = await self.meetings.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Meeting not found.",
            )
        if str(doc.get("host_id") or "") != host_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the meeting host can invite participants.",
            )
        newly_invited = await self._create_invitations_for_eligible(
            meeting_id=serialize_id(oid),
            host_id=host_id,
            requested_user_ids=invited_user_ids,
            invite_all_connections=invite_all_connections,
        )
        item = await self._serialize_meeting(doc, viewer_id=host_id)
        return item, doc, newly_invited

    async def respond_to_invitation(
        self, *, meeting_id: str, user_id: str, new_status: str
    ) -> MeetingItemResponse:
        oid = self._parse_object_id(meeting_id)
        mid = serialize_id(oid)
        doc = await self.meetings.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Meeting not found.",
            )
        if doc.get("status") == MEETING_STATUS_CANCELLED:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="This meeting has been cancelled.",
            )
        if str(doc.get("host_id") or "") == user_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="The meeting host cannot respond as an invitee.",
            )

        inv = await self.invitations.find_one({"meeting_id": mid, "user_id": user_id})
        if inv is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Invitation not found for this user.",
            )

        if new_status == INVITE_STATUS_ACCEPTED and doc.get("max_participants"):
            accepted_now = await self.invitations.count_documents(
                {
                    "meeting_id": mid,
                    "status": INVITE_STATUS_ACCEPTED,
                    "user_id": {"$ne": user_id},
                }
            )
            if accepted_now >= int(doc["max_participants"]):
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="This meeting has reached its participant capacity.",
                )

        now = datetime.now(timezone.utc)
        await self.invitations.update_one(
            {"_id": inv["_id"]},
            {
                "$set": {
                    "status": new_status,
                    "responded_at": now,
                    "updated_at": now,
                }
            },
        )

        # Real-time update + host notification (non-blocking best-effort)
        host_id = str(doc.get("host_id") or "")
        try:
            responder_doc = await self.users.find_one({"_id": ObjectId(user_id)})
            responder_name = (
                str(serialize_user_document(responder_doc).get("full_name") or "Someone")
                if responder_doc is not None
                else "Someone"
            )
            verb = "accepted" if new_status == INVITE_STATUS_ACCEPTED else "declined"
            await NotificationsService(self.db).create_and_emit_notification(
                recipient_id=host_id,
                sender_id=user_id,
                notif_type=NOTIFICATION_TYPE_MEETING_RSVP,
                title=str(doc.get("title") or "Meeting"),
                message_preview=f"{responder_name} {verb} your meeting invitation.",
                dedupe_key=f"meeting_rsvp:{mid}:{user_id}:{new_status}:{int(now.timestamp())}",
                meeting_id=mid,
                meeting_title=str(doc.get("title") or ""),
                meeting_scheduled_at=doc.get("scheduled_at"),
                meeting_duration_minutes=doc.get("duration_minutes"),
                meeting_location_or_link=str(doc.get("location_or_link") or ""),
                meeting_type=str(doc.get("meeting_type") or ""),
                sender_doc=responder_doc,
            )
            await realtime_hub.emit_to_users(
                [host_id, user_id],
                "meeting_rsvp_updated",
                {"meeting_id": mid, "user_id": user_id, "status": new_status},
            )
        except Exception as exc:
            logger.warning("RSVP notification error: %s", exc)

        return await self._serialize_meeting(doc, viewer_id=user_id)

    async def update_meeting(
        self, *, meeting_id: str, host_id: str, payload: MeetingUpdateRequest
    ) -> Tuple[MeetingItemResponse, Dict[str, Any], List[str]]:
        oid = self._parse_object_id(meeting_id)
        doc = await self.meetings.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Meeting not found.",
            )
        if str(doc.get("host_id") or "") != host_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the meeting host can reschedule or edit this meeting.",
            )

        updates: Dict[str, Any] = {"updated_at": datetime.now(timezone.utc)}
        if payload.title is not None:
            updates["title"] = payload.title.strip()
        if payload.description is not None:
            updates["description"] = payload.description.strip()
        if payload.meeting_type is not None and payload.meeting_type.strip().lower() in VALID_MEETING_TYPES:
            updates["meeting_type"] = payload.meeting_type.strip().lower()
        if payload.location_or_link is not None:
            updates["location_or_link"] = payload.location_or_link.strip()
        if payload.scheduled_at is not None:
            updates["scheduled_at"] = payload.scheduled_at
            updates["status"] = MEETING_STATUS_RESCHEDULED
        if payload.duration_minutes is not None:
            updates["duration_minutes"] = payload.duration_minutes
        if payload.max_participants is not None:
            updates["max_participants"] = payload.max_participants

        updated = await self.meetings.find_one_and_update(
            {"_id": oid},
            {"$set": updates},
            return_document=ReturnDocument.AFTER,
        )
        inv_cursor = self.invitations.find(
            {"meeting_id": serialize_id(oid), "status": {"$ne": INVITE_STATUS_DECLINED}},
            {"user_id": 1},
        )
        recipient_ids = [str(inv["user_id"]) async for inv in inv_cursor]
        item = await self._serialize_meeting(updated, viewer_id=host_id)
        return item, updated, recipient_ids

    async def cancel_meeting(
        self, *, meeting_id: str, host_id: str
    ) -> Tuple[MeetingItemResponse, Dict[str, Any], List[str]]:
        oid = self._parse_object_id(meeting_id)
        doc = await self.meetings.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Meeting not found.",
            )
        if str(doc.get("host_id") or "") != host_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the meeting host can cancel this meeting.",
            )
        updated = await self.meetings.find_one_and_update(
            {"_id": oid},
            {
                "$set": {
                    "status": MEETING_STATUS_CANCELLED,
                    "updated_at": datetime.now(timezone.utc),
                }
            },
            return_document=ReturnDocument.AFTER,
        )
        inv_cursor = self.invitations.find(
            {"meeting_id": serialize_id(oid), "status": {"$ne": INVITE_STATUS_DECLINED}},
            {"user_id": 1},
        )
        recipient_ids = [str(inv["user_id"]) async for inv in inv_cursor]
        item = await self._serialize_meeting(updated, viewer_id=host_id)
        return item, updated, recipient_ids
