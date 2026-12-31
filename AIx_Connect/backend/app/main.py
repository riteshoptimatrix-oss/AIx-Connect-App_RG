import asyncio
from contextlib import asynccontextmanager
import logging
from typing import AsyncIterator

from fastapi import FastAPI, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse

from app.api.v1.router import api_router
from app.core.config import get_settings
from app.core.security_middleware import (
    RequestSizeLimitMiddleware,
    SecurityHeadersMiddleware,
)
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
        from app.services.leadfinder_service import cancel_leadfinder_enrichment_tasks
        from app.services.scan_card_service import cancel_background_enrichment_tasks

        await cancel_leadfinder_enrichment_tasks()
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
    is_prod = settings.ENVIRONMENT.strip().lower() == "production"

    if is_prod and not (settings.INTEGRATION_ENCRYPTION_KEY or "").strip():
        logger.warning(
            "INTEGRATION_ENCRYPTION_KEY is not set in production; "
            "falling back to derived key from JWT_SECRET_KEY."
        )

    app = FastAPI(
        title=settings.APP_NAME,
        version=settings.APP_VERSION,
        debug=False if is_prod else settings.DEBUG,
        docs_url=None if is_prod else "/docs",
        redoc_url=None if is_prod else "/redoc",
        openapi_url=None if is_prod else "/openapi.json",
        lifespan=lifespan,
    )

    allow_origin_regex = (
        r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$"
        if settings.ENVIRONMENT.lower() == "development"
        else None
    )

    app.add_middleware(SecurityHeadersMiddleware)
    app.add_middleware(
        RequestSizeLimitMiddleware,
        max_body_bytes=settings.MAX_REQUEST_BODY_BYTES,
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

    @app.get("/lead/{share_token}", response_class=HTMLResponse, tags=["Shared QR Leads"])
    async def public_shared_lead_page(share_token: str) -> HTMLResponse:
        from app.api.v1.shared_leads import render_shared_lead_html

        db = mongodb.get_database()
        doc = await db["contacts"].find_one({"share_token": share_token.strip()})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Shared lead not found.",
            )
        return render_shared_lead_html(doc)

    app.include_router(api_router, prefix="/api/v1")
    return app


app = create_app()


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("app.main:app", host="0.0.0.0", port=get_settings().PORT)
