import asyncio
import base64
from datetime import datetime, timezone
import hashlib
import logging
import math
import re
import time
from typing import Any, Dict, List, Optional, Tuple

from bson import ObjectId
from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException, status
import httpx
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import DESCENDING, UpdateOne
from pymongo.errors import BulkWriteError

from app.core.config import get_settings
from app.models.contact import (
    LEAD_SOURCE_LEADFINDER,
    new_contact_document,
    serialize_contact_document,
)
from app.schemas.auth import UserResponse
from app.schemas.leadfinder import (
    AdminLeadFinderConfigResponse,
    AdminLeadFinderSyncResponse,
    AdminUserLeadFinderKeyItem,
    AdminUserLeadFinderKeyUpdateRequest,
    DashboardLeadFeedItem,
    DashboardLeadsFeedResponse,
    LeadFinderSyncLogItem,
    LeadFinderSyncSummary,
    UserLeadFinderStatusResponse,
    UserLeadFinderSyncResponse,
)
from app.schemas.scan_card import ScannedContactResponse
from app.services.activity_log_service import log_activity
from app.services.location_service import (
    _find_installed_chromium_executable,
    extract_plot_and_area,
    geocode_with_nominatim_detailed,
    resolve_contact_location,
)

logger = logging.getLogger("aix_connect.leadfinder")

PROVIDER_NAME = "leadfinder_agent"
_DEFAULT_RESOLVE_CONTACT_LOCATION = resolve_contact_location
_leadfinder_enrichment_tasks: Dict[str, asyncio.Task[Any]] = {}


async def cancel_leadfinder_enrichment_tasks() -> None:
    """Cancel and await all running LeadFinder background Playwright enrichment tasks."""
    tasks = [t for t in _leadfinder_enrichment_tasks.values() if not t.done()]
    if not tasks:
        _leadfinder_enrichment_tasks.clear()
        return
    for task in tasks:
        task.cancel()
    await asyncio.gather(*tasks, return_exceptions=True)
    _leadfinder_enrichment_tasks.clear()


async def _run_leadfinder_enrichment_job(
    db: AsyncIOMotorDatabase,
    *,
    user_id: str,
    candidates: List[Dict[str, Any]],
) -> None:
    """
    Sequentially resolve canonical Google Maps links and missing coordinates
    one-by-one using Playwright (gemini.google.com + Google Maps fallback)
    and HTTP geocoding, persisting updates per lead to MongoDB.
    """
    contacts_col = db["contacts"]
    cache_col = db["leadfinder_leads_cache"]
    geo_col = db["geocode_cache"]
    jobs_col = db["leadfinder_enrichment_jobs"]

    completed = 0
    updated = 0
    error_message: Optional[str] = None
    has_playwright = (
        resolve_contact_location is not _DEFAULT_RESOLVE_CONTACT_LOCATION
        or _find_installed_chromium_executable() is not None
    )
    if not has_playwright:
        error_message = (
            "Playwright Chromium browser binary is not installed on the server; "
            "using HTTP address geocoding only."
        )

    try:
        for doc in candidates:
            lead_label = str(doc.get("full_name") or doc.get("company") or "").strip()
            await jobs_col.update_one(
                {"user_id": user_id},
                {
                    "$set": {
                        "current_lead": lead_label[:120],
                        "updated_at": datetime.now(timezone.utc),
                    }
                },
            )

            try:
                orig_lat = doc.get("latitude")
                orig_lng = doc.get("longitude")
                has_orig_coords = orig_lat is not None and orig_lng is not None
                orig_src = str(doc.get("location_source") or "").strip().lower()
                orig_url = str(doc.get("map_url") or "").strip()

                probe = dict(doc)
                # Clear generic search/?api=1&query=... URL in probe so Playwright resolves
                # the canonical /maps/place/ URL via Gemini / Google Maps when available.
                if "/maps/place/" not in orig_url:
                    probe["map_url"] = ""

                result = await resolve_contact_location(
                    probe,
                    run_nominatim=True,
                    run_playwright=has_playwright,
                    force=False,
                )

                patch: Dict[str, Any] = {}
                new_area = str(result.get("area") or "").strip()
                new_plot = str(result.get("plot_no") or "").strip()
                new_url = str(result.get("map_url") or "").strip()
                new_lat = result.get("latitude")
                new_lng = result.get("longitude")
                new_prec = str(result.get("location_precision") or "").strip()
                new_src = str(result.get("location_source") or "").strip()

                if new_area and not str(doc.get("area") or "").strip():
                    patch["area"] = new_area
                if new_plot and not str(doc.get("plot_no") or "").strip():
                    patch["plot_no"] = new_plot

                if new_url and ("/maps/place/" in new_url or not orig_url):
                    patch["map_url"] = new_url

                # Never degrade already verified coordinates from LeadFinder API,
                # but fill missing coords or upgrade non-LeadFinder coarse coords.
                coords_valid = (
                    isinstance(new_lat, (int, float))
                    and isinstance(new_lng, (int, float))
                )
                if coords_valid and (not has_orig_coords or orig_src != "leadfinder_api"):
                    patch["latitude"] = float(new_lat)
                    patch["longitude"] = float(new_lng)
                    patch["location_precision"] = new_prec or "exact"
                    patch["location_source"] = new_src or "google_maps_playwright"
                    patch["geocode_attempted"] = True
                    if not patch.get("map_url") and not orig_url:
                        patch["map_url"] = (
                            f"https://www.google.com/maps/search/?api=1&query="
                            f"{float(new_lat)},{float(new_lng)}"
                        )

                if patch:
                    now = datetime.now(timezone.utc)
                    patch["updated_at"] = now
                    await contacts_col.update_one({"_id": doc["_id"]}, {"$set": patch})
                    ext_id = str(doc.get("external_lead_id") or "").strip()
                    if ext_id:
                        cache_patch = {
                            k: v
                            for k, v in patch.items()
                            if k
                            in {
                                "latitude",
                                "longitude",
                                "map_url",
                                "location_precision",
                                "location_source",
                                "area",
                                "plot_no",
                                "updated_at",
                            }
                        }
                        if cache_patch:
                            await cache_col.update_one(
                                {"external_lead_id": ext_id},
                                {"$set": cache_patch},
                            )
                    addr_key = str(doc.get("address") or "").strip().lower()
                    if (
                        addr_key
                        and "latitude" in patch
                        and "longitude" in patch
                    ):
                        await geo_col.update_one(
                            {"address_key": addr_key},
                            {
                                "$set": {
                                    "address_key": addr_key,
                                    "found": True,
                                    "latitude": patch["latitude"],
                                    "longitude": patch["longitude"],
                                    "precision": patch.get("location_precision", "exact"),
                                    "source": patch.get("location_source", "playwright"),
                                    "updated_at": now,
                                }
                            },
                            upsert=True,
                        )
                    updated += 1
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                logger.warning(
                    "LeadFinder enrichment skipped for lead '%s': %s",
                    doc.get("external_lead_id") or doc.get("_id"),
                    exc,
                )

            completed += 1
            await jobs_col.update_one(
                {"user_id": user_id},
                {
                    "$set": {
                        "completed": completed,
                        "updated": updated,
                        "error": error_message,
                        "updated_at": datetime.now(timezone.utc),
                    }
                },
            )
            await asyncio.sleep(0.05)
    except asyncio.CancelledError:
        error_message = error_message or "Enrichment cancelled during server shutdown."
        raise
    finally:
        current_task = _leadfinder_enrichment_tasks.get(user_id)
        if current_task is asyncio.current_task():
            _leadfinder_enrichment_tasks.pop(user_id, None)
        try:
            now = datetime.now(timezone.utc)
            await jobs_col.update_one(
                {"user_id": user_id},
                {
                    "$set": {
                        "in_progress": False,
                        "completed": completed,
                        "updated": updated,
                        "current_lead": "",
                        "error": error_message,
                        "updated_at": now,
                        "finished_at": now,
                    }
                },
            )
        except Exception:
            pass
_PLUS_CODE_PREFIX_RE = re.compile(r"^[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,4}[\s,]+", re.IGNORECASE)
_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_MAX_PAGES_PER_SYNC = 250
_MAX_INLINE_GEOCODES = 15


def _get_fernet() -> Fernet:
    """Derive deterministic Fernet cipher from configured encryption key or JWT secret."""
    settings = get_settings()
    raw_secret = (settings.INTEGRATION_ENCRYPTION_KEY or "").strip()
    if raw_secret:
        try:
            # Accept an already valid Fernet key directly
            return Fernet(raw_secret.encode("utf-8"))
        except Exception:
            digest = hashlib.sha256(raw_secret.encode("utf-8")).digest()
            return Fernet(base64.urlsafe_b64encode(digest))
    seed = f"{settings.JWT_SECRET_KEY}::aix_connect_integration_secret_v1"
    digest = hashlib.sha256(seed.encode("utf-8")).digest()
    return Fernet(base64.urlsafe_b64encode(digest))


