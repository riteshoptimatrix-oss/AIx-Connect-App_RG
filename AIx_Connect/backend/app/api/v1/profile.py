from typing import Any, Dict, Tuple

from fastapi import APIRouter, Depends, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import (
    BusinessCategoriesResponse,
    BusinessProfileUpsertRequest,
    UserResponse,
    UserTypeUpdateRequest,
)
from app.services.profile_service import ProfileService

router = APIRouter(prefix="/profile", tags=["Profile & Business Setup"])


def _service(db: AsyncIOMotorDatabase) -> ProfileService:
    return ProfileService(db)


@router.get(
    "",
    response_model=UserResponse,
    status_code=status.HTTP_200_OK,
    summary="Return the authenticated user's profile and Business Profile status",
)
async def get_profile(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
) -> UserResponse:
    current_user, _ = session
    return current_user


@router.get(
    "/business-categories",
    response_model=BusinessCategoriesResponse,
    status_code=status.HTTP_200_OK,
    summary="Return scalable active business categories for Business Profile selection",
)
async def get_business_categories(
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> BusinessCategoriesResponse:
    return await _service(db).list_business_categories()


@router.put(
    "/user-type",
    response_model=UserResponse,
    status_code=status.HTTP_200_OK,
    summary="Persist the user's selected account type (explorer or business_owner)",
)
async def update_user_type(
    payload: UserTypeUpdateRequest,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UserResponse:
    current_user, _ = session
    return await _service(db).set_user_type(
        user_id=current_user.id,
        user_type=payload.user_type,
    )


@router.put(
    "/business",
    response_model=UserResponse,
    status_code=status.HTTP_200_OK,
    summary="Create or update the authenticated Business Owner's profile",
)
async def upsert_business_profile(
    payload: BusinessProfileUpsertRequest,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UserResponse:
    current_user, _ = session
    return await _service(db).save_business_profile(
        user_id=current_user.id,
        payload=payload,
    )
