from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, Field


class EventItem(BaseModel):
    id: str
    creator_id: str
    creator_name: str = ""
    creator_username: str = ""
    creator_avatar_url: str = ""
    title: str
    description: str = ""
    location_text: str = ""
    area: str = ""
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    start_at: Optional[datetime] = None
    end_at: Optional[datetime] = None
    cover_image_url: str = ""
    visibility: str = "connections"
    status: str = "published"
    published_at: Optional[datetime] = None
    created_at: datetime
    updated_at: datetime


class EventsListResponse(BaseModel):
    items: List[EventItem] = Field(default_factory=list)
    total_count: int = 0


class EventCreateRequest(BaseModel):
    title: str = Field(..., min_length=2, max_length=140)
    description: str = Field(default="", max_length=2000)
    location_text: str = Field(default="", max_length=300)
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    start_at: Optional[datetime] = None
    end_at: Optional[datetime] = None
    visibility: str = Field(default="connections")
    publish: bool = Field(default=True)