def encrypt_api_key(api_key: str) -> str:
    """Encrypt a plaintext API key using authenticated Fernet symmetric encryption."""
    cleaned = api_key.strip()
    if not cleaned:
        raise ValueError("API key cannot be empty.")
    token = _get_fernet().encrypt(cleaned.encode("utf-8"))
    return token.decode("utf-8")


def decrypt_api_key(encrypted_token: str) -> str:
    """Decrypt a stored encrypted API key safely."""
    if not encrypted_token:
        raise ValueError("API key is not configured.")
    try:
        raw = _get_fernet().decrypt(encrypted_token.encode("utf-8"))
        return raw.decode("utf-8")
    except InvalidToken as exc:
        raise ValueError(
            "Stored API key could not be decrypted. Please re-enter and save the API key."
        ) from exc


def mask_api_key(raw_key: str) -> str:
    """Produce a safe non-reversible display mask for an API key."""
    cleaned = (raw_key or "").strip()
    if not cleaned:
        return ""
    if len(cleaned) <= 8:
        return "••••" + cleaned[-2:]
    return f"{cleaned[:8]}••••{cleaned[-4:]}"


def _clean_digits(phone: str) -> str:
    digits = "".join(ch for ch in (phone or "") if ch.isdigit())
    if len(digits) > 10 and digits.startswith("91"):
        return digits[-10:]
    if len(digits) > 10 and digits.startswith("0"):
        return digits.lstrip("0")
    return digits


def _canonical_phone_key(phone: str) -> str:
    digits = "".join(ch for ch in (phone or "") if ch.isdigit())
    if len(digits) >= 10:
        return digits[-10:]
    return digits if len(digits) >= 7 else ""


def _canonical_name_key(name: str) -> str:
    return " ".join(re.sub(r"[^a-z0-9]+", " ", (name or "").lower()).split())


def _merge_phone_numbers(raw: Dict[str, Any]) -> List[str]:
    """Merge primary_phone, phone, whatsapp_number, all_phones, phones cleanly."""
    candidates: List[str] = []
    for key in ("primary_phone", "phone", "whatsapp_number"):
        val = raw.get(key)
        if isinstance(val, str) and val.strip():
            candidates.append(val.strip())
    for list_key in ("all_phones", "phones"):
        vals = raw.get(list_key)
        if isinstance(vals, list):
            for item in vals:
                if item is not None and str(item).strip():
                    candidates.append(str(item).strip())

    seen_keys: set[str] = set()
    unique: List[str] = []
    for phone in candidates:
        cleaned = " ".join(phone.split()).strip()
        if not cleaned:
            continue
        digits = _clean_digits(cleaned)
        dedupe_key = digits if len(digits) >= 7 else cleaned.lower()
        if dedupe_key not in seen_keys:
            seen_keys.add(dedupe_key)
            unique.append(cleaned[:40])
    return unique[:10]


def _parse_valid_coords(raw_lat: Any, raw_lng: Any) -> Optional[Tuple[float, float]]:
    if raw_lat is None or raw_lng is None:
        return None
    try:
        lat = float(raw_lat)
        lng = float(raw_lng)
    except (TypeError, ValueError):
        return None
    if not (math.isfinite(lat) and math.isfinite(lng)):
        return None
    if lat == 0.0 and lng == 0.0:
        return None
    if not (-90.0 <= lat <= 90.0 and -180.0 <= lng <= 180.0):
        return None
    return lat, lng


def _build_display_address(raw: Dict[str, Any]) -> Tuple[str, str, str, str]:
    """Build clean display address, geocoding query, area, and plot_no from lead fields."""
    raw_address = " ".join(str(raw.get("address") or "").split()).strip()
    raw_area = " ".join(str(raw.get("area") or "").split()).strip()
    city = " ".join(str(raw.get("city") or "").split()).strip()
    state = " ".join(str(raw.get("state") or "").split()).strip()
    country = " ".join(str(raw.get("country") or "").split()).strip()

    fallback_parts: List[str] = []
    seen_lower: set[str] = set()
    for part in (raw_area, city, state, country):
        if part and part.lower() not in seen_lower:
            seen_lower.add(part.lower())
            fallback_parts.append(part)

    display_address = raw_address if raw_address else ", ".join(fallback_parts)

    extracted_area, extracted_plot = extract_plot_and_area(
        address=raw_address,
        existing_area=raw_area,
        existing_plot_no="",
    )
    area = extracted_area or raw_area or city

    # Build normalized geocoding address (strip Google Plus Code prefixes for OSM Nominatim)
    cleaned_for_geo = _PLUS_CODE_PREFIX_RE.sub("", raw_address).strip(" ,")
    geo_parts: List[str] = []
    geo_seen: set[str] = set()
    for part in (cleaned_for_geo, raw_area, city, state, country):
        if not part:
            continue
        low = part.lower()
        if any(low in existing for existing in geo_seen):
            continue
        geo_seen.add(low)
        geo_parts.append(part)
    geocode_query = ", ".join(geo_parts)

    return display_address[:500], geocode_query[:500], area[:150], extracted_plot[:80]


def normalize_lead_record(raw: Any) -> Optional[Dict[str, Any]]:
    """Validate and normalize a single LeadFinderAgent API lead object."""
    if not isinstance(raw, dict):
        return None
    ext_id = str(raw.get("id") or "").strip()
    if not ext_id:
        return None

    name = " ".join(str(raw.get("name") or "").split()).strip()
    business_name = " ".join(str(raw.get("business_name") or "").split()).strip()
    full_name = (name or business_name)[:120]
    company = (business_name or name)[:150]
    if not full_name:
        return None

    category = " ".join(str(raw.get("category") or "").split()).strip()[:150]
    source_user_id = str(raw.get("user_id") or "").strip()
    phones = _merge_phone_numbers(raw)

    raw_email = str(raw.get("email") or "").strip().lower()
    email = raw_email[:254] if raw_email and _EMAIL_RE.match(raw_email) else ""

    website = str(raw.get("website") or "").strip()[:255]
    display_address, geocode_query, area, plot_no = _build_display_address(raw)
    coords = _parse_valid_coords(raw.get("latitude"), raw.get("longitude"))

    lat = coords[0] if coords else None
    lng = coords[1] if coords else None
    map_url = (
        f"https://www.google.com/maps/search/?api=1&query={lat},{lng}"
        if coords is not None
        else ""
    )
    location_precision = "exact" if coords is not None else ""
    location_source = "leadfinder_api" if coords is not None else ""

    note_parts: List[str] = ["Source: LeadFinderAgent"]
    if category:
        note_parts.append(f"Category: {category}")
    whatsapp = str(raw.get("whatsapp_number") or "").strip()
    if whatsapp:
        note_parts.append(f"WhatsApp: {whatsapp}")
    loc_summary = ", ".join(
        p
        for p in (
            str(raw.get("city") or "").strip(),
            str(raw.get("state") or "").strip(),
            str(raw.get("country") or "").strip(),
        )
        if p
    )
    if loc_summary:
        note_parts.append(f"Region: {loc_summary}")
    other_info = " | ".join(note_parts)[:1000]

    hash_payload = "|".join(
        [
            full_name,
            company,
            category,
            ",".join(phones),
            email,
            website,
            display_address,
            area,
            plot_no,
            f"{lat:.7f}" if lat is not None else "",
            f"{lng:.7f}" if lng is not None else "",
        ]
    )
    lead_hash = hashlib.sha256(hash_payload.encode("utf-8")).hexdigest()

    return {
        "external_lead_id": ext_id,
        "source_user_id": source_user_id,
        "full_name": full_name,
        "company": company,
        "designation": category,
        "lead_category": category,
        "phone_numbers": phones,
        "email": email,
        "website": website,
        "address": display_address,
        "geocode_query": geocode_query,
        "area": area,
        "plot_no": plot_no,
        "latitude": lat,
        "longitude": lng,
        "map_url": map_url,
        "location_precision": location_precision,
        "location_source": location_source,
        "other_info": other_info,
        "lead_hash": lead_hash,
    }


class LeadFinderClientError(Exception):
    """Structured error raised when communicating with LeadFinderAgent API."""

    def __init__(
        self,
        message: str,
        *,
        connection_status: str = "connection_failed",
        http_status: int = 502,
    ) -> None:
        super().__init__(message)
        self.message = message
        self.connection_status = connection_status
        self.http_status = http_status


