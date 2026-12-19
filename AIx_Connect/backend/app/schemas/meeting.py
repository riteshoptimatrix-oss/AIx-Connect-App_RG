from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, Field


class MeetingParticipantItem(BaseModel):
    user_id: str
    full_name: str = "User"
    username: str = ""
    avatar_url: str = ""
    status: str = "PENDING"
    responded_at: Optional[datetime] = None


class MeetingItemResponse(BaseModel):
    id: str
    host_id: str
    host_name: str = "User"
    host_username: str = ""
    host_avatar_url: str = ""
    title: str
    description: str = ""
    meeting_type: str = "online"
    location_or_link: str = ""
    scheduled_at: datetime
    duration_minutes: int = 30
    max_participants: Optional[int] = None
    status: str = "scheduled"
    is_host: bool = False
    my_invitation_status: Optional[str] = None
    pending_count: int = 0
    accepted_count: int = 0
    declined_count: int = 0
    participants: List[MeetingParticipantItem] = Field(default_factory=list)
    created_at: datetime
    updated_at: datetime


class MeetingsListResponse(BaseModel):
    items: List[MeetingItemResponse] = Field(default_factory=list)
    total_count: int = 0


class UpcomingDashboardMeetingItem(BaseModel):
    id: str
    title: str
    scheduled_at: datetime
    contact_name: Optional[str] = None
    contact_detail: Optional[str] = None
    is_reminder: bool = False


class UpcomingDashboardMeetingsResponse(BaseModel):
    items: List[UpcomingDashboardMeetingItem] = Field(default_factory=list)


class MeetingCreateRequest(BaseModel):
    title: str = Field(..., min_length=2, max_length=140)
    description: str = Field(default="", max_length=2000)
    meeting_type: str = Field(default="online")
    location_or_link: str = Field(default="", max_length=400)
    scheduled_at: datetime
    duration_minutes: int = Field(default=30, ge=5, le=1440)
    max_participants: Optional[int] = Field(default=None, ge=1, le=5000)
    invited_user_ids: List[str] = Field(default_factory=list)
    invite_all_connections: bool = Field(default=False)


class MeetingInviteMoreRequest(BaseModel):
    invited_user_ids: List[str] = Field(default_factory=list)
    invite_all_connections: bool = Field(default=False)


class MeetingRespondRequest(BaseModel):
    status: str = Field(..., pattern="^(ACCEPTED|DECLINED)$")


class MeetingUpdateRequest(BaseModel):
    title: Optional[str] = Field(default=None, min_length=2, max_length=140)
    description: Optional[str] = Field(default=None, max_length=2000)
    meeting_type: Optional[str] = None
    location_or_link: Optional[str] = Field(default=None, max_length=400)
    scheduled_at: Optional[datetime] = None
    duration_minutes: Optional[int] = Field(default=None, ge=5, le=1440)
    max_participants: Optional[int] = Field(default=None, ge=1, le=5000)
