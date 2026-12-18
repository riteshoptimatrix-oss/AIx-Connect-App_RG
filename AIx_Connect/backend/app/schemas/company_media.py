from datetime import datetime
from typing import Dict, List, Literal, Optional

from pydantic import BaseModel, Field


class CompanyMediaItem(BaseModel):
    id: str
    owner_user_id: str
    contact_id: Optional[str] = None
    title: str
    description: str = ""
    media_type: str
    filename: str
    content_type: str
    file_size: int
    visibility: str = "network"
    download_path: str
    created_at: datetime
    updated_at: datetime


class CompanyMediaListResponse(BaseModel):
    items: List[CompanyMediaItem] = Field(default_factory=list)
    total_count: int = 0
    counts_by_type: Dict[str, int] = Field(default_factory=dict)


class CompanyMediaUpdateRequest(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1, max_length=160)
    description: Optional[str] = Field(default=None, max_length=500)
    media_type: Optional[Literal["document", "image", "video", "other"]] = None
    visibility: Optional[Literal["network", "private"]] = None


class CompanyProfileSummaryForMedia(BaseModel):
    owner_user_id: str
    contact_id: Optional[str] = None
    source_type: str = "connection"
    contact_name: str
    business_name: str = ""
    username: str = ""
    headline: str = ""
    business_categories: List[str] = Field(default_factory=list)
    mobile_number: str = ""
    additional_mobile_numbers: List[str] = Field(default_factory=list)
    business_address: str = ""
    area: str = ""
    plot_no: str = ""
    website: str = ""
    email: str = ""
    google_maps_link: str = ""


class PersonCompanyMediaExplorerResponse(BaseModel):
    profile: Optional[CompanyProfileSummaryForMedia] = None
    items: List[CompanyMediaItem] = Field(default_factory=list)
    total_count: int = 0
    counts_by_type: Dict[str, int] = Field(default_factory=dict)
