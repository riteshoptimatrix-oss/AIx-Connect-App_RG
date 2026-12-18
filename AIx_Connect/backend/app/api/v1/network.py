from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, Query, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import UserResponse
from app.services.network_directory_service import (
    AskNetworkResponse,
    NetworkDirectoryService,
)

router = APIRouter(prefix="/network", tags=["Ask My Network"])


def _service(db: AsyncIOMotorDatabase) -> NetworkDirectoryService:
    return NetworkDirectoryService(db)


@router.get(
    "/ask",
    response_model=AskNetworkResponse,
    status_code=status.HTTP_200_OK,
    summary="Smart business directory search across accepted Business Owner connections and saved contacts",
)
async def ask_my_network(
    q: str = Query(..., min_length=1, max_length=200),
    by: str = Query(default="all", max_length=40),
    limit: int = Query(default=30, ge=1, le=100),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AskNetworkResponse:
    current_user, _ = session
    return await _service(db).ask_my_network(
        current_user=current_user,
        query=q,
        filter_by=by,
        limit=limit,
    )


@router.get(
    "/search",
    response_model=AskNetworkResponse,
    status_code=status.HTTP_200_OK,
    summary="Compatibility smart network search endpoint gated on Business Owner completion",
)
async def search_my_network(
    q: str = Query(..., min_length=1, max_length=200),
    by: str = Query(default="all", max_length=40),
    limit: int = Query(default=30, ge=1, le=100),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AskNetworkResponse:
    current_user, _ = session
    return await _service(db).ask_my_network(
        current_user=current_user,
        query=q,
        filter_by=by,
        limit=limit,
    )
