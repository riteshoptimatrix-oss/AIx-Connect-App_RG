from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator


class ScanCardParseTextRequest(BaseModel):
    """Raw OCR lines sent from on-device OCR for fast Gemini field extraction."""

    front_lines: List[str] = Field(default_factory=list, max_length=200)
    back_lines: List[str] = Field(default_factory=list, max_length=200)


class ScanCardExtractResponse(BaseModel):
    """Structured OCR extraction result returned from POST /api/v1/scan-card."""

    full_name: str = ""
    company: str = ""
    designation: str = ""
    phone_numbers: List[str] = Field(default_factory=list)
    email: str = ""
    website: str = ""
    address: str = ""
    other_info: str = ""
    area: str = ""
    plot_no: str = ""
    raw_front_text: str = ""
    raw_back_text: str = ""


class ScannedContactBase(BaseModel):
    """Editable business card contact fields with optional plot/area/map metadata."""

    full_name: str = Field(..., min_length=1, max_length=120)
    company: str = Field(default="", max_length=150)
    designation: str = Field(default="", max_length=150)
    phone_numbers: List[str] = Field(default_factory=list, max_length=10)
    email: str = Field(default="", max_length=254)
    website: str = Field(default="", max_length=255)
    address: str = Field(default="", max_length=500)
    other_info: str = Field(default="", max_length=1000)
    area: str = Field(default="", max_length=150)
    plot_no: str = Field(default="", max_length=80)
    latitude: Optional[float] = Field(default=None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(default=None, ge=-180.0, le=180.0)
    map_url: str = Field(default="", max_length=1000)

    @field_validator("full_name")
    @classmethod
    def clean_full_name(cls, value: str) -> str:
        cleaned = " ".join(value.strip().split())
        if not cleaned:
            raise ValueError("Full name is required.")
        return cleaned

    @field_validator("email")
    @classmethod
    def validate_optional_email(cls, value: str) -> str:
        cleaned = value.strip().lower()
        if not cleaned:
            return ""
        if "@" not in cleaned or "." not in cleaned.split("@")[-1]:
            raise ValueError("Please provide a valid email address.")
        return cleaned

    @field_validator("map_url")
    @classmethod
    def validate_optional_map_url(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            return ""
        if not cleaned.lower().startswith(("http://", "https://")):
            raise ValueError("Map URL must start with http:// or https://.")
        return cleaned

    @field_validator("phone_numbers")
    @classmethod
    def deduplicate_phones(cls, values: List[str]) -> List[str]:
        seen: set[str] = set()
        unique: List[str] = []
        for raw in values:
            cleaned = raw.strip()
            if not cleaned:
                continue
            digits = "".join(ch for ch in cleaned if ch.isdigit())
            key = digits if len(digits) >= 7 else cleaned.lower()
            if key not in seen:
                seen.add(key)
                unique.append(cleaned)
        return unique


class ScannedContactCreate(ScannedContactBase):
    """Payload to save a user-verified business card."""

    raw_front_text: str = Field(default="", max_length=5000)
    raw_back_text: str = Field(default="", max_length=5000)
    client_request_id: Optional[str] = Field(default=None, max_length=100)


class ScannedContactUpdate(ScannedContactBase):
    """Payload to update an existing saved scanned contact."""


class ScannedContactResponse(ScannedContactBase):
    """Persisted scanned contact returned from MongoDB."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    user_id: str
    location_precision: str = ""
    location_source: str = ""
    raw_front_text: str = ""
    raw_back_text: str = ""
    is_scanned_card: bool = True
    lead_source: str = ""
    card_image_url: str = ""
    external_lead_id: str = ""
    lead_category: str = ""
    synced_at: Optional[datetime] = None
    share_token: str = ""
    share_url: str = ""
    created_at: datetime
    updated_at: datetime


class DuplicateCheckRequest(BaseModel):
    """Payload to check if a scanned contact already exists."""

    email: str = Field(default="", max_length=254)
    phone_numbers: List[str] = Field(default_factory=list, max_length=10)


class DuplicateCheckResponse(BaseModel):
    """Result of checking whether a contact with same email/phone exists."""

    is_duplicate: bool = False
    match_reason: str = ""
    existing_contact: Optional[ScannedContactResponse] = None
