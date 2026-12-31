from functools import lru_cache
from pathlib import Path
from typing import List

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

_ENV_FILE = Path(__file__).resolve().parents[2] / ".env"


class Settings(BaseSettings):
    """Application settings loaded from environment variables."""

    model_config = SettingsConfigDict(
        env_file=str(_ENV_FILE),
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    APP_NAME: str = "AIx Connect API"
    APP_VERSION: str = "1.0.0"
    ENVIRONMENT: str = "development"
    DEBUG: bool = False
    PORT: int = 9999
    PUBLIC_APP_BASE_URL: str = "https://aix-connect-app-rg.onrender.com"

    MONGODB_URL: str = Field(..., min_length=1)
    MONGODB_DB_NAME: str = Field(default="aix_connect", min_length=1)

    JWT_SECRET_KEY: str = Field(..., min_length=32)
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = Field(default=1440, ge=1)

    # Security & Rate Limiting
    RATE_LIMIT_ENABLED: bool = True
    LOGIN_RATE_LIMIT_PER_MINUTE: int = Field(default=10, ge=1)
    REGISTER_RATE_LIMIT_PER_MINUTE: int = Field(default=15, ge=1)
    MAX_REQUEST_BODY_BYTES: int = Field(default=25 * 1024 * 1024, ge=1024)

    CORS_ORIGINS: str = "http://localhost:3000,http://localhost:8080"

    # Fixed Admin Bootstrap (configured via environment variables)
    ADMIN_EMAIL: str = ""
    ADMIN_PASSWORD: str = ""
    ADMIN_FULL_NAME: str = "AIx Connect Admin"

    # Optional Gemini AI Card Parser
    GEMINI_API_KEY: str = ""
    GEMINI_MODEL: str = "gemini-3-flash-preview"

    # LeadFinderAgent Integration
    INTEGRATION_ENCRYPTION_KEY: str = ""
    LEADFINDER_API_BASE_URL: str = "https://leadfinder.easymsgsender.com"
    LEADFINDER_TIMEOUT_SECONDS: float = 20.0

    # EasyAdServer Integration
    EASYADSERVER_API_URL: str = "https://easyadserver.com/api/v1/get_contacts.php"
    EASYADSERVER_TIMEOUT_SECONDS: float = 20.0

    # Location & Map Enrichment Pipeline
    NOMINATIM_USER_AGENT: str = "AIxConnect/1.0 (https://aix-connect-app-rg.onrender.com)"
    NOMINATIM_TIMEOUT_SECONDS: float = 6.0
    ARCGIS_GEOCODER_ENABLED: bool = True
    PHOTON_GEOCODER_ENABLED: bool = True
    PLAYWRIGHT_LOCATION_ENABLED: bool = True
    PLAYWRIGHT_GOOGLE_MAPS_ENABLED: bool = True
    PLAYWRIGHT_GEMINI_ENABLED: bool = True
    PLAYWRIGHT_GEMINI_REQUIRE_AUTH: bool = True
    PLAYWRIGHT_GEMINI_HEADLESS: bool = True
    PLAYWRIGHT_STORAGE_STATE_PATH: str = ""
    PLAYWRIGHT_TIMEOUT_SECONDS: int = 35

    @field_validator("JWT_SECRET_KEY")
    @classmethod
    def validate_jwt_secret(cls, value: str) -> str:
        if value.startswith("CHANGE_ME"):
            raise ValueError(
                "JWT_SECRET_KEY must be set to a secure random value, not the placeholder."
            )
        return value

    @property
    def cors_origins_list(self) -> List[str]:
        return [
            origin.strip()
            for origin in self.CORS_ORIGINS.split(",")
            if origin.strip()
        ]


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings instance."""
    return Settings()
