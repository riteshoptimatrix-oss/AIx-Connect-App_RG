from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.core.config import get_settings
from app.core.rate_limit import auth_rate_limiter, get_client_ip

from app.database.mongodb import get_database
from app.schemas.auth import (
    AuthTokenResponse,
    MessageResponse,
    UserLoginRequest,
    UserRegisterRequest,
    UserResponse,
)
from app.services.auth_service import AuthService

router = APIRouter(prefix="/auth", tags=["Authentication"])
bearer_scheme = HTTPBearer(auto_error=True)


def get_auth_service(
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AuthService:
    """Dependency providing an AuthService bound to the active database."""
    return AuthService(db)


async def get_current_session(
    credentials: HTTPAuthorizationCredentials = Depends(bearer_scheme),
    auth_service: AuthService = Depends(get_auth_service),
) -> Tuple[UserResponse, Dict[str, Any]]:
    """Validate Bearer JWT and return (current_user, token_payload)."""
    return await auth_service.verify_token_and_get_user(credentials.credentials)


@router.post(
    "/register",
    response_model=AuthTokenResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Register a new user account",
)
async def register(
    request: Request,
    payload: UserRegisterRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> AuthTokenResponse:
    settings = get_settings()
    if settings.RATE_LIMIT_ENABLED:
        client_ip = get_client_ip(request)
        await auth_rate_limiter.check(
            f"register:{client_ip}",
            limit=settings.REGISTER_RATE_LIMIT_PER_MINUTE,
            window_seconds=60,
            detail="Too many registration attempts. Please try again later.",
        )
    return await auth_service.register_user(payload)


@router.post(
    "/login",
    response_model=AuthTokenResponse,
    status_code=status.HTTP_200_OK,
    summary="Authenticate user and issue JWT access token",
)
async def login(
    request: Request,
    payload: UserLoginRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> AuthTokenResponse:
    settings = get_settings()
    if settings.RATE_LIMIT_ENABLED:
        client_ip = get_client_ip(request)
        await auth_rate_limiter.check(
            f"login:{client_ip}:{payload.email}",
            limit=settings.LOGIN_RATE_LIMIT_PER_MINUTE,
            window_seconds=60,
            detail="Too many login attempts. Please try again later.",
        )
        await auth_rate_limiter.check(
            f"login_ip:{client_ip}",
            limit=settings.LOGIN_RATE_LIMIT_PER_MINUTE * 6,
            window_seconds=60,
            detail="Too many login attempts from this IP. Please try again later.",
        )
    return await auth_service.authenticate_user(payload)


@router.get(
    "/me",
    response_model=UserResponse,
    status_code=status.HTTP_200_OK,
    summary="Get the currently authenticated user profile",
)
async def get_me(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
) -> UserResponse:
    current_user, _ = session
    return current_user


@router.post(
    "/logout",
    response_model=MessageResponse,
    status_code=status.HTTP_200_OK,
    summary="Invalidate the current access token",
)
async def logout(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    auth_service: AuthService = Depends(get_auth_service),
) -> MessageResponse:
    _, token_payload = session
    await auth_service.logout_token(token_payload)
    return MessageResponse(message="Logged out successfully.")
