import asyncio
from contextlib import asynccontextmanager
import logging
from typing import AsyncIterator

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1.router import api_router
from app.core.config import get_settings
from app.database.mongodb import mongodb

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(name)s | %(message)s",
)
logger = logging.getLogger("aix_connect")


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncIterator[None]:
    """Initialize and tear down application resources."""
    logger.info("Connecting to MongoDB...")
    await mongodb.connect()
    logger.info("MongoDB connected and indexes verified.")
    asyncio.create_task(asyncio.to_thread(_warm_ocr_engine))
    try:
        yield
    finally:
        from app.services.scan_card_service import cancel_background_enrichment_tasks

        await cancel_background_enrichment_tasks()
        logger.info("Closing MongoDB connection...")
        await mongodb.disconnect()


def _warm_ocr_engine() -> None:
    """Pre-initialize RapidOCR in background so first card scan is fast."""
    try:
        from app.services.ocr_service import _get_ocr_engine

        _get_ocr_engine()
        logger.info("RapidOCR engine pre-warmed.")
    except Exception as exc:
        logger.warning("RapidOCR pre-warm skipped: %s", exc)


def create_app() -> FastAPI:
    """Create and configure the FastAPI application."""
    settings = get_settings()

    app = FastAPI(
        title=settings.APP_NAME,
        version=settings.APP_VERSION,
        debug=settings.DEBUG,
        lifespan=lifespan,
    )

    allow_origin_regex = (
        r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$"
        if settings.ENVIRONMENT.lower() == "development"
        else None
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins_list,
        allow_origin_regex=allow_origin_regex,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "Accept"],
    )

    @app.get("/health", tags=["Health"])
    async def health_check() -> dict[str, str]:
        db = mongodb.get_database()
        await db.client.admin.command("ping")
        return {"status": "ok", "database": "connected"}

    app.include_router(api_router, prefix="/api/v1")
    return app


app = create_app()
