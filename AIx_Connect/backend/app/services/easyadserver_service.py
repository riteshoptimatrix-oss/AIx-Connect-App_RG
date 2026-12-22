import asyncio
from datetime import datetime, timezone
import hashlib
import logging
import re
import time
from typing import Any, Dict, List, Optional, Tuple

from bson import ObjectId
from fastapi import HTTPException, status
import httpx
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import DESCENDING, UpdateOne
from pymongo.errors import BulkWriteError

from app.core.config import get_settings
from app.models.contact import (
    LEAD_SOURCE_EASYADSERVER,
    new_contact_document,
    serialize_contact_document,
)
from app.models.notification import NOTIFICATION_TYPE_EASYADSERVER
from app.schemas.auth import UserResponse
from app.schemas.leadfinder import (
    AdminLeadFinderConfigResponse,
    AdminLeadFinderSyncResponse,
    AdminUserLeadFinderKeyItem,
    AdminUserLeadFinderKeyUpdateRequest,
    LeadFinderSyncLogItem,
    LeadFinderSyncSummary,
    UserLeadFinderStatusResponse,
    UserLeadFinderSyncResponse,
)
from app.schemas.scan_card import ScannedContactResponse
from app.services.activity_log_service import log_activity
from app.services.leadfinder_service import (
    LeadFinderClientError,
    _canonical_name_key,
    _canonical_phone_key,
    _clean_digits,
    _parse_valid_coords,
    decrypt_api_key,
    encrypt_api_key,
    mask_api_key,
)
from app.services.location_service import (
    extract_plot_and_area,
    geocode_with_nominatim_detailed,
)
from app.services.notifications_service import NotificationsService

logger = logging.getLogger("aix_connect.easyadserver")

PROVIDER_NAME = "easyadserver"
_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_GMAPS_COORD_RE = re.compile(
    r"!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)"
    r"|@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)"
    r"|[?&](?:q|query)=(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)"
)
_MAX_PAGES_PER_SYNC = 100
_MAX_INLINE_GEOCODES = 15


def _extract_coords_from_map_url(url: str) -> Optional[Tuple[float, float]]:
    """Extract (lat, lng) from a Google Maps URL (e.g. !3d..!4d.. or @lat,lng)."""
    if not url:
        return None
    match = _GMAPS_COORD_RE.search(url)
    if not match:
        return None
    groups = match.groups()
    if groups[0] is not None and groups[1] is not None:
        return _parse_valid_coords(groups[0], groups[1])
    if groups[2] is not None and groups[3] is not None:
        return _parse_valid_coords(groups[2], groups[3])
    if groups[4] is not None and groups[5] is not None:
        return _parse_valid_coords(groups[4], groups[5])
    return None


def _extract_phones(raw: Dict[str, Any]) -> List[str]:
    country_code = _pick_first_str(raw, ("country_code", "dial_code", "isd_code"))
    cc_digits = _clean_digits(country_code)

    candidates: List[str] = []
    for key in (
        "number",
        "phone",
        "primary_phone",
        "phone_number",
        "mobile",
        "mobile_number",
        "contact_number",
        "whatsapp",
        "whatsapp_number",
        "alt_phone",
        "secondary_phone",
    ):
        val = raw.get(key)
        if isinstance(val, str) and val.strip():
            candidates.append(val.strip())
        elif isinstance(val, (int, float)):
            candidates.append(str(int(val)))
    for list_key in ("phones", "all_phones", "phone_numbers"):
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
        # Prepend country_code when EasyAdServer sends separate country_code + bare number
        if (
            cc_digits
            and not cleaned.startswith("+")
            and digits
            and (
                len(digits) == 10
                or (len(digits) < 10 and not digits.startswith(cc_digits))
            )
        ):
            prefix = country_code if country_code.startswith("+") else f"+{cc_digits}"
            cleaned = f"{prefix} {cleaned}"
            digits = _clean_digits(cleaned)
        dedupe_key = digits if len(digits) >= 7 else cleaned.lower()
        if dedupe_key not in seen_keys:
            seen_keys.add(dedupe_key)
            unique.append(cleaned[:40])
    return unique[:10]


def _pick_first_str(raw: Dict[str, Any], keys: Tuple[str, ...]) -> str:
    for key in keys:
        val = raw.get(key)
        if val is not None:
            cleaned = " ".join(str(val).split()).strip()
            if cleaned:
                return cleaned
    return ""


