import asyncio
import logging
from datetime import datetime, timezone
from typing import Optional, Set, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase, AsyncIOMotorGridFSBucket
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError

from app.core.config import get_settings
from app.models.business_categories import ensure_dynamic_business_category
from app.models.contact import new_contact_document, serialize_contact_document
from app.schemas.scan_card import (
    DuplicateCheckResponse,
    ScannedContactCreate,
    ScannedContactResponse,
    ScannedContactUpdate,
)
from app.services.location_migration import enrich_single_contact
from app.services.location_service import (
    extract_plot_and_area,
    fetch_location_via_playwright_gemini,
    geocode_with_nominatim,
    geocode_with_nominatim_detailed,
)

logger = logging.getLogger("aix_connect.scan_card_service")
_background_tasks: Set[asyncio.Task[object]] = set()
_DEFAULT_GEOCODE_WITH_NOMINATIM = geocode_with_nominatim


async def cancel_background_enrichment_tasks() -> None:
    """Cancel any in-flight background Playwright/location tasks on shutdown."""
    if not _background_tasks:
        return
    pending = list(_background_tasks)
    for task in pending:
        task.cancel()
    await asyncio.gather(*pending, return_exceptions=True)
    _background_tasks.clear()


class ScanCardService:
    """Manages persistence and retrieval of scanned business card contacts."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.contacts = db["contacts"]
        self.card_bucket = AsyncIOMotorGridFSBucket(db, bucket_name="card_images")

    def _schedule_playwright_enrichment(
        self,
        *,
        contact_id: ObjectId,
        user_id: str,
        need_coords: bool,
    ) -> None:
        async def _runner() -> None:
            try:
                await enrich_single_contact(
                    self.db,
                    contact_id=contact_id,
                    user_id=user_id,
                    run_nominatim=need_coords,
                    run_playwright=True,
                )
            except Exception as exc:
                logger.warning("Background location enrichment failed: %s", exc)

        try:
            task = asyncio.create_task(_runner())
            _background_tasks.add(task)
            task.add_done_callback(_background_tasks.discard)
        except RuntimeError:
            pass

    @staticmethod
    async def _resolve_http_location(
        *,
        address: str,
        area: str,
        company: str,
    ) -> Optional[Tuple[float, float, str, str]]:
        if geocode_with_nominatim is not _DEFAULT_GEOCODE_WITH_NOMINATIM:
            coords = await geocode_with_nominatim(
                address=address,
                area=area,
                company=company,
            )
            if coords is None:
                return None
            return coords[0], coords[1], "street", "nominatim"
        return await geocode_with_nominatim_detailed(
            address=address,
            area=area,
            company=company,
        )

    async def _resolve_save_location_fields(
        self,
        *,
        full_name: str,
        company: str,
        designation: str,
        website: str,
        phone_numbers: list[str],
        address: str,
        raw_area: str,
        raw_plot_no: str,
        raw_latitude: Optional[float],
        raw_longitude: Optional[float],
        raw_map_url: str,
    ) -> Tuple[str, str, Optional[float], Optional[float], str, str, str, bool]:
        area, plot_no = extract_plot_and_area(
            address=address,
            existing_area=raw_area,
            existing_plot_no=raw_plot_no,
        )
        latitude = raw_latitude
        longitude = raw_longitude
        map_url = raw_map_url.strip()
        location_precision = ""
        location_source = ""
        playwright_attempted = False

        if latitude is not None and longitude is not None:
            location_precision = "exact"
            location_source = "manual"
        elif address or area or company:
            http_hit = await self._resolve_http_location(
                address=address,
                area=area,
                company=company,
            )
            if http_hit is not None:
                latitude, longitude, location_precision, location_source = http_hit

        settings = get_settings()
        need_exact = latitude is None or longitude is None or location_precision != "exact"
        if (
            settings.PLAYWRIGHT_LOCATION_ENABLED
            and (need_exact or not map_url)
            and (address or area)
        ):
            try:
                pw_url, pw_coords = await asyncio.wait_for(
                    fetch_location_via_playwright_gemini(
                        {
                            "full_name": full_name,
                            "company": company,
                            "designation": designation,
                            "website": website,
                            "phone_numbers": phone_numbers,
                            "address": address,
                            "area": area,
                            "plot_no": plot_no,
                        },
                        need_coords=need_exact,
                    ),
                    timeout=12.0,
                )
                playwright_attempted = True
                if pw_url and not map_url:
                    map_url = pw_url
                if pw_coords is not None and need_exact:
                    latitude, longitude = pw_coords
                    location_precision = "exact"
                    location_source = "google_maps_playwright"
            except asyncio.TimeoutError:
                logger.info(
                    "Inline Playwright lookup exceeded 12s; finishing enrichment in background."
                )
            except Exception as exc:
                logger.warning("Inline Playwright lookup skipped: %s", exc)

        return (
            area,
            plot_no,
            latitude,
            longitude,
            map_url,
            location_precision,
            location_source,
            playwright_attempted,
        )

    async def save_contact(
        self,
        user_id: str,
        payload: ScannedContactCreate,
        *,
        is_scanned_card: bool = True,
    ) -> ScannedContactResponse:
        if payload.client_request_id:
            existing = await self.contacts.find_one(
                {
                    "user_id": user_id,
                    "client_request_id": payload.client_request_id,
                }
            )
            if existing is not None:
                return ScannedContactResponse(**serialize_contact_document(existing))

        (
            area,
            plot_no,
            latitude,
            longitude,
            map_url,
            location_precision,
            location_source,
            playwright_attempted,
        ) = await self._resolve_save_location_fields(
            full_name=payload.full_name,
            company=payload.company,
            designation=payload.designation,
            website=payload.website,
            phone_numbers=payload.phone_numbers,
            address=payload.address,
            raw_area=payload.area,
            raw_plot_no=payload.plot_no,
            raw_latitude=payload.latitude,
            raw_longitude=payload.longitude,
            raw_map_url=payload.map_url,
        )

        doc = new_contact_document(
            user_id=user_id,
            full_name=payload.full_name,
            company=payload.company,
            designation=payload.designation,
            phone_numbers=payload.phone_numbers,
            email=payload.email,
            website=payload.website,
            address=payload.address,
            other_info=payload.other_info,
            area=area,
            plot_no=plot_no,
            latitude=latitude,
            longitude=longitude,
            map_url=map_url,
            location_precision=location_precision,
            location_source=location_source,
            raw_front_text=payload.raw_front_text,
            raw_back_text=payload.raw_back_text,
            is_scanned_card=is_scanned_card,
            client_request_id=payload.client_request_id,
        )

        try:
            result = await self.contacts.insert_one(doc)
        except DuplicateKeyError:
            if payload.client_request_id:
                existing = await self.contacts.find_one(
                    {
                        "user_id": user_id,
                        "client_request_id": payload.client_request_id,
                    }
                )
                if existing is not None:
                    return ScannedContactResponse(
                        **serialize_contact_document(existing)
                    )
            raise

        doc["_id"] = result.inserted_id
        # Dynamically register newly discovered business category from scan/save
        candidate_category = (payload.designation or "").strip()
        if candidate_category:
            try:
                await ensure_dynamic_business_category(
                    self.db,
                    candidate_category,
                    keyword_hint=(payload.company or "").strip(),
                    source="scan_card" if is_scanned_card else "manual_contact",
                )
            except Exception:
                # Non-fatal: never block contact saving
                pass
        still_needs_upgrade = (
            not map_url
            or latitude is None
            or longitude is None
            or location_precision != "exact"
        )
        if not playwright_attempted and still_needs_upgrade and (
            payload.address or area
        ):
            self._schedule_playwright_enrichment(
                contact_id=result.inserted_id,
                user_id=user_id,
                need_coords=(latitude is None or longitude is None or location_precision != "exact"),
            )
        return ScannedContactResponse(**serialize_contact_document(doc))

    async def get_contact(
        self,
        user_id: str,
        contact_id: str,
    ) -> ScannedContactResponse:
        object_id = self._parse_object_id(contact_id)
        doc = await self.contacts.find_one({"_id": object_id, "user_id": user_id})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Scanned contact not found.",
            )
        return ScannedContactResponse(**serialize_contact_document(doc))

    async def update_contact(
        self,
        user_id: str,
        contact_id: str,
        payload: ScannedContactUpdate,
    ) -> ScannedContactResponse:
        object_id = self._parse_object_id(contact_id)
        (
            area,
            plot_no,
            latitude,
            longitude,
            map_url,
            location_precision,
            location_source,
            playwright_attempted,
        ) = await self._resolve_save_location_fields(
            full_name=payload.full_name,
            company=payload.company,
            designation=payload.designation,
            website=payload.website,
            phone_numbers=payload.phone_numbers,
            address=payload.address,
            raw_area=payload.area,
            raw_plot_no=payload.plot_no,
            raw_latitude=payload.latitude,
            raw_longitude=payload.longitude,
            raw_map_url=payload.map_url,
        )

        updated = await self.contacts.find_one_and_update(
            {"_id": object_id, "user_id": user_id},
            {
                "$set": {
                    "full_name": payload.full_name,
                    "company": payload.company.strip(),
                    "designation": payload.designation.strip(),
                    "phone_numbers": payload.phone_numbers,
                    "email": payload.email,
                    "website": payload.website.strip(),
                    "address": payload.address.strip(),
                    "other_info": payload.other_info.strip(),
                    "area": area,
                    "plot_no": plot_no,
                    "latitude": latitude,
                    "longitude": longitude,
                    "map_url": map_url,
                    "location_precision": location_precision,
                    "location_source": location_source,
                    "updated_at": datetime.now(timezone.utc),
                }
            },
            return_document=ReturnDocument.AFTER,
        )
        if updated is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Scanned contact not found.",
            )
        still_needs_upgrade = (
            not map_url
            or latitude is None
            or longitude is None
            or location_precision != "exact"
        )
        if not playwright_attempted and still_needs_upgrade and (
            payload.address or area
        ):
            self._schedule_playwright_enrichment(
                contact_id=object_id,
                user_id=user_id,
                need_coords=(latitude is None or longitude is None or location_precision != "exact"),
            )
        return ScannedContactResponse(**serialize_contact_document(updated))

    async def upload_card_image(
        self,
        *,
        user_id: str,
        contact_id: str,
        image_bytes: bytes,
        content_type: str,
        filename: str,
    ) -> ScannedContactResponse:
        object_id = self._parse_object_id(contact_id)
        existing = await self.contacts.find_one({"_id": object_id, "user_id": user_id})
        if existing is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Scanned contact not found.",
            )

        old_gridfs_id = str(existing.get("card_image_gridfs_id") or "").strip()
        gridfs_oid = await self.card_bucket.upload_from_stream(
            filename or "business_card.jpg",
            image_bytes,
            metadata={"user_id": user_id, "contact_id": str(object_id), "content_type": content_type},
        )

        updated = await self.contacts.find_one_and_update(
            {"_id": object_id, "user_id": user_id},
            {
                "$set": {
                    "card_image_gridfs_id": str(gridfs_oid),
                    "updated_at": datetime.now(timezone.utc),
                }
            },
            return_document=ReturnDocument.AFTER,
        )
        if old_gridfs_id:
            try:
                await self.card_bucket.delete(ObjectId(old_gridfs_id))
            except Exception:
                pass
        return ScannedContactResponse(**serialize_contact_document(updated))

    async def stream_card_image(
        self,
        *,
        user_id: str,
        contact_id: str,
    ) -> Tuple[bytes, str]:
        object_id = self._parse_object_id(contact_id)
        doc = await self.contacts.find_one({"_id": object_id, "user_id": user_id})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Contact not found.",
            )
        gridfs_id = str(doc.get("card_image_gridfs_id") or "").strip()
        if not gridfs_id:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="No card image stored for this contact.",
            )
        try:
            stream = await self.card_bucket.open_download_stream(ObjectId(gridfs_id))
            data = await stream.read()
            meta = stream.metadata or {}
            content_type = str(meta.get("content_type") or "image/jpeg")
            return data, content_type
        except Exception as exc:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Stored card image could not be loaded.",
            ) from exc

    async def find_duplicate_contact(
        self,
        *,
        user_id: str,
        email: str = "",
        phone_numbers: Optional[list[str]] = None,
    ) -> DuplicateCheckResponse:
        norm_email = (email or "").strip().lower()
        target_phones: set[str] = set()
        for raw in phone_numbers or []:
            digits = "".join(ch for ch in raw if ch.isdigit())
            if len(digits) >= 7:
                target_phones.add(digits[-10:] if len(digits) > 10 else digits)

        if not norm_email and not target_phones:
            return DuplicateCheckResponse(is_duplicate=False)

        if norm_email:
            email_match = await self.contacts.find_one(
                {"user_id": user_id, "email": norm_email}
            )
            if email_match is not None:
                return DuplicateCheckResponse(
                    is_duplicate=True,
                    match_reason=f"Email '{norm_email}' already exists",
                    existing_contact=ScannedContactResponse(
                        **serialize_contact_document(email_match)
                    ),
                )

        if target_phones:
            cursor = self.contacts.find(
                {"user_id": user_id, "phone_numbers": {"$exists": True, "$ne": []}}
            )
            async for doc in cursor:
                for p in doc.get("phone_numbers") or []:
                    digits = "".join(ch for ch in str(p) if ch.isdigit())
                    if len(digits) >= 7:
                        key = digits[-10:] if len(digits) > 10 else digits
                        if key in target_phones:
                            return DuplicateCheckResponse(
                                is_duplicate=True,
                                match_reason=f"Phone number '{p}' already exists",
                                existing_contact=ScannedContactResponse(
                                    **serialize_contact_document(doc)
                                ),
                            )

        return DuplicateCheckResponse(is_duplicate=False)

    @staticmethod
    def _parse_object_id(contact_id: str) -> ObjectId:
        try:
            return ObjectId(contact_id)
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid contact ID format.",
            ) from exc
