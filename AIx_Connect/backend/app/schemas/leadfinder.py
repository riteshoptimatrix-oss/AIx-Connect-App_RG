from datetime import datetime
from typing import Any, Dict, List, Literal, Optional

from pydantic import BaseModel, Field

from app.schemas.scan_card import ScannedContactResponse

ConnectionStatus = Literal[
    "connected",
    "invalid_api_key",
    "connection_failed",
    "disabled",
    "not_configured",
]


class LeadFinderSyncSummary(BaseModel):
    total_fetched: int = 0
    imported_count: int = 0
    updated_count: int = 0
    skipped_count: int = 0
    geocoded_count: int = 0
    invalid_count: int = 0
    duration_ms: int = 0


class LeadFinderSyncLogItem(BaseModel):
    id: str
    trigger_type: str
    triggered_by_user_id: Optional[str] = None
    triggered_by_email: str = ""
    target_user_id: Optional[str] = None
    target_user_email: str = ""
    status: str
    connection_status: str = ""
    total_fetched: int = 0
    imported_count: int = 0
    updated_count: int = 0
    skipped_count: int = 0
    geocoded_count: int = 0
    invalid_count: int = 0
    error_message: str = ""
    duration_ms: int = 0
    created_at: datetime


class AdminUserLeadFinderKeyItem(BaseModel):
    user_id: str
    user_full_name: str = ""
    user_email: str = ""
    user_is_active: bool = True
    has_api_key: bool = False
    api_key_masked: str = ""
    is_enabled: bool = False
    connection_status: ConnectionStatus = "not_configured"
    last_error: str = ""
    last_validated_at: Optional[datetime] = None
    last_synced_at: Optional[datetime] = None
    synced_leads_count: int = 0
    last_sync_summary: Optional[LeadFinderSyncSummary] = None
    updated_at: Optional[datetime] = None


class AdminLeadFinderConfigResponse(BaseModel):
    provider: str = "leadfinder_agent"
    is_enabled: bool = False
    has_api_key: bool = False
    api_key_masked: str = ""
    allow_all_users: bool = False
    allowed_user_emails: List[str] = Field(default_factory=list)
    connection_status: ConnectionStatus = "not_configured"
    last_error: str = ""
    last_validated_at: Optional[datetime] = None
    last_synced_at: Optional[datetime] = None
    cached_leads_count: int = 0
    total_configured_users: int = 0
    enabled_users_count: int = 0
    connected_users_count: int = 0
    total_synced_leads_count: int = 0
    last_sync_summary: Optional[LeadFinderSyncSummary] = None
    user_configs: List[AdminUserLeadFinderKeyItem] = Field(default_factory=list)
    recent_logs: List[LeadFinderSyncLogItem] = Field(default_factory=list)


class AdminUserLeadFinderKeyUpdateRequest(BaseModel):
    api_key: Optional[str] = Field(default=None, max_length=512)
    is_enabled: bool = True
    validate_connection: bool = True


class AdminLeadFinderConfigUpdateRequest(BaseModel):
    api_key: Optional[str] = Field(default=None, max_length=512)
    is_enabled: bool = True
    allow_all_users: bool = True
    allowed_user_emails: List[str] = Field(default_factory=list, max_length=500)
    validate_connection: bool = True


class AdminLeadFinderValidateRequest(BaseModel):
    api_key: Optional[str] = Field(default=None, max_length=512)


class AdminLeadFinderSyncResponse(BaseModel):
    success: bool = True
    message: str
    connection_status: ConnectionStatus
    summary: LeadFinderSyncSummary
    synced_at: Optional[datetime] = None
    config: AdminLeadFinderConfigResponse


class UserLeadFinderStatusResponse(BaseModel):
    is_enabled: bool = False
    is_configured: bool = False
    is_authorized: bool = False
    connection_status: ConnectionStatus = "not_configured"
    last_synced_at: Optional[datetime] = None
    user_leads_count: int = 0
    enrichment_in_progress: bool = False
    enrichment_total: int = 0
    enrichment_completed: int = 0
    enrichment_updated: int = 0
    enrichment_current_lead: str = ""
    enrichment_error: Optional[str] = None
    message: str = ""


class UserLeadFinderSyncResponse(BaseModel):
    success: bool = True
    message: str
    total_fetched: int = 0
    imported_count: int = 0
    updated_count: int = 0
    skipped_count: int = 0
    geocoded_count: int = 0
    invalid_count: int = 0
    total_user_leads: int = 0
    enrichment_queued_count: int = 0
    synced_at: datetime
    items: List[ScannedContactResponse] = Field(default_factory=list)


class DashboardLeadFeedItem(BaseModel):
    id: str
    name: str
    business_or_role: str
    area: str = ""
    match_reason: Optional[str] = None
    is_connected: bool = False
    lead_source: str = "leadfinder_agent"


class DashboardLeadsFeedResponse(BaseModel):
    items: List[DashboardLeadFeedItem] = Field(default_factory=list)
    integration_enabled: bool = False
    is_authorized: bool = False
    last_synced_at: Optional[datetime] = None
