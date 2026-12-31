from typing import Optional

import certifi
from motor.motor_asyncio import AsyncIOMotorClient, AsyncIOMotorDatabase
from pymongo import ASCENDING, DESCENDING

from app.core.config import get_settings
from app.core.security import hash_password
from app.models.business_categories import ensure_business_categories_seeded
from app.models.user import (
    ROLE_ADMIN,
    generate_username_candidate,
    new_user_document,
    normalize_username,
)


class MongoDBManager:
    """Manages the asynchronous Motor MongoDB client and database lifecycle."""

    def __init__(self) -> None:
        self.client: Optional[AsyncIOMotorClient] = None
        self.db: Optional[AsyncIOMotorDatabase] = None

    async def connect(self) -> None:
        """Connect to MongoDB, verify connectivity, and ensure required indexes."""
        settings = get_settings()
        client_kwargs: dict = {
            "serverSelectionTimeoutMS": 10000,
            "maxPoolSize": 50,
            "minPoolSize": 5,
        }
        if settings.MONGODB_URL.startswith("mongodb+srv://"):
            client_kwargs["tlsCAFile"] = certifi.where()
        self.client = AsyncIOMotorClient(
            settings.MONGODB_URL,
            **client_kwargs,
        )
        self.db = self.client[settings.MONGODB_DB_NAME]
        await self.client.admin.command("ping")
        await self._ensure_indexes()

    async def _ensure_indexes(self) -> None:
        if self.db is None:
            return
        users = self.db["users"]
        await users.create_index([("email", ASCENDING)], unique=True, name="uq_users_email")
        await users.create_index(
            [("username", ASCENDING)],
            unique=True,
            sparse=True,
            name="uq_users_username",
        )
        await users.create_index([("full_name", ASCENDING)], name="idx_users_full_name")
        await users.create_index([("user_type", ASCENDING)], name="idx_users_user_type")
        await users.create_index(
            [("user_type", ASCENDING), ("business_profile_completed", ASCENDING)],
            name="idx_users_business_ready",
        )
        await users.create_index(
            [("business_profile.business_categories", ASCENDING)],
            name="idx_users_business_cats",
        )
        await ensure_business_categories_seeded(self.db)

        revoked_tokens = self.db["revoked_tokens"]
        await revoked_tokens.create_index(
            [("jti", ASCENDING)], unique=True, name="uq_revoked_jti"
        )
        await revoked_tokens.create_index(
            [("expires_at", ASCENDING)],
            expireAfterSeconds=0,
            name="ttl_revoked_expires_at",
        )

        contacts = self.db["contacts"]
        await contacts.create_index(
            [("user_id", ASCENDING), ("created_at", ASCENDING)],
            name="idx_contacts_user_created",
        )
        await contacts.create_index(
            [("user_id", ASCENDING), ("client_request_id", ASCENDING)],
            unique=True,
            sparse=True,
            name="uq_contacts_user_client_req",
        )
        await contacts.create_index(
            [("user_id", ASCENDING), ("area", ASCENDING)],
            name="idx_contacts_user_area",
        )
        await contacts.create_index(
            [("user_id", ASCENDING), ("plot_no", ASCENDING)],
            name="idx_contacts_user_plot",
        )
        await contacts.create_index(
            [("share_token", ASCENDING)],
            unique=True,
            sparse=True,
            name="uq_contacts_share_token",
        )
        await contacts.create_index(
            [("user_id", ASCENDING), ("lead_source", ASCENDING)],
            name="idx_contacts_user_lead_source",
        )
        await contacts.create_index(
            [("user_id", ASCENDING), ("external_lead_id", ASCENDING)],
            unique=True,
            partialFilterExpression={"external_lead_id": {"$gt": ""}},
            name="uq_contacts_user_external_lead",
        )

        integration_configs = self.db["integration_configs"]
        await integration_configs.create_index(
            [("provider", ASCENDING)],
            unique=True,
            name="uq_integration_configs_provider",
        )

        user_leadfinder_configs = self.db["user_leadfinder_configs"]
        await user_leadfinder_configs.create_index(
            [("user_id", ASCENDING)],
            unique=True,
            name="uq_user_leadfinder_user_id",
        )
        await user_leadfinder_configs.create_index(
            [("user_email", ASCENDING)],
            name="idx_user_leadfinder_user_email",
        )

        user_easyadserver_configs = self.db["user_easyadserver_configs"]
        await user_easyadserver_configs.create_index(
            [("user_id", ASCENDING)],
            unique=True,
            name="uq_user_easyadserver_user_id",
        )
        await user_easyadserver_configs.create_index(
            [("user_email", ASCENDING)],
            name="idx_user_easyadserver_user_email",
        )

        easyadserver_logs = self.db["easyadserver_sync_logs"]
        await easyadserver_logs.create_index(
            [("created_at", DESCENDING)],
            name="idx_easyadserver_logs_created",
        )

        leadfinder_cache = self.db["leadfinder_leads_cache"]
        await leadfinder_cache.create_index(
            [("external_lead_id", ASCENDING)],
            unique=True,
            name="uq_leadfinder_cache_ext_id",
        )
        await leadfinder_cache.create_index(
            [("source_user_id", ASCENDING)],
            name="idx_leadfinder_cache_source_user",
        )

        leadfinder_logs = self.db["leadfinder_sync_logs"]
        await leadfinder_logs.create_index(
            [("created_at", DESCENDING)],
            name="idx_leadfinder_logs_created",
        )
        await leadfinder_logs.create_index(
            [("triggered_by_user_id", ASCENDING), ("created_at", DESCENDING)],
            name="idx_leadfinder_logs_user_created",
        )

        geocode_cache = self.db["geocode_cache"]
        await geocode_cache.create_index(
            [("address_key", ASCENDING)],
            unique=True,
            name="uq_geocode_cache_address_key",
        )
        from app.services.location_migration import migrate_contacts_schema

        await migrate_contacts_schema(self.db)
        await self._backfill_user_usernames()

        connection_requests = self.db["connection_requests"]
        await connection_requests.create_index(
            [("sender_id", ASCENDING), ("receiver_id", ASCENDING)],
            unique=True,
            partialFilterExpression={"status": "PENDING"},
            name="uq_conn_req_pending_pair",
        )
        await connection_requests.create_index(
            [("receiver_id", ASCENDING), ("status", ASCENDING), ("created_at", DESCENDING)],
            name="idx_conn_req_receiver",
        )
        await connection_requests.create_index(
            [("sender_id", ASCENDING), ("status", ASCENDING), ("created_at", DESCENDING)],
            name="idx_conn_req_sender",
        )

        connections = self.db["connections"]
        await connections.create_index(
            [("user_one_id", ASCENDING), ("user_two_id", ASCENDING)],
            unique=True,
            name="uq_connections_pair",
        )
        await connections.create_index([("user_one_id", ASCENDING)], name="idx_connections_user_one")
        await connections.create_index([("user_two_id", ASCENDING)], name="idx_connections_user_two")

        conversations = self.db["conversations"]
        await conversations.create_index(
            [("participant_one_id", ASCENDING), ("participant_two_id", ASCENDING)],
            unique=True,
            name="uq_conversations_pair",
        )
        await conversations.create_index(
            [("participants", ASCENDING), ("updated_at", DESCENDING)],
            name="idx_conversations_participants",
        )

        messages = self.db["messages"]
        await messages.create_index(
            [("conversation_id", ASCENDING), ("created_at", ASCENDING)],
            name="idx_messages_conv_created",
        )
        await messages.create_index(
            [("receiver_id", ASCENDING), ("read_at", ASCENDING)],
            name="idx_messages_receiver_read",
        )

        notifications = self.db["notifications"]
        await notifications.create_index(
            [("recipient_id", ASCENDING), ("created_at", DESCENDING)],
            name="idx_notifications_recipient_created",
        )
        await notifications.create_index(
            [("recipient_id", ASCENDING), ("is_read", ASCENDING)],
            name="idx_notifications_recipient_read",
        )
        await notifications.create_index(
            [("recipient_id", ASCENDING), ("dedupe_key", ASCENDING)],
            unique=True,
            name="uq_notifications_recipient_dedupe",
        )

        company_media = self.db["company_media"]
        await company_media.create_index(
            [("owner_user_id", ASCENDING), ("created_at", DESCENDING)],
            name="idx_company_media_owner_created",
        )
        await company_media.create_index(
            [("owner_user_id", ASCENDING), ("contact_id", ASCENDING)],
            name="idx_company_media_owner_contact",
        )

        network_discoveries = self.db["network_discoveries"]
        await network_discoveries.create_index(
            [("user_id", ASCENDING), ("target_id", ASCENDING)],
            unique=True,
            name="uq_network_discoveries_user_target",
        )

        await users.create_index([("role", ASCENDING)], name="idx_users_role")

        activity_logs = self.db["activity_logs"]
        await activity_logs.create_index(
            [("created_at", DESCENDING)],
            name="idx_activity_logs_created",
        )
        await activity_logs.create_index(
            [("user_id", ASCENDING), ("created_at", DESCENDING)],
            name="idx_activity_logs_user_created",
        )
        await activity_logs.create_index(
            [("action", ASCENDING), ("created_at", DESCENDING)],
            name="idx_activity_logs_action_created",
        )
        await activity_logs.create_index(
            [("module", ASCENDING), ("created_at", DESCENDING)],
            name="idx_activity_logs_module_created",
        )

        events = self.db["events"]
        await events.create_index(
            [("creator_id", ASCENDING), ("created_at", DESCENDING)],
            name="idx_events_creator_created",
        )
        await events.create_index(
            [("status", ASCENDING), ("published_at", DESCENDING)],
            name="idx_events_status_published",
        )
        await events.create_index(
            [("visibility", ASCENDING), ("status", ASCENDING)],
            name="idx_events_visibility_status",
        )

        meetings = self.db["meetings"]
        await meetings.create_index(
            [("host_id", ASCENDING), ("scheduled_at", ASCENDING)],
            name="idx_meetings_host_scheduled",
        )
        await meetings.create_index(
            [("status", ASCENDING), ("scheduled_at", ASCENDING)],
            name="idx_meetings_status_scheduled",
        )

        meeting_invitations = self.db["meeting_invitations"]
        await meeting_invitations.create_index(
            [("meeting_id", ASCENDING), ("user_id", ASCENDING)],
            unique=True,
            name="uq_meeting_invitations_meeting_user",
        )
        await meeting_invitations.create_index(
            [("user_id", ASCENDING), ("status", ASCENDING), ("created_at", DESCENDING)],
            name="idx_meeting_invitations_user_status",
        )
        await meeting_invitations.create_index(
            [("meeting_id", ASCENDING), ("status", ASCENDING)],
            name="idx_meeting_invitations_meeting_status",
        )

        await self._ensure_admin_user()

    async def _ensure_admin_user(self) -> None:
        if self.db is None:
            return
        settings = get_settings()
        admin_email = (settings.ADMIN_EMAIL or "").strip().lower()
        admin_password = settings.ADMIN_PASSWORD or ""
        if not admin_email or not admin_password:
            return
        users = self.db["users"]
        existing = await users.find_one({"email": admin_email})
        if existing is None:
            doc = new_user_document(
                full_name=settings.ADMIN_FULL_NAME or "AIx Connect Admin",
                email=admin_email,
                password_hash=hash_password(admin_password),
                username="admin",
                headline="Platform Administrator",
                company="AIx Connect",
                role=ROLE_ADMIN,
            )
            # Ensure unique username if "admin" is already taken by another user
            if await users.find_one({"username": doc["username"]}, {"_id": 1}) is not None:
                doc["username"] = await self._generate_unique_admin_username()
            await users.insert_one(doc)
        else:
            updates: dict = {}
            if existing.get("role") != ROLE_ADMIN:
                updates["role"] = ROLE_ADMIN
            if not existing.get("is_active", True):
                updates["is_active"] = True
            if updates:
                await users.update_one({"_id": existing["_id"]}, {"$set": updates})

    async def _generate_unique_admin_username(self) -> str:
        assert self.db is not None
        users = self.db["users"]
        suffix = 1
        while True:
            candidate = f"admin_{suffix}"
            if await users.find_one({"username": candidate}, {"_id": 1}) is None:
                return candidate
            suffix += 1

    async def _backfill_user_usernames(self) -> None:
        if self.db is None:
            return
        users = self.db["users"]
        cursor = users.find({"$or": [{"username": {"$exists": False}}, {"username": ""}]})
        async for doc in cursor:
            base = generate_username_candidate(
                str(doc.get("full_name") or ""),
                str(doc.get("email") or ""),
            )
            clean_base = normalize_username(base) or "user"
            candidate = clean_base
            suffix = 1
            while (
                await users.find_one(
                    {"username": candidate, "_id": {"$ne": doc["_id"]}},
                    {"_id": 1},
                )
                is not None
            ):
                suffix += 1
                candidate = f"{clean_base[:28]}_{suffix}"
            await users.update_one(
                {"_id": doc["_id"]},
                {"$set": {"username": candidate}},
            )

    async def disconnect(self) -> None:
        """Close the MongoDB client connection."""
        if self.client is not None:
            self.client.close()
            self.client = None
            self.db = None

    def get_database(self) -> AsyncIOMotorDatabase:
        """Return the active database instance."""
        if self.db is None:
            raise RuntimeError("Database connection is not initialized.")
        return self.db


mongodb = MongoDBManager()


async def get_database() -> AsyncIOMotorDatabase:
    """FastAPI dependency returning the active MongoDB database."""
    return mongodb.get_database()
