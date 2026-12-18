from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, Query, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import MessageResponse, UserResponse
from app.schemas.connection import (
    ConnectionRequestActionResponse,
    ConnectionRequestCreate,
    ConnectionRequestListResponse,
    ConnectionsListResponse,
    ConnectionsSummaryResponse,
    DiscoverUsersResponse,
)
from app.services.connections_service import ConnectionsService

router = APIRouter(prefix="/connections", tags=["Connections"])


def _service(db: AsyncIOMotorDatabase) -> ConnectionsService:
    return ConnectionsService(db)


@router.get(
    "/discover",
    response_model=DiscoverUsersResponse,
    status_code=status.HTTP_200_OK,
    summary="Search and discover other registered users with relationship status",
)
async def discover_users(
    q: str = Query(default="", max_length=100),
    limit: int = Query(default=20, ge=1, le=50),
    offset: int = Query(default=0, ge=0),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> DiscoverUsersResponse:
    current_user, _ = session
    return await _service(db).discover_users(
        current_user_id=current_user.id,
        q=q,
        limit=limit,
        offset=offset,
    )


@router.get(
    "/summary",
    response_model=ConnectionsSummaryResponse,
    status_code=status.HTTP_200_OK,
    summary="Return counts of accepted connections and pending requests",
)
async def get_connections_summary(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionsSummaryResponse:
    current_user, _ = session
    return await _service(db).get_summary(current_user.id)


@router.get(
    "",
    response_model=ConnectionsListResponse,
    status_code=status.HTTP_200_OK,
    summary="List all accepted mutual connections for the current user",
)
async def list_my_connections(
    q: str = Query(default="", max_length=100),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionsListResponse:
    current_user, _ = session
    return await _service(db).list_connections(
        current_user_id=current_user.id,
        q=q,
        limit=limit,
        offset=offset,
    )


@router.post(
    "/requests",
    response_model=ConnectionRequestActionResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Send a connection request (or accept an incoming reverse pending request)",
)
async def send_connection_request(
    payload: ConnectionRequestCreate,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionRequestActionResponse:
    current_user, _ = session
    return await _service(db).send_connection_request(
        sender_id=current_user.id,
        receiver_id=payload.receiver_id,
    )


@router.get(
    "/requests/received",
    response_model=ConnectionRequestListResponse,
    status_code=status.HTTP_200_OK,
    summary="List pending connection requests received by the current user",
)
async def list_received_requests(
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionRequestListResponse:
    current_user, _ = session
    return await _service(db).list_received_requests(
        current_user_id=current_user.id,
        limit=limit,
        offset=offset,
    )


@router.get(
    "/requests/sent",
    response_model=ConnectionRequestListResponse,
    status_code=status.HTTP_200_OK,
    summary="List pending connection requests sent by the current user",
)
async def list_sent_requests(
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionRequestListResponse:
    current_user, _ = session
    return await _service(db).list_sent_requests(
        current_user_id=current_user.id,
        limit=limit,
        offset=offset,
    )


@router.post(
    "/requests/{request_id}/accept",
    response_model=ConnectionRequestActionResponse,
    status_code=status.HTTP_200_OK,
    summary="Accept a pending connection request received by the current user",
)
async def accept_connection_request(
    request_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionRequestActionResponse:
    current_user, _ = session
    return await _service(db).accept_request(
        request_id=request_id,
        current_user_id=current_user.id,
    )


@router.post(
    "/requests/{request_id}/reject",
    response_model=ConnectionRequestActionResponse,
    status_code=status.HTTP_200_OK,
    summary="Reject a pending connection request received by the current user",
)
async def reject_connection_request(
    request_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionRequestActionResponse:
    current_user, _ = session
    return await _service(db).reject_request(
        request_id=request_id,
        current_user_id=current_user.id,
    )


@router.delete(
    "/requests/{request_id}",
    response_model=ConnectionRequestActionResponse,
    status_code=status.HTTP_200_OK,
    summary="Cancel a pending connection request sent by the current user",
)
async def cancel_connection_request(
    request_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ConnectionRequestActionResponse:
    current_user, _ = session
    return await _service(db).cancel_request(
        request_id=request_id,
        current_user_id=current_user.id,
    )


@router.delete(
    "/{other_user_id}",
    response_model=MessageResponse,
    status_code=status.HTTP_200_OK,
    summary="Remove an active mutual connection with another user",
)
async def remove_connection(
    other_user_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    current_user, _ = session
    await _service(db).remove_connection(
        other_user_id=other_user_id,
        current_user_id=current_user.id,
    )
    return MessageResponse(message="Connection removed.")
