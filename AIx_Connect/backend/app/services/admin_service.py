from collections import Counter
import csv
from datetime import datetime, timedelta, timezone
import io
import re
from typing import Any, Dict, List, Optional
import uuid

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase, AsyncIOMotorGridFSBucket
from pymongo import ASCENDING, DESCENDING, ReturnDocument

from app.core.config import get_settings
from app.core.security import hash_password, verify_password
from app.core.upload_security import sanitize_spreadsheet_cell
from app.models.activity_log import serialize_activity_log
from app.models.notification import (
    NOTIFICATION_TYPE_ADMIN_BROADCAST,
    new_notification_document,
)
from app.models.user import ROLE_ADMIN, serialize_user_document
from app.schemas.admin import (
    AdminActivityLogItem,
    AdminActivityLogsResponse,
    AdminBroadcastRequest,
    AdminBroadcastResponse,
    AdminCategoriesResponse,
    AdminCategoryCreateRequest,
    AdminCategoryItem,
    AdminCategoryUpdateRequest,
    AdminChangePasswordRequest,
    AdminConnectionsMonitorResponse,
    AdminContactItem,
    AdminContactsResponse,
    AdminDashboardResponse,
    AdminMediaItem,
    AdminMediaResponse,
    AdminMessagesStatsResponse,
    AdminRecentUserItem,
    AdminSystemHealthResponse,
    AdminTopSearchItem,
    AdminUserCreateRequest,
    AdminUserDetailResponse,
    AdminUserListItem,
    AdminUsersListResponse,
    AdminUserUpdateRequest,
)
from app.models.contact import LEAD_SOURCE_LEADFINDER
from app.schemas.auth import UserResponse
from app.services.activity_log_service import log_activity
from app.services.realtime_hub import realtime_hub


def _slugify(raw: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "_", (raw or "").strip().lower()).strip("_")
    return slug[:48] or "category"