def normalize_easyadserver_record(raw: Any) -> Optional[Dict[str, Any]]:
    """Validate and normalize a single EasyAdServer contact/lead JSON object."""
    if not isinstance(raw, dict):
        return None

    first_name = _pick_first_str(raw, ("first_name", "fname"))
    last_name = _pick_first_str(raw, ("last_name", "lname"))
    combined_name = " ".join(p for p in (first_name, last_name) if p).strip()

    company = _pick_first_str(
        raw,
        ("company", "company_name", "business_name", "organization", "account_name"),
    )[:150]
    name = (
        _pick_first_str(raw, ("full_name", "name", "contact_name"))
        or combined_name
    )[:120]
    full_name = (name or company)[:120]
    if not full_name:
        return None

    phones = _extract_phones(raw)
    raw_email = _pick_first_str(
        raw, ("email", "email_address", "primary_email", "contact_email")
    ).lower()
    email = raw_email[:254] if raw_email and _EMAIL_RE.match(raw_email) else ""

    raw_id = _pick_first_str(raw, ("id", "contact_id", "lead_id", "uuid", "_id"))
    if not raw_id:
        fallback_seed = "|".join([full_name.lower(), email, ",".join(phones)])
        raw_id = hashlib.sha256(fallback_seed.encode("utf-8")).hexdigest()[:24]
    ext_id = f"eas:{raw_id}"

    category = _pick_first_str(
        raw,
        (
            "business_category",
            "category",
            "industry",
            "source",
            "campaign",
            "campaign_name",
            "lead_type",
        ),
    )[:150]
    designation = _pick_first_str(
        raw, ("designation", "job_title", "title", "role")
    )[:120] or category
    website = _pick_first_str(raw, ("website", "url", "company_website"))[:255]

    raw_address = _pick_first_str(
        raw, ("address", "full_address", "street", "street_address", "location")
    )
    raw_area = _pick_first_str(raw, ("area", "locality", "suburb"))
    city = _pick_first_str(raw, ("city", "town"))
    state = _pick_first_str(raw, ("state", "region", "province"))
    country = _pick_first_str(raw, ("country",))
    pincode = _pick_first_str(raw, ("pincode", "postal_code", "zip", "zip_code"))

    parts: List[str] = []
    seen_lower: set[str] = set()
    for part in (raw_address, raw_area, city, state, pincode, country):
        if not part:
            continue
        low = part.lower()
        if any(low in s for s in seen_lower):
            continue
        seen_lower.add(low)
        parts.append(part)
    display_address = (raw_address if raw_address else ", ".join(parts))[:500]
    geocode_query = ", ".join(parts)[:500]

    extracted_area, plot_no = extract_plot_and_area(
        address=raw_address,
        existing_area=raw_area,
        existing_plot_no="",
    )
    area = (extracted_area or raw_area or city)[:150]

    raw_google_location = _pick_first_str(
        raw, ("google_location", "google_maps_url", "map_url", "maps_url")
    )
    raw_lat = raw.get("latitude") if raw.get("latitude") is not None else raw.get("lat")
    raw_lng = (
        raw.get("longitude")
        if raw.get("longitude") is not None
        else (raw.get("lng") if raw.get("lng") is not None else raw.get("lon"))
    )
    coords = _parse_valid_coords(raw_lat, raw_lng)
    location_source = "easyadserver_api" if coords is not None else ""
    if coords is None and raw_google_location:
        coords = _extract_coords_from_map_url(raw_google_location)
        if coords is not None:
            location_source = "easyadserver_google_location"

    lat = coords[0] if coords else None
    lng = coords[1] if coords else None
    if raw_google_location.lower().startswith(("http://", "https://")):
        map_url = raw_google_location[:1000]
    elif coords is not None:
        map_url = f"https://www.google.com/maps/search/?api=1&query={lat},{lng}"
    else:
        map_url = ""

    note_parts: List[str] = ["Source: EasyAdServer"]
    if category:
        note_parts.append(f"Category: {category}")
    ad_name = _pick_first_str(raw, ("ad_name", "ad_title", "form_name"))
    if ad_name:
        note_parts.append(f"Ad: {ad_name}")
    status_val = _pick_first_str(raw, ("status", "lead_status"))
    if status_val:
        note_parts.append(f"Status: {status_val}")
    extra_notes = _pick_first_str(raw, ("notes", "message", "comment", "comments"))
    if extra_notes:
        note_parts.append(extra_notes)
    other_info = " | ".join(note_parts)[:1000]

    hash_payload = "|".join(
        [
            full_name,
            company,
            designation,
            category,
            ",".join(phones),
            email,
            website,
            display_address,
            area,
            plot_no,
            f"{lat:.7f}" if lat is not None else "",
            f"{lng:.7f}" if lng is not None else "",
            map_url,
        ]
    )
    lead_hash = hashlib.sha256(hash_payload.encode("utf-8")).hexdigest()

    return {
        "external_lead_id": ext_id,
        "source_user_id": _pick_first_str(raw, ("user_id", "owner_id", "account_id")),
        "full_name": full_name,
        "company": company or full_name,
        "designation": designation,
        "lead_category": category,
        "phone_numbers": phones,
        "email": email,
        "website": website,
        "address": display_address,
        "geocode_query": geocode_query,
        "area": area,
        "plot_no": plot_no[:80],
        "latitude": lat,
        "longitude": lng,
        "map_url": map_url,
        "location_precision": "exact" if coords is not None else "",
        "location_source": location_source,
        "other_info": other_info,
        "lead_hash": lead_hash,
    }


