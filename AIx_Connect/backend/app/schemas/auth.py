from datetime import datetime
import re
from typing import List, Literal, Optional
from urllib.parse import urlparse

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator


class UserRegisterRequest(BaseModel):
    """Payload for user registration."""

    full_name: str = Field(..., min_length=2, max_length=100)
    email: EmailStr
    password: str = Field(..., min_length=8, max_length=128)
    username: str = Field(default="", max_length=40)
    headline: str = Field(default="", max_length=120)
    company: str = Field(default="", max_length=120)

    @field_validator("full_name")
    @classmethod
    def sanitize_full_name(cls, value: str) -> str:
        cleaned = " ".join(value.strip().split())
        if len(cleaned) < 2:
            raise ValueError("Full name must be at least 2 characters.")
        return cleaned

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()

    @field_validator("password")
    @classmethod
    def validate_password_strength(cls, value: str) -> str:
        if not any(ch.isalpha() for ch in value) or not any(ch.isdigit() for ch in value):
            raise ValueError(
                "Password must contain at least one letter and one number."
            )
        return value


class UserLoginRequest(BaseModel):
    """Payload for user login."""

    email: EmailStr
    password: str = Field(..., min_length=1, max_length=128)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()


class BusinessProfileData(BaseModel):
    """Business Owner details stored alongside the user's account."""

    full_name: str
    business_name: str
    mobile_number: str
    additional_mobile_numbers: List[str] = Field(default_factory=list)
    business_address: str
    website: str = ""
    email_address: str = ""
    google_maps_link: str
    business_categories: List[str] = Field(default_factory=list)
    area: str = ""
    plot_no: str = ""
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    updated_at: Optional[datetime] = None


class BusinessCategoryItem(BaseModel):
    """Scalable business industry category option."""

    slug: str
    name: str
    keywords: List[str] = Field(default_factory=list)


class BusinessCategoriesResponse(BaseModel):
    items: List[BusinessCategoryItem] = Field(default_factory=list)


class UserTypeUpdateRequest(BaseModel):
    user_type: Literal["explorer", "business_owner"]


def _clean_phone_digits(raw: str) -> str:
    return re.sub(r"[^0-9]", "", raw or "")


class BusinessProfileUpsertRequest(BaseModel):
    """Validated payload to create or update a Business Owner profile."""

    full_name: str = Field(..., min_length=2, max_length=120)
    business_name: str = Field(..., min_length=2, max_length=160)
    mobile_number: str = Field(..., min_length=7, max_length=30)
    additional_mobile_numbers: List[str] = Field(default_factory=list)
    business_address: str = Field(..., min_length=4, max_length=350)
    website: str = Field(default="", max_length=250)
    email_address: str = Field(default="", max_length=180)
    google_maps_link: str = Field(..., min_length=8, max_length=500)
    business_categories: List[str] = Field(..., min_length=1)

    @field_validator("full_name", "business_name", "business_address")
    @classmethod
    def clean_required_text(cls, value: str) -> str:
        cleaned = " ".join((value or "").strip().split())
        if len(cleaned) < 2:
            raise ValueError("This field cannot be blank.")
        return cleaned

    @field_validator("mobile_number")
    @classmethod
    def validate_primary_mobile(cls, value: str) -> str:
        cleaned = " ".join((value or "").strip().split())
        digits = _clean_phone_digits(cleaned)
        if len(digits) < 7 or len(digits) > 15:
            raise ValueError("Please enter a valid mobile number (7–15 digits).")
        return cleaned

    @field_validator("additional_mobile_numbers")
    @classmethod
    def validate_additional_mobiles(cls, values: List[str]) -> List[str]:
        cleaned_list: List[str] = []
        seen = set()
        for raw in values or []:
            cleaned = " ".join((raw or "").strip().split())
            if not cleaned:
                continue
            digits = _clean_phone_digits(cleaned)
            if len(digits) < 7 or len(digits) > 15:
                raise ValueError(f"Additional mobile number '{cleaned}' is invalid.")
            if cleaned not in seen:
                seen.add(cleaned)
                cleaned_list.append(cleaned)
        return cleaned_list

    @field_validator("website")
    @classmethod
    def normalize_website(cls, value: str) -> str:
        cleaned = (value or "").strip()
        if not cleaned:
            return ""
        candidate = cleaned if "://" in cleaned else f"https://{cleaned}"
        parsed = urlparse(candidate)
        if parsed.scheme not in {"http", "https"} or "." not in (parsed.netloc or ""):
            raise ValueError("Please enter a valid website URL (e.g. https://example.com).")
        return candidate

    @field_validator("email_address")
    @classmethod
    def normalize_business_email(cls, value: str) -> str:
        cleaned = (value or "").strip().lower()
        if not cleaned:
            return ""
        if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", cleaned):
            raise ValueError("Please enter a valid email address.")
        return cleaned

    @field_validator("google_maps_link")
    @classmethod
    def validate_google_maps_link(cls, value: str) -> str:
        cleaned = (value or "").strip()
        if not cleaned:
            raise ValueError("Google Maps link is required.")
        parsed = urlparse(cleaned)
        host = (parsed.netloc or "").lower()
        if parsed.scheme not in {"http", "https"} or not host:
            raise ValueError("Please enter a valid URL starting with https:// for Google Maps link.")
        allowed_markers = ("google.", "goo.gl", "g.co", "maps.")
        if not any(marker in host or marker in cleaned.lower() for marker in allowed_markers):
            raise ValueError(
                "Please enter a valid Google Maps link (e.g. https://maps.google.com/... or https://maps.app.goo.gl/...)."
            )
        return cleaned

    @field_validator("business_categories")
    @classmethod
    def validate_categories(cls, values: List[str]) -> List[str]:
        cleaned: List[str] = []
        seen = set()
        for item in values or []:
            label = " ".join((item or "").strip().split())
            if not label:
                continue
            key = label.lower()
            if key not in seen:
                seen.add(key)
                cleaned.append(label)
        if not cleaned:
            raise ValueError("Select at least one business category.")
        return cleaned


class UserResponse(BaseModel):
    """Public user profile returned by API responses."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    full_name: str
    email: EmailStr
    username: str = ""
    headline: str = ""
    company: str = ""
    avatar_url: str = ""
    role: str = "user"
    user_type: Optional[str] = None
    business_profile_completed: bool = False
    business_profile: Optional[BusinessProfileData] = None
    is_active: bool
    created_at: datetime
    updated_at: datetime


class AuthTokenResponse(BaseModel):
    """Response returned on successful login or registration."""

    access_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserResponse


class MessageResponse(BaseModel):
    """Standard status message response."""

    message: str
    detail: Optional[str] = None
