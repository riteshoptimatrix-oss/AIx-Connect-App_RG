from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, Field


class PublicUserProfile(BaseModel):
    """Discoverable user profile returned in search, requests, connections, and chat."""

    id: str
    full_name: str
    username: str = ""
    email: str = ""
    headline: str = ""
    company: str = ""
    avatar_url: str = ""
    relationship_status: str = "NONE"  # NONE, PENDING_SENT, PENDING_RECEIVED, CONNECTED
    request_id: Optional[str] = None
    connection_id: Optional[str] = None


class DiscoverUsersResponse(BaseModel):
    items: List[PublicUserProfile] = Field(default_factory=list)
    total_count: int = 0
    has_more: bool = False


class ConnectionRequestCreate(BaseModel):
    receiver_id: str = Field(..., min_length=1, max_length=64)


class ConnectionRequestItem(BaseModel):
    id: str
    sender_id: str
    receiver_id: str
    status: str
    created_at: datetime
    updated_at: datetime
    user: PublicUserProfile


class ConnectionRequestListResponse(BaseModel):
    items: List[ConnectionRequestItem] = Field(default_factory=list)
    total_count: int = 0


class ConnectionRequestActionResponse(BaseModel):
    message: str
    status: str
    request_id: str
    connection_id: Optional[str] = None
    user: Optional[PublicUserProfile] = None


class ConnectionItem(BaseModel):
    id: str
    connected_at: datetime
    user: PublicUserProfile


class ConnectionsListResponse(BaseModel):
    items: List[ConnectionItem] = Field(default_factory=list)
    total_count: int = 0


class ConnectionsSummaryResponse(BaseModel):
    connections_count: int = 0
    received_pending_count: int = 0
    sent_pending_count: int = 0


class ChatMessageItem(BaseModel):
    id: str
    conversation_id: str
    sender_id: str
    receiver_id: str
    content: str
    created_at: datetime
    read_at: Optional[datetime] = None


class ChatConversationResponse(BaseModel):
    id: str
    participants: List[str] = Field(default_factory=list)
    other_user: PublicUserProfile
    last_message_text: str = ""
    last_message_sender_id: str = ""
    last_message_at: Optional[datetime] = None
    unread_count: int = 0
    created_at: datetime
    updated_at: datetime


class ChatConversationsListResponse(BaseModel):
    items: List[ChatConversationResponse] = Field(default_factory=list)


class ChatMessagesResponse(BaseModel):
    conversation: ChatConversationResponse
    items: List[ChatMessageItem] = Field(default_factory=list)


class SendMessageRequest(BaseModel):
    content: str = Field(..., min_length=1, max_length=2000)