class LeadFinderService:
    """Manages secure LeadFinderAgent configuration, validation, geocoding, and sync."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.configs = db["integration_configs"]
        self.user_configs = db["user_leadfinder_configs"]
        self.cache = db["leadfinder_leads_cache"]
        self.sync_logs = db["leadfinder_sync_logs"]
        self.geocode_cache = db["geocode_cache"]
        self.contacts = db["contacts"]
        self.enrichment_jobs = db["leadfinder_enrichment_jobs"]

    async def _get_target_user_doc(self, user_id: str) -> Dict[str, Any]:
        try:
            oid = ObjectId(user_id)
        except Exception as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid user ID.",
            ) from exc
        doc = await self.users.find_one({"_id": oid})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )
        return doc

    async def _get_user_config_doc(self, user_id: str) -> Optional[Dict[str, Any]]:
        return await self.user_configs.find_one({"user_id": user_id})

    async def _get_recent_logs(self, limit: int = 20) -> List[LeadFinderSyncLogItem]:
        docs = (
            await self.sync_logs.find({})
            .sort("created_at", DESCENDING)
            .limit(limit)
            .to_list(length=limit)
        )
        items: List[LeadFinderSyncLogItem] = []
        for d in docs:
            items.append(
                LeadFinderSyncLogItem(
                    id=str(d["_id"]),
                    trigger_type=str(d.get("trigger_type") or "sync"),
                    triggered_by_user_id=d.get("triggered_by_user_id"),
                    triggered_by_email=str(d.get("triggered_by_email") or ""),
                    target_user_id=d.get("target_user_id"),
                    target_user_email=str(d.get("target_user_email") or ""),
                    status=str(d.get("status") or "success"),
                    connection_status=str(d.get("connection_status") or ""),
                    total_fetched=int(d.get("total_fetched") or 0),
                    imported_count=int(d.get("imported_count") or 0),
                    updated_count=int(d.get("updated_count") or 0),
                    skipped_count=int(d.get("skipped_count") or 0),
                    geocoded_count=int(d.get("geocoded_count") or 0),
                    invalid_count=int(d.get("invalid_count") or 0),
                    error_message=str(d.get("error_message") or ""),
                    duration_ms=int(d.get("duration_ms") or 0),
                    created_at=d["created_at"],
                )
            )
        return items

    async def _build_admin_overview(self) -> AdminLeadFinderConfigResponse:
        cached_count = await self.cache.count_documents({})
        recent_logs = await self._get_recent_logs(limit=20)
        cfg_docs = (
            await self.user_configs.find({})
            .sort("updated_at", DESCENDING)
            .to_list(length=500)
        )

        target_user_ids = [str(d["user_id"]) for d in cfg_docs if d.get("user_id")]
        user_lookup: Dict[str, Dict[str, Any]] = {}
        lf_lead_counts: Dict[str, int] = {}

        if target_user_ids:
            valid_oids: List[ObjectId] = []
            for uid in target_user_ids:
                try:
                    valid_oids.append(ObjectId(uid))
                except Exception:
                    continue
            if valid_oids:
                async for udoc in self.users.find(
                    {"_id": {"$in": valid_oids}},
                    {"full_name": 1, "email": 1, "is_active": 1},
                ):
                    user_lookup[str(udoc["_id"])] = udoc

            async for row in self.contacts.aggregate(
                [
                    {
                        "$match": {
                            "user_id": {"$in": target_user_ids},
                            "lead_source": LEAD_SOURCE_LEADFINDER,
                        }
                    },
                    {"$group": {"_id": "$user_id", "c": {"$sum": 1}}},
                ]
            ):
                lf_lead_counts[str(row["_id"])] = int(row["c"])

        user_items: List[AdminUserLeadFinderKeyItem] = []
        enabled_count = 0
        connected_count = 0
        total_synced_leads = 0
        latest_synced_at: Optional[datetime] = None

        for d in cfg_docs:
            uid = str(d.get("user_id") or "")
            udoc = user_lookup.get(uid)
            has_key = bool(d.get("api_key_encrypted"))
            is_enabled = bool(d.get("is_enabled", False))
            conn_status = str(d.get("connection_status") or "not_configured")
            if not has_key:
                conn_status = "not_configured"
            elif not is_enabled:
                conn_status = "disabled"

            if is_enabled and has_key:
                enabled_count += 1
            if conn_status == "connected" and is_enabled:
                connected_count += 1

            synced_count = lf_lead_counts.get(uid, 0)
            total_synced_leads += synced_count

            last_synced = d.get("last_synced_at")
            if isinstance(last_synced, datetime):
                if latest_synced_at is None or last_synced > latest_synced_at:
                    latest_synced_at = last_synced

            raw_summary = d.get("last_sync_summary")
            summary_obj = (
                LeadFinderSyncSummary(**raw_summary)
                if isinstance(raw_summary, dict)
                else None
            )

            user_items.append(
                AdminUserLeadFinderKeyItem(
                    user_id=uid,
                    user_full_name=str(
                        (udoc.get("full_name") if udoc else d.get("user_full_name")) or ""
                    ),
                    user_email=str(
                        (udoc.get("email") if udoc else d.get("user_email")) or ""
                    ),
                    user_is_active=bool(udoc.get("is_active", True)) if udoc else False,
                    has_api_key=has_key,
                    api_key_masked=str(d.get("api_key_masked") or ""),
                    is_enabled=is_enabled,
                    connection_status=conn_status,  # type: ignore[arg-type]
                    last_error=str(d.get("last_error") or ""),
                    last_validated_at=d.get("last_validated_at"),
                    last_synced_at=last_synced,
                    synced_leads_count=synced_count,
                    last_sync_summary=summary_obj,
                    updated_at=d.get("updated_at"),
                )
            )

        user_items.sort(key=lambda item: item.user_full_name.lower() or item.user_email.lower())
        overall_status = (
            "connected"
            if connected_count > 0
            else (
                "disabled"
                if (len(user_items) > 0 and enabled_count == 0)
                else ("connection_failed" if len(user_items) > 0 else "not_configured")
            )
        )

        return AdminLeadFinderConfigResponse(
            provider=PROVIDER_NAME,
            is_enabled=enabled_count > 0,
            has_api_key=len(user_items) > 0,
            allow_all_users=False,
            allowed_user_emails=[u.user_email for u in user_items if u.is_enabled and u.user_email],
            connection_status=overall_status,  # type: ignore[arg-type]
            last_synced_at=latest_synced_at,
            cached_leads_count=cached_count,
            total_configured_users=len(user_items),
            enabled_users_count=enabled_count,
            connected_users_count=connected_count,
            total_synced_leads_count=total_synced_leads,
            user_configs=user_items,
            recent_logs=recent_logs,
        )

    async def get_admin_config(self) -> AdminLeadFinderConfigResponse:
        return await self._build_admin_overview()

    async def fetch_leads_from_upstream(
        self,
        api_key: str,
    ) -> Tuple[List[Dict[str, Any]], int]:
        """Fetch all authorized leads from LeadFinderAgent API with pagination and retry handling."""
        settings = get_settings()
        base_url = settings.LEADFINDER_API_BASE_URL.rstrip("/")
        url = f"{base_url}/api/v1/ai-x/leads"
        headers = {
            "Authorization": f"Bearer {api_key.strip()}",
            "Accept": "application/json",
        }
        timeout = httpx.Timeout(settings.LEADFINDER_TIMEOUT_SECONDS, connect=10.0)

        all_raw_leads: List[Dict[str, Any]] = []
        seen_ids: set[str] = set()
        page = 1
        total_pages = 1

        async with httpx.AsyncClient(timeout=timeout) as client:
            while page <= total_pages and page <= _MAX_PAGES_PER_SYNC:
                params: Dict[str, Any] = {"all": "true"}
                if page > 1:
                    params["page"] = page

                resp = await self._request_with_retries(
                    client, url, headers=headers, params=params
                )
                payload = self._validate_upstream_response(resp)
                batch = payload.get("data") or []

                new_in_batch = 0
                for item in batch:
                    if isinstance(item, dict):
                        item_id = str(item.get("id") or "").strip()
                        if item_id:
                            if item_id in seen_ids:
                                continue
                            seen_ids.add(item_id)
                        all_raw_leads.append(item)
                        new_in_batch += 1

                pagination = payload.get("pagination")
                if isinstance(pagination, dict):
                    raw_tp = pagination.get("total_pages")
                    if isinstance(raw_tp, int) and raw_tp > 1:
                        total_pages = min(raw_tp, _MAX_PAGES_PER_SYNC)
                if page > 1 and new_in_batch == 0:
                    # Guard against servers ignoring `page` when `all=true`
                    break
                page += 1

        normalized: List[Dict[str, Any]] = []
        invalid_count = 0
        for raw in all_raw_leads:
            norm = normalize_lead_record(raw)
            if norm is None:
                invalid_count += 1
                continue
            normalized.append(norm)
        return normalized, invalid_count

    async def _request_with_retries(
        self,
        client: httpx.AsyncClient,
        url: str,
        *,
        headers: Dict[str, str],
        params: Dict[str, Any],
    ) -> httpx.Response:
        max_attempts = 3
        for attempt in range(1, max_attempts + 1):
            try:
                resp = await client.get(url, headers=headers, params=params)
            except httpx.TimeoutException as exc:
                if attempt < max_attempts:
                    await asyncio.sleep(0.6 * attempt)
                    continue
                raise LeadFinderClientError(
                    "LeadFinderAgent API request timed out.",
                    connection_status="connection_failed",
                    http_status=504,
                ) from exc
            except httpx.HTTPError as exc:
                if attempt < max_attempts:
                    await asyncio.sleep(0.5 * attempt)
                    continue
                raise LeadFinderClientError(
                    "Unable to connect to LeadFinderAgent API.",
                    connection_status="connection_failed",
                    http_status=502,
                ) from exc

            if resp.status_code in (401, 403):
                msg = self._safe_upstream_error_message(
                    resp, default="Invalid LeadFinderAgent API key."
                )
                raise LeadFinderClientError(
                    msg,
                    connection_status="invalid_api_key",
                    http_status=502,
                )
            if resp.status_code == 429:
                if attempt < max_attempts:
                    retry_after = resp.headers.get("Retry-After", "")
                    delay = min(float(retry_after), 5.0) if retry_after.isdigit() else 1.0 * attempt
                    await asyncio.sleep(delay)
                    continue
                raise LeadFinderClientError(
                    "LeadFinderAgent API rate limit reached. Please retry shortly.",
                    connection_status="connection_failed",
                    http_status=429,
                )
            if resp.status_code >= 500:
                if attempt < max_attempts:
                    await asyncio.sleep(0.8 * attempt)
                    continue
                raise LeadFinderClientError(
                    f"LeadFinderAgent server returned HTTP {resp.status_code}.",
                    connection_status="connection_failed",
                    http_status=502,
                )
            if resp.status_code >= 400:
                msg = self._safe_upstream_error_message(
                    resp,
                    default=f"LeadFinderAgent API rejected request (HTTP {resp.status_code}).",
                )
                raise LeadFinderClientError(
                    msg,
                    connection_status="connection_failed",
                    http_status=502,
                )
            return resp

        raise LeadFinderClientError(
            "Unable to connect to LeadFinderAgent API.",
            connection_status="connection_failed",
            http_status=502,
        )

    @staticmethod
    def _safe_upstream_error_message(resp: httpx.Response, default: str) -> str:
        try:
            body = resp.json()
            if isinstance(body, dict):
                err = body.get("error")
                if isinstance(err, dict) and err.get("message"):
                    return str(err["message"])[:200]
                if body.get("message"):
                    return str(body["message"])[:200]
        except Exception:
            pass
        return default

    @staticmethod
    def _validate_upstream_response(resp: httpx.Response) -> Dict[str, Any]:
        try:
            payload = resp.json()
        except Exception as exc:
            raise LeadFinderClientError(
                "LeadFinderAgent API returned an invalid non-JSON response.",
                connection_status="connection_failed",
                http_status=502,
            ) from exc

        if not isinstance(payload, dict):
            raise LeadFinderClientError(
                "LeadFinderAgent API returned an unexpected payload format.",
                connection_status="connection_failed",
                http_status=502,
            )

        if payload.get("success") is not True:
            msg = str(payload.get("message") or "LeadFinderAgent API reported an error.")[:200]
            err_code = ""
            if isinstance(payload.get("error"), dict):
                err_code = str(payload["error"].get("code") or "").upper()
            is_auth_err = (
                err_code in {"UNAUTHORIZED", "FORBIDDEN", "INVALID_API_KEY"}
                or "api key" in msg.lower()
                or "unauthorized" in msg.lower()
            )
            raise LeadFinderClientError(
                msg,
                connection_status="invalid_api_key" if is_auth_err else "connection_failed",
                http_status=502,
            )

        data = payload.get("data")
        if not isinstance(data, list):
            raise LeadFinderClientError(
                "LeadFinderAgent API response is missing the leads list.",
                connection_status="connection_failed",
                http_status=502,
            )
        return payload

    async def _resolve_missing_coordinates_with_cache(
        self,
        leads: List[Dict[str, Any]],
        *,
        owner_user_id: Optional[str] = None,
    ) -> int:
        """
        Geocode only leads missing valid coordinates that have a sufficient address,
        reusing `geocode_cache` and per-owner `leadfinder_leads_cache` entries.
        """
        missing = [
            lead
            for lead in leads
            if (lead["latitude"] is None or lead["longitude"] is None)
            and lead["geocode_query"]
        ]
        if not missing:
            return 0

        # Check cached lead coordinates for the same user key owner first
        ext_ids = [lead["external_lead_id"] for lead in missing]
        cached_leads: Dict[str, Dict[str, Any]] = {}
        cache_filter: Dict[str, Any] = {"external_lead_id": {"$in": ext_ids}}
        if owner_user_id:
            cache_filter["owner_user_id"] = owner_user_id
        async for cdoc in self.cache.find(
            cache_filter,
            {"external_lead_id": 1, "latitude": 1, "longitude": 1, "map_url": 1, "location_precision": 1, "location_source": 1},
        ):
            cached_leads[str(cdoc["external_lead_id"])] = cdoc

        still_missing: List[Dict[str, Any]] = []
        for lead in missing:
            cached = cached_leads.get(lead["external_lead_id"])
            if cached and cached.get("latitude") is not None and cached.get("longitude") is not None:
                lead["latitude"] = float(cached["latitude"])
                lead["longitude"] = float(cached["longitude"])
                lead["map_url"] = str(cached.get("map_url") or "")
                lead["location_precision"] = str(cached.get("location_precision") or "street")
                lead["location_source"] = str(cached.get("location_source") or "geocode_cache")
            else:
                still_missing.append(lead)

        if not still_missing:
            return 0

        address_keys = list({lead["geocode_query"].lower() for lead in still_missing})
        geo_hits: Dict[str, Dict[str, Any]] = {}
        async for gdoc in self.geocode_cache.find({"address_key": {"$in": address_keys}}):
            geo_hits[str(gdoc["address_key"])] = gdoc

        geocoded_now = 0
        new_lookups = 0
        now = datetime.now(timezone.utc)

        for lead in still_missing:
            addr_key = lead["geocode_query"].lower()
            cached_geo = geo_hits.get(addr_key)
            if cached_geo is not None:
                if (
                    cached_geo.get("found")
                    and cached_geo.get("latitude") is not None
                    and cached_geo.get("longitude") is not None
                ):
                    lat = float(cached_geo["latitude"])
                    lng = float(cached_geo["longitude"])
                    lead["latitude"] = lat
                    lead["longitude"] = lng
                    lead["location_precision"] = str(cached_geo.get("precision") or "street")
                    lead["location_source"] = str(cached_geo.get("source") or "nominatim")
                    lead["map_url"] = f"https://www.google.com/maps/search/?api=1&query={lat},{lng}"
                continue

            if new_lookups >= _MAX_INLINE_GEOCODES:
                continue
            new_lookups += 1

            hit = None
            try:
                hit = await geocode_with_nominatim_detailed(
                    address=lead["geocode_query"],
                    area=lead["area"],
                    company=lead["company"],
                )
            except Exception as exc:
                logger.warning("Lead geocoding skipped for '%s': %s", addr_key[:60], exc)

            if hit is not None:
                lat, lng, prec, src = hit
                lead["latitude"] = lat
                lead["longitude"] = lng
                lead["location_precision"] = prec
                lead["location_source"] = src
                lead["map_url"] = f"https://www.google.com/maps/search/?api=1&query={lat},{lng}"
                geocoded_now += 1
                geo_doc = {
                    "address_key": addr_key,
                    "found": True,
                    "latitude": lat,
                    "longitude": lng,
                    "precision": prec,
                    "source": src,
                    "updated_at": now,
                }
            else:
                geo_doc = {
                    "address_key": addr_key,
                    "found": False,
                    "latitude": None,
                    "longitude": None,
                    "precision": "",
                    "source": "geocode_unavailable",
                    "updated_at": now,
                }

            geo_hits[addr_key] = geo_doc
            await self.geocode_cache.update_one(
                {"address_key": addr_key},
                {"$set": geo_doc},
                upsert=True,
            )

        return geocoded_now

    async def _upsert_cache(
        self,
        leads: List[Dict[str, Any]],
        synced_at: datetime,
        *,
        owner_user_id: str = "",
    ) -> Tuple[int, int, int]:
        """Update LeadFinder cache incrementally and return (new, updated, skipped)."""
        if not leads:
            return 0, 0, 0

        existing_hashes: Dict[str, Tuple[str, bool]] = {}
        ext_ids = [lead["external_lead_id"] for lead in leads]
        async for doc in self.cache.find(
            {"external_lead_id": {"$in": ext_ids}},
            {"external_lead_id": 1, "lead_hash": 1, "latitude": 1},
        ):
            existing_hashes[str(doc["external_lead_id"])] = (
                str(doc.get("lead_hash") or ""),
                doc.get("latitude") is not None,
            )

        ops: List[UpdateOne] = []
        imported = 0
        updated = 0
        skipped = 0

        for lead in leads:
            ext_id = lead["external_lead_id"]
            existing = existing_hashes.get(ext_id)
            if existing is None:
                imported += 1
            else:
                old_hash, had_coords = existing
                coords_upgraded = not had_coords and lead["latitude"] is not None
                if old_hash != lead["lead_hash"] or coords_upgraded:
                    updated += 1
                else:
                    skipped += 1
                    continue

            set_doc = {
                **lead,
                "synced_at": synced_at,
                "updated_at": synced_at,
            }
            if owner_user_id:
                set_doc["owner_user_id"] = owner_user_id

            ops.append(
                UpdateOne(
                    {"external_lead_id": ext_id},
                    {
                        "$set": set_doc,
                        "$setOnInsert": {"created_at": synced_at},
                    },
                    upsert=True,
                )
            )

        if ops:
            await self.cache.bulk_write(ops, ordered=False)
        return imported, updated, skipped

    async def _sync_leads_to_user_contacts(
        self,
        *,
        user_id: str,
        leads: List[Dict[str, Any]],
        synced_at: datetime,
    ) -> Tuple[int, int, int]:
        """Idempotently upsert normalized LeadFinder leads into a user's `contacts` collection."""
        if not leads:
            return 0, 0, 0

        existing_by_ext: Dict[str, Dict[str, Any]] = {}
        existing_by_email: Dict[str, Dict[str, Any]] = {}
        existing_by_phone: Dict[str, Dict[str, Any]] = {}
        existing_by_name: Dict[str, Dict[str, Any]] = {}

        async for doc in self.contacts.find(
            {"user_id": user_id},
            {
                "_id": 1,
                "external_lead_id": 1,
                "client_request_id": 1,
                "external_lead_hash": 1,
                "full_name": 1,
                "email": 1,
                "phone_numbers": 1,
                "latitude": 1,
                "longitude": 1,
                "location_precision": 1,
                "map_url": 1,
                "address": 1,
                "area": 1,
                "plot_no": 1,
                "website": 1,
                "company": 1,
                "lead_category": 1,
                "lead_source": 1,
            },
        ):
            ext_id = str(doc.get("external_lead_id") or "").strip()
            if not ext_id:
                req_id = str(doc.get("client_request_id") or "")
                if req_id.startswith("leadfinder:"):
                    ext_id = req_id.split("leadfinder:", 1)[1].strip()
            if ext_id:
                existing_by_ext[ext_id] = doc

            em = str(doc.get("email") or "").strip().lower()
            if em:
                existing_by_email[em] = doc

            nk = _canonical_name_key(str(doc.get("full_name") or doc.get("company") or ""))
            if nk:
                existing_by_name.setdefault(nk, doc)
            for ph in doc.get("phone_numbers") or []:
                pk = _canonical_phone_key(str(ph))
                if pk:
                    existing_by_phone.setdefault(pk, doc)

        update_ops: List[UpdateOne] = []
        new_docs: List[Dict[str, Any]] = []
        imported = 0
        updated = 0
        skipped = 0

        for lead in leads:
            ext_id = lead["external_lead_id"]
            existing = existing_by_ext.get(ext_id)
            if existing is not None:
                old_hash = str(existing.get("external_lead_hash") or "")
                had_coords = (
                    existing.get("latitude") is not None
                    and existing.get("longitude") is not None
                )
                coords_upgraded = not had_coords and lead["latitude"] is not None
                if old_hash != lead["lead_hash"] or coords_upgraded:
                    update_fields: Dict[str, Any] = {
                        "full_name": lead["full_name"],
                        "company": lead["company"],
                        "designation": lead["designation"],
                        "lead_category": lead["lead_category"],
                        "phone_numbers": lead["phone_numbers"],
                        "email": lead["email"],
                        "website": lead["website"],
                        "address": lead["address"],
                        "area": lead["area"],
                        "plot_no": lead["plot_no"],
                        "other_info": lead["other_info"],
                        "external_lead_hash": lead["lead_hash"],
                        "external_lead_id": ext_id,
                        "external_source_user_id": lead["source_user_id"],
                        "lead_source": LEAD_SOURCE_LEADFINDER,
                        "synced_at": synced_at,
                        "updated_at": synced_at,
                    }
                    if lead["latitude"] is not None and lead["longitude"] is not None:
                        update_fields["latitude"] = lead["latitude"]
                        update_fields["longitude"] = lead["longitude"]
                        update_fields["map_url"] = lead["map_url"]
                        update_fields["location_precision"] = lead["location_precision"]
                        update_fields["location_source"] = lead["location_source"]
                    update_ops.append(
                        UpdateOne({"_id": existing["_id"]}, {"$set": update_fields})
                    )
                    updated += 1
                else:
                    skipped += 1
                continue

            # Secondary duplicate detection against manual/scanned/other-source contacts
            dup_doc = None
            if lead["email"] and lead["email"] in existing_by_email:
                dup_doc = existing_by_email[lead["email"]]
            if dup_doc is None and lead["phone_numbers"]:
                for ph in lead["phone_numbers"]:
                    pk = _canonical_phone_key(ph)
                    if pk and pk in existing_by_phone:
                        dup_doc = existing_by_phone[pk]
                        break
            if dup_doc is None:
                nk = _canonical_name_key(lead["full_name"] or lead["company"])
                if nk and nk in existing_by_name:
                    dup_doc = existing_by_name[nk]

            if dup_doc is not None:
                # Enrich missing/better fields on existing contact without duplicating
                patch: Dict[str, Any] = {}
                dup_has_coords = (
                    dup_doc.get("latitude") is not None
                    and dup_doc.get("longitude") is not None
                )
                if lead["latitude"] is not None and lead["longitude"] is not None and (
                    not dup_has_coords
                    or (
                        lead["location_precision"] == "exact"
                        and dup_doc.get("location_precision") != "exact"
                    )
                ):
                    patch["latitude"] = lead["latitude"]
                    patch["longitude"] = lead["longitude"]
                    patch["map_url"] = lead["map_url"]
                    patch["location_precision"] = lead["location_precision"]
                    patch["location_source"] = lead["location_source"]
                elif not dup_doc.get("map_url") and lead["map_url"]:
                    patch["map_url"] = lead["map_url"]
                existing_addr = str(dup_doc.get("address") or "").strip()
                if lead["address"] and len(lead["address"]) > len(existing_addr):
                    patch["address"] = lead["address"]
                if not dup_doc.get("area") and lead["area"]:
                    patch["area"] = lead["area"]
                if not dup_doc.get("plot_no") and lead["plot_no"]:
                    patch["plot_no"] = lead["plot_no"]
                if not dup_doc.get("website") and lead["website"]:
                    patch["website"] = lead["website"]
                if not dup_doc.get("email") and lead["email"]:
                    patch["email"] = lead["email"]
                if not dup_doc.get("lead_category") and lead["lead_category"]:
                    patch["lead_category"] = lead["lead_category"]
                if not dup_doc.get("phone_numbers") and lead["phone_numbers"]:
                    patch["phone_numbers"] = lead["phone_numbers"]
                if patch:
                    patch["updated_at"] = synced_at
                    update_ops.append(
                        UpdateOne(
                            {"_id": dup_doc["_id"]},
                            {
                                "$set": patch,
                                "$addToSet": {"lead_sources": LEAD_SOURCE_LEADFINDER},
                            },
                        )
                    )
                    updated += 1
                else:
                    update_ops.append(
                        UpdateOne(
                            {"_id": dup_doc["_id"]},
                            {"$addToSet": {"lead_sources": LEAD_SOURCE_LEADFINDER}},
                        )
                    )
                    skipped += 1
                continue

            doc = new_contact_document(
                user_id=user_id,
                full_name=lead["full_name"],
                company=lead["company"],
                designation=lead["designation"],
                phone_numbers=lead["phone_numbers"],
                email=lead["email"],
                website=lead["website"],
                address=lead["address"],
                other_info=lead["other_info"],
                area=lead["area"],
                plot_no=lead["plot_no"],
                latitude=lead["latitude"],
                longitude=lead["longitude"],
                map_url=lead["map_url"],
                location_precision=lead["location_precision"],
                location_source=lead["location_source"],
                is_scanned_card=False,
                lead_source=LEAD_SOURCE_LEADFINDER,
                external_lead_id=ext_id,
                external_source_user_id=lead["source_user_id"],
                lead_category=lead["lead_category"],
                external_lead_hash=lead["lead_hash"],
                synced_at=synced_at,
                client_request_id=f"leadfinder:{ext_id}",
            )
            doc["geocode_attempted"] = True
            new_docs.append(doc)
            existing_by_ext[ext_id] = doc
            if lead["email"]:
                existing_by_email[lead["email"]] = doc
            nk = _canonical_name_key(lead["full_name"] or lead["company"])
            if nk:
                existing_by_name.setdefault(nk, doc)
            for ph in lead["phone_numbers"]:
                pk = _canonical_phone_key(ph)
                if pk:
                    existing_by_phone.setdefault(pk, doc)
            imported += 1

        if update_ops:
            await self.contacts.bulk_write(update_ops, ordered=False)
        if new_docs:
            try:
                await self.contacts.insert_many(new_docs, ordered=False)
            except BulkWriteError as exc:
                # Duplicate key collisions under concurrent requests are safely counted as skipped
                write_errors = exc.details.get("writeErrors") or []
                dup_errors = sum(1 for e in write_errors if e.get("code") == 11000)
                if dup_errors != len(write_errors):
                    raise
                imported = max(0, imported - dup_errors)
                skipped += dup_errors

        return imported, updated, skipped

    async def _write_sync_log(
        self,
        *,
        trigger_type: str,
        user: UserResponse,
        sync_status: str,
        connection_status: str,
        summary: LeadFinderSyncSummary,
        error_message: str = "",
        target_user_id: Optional[str] = None,
        target_user_email: str = "",
    ) -> None:
        await self.sync_logs.insert_one(
            {
                "trigger_type": trigger_type,
                "triggered_by_user_id": user.id,
                "triggered_by_email": str(user.email).lower(),
                "target_user_id": target_user_id or user.id,
                "target_user_email": (target_user_email or str(user.email)).lower(),
                "status": sync_status,
                "connection_status": connection_status,
                "total_fetched": summary.total_fetched,
                "imported_count": summary.imported_count,
                "updated_count": summary.updated_count,
                "skipped_count": summary.skipped_count,
                "geocoded_count": summary.geocoded_count,
                "invalid_count": summary.invalid_count,
                "error_message": (error_message or "")[:500],
                "duration_ms": summary.duration_ms,
                "created_at": datetime.now(timezone.utc),
            }
        )

    async def update_admin_user_config(
        self,
        target_user_id: str,
        payload: AdminUserLeadFinderKeyUpdateRequest,
        admin: UserResponse,
    ) -> AdminLeadFinderConfigResponse:
        """Assign or update a user's personal LeadFinderAgent API key & enabled state."""
        user_doc = await self._get_target_user_doc(target_user_id)
        uid = str(user_doc["_id"])
        target_email = str(user_doc.get("email") or "").strip().lower()
        target_name = str(user_doc.get("full_name") or "").strip()

        now = datetime.now(timezone.utc)
        existing = await self._get_user_config_doc(uid)

        encrypted_key = existing.get("api_key_encrypted", "") if existing else ""
        masked_key = existing.get("api_key_masked", "") if existing else ""

        incoming_key = (payload.api_key or "").strip()
        if incoming_key:
            encrypted_key = encrypt_api_key(incoming_key)
            masked_key = mask_api_key(incoming_key)

        if not encrypted_key:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Please enter a LeadFinderAgent API key for this user.",
            )

        synced_at = existing.get("last_synced_at") if existing else None
        last_sync_summary = existing.get("last_sync_summary") if existing else None

        if not payload.is_enabled:
            conn_status = "disabled"
            last_error = ""
            validated_at = existing.get("last_validated_at") if existing else None
        elif payload.validate_connection:
            plaintext = decrypt_api_key(encrypted_key)
            conn_status, last_error, leads_fetched, invalid_count = (
                await self._validate_and_fetch_live(plaintext)
            )
            validated_at = now
            if conn_status == "connected":
                try:
                    geocoded_now = await self._resolve_missing_coordinates_with_cache(
                        leads_fetched,
                        owner_user_id=uid,
                    )
                    await self._upsert_cache(
                        leads_fetched,
                        now,
                        owner_user_id=uid,
                    )
                    imported, updated, skipped = await self._sync_leads_to_user_contacts(
                        user_id=uid,
                        leads=leads_fetched,
                        synced_at=now,
                    )
                    synced_at = now
                    last_sync_summary = LeadFinderSyncSummary(
                        total_fetched=len(leads_fetched) + invalid_count,
                        imported_count=imported,
                        updated_count=updated,
                        skipped_count=skipped,
                        geocoded_count=geocoded_now,
                        invalid_count=invalid_count,
                    ).model_dump()
                except Exception as exc:
                    logger.warning(
                        "Initial user lead sync on config save skipped for %s: %s",
                        target_email,
                        exc,
                    )
        else:
            prev_status = str((existing or {}).get("connection_status") or "connected")
            conn_status = "connected" if prev_status in {"disabled", "not_configured"} else prev_status
            last_error = ""
            validated_at = (existing or {}).get("last_validated_at")

        await self.user_configs.update_one(
            {"user_id": uid},
            {
                "$set": {
                    "user_id": uid,
                    "user_email": target_email,
                    "user_full_name": target_name,
                    "api_key_encrypted": encrypted_key,
                    "api_key_masked": masked_key,
                    "is_enabled": bool(payload.is_enabled),
                    "connection_status": conn_status,
                    "last_error": last_error,
                    "last_validated_at": validated_at,
                    "last_synced_at": synced_at,
                    "last_sync_summary": last_sync_summary,
                    "updated_by": admin.id,
                    "updated_at": now,
                },
                "$setOnInsert": {"created_at": now},
            },
            upsert=True,
        )

        await log_activity(
            self.db,
            action="ADMIN_LEADFINDER_USER_CONFIG_UPDATED",
            module="admin",
            status="success" if conn_status in {"connected", "disabled"} else "warning",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=(
                f"Configured LeadFinderAgent API key ({masked_key}) for {target_email} "
                f"(enabled={payload.is_enabled}, status={conn_status})."
            ),
            metadata={
                "target_user_id": uid,
                "target_user_email": target_email,
                "api_key_masked": masked_key,
                "is_enabled": payload.is_enabled,
                "connection_status": conn_status,
            },
        )
        if payload.is_enabled and conn_status == "connected":
            try:
                from app.models.notification import NOTIFICATION_TYPE_LEADFINDER
                from app.services.notifications_service import NotificationsService

                leads_total = (last_sync_summary or {}).get("total_fetched", 0)
                preview = (
                    f"{leads_total} LeadFinderAgent leads are ready on your Map & Contacts."
                    if leads_total
                    else "Your LeadFinderAgent API access is now active. Tap to sync leads."
                )
                await NotificationsService(self.db).create_and_emit_notification(
                    recipient_id=uid,
                    sender_id=admin.id,
                    notif_type=NOTIFICATION_TYPE_LEADFINDER,
                    title="LeadFinderAgent Access Enabled",
                    message_preview=preview,
                    dedupe_key=f"lf_cfg:{uid}:{int(now.timestamp())}",
                )
            except Exception as exc:
                logger.warning("LeadFinder config notification skipped: %s", exc)
        return await self.get_admin_config()

    async def _validate_and_fetch_live(
        self, api_key: str
    ) -> Tuple[str, str, List[Dict[str, Any]], int]:
        try:
            leads, invalid_count = await self.fetch_leads_from_upstream(api_key)
            return "connected", "", leads, invalid_count
        except LeadFinderClientError as exc:
            return exc.connection_status, exc.message, [], 0

    async def _validate_key_live(self, api_key: str) -> Tuple[str, str]:
        conn_status, msg, _, _ = await self._validate_and_fetch_live(api_key)
        return conn_status, msg

    async def validate_admin_user_key(
        self,
        target_user_id: str,
        admin: UserResponse,
        override_api_key: Optional[str] = None,
    ) -> AdminLeadFinderConfigResponse:
        """Validate a specific user's saved or override LeadFinderAgent API key."""
        user_doc = await self._get_target_user_doc(target_user_id)
        uid = str(user_doc["_id"])
        target_email = str(user_doc.get("email") or "").strip().lower()
        target_name = str(user_doc.get("full_name") or "").strip()

        now = datetime.now(timezone.utc)
        doc = await self._get_user_config_doc(uid)
        candidate_key = (override_api_key or "").strip()

        if not candidate_key:
            if not doc or not doc.get("api_key_encrypted"):
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Please enter an API key for this user first.",
                )
            try:
                candidate_key = decrypt_api_key(doc["api_key_encrypted"])
            except ValueError as exc:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail=str(exc),
                ) from exc

        conn_status, last_error = await self._validate_key_live(candidate_key)
        is_enabled = True if doc is None else bool(doc.get("is_enabled", True))
        updates: Dict[str, Any] = {
            "user_id": uid,
            "user_email": target_email,
            "user_full_name": target_name,
            "connection_status": conn_status if is_enabled else "disabled",
            "last_error": last_error,
            "last_validated_at": now,
            "updated_by": admin.id,
            "updated_at": now,
        }
        if override_api_key and override_api_key.strip():
            updates["api_key_encrypted"] = encrypt_api_key(candidate_key)
            updates["api_key_masked"] = mask_api_key(candidate_key)

        await self.user_configs.update_one(
            {"user_id": uid},
            {
                "$set": updates,
                "$setOnInsert": {
                    "is_enabled": True,
                    "created_at": now,
                },
            },
            upsert=True,
        )
        await log_activity(
            self.db,
            action="ADMIN_LEADFINDER_USER_KEY_VALIDATED",
            module="admin",
            status="success" if conn_status == "connected" else "error",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Validated LeadFinderAgent API key for {target_email}: {conn_status}.",
            metadata={"target_user_id": uid, "connection_status": conn_status},
        )
        return await self.get_admin_config()

    async def delete_admin_user_config(
        self,
        target_user_id: str,
        admin: UserResponse,
    ) -> AdminLeadFinderConfigResponse:
        """Remove a user's LeadFinderAgent API key assignment."""
        user_doc = await self._get_target_user_doc(target_user_id)
        uid = str(user_doc["_id"])
        target_email = str(user_doc.get("email") or "").strip().lower()

        res = await self.user_configs.delete_one({"user_id": uid})
        if res.deleted_count == 0:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="No LeadFinderAgent API key configured for this user.",
            )

        await log_activity(
            self.db,
            action="ADMIN_LEADFINDER_USER_KEY_REMOVED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Removed LeadFinderAgent API key for {target_email}.",
            metadata={"target_user_id": uid, "target_user_email": target_email},
        )
        return await self.get_admin_config()

    async def _execute_user_sync_pipeline(
        self,
        *,
        target_user_id: str,
        target_user_email: str,
        api_key: str,
        actor: UserResponse,
        trigger_type: str,
        enqueue_playwright: bool = True,
    ) -> Tuple[
        List[Dict[str, Any]],
        LeadFinderSyncSummary,
        datetime,
        int,
    ]:
        """Shared sync pipeline fetching from LeadFinder API and writing into target user's Contacts."""
        started = time.perf_counter()
        now = datetime.now(timezone.utc)
        try:
            leads, invalid_count = await self.fetch_leads_from_upstream(api_key)
            geocoded_now = await self._resolve_missing_coordinates_with_cache(
                leads,
                owner_user_id=target_user_id,
            )
            await self._upsert_cache(
                leads,
                now,
                owner_user_id=target_user_id,
            )
            imported, updated, skipped = await self._sync_leads_to_user_contacts(
                user_id=target_user_id,
                leads=leads,
                synced_at=now,
            )
            duration_ms = int((time.perf_counter() - started) * 1000)

            summary = LeadFinderSyncSummary(
                total_fetched=len(leads) + invalid_count,
                imported_count=imported,
                updated_count=updated,
                skipped_count=skipped,
                geocoded_count=geocoded_now,
                invalid_count=invalid_count,
                duration_ms=duration_ms,
            )
            await self.user_configs.update_one(
                {"user_id": target_user_id},
                {
                    "$set": {
                        "connection_status": "connected",
                        "last_error": "",
                        "last_validated_at": now,
                        "last_synced_at": now,
                        "last_sync_summary": summary.model_dump(),
                        "updated_at": now,
                    }
                },
            )
            await self._write_sync_log(
                trigger_type=trigger_type,
                user=actor,
                sync_status="success",
                connection_status="connected",
                summary=summary,
                target_user_id=target_user_id,
                target_user_email=target_user_email,
            )
            enrichment_queued = (
                await self._enqueue_user_playwright_enrichment(user_id=target_user_id)
                if enqueue_playwright
                else 0
            )
            return leads, summary, now, enrichment_queued
        except LeadFinderClientError as exc:
            duration_ms = int((time.perf_counter() - started) * 1000)
            empty_summary = LeadFinderSyncSummary(duration_ms=duration_ms)
            await self.user_configs.update_one(
                {"user_id": target_user_id},
                {
                    "$set": {
                        "connection_status": exc.connection_status,
                        "last_error": exc.message,
                        "updated_at": now,
                    }
                },
            )
            await self._write_sync_log(
                trigger_type=trigger_type,
                user=actor,
                sync_status="error",
                connection_status=exc.connection_status,
                summary=empty_summary,
                error_message=exc.message,
                target_user_id=target_user_id,
                target_user_email=target_user_email,
            )
            await log_activity(
                self.db,
                action=(
                    "ADMIN_LEADFINDER_USER_SYNC"
                    if trigger_type == "admin_user_sync"
                    else "USER_LEADFINDER_SYNC"
                ),
                module="admin" if trigger_type == "admin_user_sync" else "leads",
                status="error",
                user_id=actor.id,
                user_email=str(actor.email),
                user_name=actor.full_name,
                detail=f"LeadFinderAgent sync failed for {target_user_email}: {exc.message}",
            )
            raise HTTPException(status_code=exc.http_status, detail=exc.message) from exc

    async def trigger_admin_user_sync(
        self,
        target_user_id: str,
        admin: UserResponse,
    ) -> AdminLeadFinderSyncResponse:
        user_doc = await self._get_target_user_doc(target_user_id)
        uid = str(user_doc["_id"])
        target_email = str(user_doc.get("email") or "").strip().lower()

        doc = await self._get_user_config_doc(uid)
        if doc is None or not doc.get("api_key_encrypted"):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="LeadFinderAgent API key is not configured for this user.",
            )
        if not doc.get("is_enabled", False):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="LeadFinderAgent integration is disabled for this user.",
            )

        try:
            api_key = decrypt_api_key(doc["api_key_encrypted"])
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(exc),
            ) from exc

        leads, summary, now, _ = await self._execute_user_sync_pipeline(
            target_user_id=uid,
            target_user_email=target_email,
            api_key=api_key,
            actor=admin,
            trigger_type="admin_user_sync",
            enqueue_playwright=True,
        )
        await log_activity(
            self.db,
            action="ADMIN_LEADFINDER_USER_SYNC",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=(
                f"Synced {len(leads)} LeadFinderAgent leads for {target_email} "
                f"(new={summary.imported_count}, updated={summary.updated_count}, skipped={summary.skipped_count})."
            ),
            metadata={"target_user_id": uid, "target_user_email": target_email},
        )
        if summary.imported_count > 0 or summary.updated_count > 0:
            try:
                from app.models.notification import NOTIFICATION_TYPE_LEADFINDER
                from app.services.notifications_service import NotificationsService

                await NotificationsService(self.db).create_and_emit_notification(
                    recipient_id=uid,
                    sender_id=admin.id,
                    notif_type=NOTIFICATION_TYPE_LEADFINDER,
                    title="New LeadFinder Leads Synced",
                    message_preview=(
                        f"{summary.imported_count} new, {summary.updated_count} updated "
                        "leads are now available in your Map & Contacts."
                    ),
                    dedupe_key=f"lf_sync:{uid}:{int(now.timestamp())}",
                )
            except Exception as exc:
                logger.warning("LeadFinder sync notification skipped: %s", exc)
        config = await self.get_admin_config()
        return AdminLeadFinderSyncResponse(
            success=True,
            message=f"Synchronized {len(leads)} leads for {target_email}.",
            connection_status="connected",
            summary=summary,
            synced_at=now,
            config=config,
        )

    def _is_user_authorized(
        self, config_doc: Optional[Dict[str, Any]], user: UserResponse
    ) -> Tuple[bool, str]:
        if config_doc is None or not config_doc.get("api_key_encrypted"):
            return (
                False,
                "No LeadFinderAgent API key has been configured for your account by Admin yet.",
            )
        if not config_doc.get("is_enabled", False):
            return False, "LeadFinderAgent integration is currently disabled by Admin for your account."
        if not user.is_active:
            return False, "Your account is inactive."
        return True, ""

    async def _enqueue_user_playwright_enrichment(
        self, *, user_id: str
    ) -> int:
        """
        Queue sequential background Playwright/Gemini + HTTP geocoding enrichment
        for LeadFinder leads missing coordinates or canonical /maps/place/ links.
        """
        settings = get_settings()
        is_mocked = resolve_contact_location is not _DEFAULT_RESOLVE_CONTACT_LOCATION
        if not settings.PLAYWRIGHT_LOCATION_ENABLED and not is_mocked:
            return 0

        existing_task = _leadfinder_enrichment_tasks.get(user_id)
        if existing_task is not None and not existing_task.done():
            job_doc = await self.enrichment_jobs.find_one({"user_id": user_id})
            if job_doc:
                return max(
                    0,
                    int(job_doc.get("total") or 0) - int(job_doc.get("completed") or 0),
                )
            return 0

        candidates: List[Dict[str, Any]] = []
        async for cdoc in self.contacts.find(
            {"user_id": user_id, "lead_source": LEAD_SOURCE_LEADFINDER}
        ):
            addr = str(cdoc.get("address") or "").strip()
            area = str(cdoc.get("area") or "").strip()
            if not addr and not area:
                continue
            has_coords = (
                cdoc.get("latitude") is not None and cdoc.get("longitude") is not None
            )
            map_url = str(cdoc.get("map_url") or "").strip()
            if not has_coords or "/maps/place/" not in map_url:
                candidates.append(cdoc)

        if not candidates:
            return 0

        # Prioritize leads completely missing coordinates first, then canonical map links.
        candidates.sort(
            key=lambda d: (
                0
                if (d.get("latitude") is None or d.get("longitude") is None)
                else 1
            )
        )
        candidates = candidates[:200]

        now = datetime.now(timezone.utc)
        first_label = str(
            candidates[0].get("full_name") or candidates[0].get("company") or ""
        ).strip()
        await self.enrichment_jobs.update_one(
            {"user_id": user_id},
            {
                "$set": {
                    "user_id": user_id,
                    "in_progress": True,
                    "total": len(candidates),
                    "completed": 0,
                    "updated": 0,
                    "current_lead": first_label[:120],
                    "error": None,
                    "started_at": now,
                    "updated_at": now,
                    "finished_at": None,
                }
            },
            upsert=True,
        )
        task = asyncio.create_task(
            _run_leadfinder_enrichment_job(
                self.db,
                user_id=user_id,
                candidates=candidates,
            ),
            name=f"leadfinder-enrichment:{user_id}",
        )
        _leadfinder_enrichment_tasks[user_id] = task
        return len(candidates)

    async def get_user_status(
        self, user: UserResponse
    ) -> UserLeadFinderStatusResponse:
        doc = await self._get_user_config_doc(user.id)
        user_leads_count = await self.contacts.count_documents(
            {"user_id": user.id, "lead_source": LEAD_SOURCE_LEADFINDER}
        )
        job_doc = await self.enrichment_jobs.find_one({"user_id": user.id})
        active_task = _leadfinder_enrichment_tasks.get(user.id)
        task_running = active_task is not None and not active_task.done()
        enrichment_in_progress = bool(
            job_doc and job_doc.get("in_progress") and task_running
        )
        if job_doc and job_doc.get("in_progress") and not task_running:
            await self.enrichment_jobs.update_one(
                {"user_id": user.id},
                {
                    "$set": {
                        "in_progress": False,
                        "current_lead": "",
                        "updated_at": datetime.now(timezone.utc),
                    }
                },
            )

        enrichment_fields: Dict[str, Any] = {
            "enrichment_in_progress": enrichment_in_progress,
            "enrichment_total": int(job_doc.get("total") or 0) if job_doc else 0,
            "enrichment_completed": int(job_doc.get("completed") or 0) if job_doc else 0,
            "enrichment_updated": int(job_doc.get("updated") or 0) if job_doc else 0,
            "enrichment_current_lead": (
                str(job_doc.get("current_lead") or "")
                if (job_doc and enrichment_in_progress)
                else ""
            ),
            "enrichment_error": job_doc.get("error") if job_doc else None,
        }

        if doc is None or not doc.get("api_key_encrypted"):
            return UserLeadFinderStatusResponse(
                is_enabled=False,
                is_configured=False,
                is_authorized=False,
                connection_status="not_configured",
                user_leads_count=user_leads_count,
                message="No LeadFinderAgent API key has been configured for your account by Admin yet.",
                **enrichment_fields,
            )

        is_enabled = bool(doc.get("is_enabled", False))
        authorized, msg = self._is_user_authorized(doc, user)
        conn_status = str(doc.get("connection_status") or "not_configured")
        if not is_enabled:
            conn_status = "disabled"
        return UserLeadFinderStatusResponse(
            is_enabled=is_enabled,
            is_configured=True,
            is_authorized=authorized,
            connection_status=conn_status,  # type: ignore[arg-type]
            last_synced_at=doc.get("last_synced_at"),
            user_leads_count=user_leads_count,
            message=msg,
            **enrichment_fields,
        )

    async def sync_for_user(
        self, user: UserResponse
    ) -> UserLeadFinderSyncResponse:
        doc = await self._get_user_config_doc(user.id)
        authorized, reason = self._is_user_authorized(doc, user)
        if not authorized:
            status_code = (
                status.HTTP_403_FORBIDDEN
                if doc is not None
                else status.HTTP_400_BAD_REQUEST
            )
            raise HTTPException(status_code=status_code, detail=reason)

        assert doc is not None
        try:
            api_key = decrypt_api_key(doc["api_key_encrypted"])
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="LeadFinderAgent credentials need attention from an Administrator.",
            ) from exc

        leads, summary, now, enrichment_queued_count = await self._execute_user_sync_pipeline(
            target_user_id=user.id,
            target_user_email=str(user.email),
            api_key=api_key,
            actor=user,
            trigger_type="user_sync",
            enqueue_playwright=True,
        )
        await log_activity(
            self.db,
            action="USER_LEADFINDER_SYNC",
            module="leads",
            status="success",
            user_id=user.id,
            user_email=str(user.email),
            user_name=user.full_name,
            detail=(
                f"User synced {len(leads)} LeadFinderAgent leads "
                f"(imported={summary.imported_count}, updated={summary.updated_count}, skipped={summary.skipped_count})."
            ),
        )

        cursor = (
            self.contacts.find(
                {"user_id": user.id, "lead_source": LEAD_SOURCE_LEADFINDER}
            )
            .sort("updated_at", DESCENDING)
            .limit(200)
        )
        synced_items: List[ScannedContactResponse] = []
        async for cdoc in cursor:
            synced_items.append(
                ScannedContactResponse(**serialize_contact_document(cdoc))
            )
        total_user_leads = await self.contacts.count_documents(
            {"user_id": user.id, "lead_source": LEAD_SOURCE_LEADFINDER}
        )
        return UserLeadFinderSyncResponse(
            success=True,
            message=(
                f"Synced {len(leads)} leads: {summary.imported_count} imported, "
                f"{summary.updated_count} updated, {summary.skipped_count} already up to date."
            ),
            total_fetched=summary.total_fetched,
            imported_count=summary.imported_count,
            updated_count=summary.updated_count,
            skipped_count=summary.skipped_count,
            geocoded_count=summary.geocoded_count,
            invalid_count=summary.invalid_count,
            total_user_leads=total_user_leads,
            enrichment_queued_count=enrichment_queued_count,
            synced_at=now,
            items=synced_items,
        )

    async def get_dashboard_leads_feed(
        self, user: UserResponse
    ) -> DashboardLeadsFeedResponse:
        config = await self._get_user_config_doc(user.id)
        authorized, _ = self._is_user_authorized(config, user)
        cursor = (
            self.contacts.find(
                {"user_id": user.id, "lead_source": LEAD_SOURCE_LEADFINDER}
            )
            .sort("updated_at", DESCENDING)
            .limit(8)
        )
        items: List[DashboardLeadFeedItem] = []
        async for doc in cursor:
            role_or_biz = str(
                doc.get("lead_category")
                or doc.get("designation")
                or doc.get("company")
                or "Lead"
            )
            items.append(
                DashboardLeadFeedItem(
                    id=str(doc["_id"]),
                    name=str(doc.get("full_name") or ""),
                    business_or_role=role_or_biz,
                    area=str(doc.get("area") or ""),
                    match_reason="LeadFinderAgent",
                    is_connected=True,
                    lead_source=LEAD_SOURCE_LEADFINDER,
                )
            )
        return DashboardLeadsFeedResponse(
            items=items,
            integration_enabled=bool(config and config.get("is_enabled")),
            is_authorized=authorized,
            last_synced_at=config.get("last_synced_at") if config else None,
        )
