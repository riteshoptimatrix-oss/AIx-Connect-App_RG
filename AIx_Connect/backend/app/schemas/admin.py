from datetime import datetime
from typing import Any, Dict, List, Literal, Optional

from pydantic import BaseModel, Field, field_validator


def _check_password_complexity(value: str) -> str:
    if not any(ch.isalpha() for ch in value) or not any(ch.isdigit() for ch in value):
        raise ValueError("Password must contain at least one letter and one number.")
    return value


class AdminTopSearchItem(BaseModel):
    query: str
    count: int


class AdminRecentUserItem(BaseModel):
    id: str
    full_name: str
    email: str
    username: str = ""
    role: str = "user"
    user_type: Optional[str] = None
    is_active: bool = True
    business_profile_completed: bool = False
    created_at: datetime


class AdminDashboardResponse(BaseModel):
    total_users: int = 0
    active_users: int = 0
    blocked_users: int = 0
    explorers_count: int = 0
    business_owners_count: int = 0
    completed_business_profiles: int = 0
    new_users_7d: int = 0
    total_contacts: int = 0
    scanned_cards_count: int = 0
    manual_contacts_count: int = 0
    geocoded_contacts_count: int = 0
    total_connections: int = 0
    pending_requests_count: int = 0
    total_conversations: int = 0
    total_messages: int = 0
    total_notifications: int = 0
    total_media_files: int = 0
    total_media_bytes: int = 0
    total_logs: int = 0
    recent_users: List[AdminRecentUserItem] = Field(default_factory=list)
    top_searches: List[AdminTopSearchItem] = Field(default_factory=list)


class AdminUserListItem(BaseModel):
    id: str
    full_name: str
    email: str
    username: str = ""
    headline: str = ""
    company: str = ""
    role: str = "user"
    user_type: Optional[str] = None
    business_profile_completed: bool = False
    business_name: str = ""
    is_active: bool = True
    contacts_count: int = 0
    connections_count: int = 0
    media_count: int = 0
    has_leadfinder_access: bool = False
    leadfinder_leads_count: int = 0
    leadfinder_api_key_masked: str = ""
    leadfinder_connection_status: str = "not_configured"
    created_at: datetime


class AdminUserLeadFinderAccessRequest(BaseModel):
    has_access: bool


class AdminUsersListResponse(BaseModel):
    items: List[AdminUserListItem] = Field(default_factory=list)
    total_count: int = 0


class AdminUserDetailResponse(BaseModel):
    user: Dict[str, Any]
    contacts_count: int = 0
    connections_count: int = 0
    media_count: int = 0
    media_bytes: int = 0
    logs_count: int = 0
    recent_logs: List[Dict[str, Any]] = Field(default_factory=list)


class AdminUserStatusUpdateRequest(BaseModel):
    is_active: bool


class AdminUserCreateRequest(BaseModel):
    full_name: str = Field(..., min_length=2, max_length=120)
    email: str = Field(..., min_length=5, max_length=160)
    password: str = Field(..., min_length=8, max_length=128)
    username: Optional[str] = Field(default="", max_length=60)
    headline: Optional[str] = Field(default="", max_length=160)
    company: Optional[str] = Field(default="", max_length=160)
    business_name: Optional[str] = Field(default="", max_length=160)
    role: Literal["user", "admin"] = "user"
    user_type: Optional[Literal["explorer", "business_owner"]] = "explorer"
    is_active: bool = True

    @field_validator("password")
    @classmethod
    def validate_password(cls, value: str) -> str:
        return _check_password_complexity(value)


class AdminUserUpdateRequest(BaseModel):
    full_name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    email: Optional[str] = Field(default=None, min_length=5, max_length=160)
    username: Optional[str] = Field(default=None, max_length=60)
    headline: Optional[str] = Field(default=None, max_length=160)
    company: Optional[str] = Field(default=None, max_length=160)
    business_name: Optional[str] = Field(default=None, max_length=160)
    role: Optional[Literal["user", "admin"]] = None
    user_type: Optional[Literal["explorer", "business_owner"]] = None
    is_active: Optional[bool] = None
    password: Optional[str] = Field(default=None, min_length=8, max_length=128)

    @field_validator("password")
    @classmethod
    def validate_optional_password(cls, value: Optional[str]) -> Optional[str]:
        if value is None or not value.strip():
            return value
        return _check_password_complexity(value)