def _extract_records_and_pagination(
    payload: Any,
) -> Tuple[List[Any], Optional[int], Optional[int], bool]:
    """Extract records list plus optional (current_page, total_pages, has_more)."""
    if isinstance(payload, list):
        return payload, 1, 1, False

    if not isinstance(payload, dict):
        raise LeadFinderClientError(
            "EasyAdServer API returned an unexpected payload format.",
            connection_status="connection_failed",
            http_status=502,
        )

    if payload.get("success") is False or str(payload.get("status") or "").lower() == "error":
        err = payload.get("error")
        msg = (
            str(err.get("message") if isinstance(err, dict) else (err or payload.get("message") or "EasyAdServer API reported an error."))
        )[:200]
        is_auth = any(k in msg.lower() for k in ("api key", "token", "unauthorized", "invalid key", "forbidden"))
        raise LeadFinderClientError(
            msg,
            connection_status="invalid_api_key" if is_auth else "connection_failed",
            http_status=502,
        )

    records: Optional[List[Any]] = None
    for key in ("contacts", "data", "leads", "results", "items", "records"):
        val = payload.get(key)
        if isinstance(val, list):
            records = val
            break
        if isinstance(val, dict):
            for nested_key in ("contacts", "leads", "items", "results", "records", "data"):
                nested_val = val.get(nested_key)
                if isinstance(nested_val, list):
                    records = nested_val
                    break
            if records is not None:
                break

    if records is None:
        raise LeadFinderClientError(
            "EasyAdServer API response does not contain a recognizable contacts list.",
            connection_status="connection_failed",
            http_status=502,
        )

    meta = payload.get("pagination") or payload.get("meta")
    cur_page: Optional[int] = None
    total_pages: Optional[int] = None
    has_more = False
    if isinstance(meta, dict):
        for k in ("current_page", "page"):
            if isinstance(meta.get(k), int):
                cur_page = meta[k]
                break
        for k in ("total_pages", "last_page"):
            if isinstance(meta.get(k), int):
                total_pages = meta[k]
                break
        has_more = bool(meta.get("has_more") or meta.get("next_page_url"))
    return records, cur_page, total_pages, has_more


