from typing import Optional

import certifi
from motor.motor_asyncio import AsyncIOMotorClient, AsyncIOMotorDatabase
from pymongo import ASCENDING

from app.core.config import get_settings


class MongoDBManager:
    """Manages the asynchronous Motor MongoDB client and database lifecycle."""

    def __init__(self) -> None:
        self.client: Optional[AsyncIOMotorClient] = None
        self.db: Optional[AsyncIOMotorDatabase] = None

    async def connect(self) -> None:
        """Connect to MongoDB, verify connectivity, and ensure required indexes."""
        settings = get_settings()
        client_kwargs: dict = {"serverSelectionTimeoutMS": 10000}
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
        from app.services.location_migration import migrate_contacts_schema

        await migrate_contacts_schema(self.db)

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
