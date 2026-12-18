from collections import Counter
from datetime import datetime, timezone
import logging
from typing import Any, AsyncIterator, Dict, List, Optional, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, UploadFile, status
from motor.motor_asyncio import AsyncIOMotorDatabase, AsyncIOMotorGridFSBucket
from pymongo import DESCENDING, ReturnDocument

from app.models.company_media import (
    VALID_VISIBILITIES,
    VISIBILITY_NETWORK,
    detect_media_type,
    new_company_media_document,
)
from app.models.connection import canonical_user_pair, serialize_id
from app.models.contact import serialize_contact_document
from app.models.user import serialize_user_document
from app.schemas.company_media import (
    CompanyMediaItem,
    CompanyMediaListResponse,
    CompanyMediaUpdateRequest,
    CompanyProfileSummaryForMedia,
    PersonCompanyMediaExplorerResponse,
)

logger = logging.getLogger("aix_connect.media")

MAX_COMPANY_MEDIA_BYTES = 15 * 1024 * 1024  # 15 MB per file


class CompanyMediaService:
    """Manages GridFS storage, metadata, and access-controlled company media browsing."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.media = db["company_media"]
        self.users = db["users"]
        self.contacts = db["contacts"]
        self.connections = db["connections"]
        self.bucket = AsyncIOMotorGridFSBucket(db, bucket_name="company_media_files")

    @staticmethod
    def _parse_object_id(raw_id: str, label: str = "ID") -> ObjectId:
        try:
            return ObjectId(raw_id.strip())
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid {label} format.",
            ) from exc

    @staticmethod
    def _serialize(doc: Dict[str, Any]) -> CompanyMediaItem:
        media_id = serialize_id(doc["_id"])
        return CompanyMediaItem(
            id=media_id,
            owner_user_id=str(doc["owner_user_id"]),
            contact_id=doc.get("contact_id"),
            title=str(doc.get("title") or doc.get("filename") or "File"),
            description=str(doc.get("description") or ""),
            media_type=str(doc.get("media_type") or "other"),
            filename=str(doc.get("filename") or "file"),
            content_type=str(doc.get("content_type") or "application/octet-stream"),
            file_size=int(doc.get("file_size") or 0),
            visibility=str(doc.get("visibility") or VISIBILITY_NETWORK),
            download_path=f"/media/{media_id}/file",
            created_at=doc["created_at"],
            updated_at=doc["updated_at"],
        )

    @staticmethod
    def _counts_by_type(items: List[CompanyMediaItem]) -> Dict[str, int]:
        counts = Counter(item.media_type for item in items)
        return {
            "document": counts.get("document", 0),
            "image": counts.get("image", 0),
            "video": counts.get("video", 0),
            "other": counts.get("other", 0),
        }

    async def _require_viewer_access(
        self, *, viewer_id: str, owner_user_id: str, visibility: str = VISIBILITY_NETWORK
    ) -> None:
        if viewer_id == owner_user_id:
            return
        if visibility != VISIBILITY_NETWORK:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="This media item is private to its owner.",
            )
        u1, u2 = canonical_user_pair(viewer_id, owner_user_id)
        conn = await self.connections.find_one(
            {"user_one_id": u1, "user_two_id": u2}, {"_id": 1}
        )
        if conn is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Connect with this user first to view their shared company media.",
            )

    async def upload_media(
        self,
        *,
        owner_user_id: str,
        file: UploadFile,
        title: str = "",
        description: str = "",
        media_type: str = "",
        visibility: str = VISIBILITY_NETWORK,
        contact_id: Optional[str] = None,
    ) -> CompanyMediaItem:
        raw_bytes = await file.read()
        if not raw_bytes:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Uploaded file is empty.",
            )
        if len(raw_bytes) > MAX_COMPANY_MEDIA_BYTES:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail="File exceeds the 15 MB upload limit.",
            )

        clean_contact_id: Optional[str] = None
        if contact_id and contact_id.strip():
            coid = self._parse_object_id(contact_id, "contact ID")
            cdoc = await self.contacts.find_one({"_id": coid})
            if cdoc is None:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Target contact not found.",
                )
            if str(cdoc["user_id"]) != owner_user_id:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="You can only attach documents or media to your own contacts.",
                )
            clean_contact_id = contact_id.strip()

        filename = (file.filename or "upload").strip()
        content_type = (file.content_type or "application/octet-stream").strip()
        resolved_type = detect_media_type(filename, content_type, media_type)
        resolved_vis = (
            visibility.strip().lower()
            if visibility and visibility.strip().lower() in VALID_VISIBILITIES
            else VISIBILITY_NETWORK
        )

        gridfs_oid = await self.bucket.upload_from_stream(
            filename,
            raw_bytes,
            metadata={
                "owner_user_id": owner_user_id,
                "content_type": content_type,
                "media_type": resolved_type,
            },
        )
        try:
            doc = new_company_media_document(
                owner_user_id=owner_user_id,
                title=title.strip() or filename,
                description=description,
                media_type=resolved_type,
                filename=filename,
                content_type=content_type,
                file_size=len(raw_bytes),
                gridfs_id=str(gridfs_oid),
                visibility=resolved_vis,
                contact_id=clean_contact_id,
            )
            res = await self.media.insert_one(doc)
            doc["_id"] = res.inserted_id
            return self._serialize(doc)
        except Exception:
            try:
                await self.bucket.delete(gridfs_oid)
            except Exception as cleanup_exc:
                logger.warning("GridFS cleanup failed: %s", cleanup_exc)
            raise

    async def list_my_media(
        self,
        *,
        owner_user_id: str,
        media_type: Optional[str] = None,
        contact_id: Optional[str] = None,
        include_contact_attachments: bool = False,
    ) -> CompanyMediaListResponse:
        base_query: Dict[str, Any] = {"owner_user_id": owner_user_id}
        if contact_id and contact_id.strip():
            base_query["contact_id"] = contact_id.strip()
        elif not include_contact_attachments:
            base_query["contact_id"] = None

        all_docs = (
            await self.media.find(base_query)
            .sort("created_at", DESCENDING)
            .to_list(length=200)
        )
        all_items = [self._serialize(doc) for doc in all_docs]
        counts = self._counts_by_type(all_items)

        type_filter = (media_type or "").strip().lower()
        filtered = (
            [it for it in all_items if it.media_type == type_filter]
            if type_filter and type_filter != "all"
            else all_items
        )
        return CompanyMediaListResponse(
            items=filtered,
            total_count=len(filtered),
            counts_by_type=counts,
        )

    async def explore_person_or_company_media(
        self,
        *,
        viewer_id: str,
        owner_user_id: Optional[str] = None,
        contact_id: Optional[str] = None,
        media_type: Optional[str] = None,
    ) -> PersonCompanyMediaExplorerResponse:
        clean_owner = (owner_user_id or "").strip() or None
        clean_contact = (contact_id or "").strip() or None

        if clean_contact is not None and (clean_owner is None or clean_owner == viewer_id):
            coid = self._parse_object_id(clean_contact, "contact ID")
            cdoc = await self.contacts.find_one({"_id": coid})
            if cdoc is None:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="Contact not found.",
                )
            if str(cdoc["user_id"]) != viewer_id:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="You do not have permission to access this contact's media.",
                )
            c = serialize_contact_document(cdoc)
            phones = list(c.get("phone_numbers") or [])
            profile = CompanyProfileSummaryForMedia(
                owner_user_id=viewer_id,
                contact_id=c["id"],
                source_type="contact",
                contact_name=str(c.get("full_name") or ""),
                business_name=str(c.get("company") or ""),
                headline=str(c.get("designation") or ""),
                mobile_number=phones[0] if phones else "",
                additional_mobile_numbers=phones[1:] if len(phones) > 1 else [],
                business_address=str(c.get("address") or ""),
                area=str(c.get("area") or ""),
                plot_no=str(c.get("plot_no") or ""),
                website=str(c.get("website") or ""),
                email=str(c.get("email") or ""),
                google_maps_link=str(c.get("map_url") or ""),
            )
            media_res = await self.list_my_media(
                owner_user_id=viewer_id,
                media_type=media_type,
                contact_id=clean_contact,
            )
            return PersonCompanyMediaExplorerResponse(
                profile=profile,
                items=media_res.items,
                total_count=media_res.total_count,
                counts_by_type=media_res.counts_by_type,
            )

        target_owner = clean_owner or viewer_id
        owner_oid = self._parse_object_id(target_owner, "user ID")
        await self._require_viewer_access(viewer_id=viewer_id, owner_user_id=target_owner)

        udoc = await self.users.find_one({"_id": owner_oid, "is_active": True})
        if udoc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User profile not found.",
            )
        s = serialize_user_document(udoc)
        bp = s.get("business_profile") or {}
        cats = list(bp.get("business_categories") or [])
        profile = CompanyProfileSummaryForMedia(
            owner_user_id=s["id"],
            source_type="connection" if target_owner != viewer_id else "self",
            contact_name=str(bp.get("full_name") or s["full_name"]),
            business_name=str(bp.get("business_name") or s.get("company") or ""),
            username=str(s.get("username") or ""),
            headline=str(s.get("headline") or ""),
            business_categories=cats,
            mobile_number=str(bp.get("mobile_number") or ""),
            additional_mobile_numbers=list(bp.get("additional_mobile_numbers") or []),
            business_address=str(bp.get("business_address") or ""),
            website=str(bp.get("website") or ""),
            email=str(bp.get("email_address") or s.get("email") or ""),
            google_maps_link=str(bp.get("google_maps_link") or ""),
        )

        query: Dict[str, Any] = {
            "owner_user_id": target_owner,
            "contact_id": None,
        }
        if target_owner != viewer_id:
            query["visibility"] = VISIBILITY_NETWORK

        docs = (
            await self.media.find(query).sort("created_at", DESCENDING).to_list(length=200)
        )
        all_items = [self._serialize(doc) for doc in docs]
        counts = self._counts_by_type(all_items)
        type_filter = (media_type or "").strip().lower()
        filtered = (
            [it for it in all_items if it.media_type == type_filter]
            if type_filter and type_filter != "all"
            else all_items
        )
        return PersonCompanyMediaExplorerResponse(
            profile=profile,
            items=filtered,
            total_count=len(filtered),
            counts_by_type=counts,
        )

    async def update_media(
        self,
        *,
        media_id: str,
        current_user_id: str,
        payload: CompanyMediaUpdateRequest,
    ) -> CompanyMediaItem:
        mid = self._parse_object_id(media_id, "media ID")
        existing = await self.media.find_one({"_id": mid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Media item not found.",
            )
        if str(existing["owner_user_id"]) != current_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the owner can update this media item.",
            )

        updates: Dict[str, Any] = {"updated_at": datetime.now(timezone.utc)}
        if payload.title is not None:
            cleaned_title = " ".join(payload.title.strip().split())
            if cleaned_title:
                updates["title"] = cleaned_title
        if payload.description is not None:
            updates["description"] = payload.description.strip()
        if payload.media_type is not None:
            updates["media_type"] = payload.media_type
        if payload.visibility is not None:
            updates["visibility"] = payload.visibility

        updated = await self.media.find_one_and_update(
            {"_id": mid, "owner_user_id": current_user_id},
            {"$set": updates},
            return_document=ReturnDocument.AFTER,
        )
        return self._serialize(updated)

    async def delete_media(self, *, media_id: str, current_user_id: str) -> None:
        mid = self._parse_object_id(media_id, "media ID")
        existing = await self.media.find_one({"_id": mid})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Media item not found.",
            )
        if str(existing["owner_user_id"]) != current_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the owner can delete this media item.",
            )

        await self.media.delete_one({"_id": mid, "owner_user_id": current_user_id})
        raw_gfs_id = existing.get("gridfs_id")
        if raw_gfs_id:
            try:
                await self.bucket.delete(ObjectId(str(raw_gfs_id)))
            except Exception as exc:
                logger.warning("Failed deleting GridFS blob %s: %s", raw_gfs_id, exc)

    async def open_authorized_stream(
        self, *, media_id: str, viewer_id: str
    ) -> Tuple[CompanyMediaItem, AsyncIterator[bytes]]:
        mid = self._parse_object_id(media_id, "media ID")
        doc = await self.media.find_one({"_id": mid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Media item not found.",
            )

        await self._require_viewer_access(
            viewer_id=viewer_id,
            owner_user_id=str(doc["owner_user_id"]),
            visibility=str(doc.get("visibility") or VISIBILITY_NETWORK),
        )
        gfs_oid = self._parse_object_id(str(doc["gridfs_id"]), "GridFS file ID")
        try:
            grid_out = await self.bucket.open_download_stream(gfs_oid)
        except Exception as exc:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Media file contents not found in storage.",
            ) from exc

        async def _chunk_generator() -> AsyncIterator[bytes]:
            while True:
                chunk = await grid_out.readchunk()
                if not chunk:
                    break
                yield chunk

        return self._serialize(doc), _chunk_generator()
