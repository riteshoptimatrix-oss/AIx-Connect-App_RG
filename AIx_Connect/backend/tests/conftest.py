import os
from typing import AsyncIterator

import pytest
import pytest_asyncio
from asgi_lifespan import LifespanManager
from httpx import ASGITransport, AsyncClient

os.environ.setdefault("MONGODB_URL", "mongodb://localhost:27017")
os.environ["MONGODB_DB_NAME"] = "aix_connect_test"
os.environ.setdefault(
    "JWT_SECRET_KEY",
    "test_only_secret_key_for_pytest_suite_32bytes_minimum",
)
os.environ.setdefault("JWT_ALGORITHM", "HS256")
os.environ.setdefault("ACCESS_TOKEN_EXPIRE_MINUTES", "60")
os.environ.setdefault("PLAYWRIGHT_LOCATION_ENABLED", "false")

from app.core.config import get_settings  # noqa: E402
from app.core.rate_limit import auth_rate_limiter  # noqa: E402
from app.database.mongodb import mongodb  # noqa: E402
from app.main import create_app  # noqa: E402


@pytest_asyncio.fixture
async def client() -> AsyncIterator[AsyncClient]:
    """Provide an AsyncClient wired to the FastAPI app and a clean test MongoDB."""
    get_settings.cache_clear()
    auth_rate_limiter.reset()
    app = create_app()
    async with LifespanManager(app) as manager:
        db = mongodb.get_database()
        for col_name in (
            "users",
            "revoked_tokens",
            "contacts",
            "connection_requests",
            "connections",
            "conversations",
            "messages",
            "notifications",
            "company_media",
            "company_media_files.files",
            "company_media_files.chunks",
            "network_discoveries",
            "activity_logs",
            "integration_configs",
            "user_leadfinder_configs",
            "user_easyadserver_configs",
            "easyadserver_sync_logs",
            "leadfinder_leads_cache",
            "leadfinder_sync_logs",
            "leadfinder_enrichment_jobs",
            "geocode_cache",
        ):
            await db[col_name].delete_many({})
        transport = ASGITransport(app=manager.app)
        async with AsyncClient(transport=transport, base_url="http://test") as ac:
            yield ac
        for col_name in (
            "users",
            "revoked_tokens",
            "contacts",
            "connection_requests",
            "connections",
            "conversations",
            "messages",
            "notifications",
            "company_media",
            "company_media_files.files",
            "company_media_files.chunks",
            "network_discoveries",
            "activity_logs",
            "integration_configs",
            "user_leadfinder_configs",
            "user_easyadserver_configs",
            "easyadserver_sync_logs",
            "leadfinder_leads_cache",
            "leadfinder_sync_logs",
            "leadfinder_enrichment_jobs",
            "geocode_cache",
        ):
            await db[col_name].delete_many({})
