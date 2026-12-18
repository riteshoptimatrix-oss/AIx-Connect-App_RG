from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, Query, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import UserResponse
from app.schemas.connection import (
    ChatConversationResponse,
    ChatConversationsListResponse,
    ChatMessageItem,
    ChatMessagesResponse,
    SendMessageRequest,
)
from app.services.chat_service import ChatService

router = APIRouter(prefix="/chat", tags=["Private Chat"])


def _service(db: AsyncIOMotorDatabase) -> ChatService:
    return ChatService(db)


@router.get(
    "/conversations",
    response_model=ChatConversationsListResponse,
    status_code=status.HTTP_200_OK,
    summary="List active private conversations between accepted connections",
)
async def list_conversations(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ChatConversationsListResponse:
    current_user, _ = session
    return await _service(db).list_conversations(current_user_id=current_user.id)


@router.post(
    "/conversations/with/{other_user_id}",
    response_model=ChatConversationResponse,
    status_code=status.HTTP_200_OK,
    summary="Open or create canonical 1:1 conversation with an accepted connection",
)
async def open_conversation_with_user(
    other_user_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ChatConversationResponse:
    current_user, _ = session
    return await _service(db).get_or_create_conversation(
        current_user_id=current_user.id,
        other_user_id=other_user_id,
    )


@router.get(
    "/conversations/{conversation_id}/messages",
    response_model=ChatMessagesResponse,
    status_code=status.HTTP_200_OK,
    summary="List messages in an authorized private conversation",
)
async def list_conversation_messages(
    conversation_id: str,
    limit: int = Query(default=100, ge=1, le=200),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ChatMessagesResponse:
    current_user, _ = session
    return await _service(db).list_messages(
        conversation_id=conversation_id,
        current_user_id=current_user.id,
        limit=limit,
    )


@router.post(
    "/conversations/{conversation_id}/messages",
    response_model=ChatMessageItem,
    status_code=status.HTTP_201_CREATED,
    summary="Send a private chat message to an accepted connection",
)
async def send_conversation_message(
    conversation_id: str,
    payload: SendMessageRequest,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ChatMessageItem:
    current_user, _ = session
    return await _service(db).send_message(
        conversation_id=conversation_id,
        current_user_id=current_user.id,
        content=payload.content,
    )
