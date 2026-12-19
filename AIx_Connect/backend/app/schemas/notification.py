from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, Field


class NotificationItem(BaseModel):
    id: str
    recipient_id: str
    sender_id: str
    sender_name: str
    sender_username: str = ""
    sender_avatar_url: str = ""
    type: str
    title: str
    message_preview: str = ""
    conversation_id: Optional[str] = None
    request_id: Optional[str] = None
    connection_id: Optional[str] = None
    event_id: Optional[str] = None
    event_title: str = ""
    event_location: str = ""
    event_cover_url: str = ""
    meeting_id: Optional[str] = None
    meeting_title: str = ""
    meeting_scheduled_at: Optional[datetime] = None
    meeting_duration_minutes: Optional[int] = None
    meeting_location_or_link: str = ""
    meeting_type: str = ""
    is_read: bool = False
    read_at: Optional[datetime] = None
    created_at: datetime


class NotificationsListResponse(BaseModel):
    items: List[NotificationItem] = Field(default_factory=list)
    unread_count: int = 0
    total_count: int = 0


class UnreadCountResponse(BaseModel):
    unread_count: int = 0


class NotificationMarkReadResponse(BaseModel):
    notification: NotificationItem
    unread_count: int = 0


class NotificationMarkAllReadResponse(BaseModel):
    marked_count: int = 0
    unread_count: int = 0