class AdminService:
    """Comprehensive platform administration, moderation, analytics, and audit logs."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.contacts = db["contacts"]
        self.connections = db["connections"]
        self.connection_requests = db["connection_requests"]
        self.conversations = db["conversations"]
        self.messages = db["messages"]
        self.notifications = db["notifications"]
        self.company_media = db["company_media"]
        self.categories = db["business_categories"]
        self.discoveries = db["network_discoveries"]
        self.logs = db["activity_logs"]
        self.bucket = AsyncIOMotorGridFSBucket(db, bucket_name="company_media_files")

    @staticmethod
    def _oid(raw_id: str, label: str = "ID") -> ObjectId:
        try:
            return ObjectId(raw_id.strip())
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid {label} format.",
            ) from exc

    async def _top_searches(self, limit: int = 8) -> List[AdminTopSearchItem]:
        pipeline = [
            {"$match": {"last_query": {"$exists": True, "$ne": ""}}},
            {"$group": {"_id": {"$toLower": "$last_query"}, "count": {"$sum": 1}}},
            {"$sort": {"count": -1}},
            {"$limit": limit},
        ]
        rows = await self.discoveries.aggregate(pipeline).to_list(length=limit)
        return [
            AdminTopSearchItem(query=str(r["_id"]), count=int(r["count"]))
            for r in rows
        ]

    async def get_dashboard(self) -> AdminDashboardResponse:
        now = datetime.now(timezone.utc)
        week_ago = now - timedelta(days=7)

        total_users = await self.users.count_documents({})
        active_users = await self.users.count_documents({"is_active": True})
        blocked_users = await self.users.count_documents({"is_active": False})
        explorers_count = await self.users.count_documents({"user_type": "explorer"})
        business_owners_count = await self.users.count_documents(
            {"user_type": "business_owner"}
        )
        completed_bp = await self.users.count_documents(
            {"user_type": "business_owner", "business_profile_completed": True}
        )
        new_users_7d = await self.users.count_documents({"created_at": {"$gte": week_ago}})

        total_contacts = await self.contacts.count_documents({})
        scanned_cards = await self.contacts.count_documents({"is_scanned_card": True})
        manual_contacts = total_contacts - scanned_cards
        geocoded_contacts = await self.contacts.count_documents(
            {
                "latitude": {"$type": "number"},
                "longitude": {"$type": "number"},
            }
        )

        total_connections = await self.connections.count_documents({})
        pending_requests = await self.connection_requests.count_documents(
            {"status": "PENDING"}
        )
        total_conversations = await self.conversations.count_documents({})
        total_messages = await self.messages.count_documents({})
        total_notifications = await self.notifications.count_documents({})
        total_media_files = await self.company_media.count_documents({})

        bytes_agg = await self.company_media.aggregate(
            [{"$group": {"_id": None, "total": {"$sum": "$file_size"}}}]
        ).to_list(length=1)
        total_media_bytes = int(bytes_agg[0]["total"]) if bytes_agg else 0
        total_logs = await self.logs.count_documents({})

        recent_docs = (
            await self.users.find({})
            .sort("created_at", DESCENDING)
            .limit(6)
            .to_list(length=6)
        )
        recent_users = [
            AdminRecentUserItem(
                id=str(d["_id"]),
                full_name=str(d.get("full_name") or ""),
                email=str(d.get("email") or ""),
                username=str(d.get("username") or ""),
                role=str(d.get("role") or "user"),
                user_type=d.get("user_type"),
                is_active=bool(d.get("is_active", True)),
                business_profile_completed=bool(
                    d.get("business_profile_completed", False)
                ),
                created_at=d["created_at"],
            )
            for d in recent_docs
        ]
        top_searches = await self._top_searches(limit=6)

        return AdminDashboardResponse(
            total_users=total_users,
            active_users=active_users,
            blocked_users=blocked_users,
            explorers_count=explorers_count,
            business_owners_count=business_owners_count,
            completed_business_profiles=completed_bp,
            new_users_7d=new_users_7d,
            total_contacts=total_contacts,
            scanned_cards_count=scanned_cards,
            manual_contacts_count=manual_contacts,
            geocoded_contacts_count=geocoded_contacts,
            total_connections=total_connections,
            pending_requests_count=pending_requests,
            total_conversations=total_conversations,
            total_messages=total_messages,
            total_notifications=total_notifications,
            total_media_files=total_media_files,
            total_media_bytes=total_media_bytes,
            total_logs=total_logs,
            recent_users=recent_users,
            top_searches=top_searches,
        )

    async def list_users(
        self,
        *,
        q: str = "",
        user_type: str = "",
        is_active: Optional[bool] = None,
        role: str = "",
        limit: int = 50,
        offset: int = 0,
    ) -> AdminUsersListResponse:
        query: Dict[str, Any] = {}
        clean_q = (q or "").strip()
        if clean_q:
            regex = {"$regex": re.escape(clean_q), "$options": "i"}
            query["$or"] = [
                {"full_name": regex},
                {"email": regex},
                {"username": regex},
                {"company": regex},
                {"business_profile.business_name": regex},
            ]
        if user_type in {"explorer", "business_owner"}:
            query["user_type"] = user_type
        elif user_type == "unset":
            query["$or"] = query.get("$or") or [{"user_type": None}, {"user_type": {"$exists": False}}]
        if is_active is not None:
            query["is_active"] = is_active
        if role in {"user", "admin"}:
            query["role"] = role

        total = await self.users.count_documents(query)
        docs = (
            await self.users.find(query)
            .sort("created_at", DESCENDING)
            .skip(max(0, offset))
            .limit(min(max(1, limit), 200))
            .to_list(length=200)
        )

        # Precompute per-user counts in batch
        user_ids = [str(d["_id"]) for d in docs]
        contact_counts: Counter[str] = Counter()
        lf_counts: Counter[str] = Counter()
        media_counts: Counter[str] = Counter()
        conn_counts: Counter[str] = Counter()

        if user_ids:
            async for r in self.contacts.aggregate(
                [
                    {"$match": {"user_id": {"$in": user_ids}}},
                    {"$group": {"_id": "$user_id", "c": {"$sum": 1}}},
                ]
            ):
                contact_counts[str(r["_id"])] = int(r["c"])
            async for r in self.contacts.aggregate(
                [
                    {
                        "$match": {
                            "user_id": {"$in": user_ids},
                            "lead_source": LEAD_SOURCE_LEADFINDER,
                        }
                    },
                    {"$group": {"_id": "$user_id", "c": {"$sum": 1}}},
                ]
            ):
                lf_counts[str(r["_id"])] = int(r["c"])
            async for r in self.company_media.aggregate(
                [
                    {"$match": {"owner_user_id": {"$in": user_ids}}},
                    {"$group": {"_id": "$owner_user_id", "c": {"$sum": 1}}},
                ]
            ):
                media_counts[str(r["_id"])] = int(r["c"])
            async for cdoc in self.connections.find(
                {
                    "$or": [
                        {"user_one_id": {"$in": user_ids}},
                        {"user_two_id": {"$in": user_ids}},
                    ]
                },
                {"user_one_id": 1, "user_two_id": 1},
            ):
                u1 = str(cdoc.get("user_one_id") or "")
                u2 = str(cdoc.get("user_two_id") or "")
                if u1 in contact_counts or u1 in user_ids:
                    conn_counts[u1] += 1
                if u2 in conn_counts or u2 in user_ids:
                    conn_counts[u2] += 1

        lf_cfgs: Dict[str, Dict[str, Any]] = {}
        if user_ids:
            async for cfg_doc in self.db["user_leadfinder_configs"].find(
                {"user_id": {"$in": user_ids}},
                {
                    "user_id": 1,
                    "is_enabled": 1,
                    "api_key_encrypted": 1,
                    "api_key_masked": 1,
                    "connection_status": 1,
                },
            ):
                lf_cfgs[str(cfg_doc.get("user_id") or "")] = cfg_doc

        items: List[AdminUserListItem] = []
        for d in docs:
            uid = str(d["_id"])
            is_user_active = bool(d.get("is_active", True))
            lf_cfg = lf_cfgs.get(uid)
            has_key = bool(lf_cfg and lf_cfg.get("api_key_encrypted"))
            lf_enabled = bool(lf_cfg and lf_cfg.get("is_enabled", False))
            lf_masked = str(lf_cfg.get("api_key_masked") or "") if lf_cfg else ""
            lf_conn_status = (
                str(lf_cfg.get("connection_status") or "not_configured")
                if lf_cfg
                else "not_configured"
            )
            if not has_key:
                lf_conn_status = "not_configured"
            elif not lf_enabled:
                lf_conn_status = "disabled"
            has_lf_access = bool(has_key and lf_enabled and is_user_active)

            bp = d.get("business_profile") if isinstance(d.get("business_profile"), dict) else {}
            items.append(
                AdminUserListItem(
                    id=uid,
                    full_name=str(d.get("full_name") or ""),
                    email=str(d.get("email") or ""),
                    username=str(d.get("username") or ""),
                    headline=str(d.get("headline") or ""),
                    company=str(d.get("company") or ""),
                    role=str(d.get("role") or "user"),
                    user_type=d.get("user_type"),
                    business_profile_completed=bool(
                        d.get("business_profile_completed", False)
                    ),
                    business_name=str(bp.get("business_name") or ""),
                    is_active=is_user_active,
                    contacts_count=contact_counts.get(uid, 0),
                    connections_count=conn_counts.get(uid, 0),
                    media_count=media_counts.get(uid, 0),
                    has_leadfinder_access=has_lf_access,
                    leadfinder_leads_count=lf_counts.get(uid, 0),
                    leadfinder_api_key_masked=lf_masked,
                    leadfinder_connection_status=lf_conn_status,
                    created_at=d["created_at"],
                )
            )
        return AdminUsersListResponse(items=items, total_count=total)

    async def get_user_detail(self, user_id: str) -> AdminUserDetailResponse:
        oid = self._oid(user_id, "user ID")
        doc = await self.users.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )
        uid = str(doc["_id"])
        contacts_count = await self.contacts.count_documents({"user_id": uid})
        connections_count = await self.connections.count_documents(
            {"$or": [{"user_one_id": uid}, {"user_two_id": uid}]}
        )
        media_count = await self.company_media.count_documents({"owner_user_id": uid})
        bytes_agg = await self.company_media.aggregate(
            [
                {"$match": {"owner_user_id": uid}},
                {"$group": {"_id": None, "total": {"$sum": "$file_size"}}},
            ]
        ).to_list(length=1)
        media_bytes = int(bytes_agg[0]["total"]) if bytes_agg else 0
        logs_count = await self.logs.count_documents({"user_id": uid})
        recent_log_docs = (
            await self.logs.find({"user_id": uid})
            .sort("created_at", DESCENDING)
            .limit(20)
            .to_list(length=20)
        )
        return AdminUserDetailResponse(
            user=serialize_user_document(doc),
            contacts_count=contacts_count,
            connections_count=connections_count,
            media_count=media_count,
            media_bytes=media_bytes,
            logs_count=logs_count,
            recent_logs=[serialize_activity_log(l) for l in recent_log_docs],
        )

    async def create_user(
        self,
        *,
        payload: AdminUserCreateRequest,
        admin: UserResponse,
    ) -> AdminUserListItem:
        email = payload.email.strip().lower()
        if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", email):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Please enter a valid email address.",
            )
        if await self.users.find_one({"email": email}) is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="A user with this email already exists.",
            )

        username = (payload.username or "").strip().lower()
        if username:
            if await self.users.find_one({"username": username}) is not None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Username is already taken.",
                )
        else:
            base = re.sub(r"[^a-z0-9.]+", "", email.split("@")[0]) or "user"
            username = base
            suffix = 1
            while await self.users.find_one({"username": username}) is not None:
                username = f"{base}{suffix}"
                suffix += 1

        now = datetime.now(timezone.utc)
        business_name = (payload.business_name or "").strip()
        company = (payload.company or "").strip()
        doc: Dict[str, Any] = {
            "full_name": payload.full_name.strip(),
            "email": email,
            "username": username,
            "password_hash": hash_password(payload.password),
            "headline": (payload.headline or "").strip(),
            "company": company,
            "role": payload.role,
            "user_type": payload.user_type,
            "is_active": payload.is_active,
            "business_profile_completed": bool(business_name),
            "business_profile": {"business_name": business_name} if business_name else {},
            "created_at": now,
            "updated_at": now,
        }
        result = await self.users.insert_one(doc)
        created_id = str(result.inserted_id)

        await log_activity(
            self.db,
            action="ADMIN_USER_CREATED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Created user {email} ({payload.role}).",
            metadata={"target_user_id": created_id},
        )
        return AdminUserListItem(
            id=created_id,
            full_name=doc["full_name"],
            email=email,
            username=username,
            headline=doc["headline"],
            company=company,
            role=payload.role,
            user_type=payload.user_type,
            business_profile_completed=doc["business_profile_completed"],
            business_name=business_name,
            is_active=payload.is_active,
            created_at=now,
        )

    async def update_user(
        self,
        *,
        target_user_id: str,
        payload: AdminUserUpdateRequest,
        admin: UserResponse,
    ) -> AdminUserListItem:
        oid = self._oid(target_user_id, "user ID")
        existing = await self.users.find_one({"_id": oid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )

        updates: Dict[str, Any] = {"updated_at": datetime.now(timezone.utc)}

        if payload.full_name is not None:
            updates["full_name"] = payload.full_name.strip()

        if payload.email is not None:
            email = payload.email.strip().lower()
            if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", email):
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Please enter a valid email address.",
                )
            dup = await self.users.find_one({"email": email, "_id": {"$ne": oid}})
            if dup is not None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Another user already uses this email.",
                )
            updates["email"] = email

        if payload.username is not None:
            username = payload.username.strip().lower()
            if username:
                dup = await self.users.find_one({"username": username, "_id": {"$ne": oid}})
                if dup is not None:
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail="Username is already taken.",
                    )
            updates["username"] = username

        if payload.headline is not None:
            updates["headline"] = payload.headline.strip()

        if payload.company is not None:
            updates["company"] = payload.company.strip()

        if payload.business_name is not None:
            bp = (
                dict(existing.get("business_profile"))
                if isinstance(existing.get("business_profile"), dict)
                else {}
            )
            bname = payload.business_name.strip()
            bp["business_name"] = bname
            updates["business_profile"] = bp
            if bname:
                updates["business_profile_completed"] = True

        if payload.role is not None:
            if target_user_id == admin.id and payload.role != ROLE_ADMIN:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Admin cannot remove their own admin role.",
                )
            updates["role"] = payload.role

        if payload.user_type is not None:
            updates["user_type"] = payload.user_type

        if payload.is_active is not None:
            if target_user_id == admin.id and not payload.is_active:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Admin cannot deactivate their own account.",
                )
            updates["is_active"] = payload.is_active

        inc_updates: Dict[str, Any] = {}
        if payload.password is not None and payload.password.strip():
            updates["password_hash"] = hash_password(payload.password.strip())
            inc_updates["token_version"] = 1

        update_op: Dict[str, Any] = {"$set": updates}
        if inc_updates:
            update_op["$inc"] = inc_updates

        updated = await self.users.find_one_and_update(
            {"_id": oid},
            update_op,
            return_document=ReturnDocument.AFTER,
        )
        if updated is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )

        await log_activity(
            self.db,
            action="ADMIN_USER_UPDATED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Updated user {updated.get('email')}.",
            metadata={"target_user_id": target_user_id},
        )
        uid = str(updated["_id"])
        contacts_count = await self.contacts.count_documents({"user_id": uid})
        connections_count = await self.connections.count_documents(
            {"$or": [{"user_one_id": uid}, {"user_two_id": uid}]}
        )
        media_count = await self.company_media.count_documents({"owner_user_id": uid})
        lf_count = await self.contacts.count_documents(
            {"user_id": uid, "lead_source": LEAD_SOURCE_LEADFINDER}
        )
        lf_cfg = await self.db["user_leadfinder_configs"].find_one({"user_id": uid})
        has_key = bool(lf_cfg and lf_cfg.get("api_key_encrypted"))
        lf_enabled = bool(lf_cfg and lf_cfg.get("is_enabled", False))
        is_user_active = bool(updated.get("is_active", True))
        bp = updated.get("business_profile") if isinstance(updated.get("business_profile"), dict) else {}

        return AdminUserListItem(
            id=uid,
            full_name=str(updated.get("full_name") or ""),
            email=str(updated.get("email") or ""),
            username=str(updated.get("username") or ""),
            headline=str(updated.get("headline") or ""),
            company=str(updated.get("company") or ""),
            role=str(updated.get("role") or "user"),
            user_type=updated.get("user_type"),
            business_profile_completed=bool(
                updated.get("business_profile_completed", False)
            ),
            business_name=str(bp.get("business_name") or ""),
            is_active=is_user_active,
            contacts_count=contacts_count,
            connections_count=connections_count,
            media_count=media_count,
            has_leadfinder_access=bool(has_key and lf_enabled and is_user_active),
            leadfinder_leads_count=lf_count,
            leadfinder_api_key_masked=str(lf_cfg.get("api_key_masked") or "") if lf_cfg else "",
            leadfinder_connection_status=str(lf_cfg.get("connection_status") or "not_configured") if has_key else "not_configured",
            created_at=updated["created_at"],
        )

    async def delete_user(
        self,
        *,
        target_user_id: str,
        admin: UserResponse,
    ) -> None:
        if target_user_id == admin.id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Admin cannot delete their own account.",
            )
        oid = self._oid(target_user_id, "user ID")
        existing = await self.users.find_one({"_id": oid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )

        await self.users.delete_one({"_id": oid})
        await self.db["user_leadfinder_configs"].delete_many({"user_id": target_user_id})
        await self.db["user_easyadserver_configs"].delete_many({"user_id": target_user_id})

        await log_activity(
            self.db,
            action="ADMIN_USER_DELETED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Deleted user {existing.get('email')}.",
            metadata={"target_user_id": target_user_id},
        )

    async def update_user_status(
        self,
        *,
        target_user_id: str,
        is_active: bool,
        admin: UserResponse,
    ) -> AdminUserListItem:
        if target_user_id == admin.id and not is_active:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Admin cannot deactivate their own account.",
            )
        oid = self._oid(target_user_id, "user ID")
        updated = await self.users.find_one_and_update(
            {"_id": oid},
            {"$set": {"is_active": is_active, "updated_at": datetime.now(timezone.utc)}},
            return_document=ReturnDocument.AFTER,
        )
        if updated is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )
        await log_activity(
            self.db,
            action="ADMIN_USER_ACTIVATED" if is_active else "ADMIN_USER_BLOCKED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"{'Activated' if is_active else 'Blocked'} user {updated.get('email')}.",
            metadata={"target_user_id": target_user_id},
        )
        bp = updated.get("business_profile") if isinstance(updated.get("business_profile"), dict) else {}
        return AdminUserListItem(
            id=str(updated["_id"]),
            full_name=str(updated.get("full_name") or ""),
            email=str(updated.get("email") or ""),
            username=str(updated.get("username") or ""),
            headline=str(updated.get("headline") or ""),
            company=str(updated.get("company") or ""),
            role=str(updated.get("role") or "user"),
            user_type=updated.get("user_type"),
            business_profile_completed=bool(
                updated.get("business_profile_completed", False)
            ),
            business_name=str(bp.get("business_name") or ""),
            is_active=bool(updated.get("is_active", True)),
            created_at=updated["created_at"],
        )

    async def update_user_leadfinder_access(
        self,
        *,
        target_user_id: str,
        has_access: bool,
        admin: UserResponse,
    ) -> AdminUserListItem:
        oid = self._oid(target_user_id, "user ID")
        user_doc = await self.users.find_one({"_id": oid})
        if user_doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )
        uid = str(user_doc["_id"])
        target_email = str(user_doc.get("email") or "").strip().lower()

        cfg_col = self.db["user_leadfinder_configs"]
        cfg = await cfg_col.find_one({"user_id": uid})
        if cfg is None or not cfg.get("api_key_encrypted"):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="No LeadFinderAgent API key is assigned to this user yet. Assign an API key first.",
            )

        prev_status = str(cfg.get("connection_status") or "connected")
        new_conn_status = (
            "disabled"
            if not has_access
            else ("connected" if prev_status in {"disabled", "not_configured"} else prev_status)
        )
        now = datetime.now(timezone.utc)
        await cfg_col.update_one(
            {"user_id": uid},
            {
                "$set": {
                    "is_enabled": bool(has_access),
                    "connection_status": new_conn_status,
                    "updated_by": admin.id,
                    "updated_at": now,
                }
            },
        )
        await log_activity(
            self.db,
            action="ADMIN_USER_LEADFINDER_ACCESS_UPDATED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=(
                f"{'Enabled' if has_access else 'Disabled'} LeadFinderAgent access "
                f"for {target_email}."
            ),
            metadata={"target_user_id": uid, "has_access": has_access},
        )

        contacts_count = await self.contacts.count_documents({"user_id": uid})
        lf_count = await self.contacts.count_documents(
            {"user_id": uid, "lead_source": LEAD_SOURCE_LEADFINDER}
        )
        conn_count = await self.connections.count_documents(
            {"$or": [{"user_one_id": uid}, {"user_two_id": uid}]}
        )
        media_count = await self.company_media.count_documents({"owner_user_id": uid})
        bp = (
            user_doc.get("business_profile")
            if isinstance(user_doc.get("business_profile"), dict)
            else {}
        )
        is_user_active = bool(user_doc.get("is_active", True))
        effective_access = bool(has_access and is_user_active)
        return AdminUserListItem(
            id=uid,
            full_name=str(user_doc.get("full_name") or ""),
            email=str(user_doc.get("email") or ""),
            username=str(user_doc.get("username") or ""),
            headline=str(user_doc.get("headline") or ""),
            company=str(user_doc.get("company") or ""),
            role=str(user_doc.get("role") or "user"),
            user_type=user_doc.get("user_type"),
            business_profile_completed=bool(
                user_doc.get("business_profile_completed", False)
            ),
            business_name=str(bp.get("business_name") or ""),
            is_active=is_user_active,
            contacts_count=contacts_count,
            connections_count=conn_count,
            media_count=media_count,
            has_leadfinder_access=effective_access,
            leadfinder_leads_count=lf_count,
            leadfinder_api_key_masked=str(cfg.get("api_key_masked") or ""),
            leadfinder_connection_status=new_conn_status,
            created_at=user_doc["created_at"],
        )

    async def list_logs(
        self,
        *,
        q: str = "",
        user_id: str = "",
        action: str = "",
        module: str = "",
        log_status: str = "",
        limit: int = 100,
        offset: int = 0,
    ) -> AdminActivityLogsResponse:
        query: Dict[str, Any] = {}
        clean_q = (q or "").strip()
        if clean_q:
            regex = {"$regex": re.escape(clean_q), "$options": "i"}
            query["$or"] = [
                {"user_name": regex},
                {"user_email": regex},
                {"action": regex},
                {"detail": regex},
                {"module": regex},
            ]
        if user_id.strip():
            query["user_id"] = user_id.strip()
        if action.strip() and action.strip().lower() != "all":
            query["action"] = action.strip().upper()
        if module.strip() and module.strip().lower() != "all":
            query["module"] = module.strip().lower()
        if log_status.strip() and log_status.strip().lower() != "all":
            query["status"] = log_status.strip().lower()

        total = await self.logs.count_documents(query)
        docs = (
            await self.logs.find(query)
            .sort("created_at", DESCENDING)
            .skip(max(0, offset))
            .limit(min(max(1, limit), 500))
            .to_list(length=500)
        )
        actions = sorted(a for a in await self.logs.distinct("action") if a)
        modules = sorted(m for m in await self.logs.distinct("module") if m)
        return AdminActivityLogsResponse(
            items=[AdminActivityLogItem(**serialize_activity_log(d)) for d in docs],
            total_count=total,
            available_actions=actions,
            available_modules=modules,
        )

    async def export_logs_csv(
        self,
        *,
        q: str = "",
        user_id: str = "",
        action: str = "",
        module: str = "",
        log_status: str = "",
    ) -> str:
        res = await self.list_logs(
            q=q,
            user_id=user_id,
            action=action,
            module=module,
            log_status=log_status,
            limit=500,
            offset=0,
        )
        buf = io.StringIO()
        writer = csv.writer(buf)
        writer.writerow(
            [
                "Timestamp (UTC)",
                "Action",
                "Module",
                "Status",
                "User Name",
                "User Email",
                "User ID",
                "Detail",
                "IP Address",
            ]
        )
        for item in res.items:
            writer.writerow(
                [
                    sanitize_spreadsheet_cell(item.created_at.isoformat()),
                    sanitize_spreadsheet_cell(item.action),
                    sanitize_spreadsheet_cell(item.module),
                    sanitize_spreadsheet_cell(item.status),
                    sanitize_spreadsheet_cell(item.user_name),
                    sanitize_spreadsheet_cell(item.user_email),
                    sanitize_spreadsheet_cell(item.user_id or ""),
                    sanitize_spreadsheet_cell(item.detail),
                    sanitize_spreadsheet_cell(item.ip_address),
                ]
            )
        return buf.getvalue()

    async def list_contacts(
        self,
        *,
        q: str = "",
        is_scanned_card: Optional[bool] = None,
        geocoded: Optional[bool] = None,
        limit: int = 50,
        offset: int = 0,
    ) -> AdminContactsResponse:
        query: Dict[str, Any] = {}
        clean_q = (q or "").strip()
        if clean_q:
            regex = {"$regex": re.escape(clean_q), "$options": "i"}
            query["$or"] = [
                {"full_name": regex},
                {"company": regex},
                {"email": regex},
                {"area": regex},
                {"plot_no": regex},
            ]
        if is_scanned_card is not None:
            query["is_scanned_card"] = is_scanned_card
        if geocoded is True:
            query["latitude"] = {"$type": "number"}
            query["longitude"] = {"$type": "number"}
        elif geocoded is False:
            query["$or"] = query.get("$or") or []
            query["latitude"] = None

        total_all = await self.contacts.count_documents({})
        scanned_count = await self.contacts.count_documents({"is_scanned_card": True})
        geocoded_count = await self.contacts.count_documents(
            {"latitude": {"$type": "number"}, "longitude": {"$type": "number"}}
        )
        total = await self.contacts.count_documents(query)

        docs = (
            await self.contacts.find(query)
            .sort("created_at", DESCENDING)
            .skip(max(0, offset))
            .limit(min(max(1, limit), 200))
            .to_list(length=200)
        )
        owner_oids = []
        for d in docs:
            try:
                owner_oids.append(ObjectId(str(d.get("user_id") or "")))
            except Exception:
                continue
        owners_map: Dict[str, Dict[str, str]] = {}
        if owner_oids:
            async for u in self.users.find(
                {"_id": {"$in": owner_oids}},
                {"full_name": 1, "email": 1},
            ):
                owners_map[str(u["_id"])] = {
                    "name": str(u.get("full_name") or ""),
                    "email": str(u.get("email") or ""),
                }

        items: List[AdminContactItem] = []
        for d in docs:
            uid = str(d.get("user_id") or "")
            owner = owners_map.get(uid, {})
            has_coords = isinstance(d.get("latitude"), (int, float)) and isinstance(
                d.get("longitude"), (int, float)
            )
            items.append(
                AdminContactItem(
                    id=str(d["_id"]),
                    user_id=uid,
                    owner_name=owner.get("name", ""),
                    owner_email=owner.get("email", ""),
                    full_name=str(d.get("full_name") or ""),
                    company=str(d.get("company") or ""),
                    phone_numbers=list(d.get("phone_numbers") or []),
                    email=str(d.get("email") or ""),
                    area=str(d.get("area") or ""),
                    plot_no=str(d.get("plot_no") or ""),
                    is_scanned_card=bool(d.get("is_scanned_card", False)),
                    has_coordinates=has_coords,
                    map_url=str(d.get("map_url") or ""),
                    created_at=d["created_at"],
                )
            )
        return AdminContactsResponse(
            items=items,
            total_count=total,
            scanned_count=scanned_count,
            manual_count=max(0, total_all - scanned_count),
            geocoded_count=geocoded_count,
        )

    async def delete_contact(self, contact_id: str, admin: UserResponse) -> None:
        oid = self._oid(contact_id, "contact ID")
        doc = await self.contacts.find_one_and_delete({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Contact not found.",
            )
        await log_activity(
            self.db,
            action="ADMIN_CONTACT_DELETED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Deleted contact {doc.get('full_name') or contact_id}.",
            metadata={"contact_id": contact_id},
        )

    async def list_categories(self) -> AdminCategoriesResponse:
        docs = (
            await self.categories.find({})
            .sort([("sort_order", ASCENDING), ("name", ASCENDING)])
            .to_list(length=200)
        )
        return AdminCategoriesResponse(
            items=[
                AdminCategoryItem(
                    slug=str(d.get("slug") or ""),
                    name=str(d.get("name") or ""),
                    keywords=list(d.get("keywords") or []),
                    sort_order=int(d.get("sort_order") or 0),
                    is_enabled=bool(d.get("is_active", True)),
                )
                for d in docs
            ]
        )

    async def create_category(
        self, payload: AdminCategoryCreateRequest, admin: UserResponse
    ) -> AdminCategoryItem:
        slug = _slugify(payload.name)
        existing = await self.categories.find_one({"slug": slug})
        if existing is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="A category with this name already exists.",
            )
        keywords = [k.strip().lower() for k in payload.keywords if k.strip()]
        doc = {
            "slug": slug,
            "name": payload.name.strip(),
            "keywords": keywords,
            "sort_order": int(payload.sort_order),
            "is_active": bool(payload.is_enabled),
        }
        await self.categories.insert_one(doc)
        await log_activity(
            self.db,
            action="ADMIN_CATEGORY_CREATED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Created business category '{doc['name']}'.",
        )
        return AdminCategoryItem(
            slug=slug,
            name=doc["name"],
            keywords=keywords,
            sort_order=doc["sort_order"],
            is_enabled=doc["is_active"],
        )

    async def update_category(
        self, slug: str, payload: AdminCategoryUpdateRequest, admin: UserResponse
    ) -> AdminCategoryItem:
        updates: Dict[str, Any] = {}
        if payload.name is not None:
            updates["name"] = payload.name.strip()
        if payload.keywords is not None:
            updates["keywords"] = [k.strip().lower() for k in payload.keywords if k.strip()]
        if payload.sort_order is not None:
            updates["sort_order"] = int(payload.sort_order)
        if payload.is_enabled is not None:
            updates["is_active"] = bool(payload.is_enabled)
        if not updates:
            doc = await self.categories.find_one({"slug": slug})
        else:
            doc = await self.categories.find_one_and_update(
                {"slug": slug},
                {"$set": updates},
                return_document=ReturnDocument.AFTER,
            )
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Category not found.",
            )
        await log_activity(
            self.db,
            action="ADMIN_CATEGORY_UPDATED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Updated business category '{doc.get('name')}'.",
        )
        return AdminCategoryItem(
            slug=str(doc["slug"]),
            name=str(doc["name"]),
            keywords=list(doc.get("keywords") or []),
            sort_order=int(doc.get("sort_order") or 0),
            is_enabled=bool(doc.get("is_active", True)),
        )

    async def delete_category(self, slug: str, admin: UserResponse) -> None:
        doc = await self.categories.find_one_and_delete({"slug": slug})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Category not found.",
            )
        await log_activity(
            self.db,
            action="ADMIN_CATEGORY_DELETED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Deleted business category '{doc.get('name')}'.",
        )

    async def get_connections_monitor(self) -> AdminConnectionsMonitorResponse:
        total_connections = await self.connections.count_documents({})
        pending = await self.connection_requests.count_documents({"status": "PENDING"})
        accepted = await self.connection_requests.count_documents({"status": "ACCEPTED"})
        rejected = await self.connection_requests.count_documents({"status": "REJECTED"})
        cancelled = await self.connection_requests.count_documents({"status": "CANCELLED"})

        req_docs = (
            await self.connection_requests.find({})
            .sort("created_at", DESCENDING)
            .limit(20)
            .to_list(length=20)
        )
        recent_requests: List[Dict[str, Any]] = []
        for d in req_docs:
            recent_requests.append(
                {
                    "id": str(d["_id"]),
                    "sender_id": str(d.get("sender_id") or ""),
                    "receiver_id": str(d.get("receiver_id") or ""),
                    "status": str(d.get("status") or ""),
                    "created_at": d["created_at"].isoformat()
                    if isinstance(d.get("created_at"), datetime)
                    else str(d.get("created_at") or ""),
                }
            )
        top_searches = await self._top_searches(limit=10)
        return AdminConnectionsMonitorResponse(
            total_connections=total_connections,
            pending_requests=pending,
            accepted_requests=accepted,
            rejected_requests=rejected,
            cancelled_requests=cancelled,
            recent_requests=recent_requests,
            top_searches=top_searches,
        )

    async def list_media(
        self,
        *,
        q: str = "",
        media_type: str = "",
        visibility: str = "",
        limit: int = 100,
    ) -> AdminMediaResponse:
        query: Dict[str, Any] = {}
        clean_q = (q or "").strip()
        if clean_q:
            regex = {"$regex": re.escape(clean_q), "$options": "i"}
            query["$or"] = [{"title": regex}, {"filename": regex}]
        if media_type.strip() and media_type.strip().lower() != "all":
            query["media_type"] = media_type.strip().lower()
        if visibility.strip() and visibility.strip().lower() != "all":
            query["visibility"] = visibility.strip().lower()

        docs = (
            await self.company_media.find(query)
            .sort("created_at", DESCENDING)
            .limit(min(max(1, limit), 200))
            .to_list(length=200)
        )
        all_docs = await self.company_media.find(
            {}, {"media_type": 1, "file_size": 1}
        ).to_list(length=2000)
        counts = Counter(str(d.get("media_type") or "other") for d in all_docs)
        total_bytes = sum(int(d.get("file_size") or 0) for d in all_docs)

        owner_oids = []
        for d in docs:
            try:
                owner_oids.append(ObjectId(str(d.get("owner_user_id") or "")))
            except Exception:
                continue
        owners_map: Dict[str, Dict[str, str]] = {}
        if owner_oids:
            async for u in self.users.find(
                {"_id": {"$in": owner_oids}}, {"full_name": 1, "email": 1}
            ):
                owners_map[str(u["_id"])] = {
                    "name": str(u.get("full_name") or ""),
                    "email": str(u.get("email") or ""),
                }

        items: List[AdminMediaItem] = []
        for d in docs:
            mid = str(d["_id"])
            oid_str = str(d.get("owner_user_id") or "")
            owner = owners_map.get(oid_str, {})
            items.append(
                AdminMediaItem(
                    id=mid,
                    owner_user_id=oid_str,
                    owner_name=owner.get("name", ""),
                    owner_email=owner.get("email", ""),
                    title=str(d.get("title") or d.get("filename") or "File"),
                    media_type=str(d.get("media_type") or "other"),
                    filename=str(d.get("filename") or "file"),
                    content_type=str(d.get("content_type") or "application/octet-stream"),
                    file_size=int(d.get("file_size") or 0),
                    visibility=str(d.get("visibility") or "network"),
                    download_path=f"/media/{mid}/file",
                    created_at=d["created_at"],
                )
            )
        return AdminMediaResponse(
            items=items,
            total_count=len(all_docs),
            total_bytes=total_bytes,
            counts_by_type={
                "document": counts.get("document", 0),
                "image": counts.get("image", 0),
                "video": counts.get("video", 0),
                "other": counts.get("other", 0),
            },
        )

    async def delete_media(self, media_id: str, admin: UserResponse) -> None:
        oid = self._oid(media_id, "media ID")
        doc = await self.company_media.find_one_and_delete({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Media item not found.",
            )
        gridfs_id = doc.get("gridfs_id")
        if gridfs_id:
            try:
                await self.bucket.delete(ObjectId(str(gridfs_id)))
            except Exception:
                pass
        await log_activity(
            self.db,
            action="ADMIN_MEDIA_DELETED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Deleted media '{doc.get('title') or doc.get('filename')}' ({media_id}).",
            metadata={"media_id": media_id},
        )

    async def broadcast_notification(
        self, payload: AdminBroadcastRequest, admin: UserResponse
    ) -> AdminBroadcastResponse:
        query: Dict[str, Any] = {"is_active": True, "role": {"$ne": ROLE_ADMIN}}
        if payload.audience == "business_owner":
            query["user_type"] = "business_owner"
        elif payload.audience == "explorer":
            query["user_type"] = "explorer"
        elif payload.audience == "user":
            if not payload.target_user_id or not payload.target_user_id.strip():
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="target_user_id is required when audience is 'user'.",
                )
            oid = self._oid(payload.target_user_id, "user ID")
            query = {"_id": oid}

        recipients = await self.users.find(query, {"_id": 1}).to_list(length=5000)
        recipient_ids = [str(r["_id"]) for r in recipients]
        broadcast_id = uuid.uuid4().hex[:12]

        sent_count = 0
        for rid in recipient_ids:
            ndoc = new_notification_document(
                recipient_id=rid,
                sender_id=admin.id,
                sender_name="AIx Connect Admin",
                sender_username="admin",
                notif_type=NOTIFICATION_TYPE_ADMIN_BROADCAST,
                title=payload.title.strip(),
                message_preview=payload.body.strip(),
                dedupe_key=f"broadcast:{broadcast_id}:{rid}",
            )
            await self.notifications.insert_one(ndoc)
            sent_count += 1

        if recipient_ids:
            await realtime_hub.emit_to_users(
                recipient_ids,
                "notification.created",
                {
                    "type": NOTIFICATION_TYPE_ADMIN_BROADCAST,
                    "title": payload.title.strip(),
                    "message_preview": payload.body.strip(),
                    "sender_name": "AIx Connect Admin",
                },
            )

        await log_activity(
            self.db,
            action="ADMIN_BROADCAST_SENT",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Sent broadcast '{payload.title.strip()}' to {sent_count} user(s) ({payload.audience}).",
            metadata={"audience": payload.audience, "sent_count": sent_count},
        )
        return AdminBroadcastResponse(
            sent_count=sent_count,
            audience=payload.audience,
            message=f"Notification sent to {sent_count} user(s).",
        )

    async def get_messages_stats(self) -> AdminMessagesStatsResponse:
        now = datetime.now(timezone.utc)
        day_ago = now - timedelta(days=1)
        week_ago = now - timedelta(days=7)

        total_conversations = await self.conversations.count_documents({})
        total_messages = await self.messages.count_documents({})
        messages_24h = await self.messages.count_documents({"created_at": {"$gte": day_ago}})
        messages_7d = await self.messages.count_documents({"created_at": {"$gte": week_ago}})
        active_senders = await self.messages.distinct(
            "sender_id", {"created_at": {"$gte": week_ago}}
        )
        return AdminMessagesStatsResponse(
            total_conversations=total_conversations,
            total_messages=total_messages,
            messages_last_24h=messages_24h,
            messages_last_7d=messages_7d,
            active_participants_7d=len(active_senders),
        )

    async def get_system_health(self) -> AdminSystemHealthResponse:
        settings = get_settings()
        await self.db.client.admin.command("ping")
        col_names = [
            "users",
            "contacts",
            "connections",
            "connection_requests",
            "conversations",
            "messages",
            "notifications",
            "company_media",
            "business_categories",
            "network_discoveries",
            "activity_logs",
            "user_leadfinder_configs",
            "leadfinder_leads_cache",
            "leadfinder_sync_logs",
        ]
        counts: Dict[str, int] = {}
        for name in col_names:
            counts[name] = await self.db[name].count_documents({})
        active_lf_users = await self.db["user_leadfinder_configs"].count_documents(
            {"is_enabled": True, "api_key_encrypted": {"$gt": ""}}
        )
        return AdminSystemHealthResponse(
            database_status="connected",
            environment=settings.ENVIRONMENT,
            app_version=settings.APP_VERSION,
            collection_counts=counts,
            services={
                "ai_configured": bool((settings.GEMINI_API_KEY or "").strip()),
                "leadfinder_configured": active_lf_users > 0,
                "nominatim_enabled": True,
                "arcgis_geocoder_enabled": bool(settings.ARCGIS_GEOCODER_ENABLED),
                "photon_geocoder_enabled": bool(settings.PHOTON_GEOCODER_ENABLED),
                "playwright_location_enabled": bool(settings.PLAYWRIGHT_LOCATION_ENABLED),
                "gridfs_media_enabled": True,
                "realtime_ws_enabled": True,
            },
        )

    async def change_password(
        self, payload: AdminChangePasswordRequest, admin: UserResponse
    ) -> None:
        oid = self._oid(admin.id, "user ID")
        doc = await self.users.find_one({"_id": oid})
        if doc is None or not verify_password(
            payload.current_password, doc.get("password_hash", "")
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Current password is incorrect.",
            )
        await self.users.update_one(
            {"_id": oid},
            {
                "$set": {
                    "password_hash": hash_password(payload.new_password),
                    "updated_at": datetime.now(timezone.utc),
                },
                "$inc": {"token_version": 1},
            },
        )
        await log_activity(
            self.db,
            action="ADMIN_PASSWORD_CHANGED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail="Admin updated account password.",
        )