class EasyAdServerService:
    """Manages per-user EasyAdServer API tokens, validation, sync, and logs."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.user_configs = db["user_easyadserver_configs"]
        self.sync_logs = db["easyadserver_sync_logs"]
        self.geocode_cache = db["geocode_cache"]
        self.contacts = db["contacts"]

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

    @staticmethod
    def _safe_error_message(resp: httpx.Response, default: str) -> str:
        try:
            body = resp.json()
            if isinstance(body, dict):
                err = body.get("error")
                if isinstance(err, dict) and err.get("message"):
                    return str(err["message"])[:200]
                if isinstance(err, str) and err.strip():
                    return err.strip()[:200]
                if body.get("message"):
                    return str(body["message"])[:200]
        except Exception:
            pass
        return default

    async def fetch_contacts_from_upstream(
        self,
        api_token: str,
    ) -> Tuple[List[Dict[str, Any]], int]:
        """POST to EasyAdServer get_contacts.php with X-API-Key header and pagination."""
        settings = get_settings()
        url = settings.EASYADSERVER_API_URL.strip()
        headers = {
            "X-API-Key": api_token.strip(),
            "Accept": "application/json",
        }
        timeout = httpx.Timeout(settings.EASYADSERVER_TIMEOUT_SECONDS, connect=10.0)

        normalized: List[Dict[str, Any]] = []
        seen_ids: set[str] = set()
        invalid_count = 0

        async with httpx.AsyncClient(timeout=timeout) as client:
            for page in range(1, _MAX_PAGES_PER_SYNC + 1):
                resp: Optional[httpx.Response] = None
                for attempt in range(1, 3):
                    try:
                        if page == 1:
                            resp = await client.post(url, headers=headers)
                        else:
                            resp = await client.post(
                                url,
                                headers=headers,
                                json={"page": page},
                            )
                        break
                    except httpx.TimeoutException as exc:
                        if attempt == 2:
                            raise LeadFinderClientError(
                                "EasyAdServer API request timed out.",
                                connection_status="connection_failed",
                                http_status=504,
                            ) from exc
                        await asyncio.sleep(0.6)
                    except httpx.RequestError as exc:
                        if attempt == 2:
                            raise LeadFinderClientError(
                                "Unable to reach EasyAdServer API.",
                                connection_status="connection_failed",
                                http_status=502,
                            ) from exc
                        await asyncio.sleep(0.6)

                assert resp is not None
                if resp.status_code in (401, 403):
                    msg = self._safe_error_message(
                        resp,
                        default="Invalid or unauthorized EasyAdServer API token.",
                    )
                    raise LeadFinderClientError(
                        msg,
                        connection_status="invalid_api_key",
                        http_status=502,
                    )
                if resp.status_code == 429:
                    raise LeadFinderClientError(
                        "EasyAdServer API rate limit reached. Please retry shortly.",
                        connection_status="connection_failed",
                        http_status=429,
                    )
                if resp.status_code >= 400:
                    msg = self._safe_error_message(
                        resp,
                        default=f"EasyAdServer API returned HTTP {resp.status_code}.",
                    )
                    raise LeadFinderClientError(
                        msg,
                        connection_status="connection_failed",
                        http_status=502,
                    )

                try:
                    payload = resp.json()
                except Exception as exc:
                    raise LeadFinderClientError(
                        "EasyAdServer API returned an invalid non-JSON response.",
                        connection_status="connection_failed",
                        http_status=502,
                    ) from exc

                records, cur_page, total_pages, has_more = _extract_records_and_pagination(
                    payload
                )
                if not records:
                    break

                for raw in records:
                    norm = normalize_easyadserver_record(raw)
                    if norm is None:
                        invalid_count += 1
                        continue
                    ext_id = norm["external_lead_id"]
                    if ext_id in seen_ids:
                        continue
                    seen_ids.add(ext_id)
                    normalized.append(norm)

                more_pages = has_more or (
                    cur_page is not None
                    and total_pages is not None
                    and cur_page < total_pages
                )
                if not more_pages:
                    break

        return normalized, invalid_count

    async def _resolve_missing_coordinates_with_cache(
        self, leads: List[Dict[str, Any]]
    ) -> int:
        missing = [
            lead
            for lead in leads
            if (lead["latitude"] is None or lead["longitude"] is None)
            and lead["geocode_query"]
        ]
        if not missing:
            return 0

        address_keys = list({lead["geocode_query"].lower() for lead in missing})
        geo_hits: Dict[str, Dict[str, Any]] = {}
        async for gdoc in self.geocode_cache.find({"address_key": {"$in": address_keys}}):
            geo_hits[str(gdoc["address_key"])] = gdoc

        geocoded_now = 0
        new_lookups = 0
        now = datetime.now(timezone.utc)
        for lead in missing:
            addr_key = lead["geocode_query"].lower()
            cached = geo_hits.get(addr_key)
            if cached is not None:
                if (
                    cached.get("found")
                    and cached.get("latitude") is not None
                    and cached.get("longitude") is not None
                ):
                    lat = float(cached["latitude"])
                    lng = float(cached["longitude"])
                    lead["latitude"] = lat
                    lead["longitude"] = lng
                    lead["location_precision"] = str(cached.get("precision") or "street")
                    lead["location_source"] = str(cached.get("source") or "nominatim")
                    lead["map_url"] = (
                        f"https://www.google.com/maps/search/?api=1&query={lat},{lng}"
                    )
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
            except Exception:
                pass

            if hit is not None:
                lat, lng, prec, src = hit
                lead["latitude"] = lat
                lead["longitude"] = lng
                lead["location_precision"] = prec
                lead["location_source"] = src
                lead["map_url"] = (
                    f"https://www.google.com/maps/search/?api=1&query={lat},{lng}"
                )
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

    async def _sync_leads_to_user_contacts(
        self,
        *,
        user_id: str,
        leads: List[Dict[str, Any]],
        synced_at: datetime,
    ) -> Tuple[int, int, int]:
        if not leads:
            return 0, 0, 0

        existing_by_ext: Dict[str, Dict[str, Any]] = {}
        existing_by_email: Dict[str, Dict[str, Any]] = {}
        existing_by_phone: Dict[str, Dict[str, Any]] = {}
        existing_by_name: Dict[str, Dict[str, Any]] = {}
        legacy_easyadserver_by_name: Dict[str, Dict[str, Any]] = {}

        async for doc in self.contacts.find(
            {"user_id": user_id},
            {
                "_id": 1,
                "lead_source": 1,
                "external_lead_id": 1,
                "client_request_id": 1,
                "external_lead_hash": 1,
                "full_name": 1,
                "company": 1,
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
                "lead_category": 1,
            },
        ):
            ext_id = str(doc.get("external_lead_id") or "").strip()
            if ext_id:
                existing_by_ext[ext_id] = doc
            em = str(doc.get("email") or "").strip().lower()
            if em:
                existing_by_email[em] = doc
            nk = _canonical_name_key(str(doc.get("full_name") or doc.get("company") or ""))
            phones_list = doc.get("phone_numbers") or []
            for ph in phones_list:
                pk = _canonical_phone_key(str(ph))
                if pk:
                    existing_by_phone.setdefault(pk, doc)
            if nk:
                # Prefer non-easyadserver (manual / leadfinder) as primary cross-source match
                if nk not in existing_by_name or existing_by_name[nk].get("lead_source") == LEAD_SOURCE_EASYADSERVER:
                    existing_by_name[nk] = doc
            if (
                doc.get("lead_source") == LEAD_SOURCE_EASYADSERVER
                and nk
                and not phones_list
            ):
                legacy_easyadserver_by_name[nk] = doc

        update_ops: List[UpdateOne] = []
        new_docs: List[Dict[str, Any]] = []
        imported = 0
        updated = 0
        skipped = 0

        for lead in leads:
            ext_id = lead["external_lead_id"]
            nk = _canonical_name_key(lead["full_name"] or lead["company"])

            # First check cross-source match (email / canonical phone / canonical name)
            # so EasyAdServer enriches existing LeadFinder/manual contacts without duplicating.
            dup_doc = None
            if lead["email"] and lead["email"] in existing_by_email:
                cand = existing_by_email[lead["email"]]
                if cand.get("lead_source") != LEAD_SOURCE_EASYADSERVER:
                    dup_doc = cand
            if dup_doc is None and lead["phone_numbers"]:
                for ph in lead["phone_numbers"]:
                    pk = _canonical_phone_key(ph)
                    if pk and pk in existing_by_phone:
                        cand = existing_by_phone[pk]
                        if cand.get("lead_source") != LEAD_SOURCE_EASYADSERVER:
                            dup_doc = cand
                            break
            if dup_doc is None and nk and nk in existing_by_name:
                cand = existing_by_name[nk]
                if cand.get("lead_source") != LEAD_SOURCE_EASYADSERVER:
                    dup_doc = cand

            if dup_doc is not None:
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
                                "$addToSet": {"lead_sources": LEAD_SOURCE_EASYADSERVER},
                            },
                        )
                    )
                    updated += 1
                else:
                    update_ops.append(
                        UpdateOne(
                            {"_id": dup_doc["_id"]},
                            {"$addToSet": {"lead_sources": LEAD_SOURCE_EASYADSERVER}},
                        )
                    )
                    skipped += 1
                continue

            existing = existing_by_ext.get(ext_id)
            if existing is None:
                # Upgrade legacy phone-less EasyAdServer records in place (avoids duplicates)
                existing = legacy_easyadserver_by_name.pop(nk, None)
            if existing is not None:
                old_hash = str(existing.get("external_lead_hash") or "")
                had_coords = (
                    existing.get("latitude") is not None
                    and existing.get("longitude") is not None
                )
                coords_upgraded = (
                    not had_coords and lead["latitude"] is not None
                ) or (
                    lead["location_precision"] == "exact"
                    and existing.get("location_precision") != "exact"
                    and lead["latitude"] is not None
                )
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
                        "lead_source": LEAD_SOURCE_EASYADSERVER,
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

            dup_doc = None
            if lead["email"] and lead["email"] in existing_by_email:
                dup_doc = existing_by_email[lead["email"]]
            if dup_doc is None and lead["phone_numbers"]:
                for ph in lead["phone_numbers"]:
                    pk = _canonical_phone_key(ph)
                    if pk and pk in existing_by_phone:
                        dup_doc = existing_by_phone[pk]
                        break
            if dup_doc is None and nk and nk in existing_by_name:
                dup_doc = existing_by_name[nk]

            if dup_doc is not None:
                patch: Dict[str, Any] = {}
                if (
                    (dup_doc.get("latitude") is None or dup_doc.get("longitude") is None)
                    and lead["latitude"] is not None
                    and lead["longitude"] is not None
                ):
                    patch["latitude"] = lead["latitude"]
                    patch["longitude"] = lead["longitude"]
                    patch["map_url"] = lead["map_url"]
                    patch["location_precision"] = lead["location_precision"]
                    patch["location_source"] = lead["location_source"]
                if not dup_doc.get("address") and lead["address"]:
                    patch["address"] = lead["address"]
                if not dup_doc.get("area") and lead["area"]:
                    patch["area"] = lead["area"]
                if not dup_doc.get("website") and lead["website"]:
                    patch["website"] = lead["website"]
                if patch:
                    patch["updated_at"] = synced_at
                    update_ops.append(
                        UpdateOne(
                            {"_id": dup_doc["_id"]},
                            {
                                "$set": patch,
                                "$addToSet": {"lead_sources": LEAD_SOURCE_EASYADSERVER},
                            },
                        )
                    )
                    updated += 1
                else:
                    update_ops.append(
                        UpdateOne(
                            {"_id": dup_doc["_id"]},
                            {"$addToSet": {"lead_sources": LEAD_SOURCE_EASYADSERVER}},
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
                lead_source=LEAD_SOURCE_EASYADSERVER,
                external_lead_id=ext_id,
                external_source_user_id=lead["source_user_id"],
                lead_category=lead["lead_category"],
                external_lead_hash=lead["lead_hash"],
                synced_at=synced_at,
                client_request_id=f"easyadserver:{ext_id}",
            )
            doc["geocode_attempted"] = True
            new_docs.append(doc)
            existing_by_ext[ext_id] = doc
            if lead["email"]:
                existing_by_email[lead["email"]] = doc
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
        actor: UserResponse,
        target_user_id: str,
        target_user_email: str,
        sync_status: str,
        connection_status: str,
        summary: LeadFinderSyncSummary,
        error_message: str = "",
    ) -> None:
        await self.sync_logs.insert_one(
            {
                "trigger_type": trigger_type,
                "triggered_by_user_id": actor.id,
                "triggered_by_email": str(actor.email).lower(),
                "target_user_id": target_user_id,
                "target_user_email": target_user_email.lower(),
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

    async def _get_recent_logs(self, limit: int = 20) -> List[LeadFinderSyncLogItem]:
        docs = (
            await self.sync_logs.find({})
            .sort("created_at", DESCENDING)
            .limit(limit)
            .to_list(length=limit)
        )
        return [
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
            for d in docs
        ]

    async def get_admin_config(self) -> AdminLeadFinderConfigResponse:
        recent_logs = await self._get_recent_logs(limit=20)
        cfg_docs = (
            await self.user_configs.find({})
            .sort("updated_at", DESCENDING)
            .to_list(length=500)
        )
        target_user_ids = [str(d["user_id"]) for d in cfg_docs if d.get("user_id")]
        user_lookup: Dict[str, Dict[str, Any]] = {}
        lead_counts: Dict[str, int] = {}

        if target_user_ids:
            valid_oids = []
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
                            "lead_source": LEAD_SOURCE_EASYADSERVER,
                        }
                    },
                    {"$group": {"_id": "$user_id", "c": {"$sum": 1}}},
                ]
            ):
                lead_counts[str(row["_id"])] = int(row["c"])

        user_items: List[AdminUserLeadFinderKeyItem] = []
        enabled_count = 0
        connected_count = 0
        total_synced = 0
        latest_synced: Optional[datetime] = None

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
            synced_cnt = lead_counts.get(uid, 0)
            total_synced += synced_cnt

            ls = d.get("last_synced_at")
            if isinstance(ls, datetime) and (latest_synced is None or ls > latest_synced):
                latest_synced = ls

            raw_sum = d.get("last_sync_summary")
            summary_obj = (
                LeadFinderSyncSummary(**raw_sum) if isinstance(raw_sum, dict) else None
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
                    last_synced_at=ls,
                    synced_leads_count=synced_cnt,
                    last_sync_summary=summary_obj,
                    updated_at=d.get("updated_at"),
                )
            )

        user_items.sort(key=lambda i: i.user_full_name.lower() or i.user_email.lower())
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
            last_synced_at=latest_synced,
            cached_leads_count=total_synced,
            total_configured_users=len(user_items),
            enabled_users_count=enabled_count,
            connected_users_count=connected_count,
            total_synced_leads_count=total_synced,
            user_configs=user_items,
            recent_logs=recent_logs,
        )

    async def _validate_and_fetch_live(
        self, api_token: str
    ) -> Tuple[str, str, List[Dict[str, Any]], int]:
        try:
            leads, invalid_count = await self.fetch_contacts_from_upstream(api_token)
            return "connected", "", leads, invalid_count
        except LeadFinderClientError as exc:
            return exc.connection_status, exc.message, [], 0

    async def update_admin_user_config(
        self,
        target_user_id: str,
        payload: AdminUserLeadFinderKeyUpdateRequest,
        admin: UserResponse,
    ) -> AdminLeadFinderConfigResponse:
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
                detail="Please enter an EasyAdServer API token for this user.",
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
                        leads_fetched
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
                        "Initial EasyAdServer sync skipped for %s: %s",
                        target_email,
                        exc,
                    )
        else:
            prev_status = str((existing or {}).get("connection_status") or "connected")
            conn_status = (
                "connected"
                if prev_status in {"disabled", "not_configured"}
                else prev_status
            )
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
            action="ADMIN_EASYADSERVER_USER_CONFIG_UPDATED",
            module="admin",
            status="success" if conn_status in {"connected", "disabled"} else "warning",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=(
                f"Configured EasyAdServer API token ({masked_key}) for {target_email} "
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
                leads_total = (last_sync_summary or {}).get("total_fetched", 0)
                preview = (
                    f"{leads_total} EasyAdServer leads are ready on your Map & Contacts."
                    if leads_total
                    else "Your EasyAdServer API access is now active."
                )
                await NotificationsService(self.db).create_and_emit_notification(
                    recipient_id=uid,
                    sender_id=admin.id,
                    notif_type=NOTIFICATION_TYPE_EASYADSERVER,
                    title="EasyAdServer Access Enabled",
                    message_preview=preview,
                    dedupe_key=f"eas_cfg:{uid}:{int(now.timestamp())}",
                )
            except Exception as exc:
                logger.warning("EasyAdServer config notification skipped: %s", exc)
        return await self.get_admin_config()

    async def validate_admin_user_key(
        self,
        target_user_id: str,
        admin: UserResponse,
        override_api_key: Optional[str] = None,
    ) -> AdminLeadFinderConfigResponse:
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
                    detail="Please enter an EasyAdServer API token for this user first.",
                )
            try:
                candidate_key = decrypt_api_key(doc["api_key_encrypted"])
            except ValueError as exc:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail=str(exc),
                ) from exc

        conn_status, last_error, _, _ = await self._validate_and_fetch_live(candidate_key)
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
            {"$set": updates, "$setOnInsert": {"is_enabled": True, "created_at": now}},
            upsert=True,
        )
        return await self.get_admin_config()

    async def delete_admin_user_config(
        self,
        target_user_id: str,
        admin: UserResponse,
    ) -> AdminLeadFinderConfigResponse:
        user_doc = await self._get_target_user_doc(target_user_id)
        uid = str(user_doc["_id"])
        target_email = str(user_doc.get("email") or "").strip().lower()

        res = await self.user_configs.delete_one({"user_id": uid})
        if res.deleted_count == 0:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="No EasyAdServer API token configured for this user.",
            )
        await log_activity(
            self.db,
            action="ADMIN_EASYADSERVER_USER_KEY_REMOVED",
            module="admin",
            status="success",
            user_id=admin.id,
            user_email=str(admin.email),
            user_name=admin.full_name,
            detail=f"Removed EasyAdServer API token for {target_email}.",
            metadata={"target_user_id": uid},
        )
        return await self.get_admin_config()

    async def _execute_user_sync_pipeline(
        self,
        *,
        target_user_id: str,
        target_user_email: str,
        api_token: str,
        actor: UserResponse,
        trigger_type: str,
    ) -> Tuple[List[Dict[str, Any]], LeadFinderSyncSummary, datetime]:
        started = time.perf_counter()
        now = datetime.now(timezone.utc)
        try:
            leads, invalid_count = await self.fetch_contacts_from_upstream(api_token)
            geocoded_now = await self._resolve_missing_coordinates_with_cache(leads)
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
                actor=actor,
                target_user_id=target_user_id,
                target_user_email=target_user_email,
                sync_status="success",
                connection_status="connected",
                summary=summary,
            )
            return leads, summary, now
        except LeadFinderClientError as exc:
            duration_ms = int((time.perf_counter() - started) * 1000)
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
                actor=actor,
                target_user_id=target_user_id,
                target_user_email=target_user_email,
                sync_status="error",
                connection_status=exc.connection_status,
                summary=LeadFinderSyncSummary(duration_ms=duration_ms),
                error_message=exc.message,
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
                detail="EasyAdServer API token is not configured for this user.",
            )
        if not doc.get("is_enabled", False):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="EasyAdServer integration is disabled for this user.",
            )

        try:
            api_token = decrypt_api_key(doc["api_key_encrypted"])
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(exc),
            ) from exc

        leads, summary, now = await self._execute_user_sync_pipeline(
            target_user_id=uid,
            target_user_email=target_email,
            api_token=api_token,
            actor=admin,
            trigger_type="admin_user_sync",
        )
        if summary.imported_count > 0 or summary.updated_count > 0:
            try:
                await NotificationsService(self.db).create_and_emit_notification(
                    recipient_id=uid,
                    sender_id=admin.id,
                    notif_type=NOTIFICATION_TYPE_EASYADSERVER,
                    title="New EasyAdServer Leads Synced",
                    message_preview=(
                        f"{summary.imported_count} new, {summary.updated_count} updated "
                        "leads are now available in your Map & Contacts."
                    ),
                    dedupe_key=f"eas_sync:{uid}:{int(now.timestamp())}",
                )
            except Exception as exc:
                logger.warning("EasyAdServer sync notification skipped: %s", exc)

        config = await self.get_admin_config()
        return AdminLeadFinderSyncResponse(
            success=True,
            message=f"Synchronized {len(leads)} EasyAdServer leads for {target_email}.",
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
                "No EasyAdServer API token has been configured for your account by Admin yet.",
            )
        if not config_doc.get("is_enabled", False):
            return (
                False,
                "EasyAdServer integration is currently disabled by Admin for your account.",
            )
        if not user.is_active:
            return False, "Your account is inactive."
        return True, ""

    async def get_user_status(
        self, user: UserResponse
    ) -> UserLeadFinderStatusResponse:
        doc = await self._get_user_config_doc(user.id)
        user_leads_count = await self.contacts.count_documents(
            {"user_id": user.id, "lead_source": LEAD_SOURCE_EASYADSERVER}
        )
        if doc is None or not doc.get("api_key_encrypted"):
            return UserLeadFinderStatusResponse(
                is_enabled=False,
                is_configured=False,
                is_authorized=False,
                connection_status="not_configured",
                user_leads_count=user_leads_count,
                message="No EasyAdServer API token has been configured for your account by Admin yet.",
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
            api_token = decrypt_api_key(doc["api_key_encrypted"])
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="EasyAdServer credentials need attention from an Administrator.",
            ) from exc

        leads, summary, now = await self._execute_user_sync_pipeline(
            target_user_id=user.id,
            target_user_email=str(user.email),
            api_token=api_token,
            actor=user,
            trigger_type="user_sync",
        )
        await log_activity(
            self.db,
            action="USER_EASYADSERVER_SYNC",
            module="leads",
            status="success",
            user_id=user.id,
            user_email=str(user.email),
            user_name=user.full_name,
            detail=(
                f"User synced {len(leads)} EasyAdServer leads "
                f"(imported={summary.imported_count}, updated={summary.updated_count}, skipped={summary.skipped_count})."
            ),
        )

        cursor = (
            self.contacts.find(
                {"user_id": user.id, "lead_source": LEAD_SOURCE_EASYADSERVER}
            )
            .sort("updated_at", DESCENDING)
            .limit(200)
        )
        synced_items = [
            ScannedContactResponse(**serialize_contact_document(cdoc))
            async for cdoc in cursor
        ]
        total_user_leads = await self.contacts.count_documents(
            {"user_id": user.id, "lead_source": LEAD_SOURCE_EASYADSERVER}
        )
        return UserLeadFinderSyncResponse(
            success=True,
            message=(
                f"Synced {len(leads)} EasyAdServer leads: {summary.imported_count} imported, "
                f"{summary.updated_count} updated, {summary.skipped_count} already up to date."
            ),
            total_fetched=summary.total_fetched,
            imported_count=summary.imported_count,
            updated_count=summary.updated_count,
            skipped_count=summary.skipped_count,
            geocoded_count=summary.geocoded_count,
            invalid_count=summary.invalid_count,
            total_user_leads=total_user_leads,
            enrichment_queued_count=0,
            synced_at=now,
            items=synced_items,
        )
