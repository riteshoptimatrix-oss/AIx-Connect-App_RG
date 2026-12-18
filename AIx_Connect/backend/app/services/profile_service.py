from datetime import datetime, timezone
from typing import Any, Dict, List

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import ASCENDING, ReturnDocument

from app.models.business_categories import (
    DEFAULT_BUSINESS_CATEGORIES,
    ensure_business_categories_seeded,
)
from app.models.user import USER_TYPE_BUSINESS_OWNER, serialize_user_document
from app.schemas.auth import (
    BusinessCategoriesResponse,
    BusinessCategoryItem,
    BusinessProfileUpsertRequest,
    UserResponse,
)
from app.services.location_service import (
    extract_coords_from_text,
    extract_plot_and_area,
    geocode_with_nominatim_detailed,
)


class ProfileService:
    """Manages user account type selection, scalable categories, and Business Profiles."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.categories = db["business_categories"]

    @staticmethod
    def _parse_object_id(user_id: str) -> ObjectId:
        try:
            return ObjectId(user_id.strip())
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid user ID format.",
            ) from exc

    async def list_business_categories(self) -> BusinessCategoriesResponse:
        docs = (
            await self.categories.find({"is_active": {"$ne": False}})
            .sort([("sort_order", ASCENDING), ("name", ASCENDING)])
            .to_list(length=200)
        )
        if not docs:
            await ensure_business_categories_seeded(self.db)
            docs = (
                await self.categories.find({"is_active": {"$ne": False}})
                .sort([("sort_order", ASCENDING), ("name", ASCENDING)])
                .to_list(length=200)
            )
        if not docs:
            return BusinessCategoriesResponse(
                items=[
                    BusinessCategoryItem(
                        slug=c["slug"],
                        name=c["name"],
                        keywords=list(c.get("keywords") or []),
                    )
                    for c in DEFAULT_BUSINESS_CATEGORIES
                ]
            )
        items = [
            BusinessCategoryItem(
                slug=str(doc.get("slug") or ""),
                name=str(doc.get("name") or ""),
                keywords=[str(k) for k in (doc.get("keywords") or [])],
            )
            for doc in docs
            if str(doc.get("name") or "").strip()
        ]
        return BusinessCategoriesResponse(items=items)

    async def set_user_type(self, *, user_id: str, user_type: str) -> UserResponse:
        oid = self._parse_object_id(user_id)
        now = datetime.now(timezone.utc)
        updated = await self.users.find_one_and_update(
            {"_id": oid},
            {"$set": {"user_type": user_type, "updated_at": now}},
            return_document=ReturnDocument.AFTER,
        )
        if updated is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User account not found.",
            )
        return UserResponse(**serialize_user_document(updated))

    async def save_business_profile(
        self, *, user_id: str, payload: BusinessProfileUpsertRequest
    ) -> UserResponse:
        oid = self._parse_object_id(user_id)
        existing = await self.users.find_one({"_id": oid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User account not found.",
            )

        now = datetime.now(timezone.utc)
        area, plot_no = extract_plot_and_area(address=payload.business_address)
        coords = extract_coords_from_text(payload.google_maps_link)
        if coords is None:
            try:
                geo = await geocode_with_nominatim_detailed(
                    address=payload.business_address,
                    area=area,
                    company=payload.business_name,
                )
                if geo is not None:
                    coords = (geo[0], geo[1])
            except Exception:
                coords = None

        business_doc: Dict[str, Any] = {
            "full_name": payload.full_name,
            "business_name": payload.business_name,
            "mobile_number": payload.mobile_number,
            "additional_mobile_numbers": payload.additional_mobile_numbers,
            "business_address": payload.business_address,
            "website": payload.website,
            "email_address": payload.email_address,
            "google_maps_link": payload.google_maps_link,
            "business_categories": payload.business_categories,
            "area": area,
            "plot_no": plot_no,
            "latitude": coords[0] if coords else None,
            "longitude": coords[1] if coords else None,
            "updated_at": now,
        }

        update_fields: Dict[str, Any] = {
            "user_type": USER_TYPE_BUSINESS_OWNER,
            "business_profile_completed": True,
            "business_profile": business_doc,
            "full_name": payload.full_name,
            "company": payload.business_name,
            "updated_at": now,
        }
        if not str(existing.get("headline") or "").strip():
            update_fields["headline"] = " • ".join(payload.business_categories[:3])

        updated = await self.users.find_one_and_update(
            {"_id": oid},
            {"$set": update_fields},
            return_document=ReturnDocument.AFTER,
        )
        return UserResponse(**serialize_user_document(updated))