class AdminActivityLogItem(BaseModel):
    id: str
    user_id: Optional[str] = None
    user_email: str = ""
    user_name: str = ""
    action: str
    module: str
    status: str = "success"
    detail: str = ""
    metadata: Dict[str, Any] = Field(default_factory=dict)
    ip_address: str = ""
    created_at: datetime


class AdminActivityLogsResponse(BaseModel):
    items: List[AdminActivityLogItem] = Field(default_factory=list)
    total_count: int = 0
    available_actions: List[str] = Field(default_factory=list)
    available_modules: List[str] = Field(default_factory=list)


class AdminContactItem(BaseModel):
    id: str
    user_id: str
    owner_name: str = ""
    owner_email: str = ""
    full_name: str
    company: str = ""
    phone_numbers: List[str] = Field(default_factory=list)
    email: str = ""
    area: str = ""
    plot_no: str = ""
    is_scanned_card: bool = False
    has_coordinates: bool = False
    map_url: str = ""
    created_at: datetime


class AdminContactsResponse(BaseModel):
    items: List[AdminContactItem] = Field(default_factory=list)
    total_count: int = 0
    scanned_count: int = 0
    manual_count: int = 0
    geocoded_count: int = 0


class AdminCategoryItem(BaseModel):
    slug: str
    name: str
    keywords: List[str] = Field(default_factory=list)
    sort_order: int = 0
    is_enabled: bool = True


class AdminCategoriesResponse(BaseModel):
    items: List[AdminCategoryItem] = Field(default_factory=list)


class AdminCategoryCreateRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=80)
    keywords: List[str] = Field(default_factory=list)
    sort_order: int = 99
    is_enabled: bool = True


class AdminCategoryUpdateRequest(BaseModel):
    name: Optional[str] = Field(default=None, min_length=2, max_length=80)
    keywords: Optional[List[str]] = None
    sort_order: Optional[int] = None
    is_enabled: Optional[bool] = None


class AdminConnectionsMonitorResponse(BaseModel):
    total_connections: int = 0
    pending_requests: int = 0
    accepted_requests: int = 0
    rejected_requests: int = 0
    cancelled_requests: int = 0
    recent_requests: List[Dict[str, Any]] = Field(default_factory=list)
    top_searches: List[AdminTopSearchItem] = Field(default_factory=list)


class AdminMediaItem(BaseModel):
    id: str
    owner_user_id: str
    owner_name: str = ""
    owner_email: str = ""
    title: str
    media_type: str
    filename: str
    content_type: str
    file_size: int
    visibility: str = "network"
    download_path: str
    created_at: datetime


class AdminMediaResponse(BaseModel):
    items: List[AdminMediaItem] = Field(default_factory=list)
    total_count: int = 0
    total_bytes: int = 0
    counts_by_type: Dict[str, int] = Field(default_factory=dict)


class AdminBroadcastRequest(BaseModel):
    audience: Literal["all", "business_owner", "explorer", "user"] = "all"
    target_user_id: Optional[str] = None
    title: str = Field(..., min_length=2, max_length=120)
    body: str = Field(..., min_length=2, max_length=500)


class AdminBroadcastResponse(BaseModel):
    sent_count: int = 0
    audience: str
    message: str


class AdminMessagesStatsResponse(BaseModel):
    total_conversations: int = 0
    total_messages: int = 0
    messages_last_24h: int = 0
    messages_last_7d: int = 0
    active_participants_7d: int = 0
    note: str = (
        "Private message contents are hidden to protect user privacy. "
        "Only aggregate usage metrics are shown."
    )


class AdminSystemHealthResponse(BaseModel):
    database_status: str
    environment: str
    app_version: str
    collection_counts: Dict[str, int] = Field(default_factory=dict)
    services: Dict[str, bool] = Field(default_factory=dict)


class AdminChangePasswordRequest(BaseModel):
    current_password: str = Field(..., min_length=1, max_length=128)
    new_password: str = Field(..., min_length=8, max_length=128)

    @field_validator("new_password")
    @classmethod
    def validate_new_password(cls, value: str) -> str:
        return _check_password_complexity(value)
