from datetime import datetime, timezone
from typing import Any, AsyncIterator, Dict, List, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, UploadFile, status
from motor.motor_asyncio import AsyncIOMotorDatabase, AsyncIOMotorGridFSBucket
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


MAX_AVATAR_BYTES = 5 * 1024 * 1024  # 5 MB
ALLOWED_AVATAR_CONTENT_TYPES = {
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
    "image/gif",
}


class ProfileService:
    """Manages user account type selection, scalable categories, and Business Profiles."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.categories = db["business_categories"]
        self.avatar_bucket = AsyncIOMotorGridFSBucket(db, bucket_name="user_avatars")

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

    async def upload_avatar(self, *, user_id: str, file: UploadFile) -> UserResponse:
        oid = self._parse_object_id(user_id)
        existing = await self.users.find_one({"_id": oid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User account not found.",
            )

        content_type = (file.content_type or "image/jpeg").strip().lower()
        if content_type == "image/jpg":
            content_type = "image/jpeg"
        if content_type not in ALLOWED_AVATAR_CONTENT_TYPES:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Unsupported image format. Please upload JPG, PNG, WebP, or GIF.",
            )

        raw_bytes = await file.read()
        if not raw_bytes:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Uploaded image file is empty.",
            )
        if len(raw_bytes) > MAX_AVATAR_BYTES:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail="Profile image must be 5 MB or smaller.",
            )

        old_file_id = existing.get("avatar_file_id")
        if old_file_id:
            try:
                old_oid = (
                    old_file_id
                    if isinstance(old_file_id, ObjectId)
                    else ObjectId(str(old_file_id))
                )
                await self.avatar_bucket.delete(old_oid)
            except Exception:
                pass

        filename = (file.filename or "avatar.jpg").strip() or "avatar.jpg"
        new_file_id = await self.avatar_bucket.upload_from_stream(
            filename,
            raw_bytes,
            metadata={"user_id": user_id, "content_type": content_type},
        )

        now = datetime.now(timezone.utc)
        avatar_url = f"/api/v1/profile/avatar/{user_id}?v={int(now.timestamp())}"

        updated = await self.users.find_one_and_update(
            {"_id": oid},
            {
                "$set": {
                    "avatar_file_id": new_file_id,
                    "avatar_url": avatar_url,
                    "updated_at": now,
                }
            },
            return_document=ReturnDocument.AFTER,
        )
        return UserResponse(**serialize_user_document(updated))

    async def delete_avatar(self, *, user_id: str) -> UserResponse:
        oid = self._parse_object_id(user_id)
        existing = await self.users.find_one({"_id": oid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User account not found.",
            )

        old_file_id = existing.get("avatar_file_id")
        if old_file_id:
            try:
                old_oid = (
                    old_file_id
                    if isinstance(old_file_id, ObjectId)
                    else ObjectId(str(old_file_id))
                )
                await self.avatar_bucket.delete(old_oid)
            except Exception:
                pass

        now = datetime.now(timezone.utc)
        updated = await self.users.find_one_and_update(
            {"_id": oid},
            {
                "$set": {"avatar_url": "", "updated_at": now},
                "$unset": {"avatar_file_id": ""},
            },
            return_document=ReturnDocument.AFTER,
        )
        return UserResponse(**serialize_user_document(updated))

    async def open_avatar_stream(
        self, *, user_id: str
    ) -> Tuple[AsyncIterator[bytes], str]:
        oid = self._parse_object_id(user_id)
        user_doc = await self.users.find_one({"_id": oid}, {"avatar_file_id": 1})
        if user_doc is None or not user_doc.get("avatar_file_id"):
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Profile image not found.",
            )

        raw_file_id = user_doc["avatar_file_id"]
        file_oid = (
            raw_file_id
            if isinstance(raw_file_id, ObjectId)
            else ObjectId(str(raw_file_id))
        )

        try:
            grid_out = await self.avatar_bucket.open_download_stream(file_oid)
        except Exception as exc:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Profile image not found.",
            ) from exc

        metadata = grid_out.metadata or {}
        content_type = str(metadata.get("content_type") or "image/jpeg")

        async def _iter_chunks() -> AsyncIterator[bytes]:
            while True:
                chunk = await grid_out.readchunk()
                if not chunk:
                    break
                yield chunk

        return _iter_chunks(), content_type
