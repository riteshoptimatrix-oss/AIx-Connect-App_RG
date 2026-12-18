import asyncio
import logging
import math
import os
from pathlib import Path
import re
from typing import Any, Dict, List, Optional, Tuple
import urllib.parse

import httpx

from app.core.config import get_settings

logger = logging.getLogger("aix_connect.location")
_playwright_semaphore = asyncio.Semaphore(1)
_nominatim_cache: Dict[str, Optional[Tuple[float, float, str, str]]] = {}

PRECISION_RANK: Dict[str, int] = {
    "exact": 5,
    "landmark": 4,
    "street": 3,
    "locality": 2,
    "city": 1,
    "": 0,
}


def precision_rank(precision: str) -> int:
    """Return ordinal precision weight (higher means closer to pin-level)."""
    return PRECISION_RANK.get((precision or "").strip().lower(), 0)


def _normalize_spacing_for_geocoding(text: str) -> str:
    """Split joined camelCase words and normalize commas for better geocoding."""
    spaced = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", text or "")
    spaced = re.sub(r",(?=\S)", ", ", spaced)
    return " ".join(spaced.split())


GEMINI_MAP_PROMPT_TEMPLATE = """Find the exact Google Maps link and geographic coordinates for the following business/contact.
Company: {company}
Name: {full_name}
Designation: {designation}
Address: {address}
Area: {area}
Plot No: {plot_no}
Website: {website}
Phone: {phone}

Respond ONLY in this exact format:
MAP_URL: <full Google Maps URL>
COORDS: <latitude, longitude>"""

_PLOT_EXPLICIT_RE = re.compile(
    r"\b(plot|pl|shed|shop|flat|office|unit|gala|survey|suite|block)"
    r"\s*(?:no\.?|number|#|:|-)?\s*([A-Za-z0-9][A-Za-z0-9\-/]{0,19})\b",
    re.IGNORECASE,
)
_LEADING_UNIT_RE = re.compile(r"^([A-Za-z]{0,3}-?\d{1,5}[A-Za-z0-9/\-]{0,6})$")
_PIN_RE = re.compile(r"[-\s]*\b\d{5,6}\b")
_POSTAL_CODE_CAPTURE_RE = re.compile(r"\b(\d{5,6})\b")
_LANDMARK_RE = re.compile(
    r"^(?:opp\.?|opposite|near|nr\.?|behind|beside|above|below|b/h)\b",
    re.IGNORECASE,
)
_ROAD_TOKEN_RE = re.compile(
    r"\b(road|rd|street|st|marg|nagar|gidc|estate|phase|sector|circle|cross)\b",
    re.IGNORECASE,
)
_IGNORED_AREA_TOKENS = {"india", "usa", "uk", "united states", "u.s.a", "u.k"}
_STATE_TOKENS = {
    "gujarat",
    "maharashtra",
    "rajasthan",
    "karnataka",
    "delhi",
    "tamil nadu",
    "uttar pradesh",
    "madhya pradesh",
    "telangana",
    "andhra pradesh",
    "kerala",
    "punjab",
    "haryana",
    "west bengal",
    "bihar",
    "odisha",
    "goa",
}

_GOOGLE_MAPS_URL_RE = re.compile(
    r"https?://(?:www\.)?(?:google\.[a-z.]+/maps[^\s\"'<>)\]]*|maps\.google\.[a-z.]+[^\s\"'<>)\]]*|maps\.app\.goo\.gl/[^\s\"'<>)\]]+|goo\.gl/maps/[^\s\"'<>)\]]+)",
    re.IGNORECASE,
)
_URL_3D4D_COORDS_RE = re.compile(r"!3d(-?\d{1,2}\.\d+)!4d(-?\d{1,3}\.\d+)")
_URL_AT_COORDS_RE = re.compile(r"@(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)")
_URL_Q_COORDS_RE = re.compile(
    r"[?&](?:q|ll|query)=(-?\d{1,2}\.\d+),\s*(-?\d{1,3}\.\d+)"
)
_COORDS_LINE_RE = re.compile(
    r"(?:COORDS?|LAT(?:ITUDE)?[,/ ]+LON(?:GITUDE)?)\s*[:=]\s*(-?\d{1,2}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)",
    re.IGNORECASE,
)
_GENERIC_COORDS_RE = re.compile(r"\b(-?\d{1,2}\.\d{3,8})\s*,\s*(-?\d{1,3}\.\d{3,8})\b")

_EXACT_OSM_CLASSES = {
    "building",
    "amenity",
    "office",
    "shop",
    "tourism",
    "leisure",
    "craft",
    "man_made",
    "healthcare",
}
_EXACT_OSM_TYPES = {
    "house",
    "apartments",
    "commercial",
    "industrial",
    "office",
    "building",
    "retail",
    "yes",
    "warehouse",
}
_EXACT_OSM_ADDRTYPES = {
    "building",
    "house_number",
    "office",
    "shop",
    "amenity",
    "commercial",
    "industrial",
    "man_made",
}


def _split_address_segments(address: str) -> List[str]:
    """Split an address on commas, newlines, and landmark sentence dots."""
    normalized = _normalize_spacing_for_geocoding((address or "").replace("\n", ", "))
    normalized = re.sub(
        r"(?<!\bOpp)(?<!\bNo)(?<!\bSt)(?<!\bRd)(?<!\bDr)(?<!\bNr)\.\s+",
        ", ",
        normalized,
        flags=re.IGNORECASE,
    )
    return [seg.strip() for seg in normalized.split(",") if seg.strip()]


def _extract_postal_code(text: str) -> str:
    match = _POSTAL_CODE_CAPTURE_RE.search(text or "")
    return match.group(1) if match else ""


def _strip_landmark_prefix(segment: str) -> str:
    return _LANDMARK_RE.sub("", segment or "").strip(" ,.-")


def _extract_address_components(address: str) -> Dict[str, Any]:
    """Parse cleaned address into building, landmark, road, locality, city, state, pin."""
    cleaned = _normalize_spacing_for_geocoding((address or "").replace("\n", ", "))
    segments = _split_address_segments(cleaned)
    postal_code = _extract_postal_code(cleaned)

    core_parts: List[str] = []
    landmarks: List[str] = []
    states: List[str] = []

    for seg in segments:
        no_pin = _PIN_RE.sub("", seg).strip(" ,.-")
        if not no_pin:
            continue
        lower = no_pin.lower()
        if lower in _IGNORED_AREA_TOKENS:
            continue
        if lower in _STATE_TOKENS:
            states.append(no_pin)
            continue
        if _LANDMARK_RE.match(no_pin):
            lm_name = _strip_landmark_prefix(no_pin)
            if lm_name:
                landmarks.append(lm_name)
            continue
        if _LEADING_UNIT_RE.match(no_pin) or _PLOT_EXPLICIT_RE.fullmatch(no_pin):
            continue
        cleaned_seg = _PLOT_EXPLICIT_RE.sub("", no_pin).strip(" ,.-")
        if cleaned_seg and cleaned_seg.lower() not in _IGNORED_AREA_TOKENS | _STATE_TOKENS:
            core_parts.append(cleaned_seg)

    return {
        "cleaned": cleaned,
        "segments": segments,
        "core_parts": core_parts,
        "landmarks": landmarks,
        "states": states,
        "postal_code": postal_code,
    }


def extract_plot_and_area(
    address: str,
    existing_area: str = "",
    existing_plot_no: str = "",
) -> Tuple[str, str]:
    """Extract plot_no and area from an address when not already set."""
    cleaned_address = _normalize_spacing_for_geocoding(
        (address or "").replace("\n", ", ")
    )
    plot_no = " ".join((existing_plot_no or "").split())
    area = " ".join((existing_area or "").split())

    if not cleaned_address:
        return area, plot_no

    raw_segments = _split_address_segments(cleaned_address)

    if not plot_no:
        explicit = _PLOT_EXPLICIT_RE.search(cleaned_address)
        if explicit:
            keyword = explicit.group(1).strip().title()
            if keyword.lower() == "pl":
                keyword = "Plot"
            value = explicit.group(2).strip().rstrip(".,")
            plot_no = f"{keyword} {value}"
        else:
            for seg in raw_segments:
                token = seg.strip()
                if _LEADING_UNIT_RE.match(token) and not re.match(r"^\d{5,6}$", token):
                    plot_no = token
                    break

    if not area:
        meaningful: List[str] = []
        plot_lower = plot_no.lower()
        for seg in raw_segments:
            no_pin = _PIN_RE.sub("", seg).strip(" ,.-")
            if not no_pin:
                continue
            no_pin_lower = no_pin.lower()
            if no_pin_lower in _IGNORED_AREA_TOKENS or no_pin_lower in _STATE_TOKENS:
                continue
            if plot_no and (no_pin_lower == plot_lower or no_pin_lower in plot_lower):
                continue
            if _LANDMARK_RE.match(no_pin):
                continue
            if _PLOT_EXPLICIT_RE.fullmatch(no_pin):
                continue
            stripped_plot = _PLOT_EXPLICIT_RE.sub("", no_pin).strip(" ,.-")
            candidate = stripped_plot if stripped_plot else no_pin
            cand_lower = candidate.lower()
            if (
                candidate
                and cand_lower not in _IGNORED_AREA_TOKENS
                and cand_lower not in _STATE_TOKENS
            ):
                meaningful.append(candidate)

        if len(meaningful) >= 2:
            area = ", ".join(meaningful[-2:])
        elif len(meaningful) == 1:
            area = meaningful[0]

    return area, plot_no


def _is_valid_lat_lng(lat: float, lng: float) -> bool:
    return -90.0 <= lat <= 90.0 and -180.0 <= lng <= 180.0 and not (lat == 0.0 and lng == 0.0)


def _haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    radius = 6371.0088
    d_lat = math.radians(lat2 - lat1)
    d_lon = math.radians(lon2 - lon1)
    a = (
        math.sin(d_lat / 2) ** 2
        + math.cos(math.radians(lat1))
        * math.cos(math.radians(lat2))
        * math.sin(d_lon / 2) ** 2
    )
    return 2 * radius * math.asin(min(1.0, math.sqrt(a)))


def extract_google_maps_url(text: str) -> str:
    """Extract the first valid Google Maps URL from text."""
    if not text:
        return ""
    match = _GOOGLE_MAPS_URL_RE.search(text)
    if not match:
        return ""
    return match.group(0).rstrip(".,;)]}>\"'")


def extract_coords_from_text(text: str) -> Optional[Tuple[float, float]]:
    """Extract (latitude, longitude) prioritizing exact !3d!4d pin coordinates."""
    if not text:
        return None
    for pattern in (
        _URL_3D4D_COORDS_RE,
        _URL_AT_COORDS_RE,
        _URL_Q_COORDS_RE,
        _COORDS_LINE_RE,
        _GENERIC_COORDS_RE,
    ):
        for match in pattern.finditer(text):
            try:
                lat = float(match.group(1))
                lng = float(match.group(2))
            except (TypeError, ValueError):
                continue
            if _is_valid_lat_lng(lat, lng):
                return lat, lng
    return None


def _build_nominatim_queries(address: str, area: str = "", company: str = "") -> List[str]:
    """Build ordered geocoding queries from building/landmark down to street/area/city."""
    queries: List[str] = []

    def _add(q: str) -> None:
        cleaned_q = " ".join(q.split()).strip(" ,.-")
        if cleaned_q and cleaned_q not in queries:
            queries.append(cleaned_q)

    parsed = _extract_address_components(address)
    cleaned = parsed["cleaned"]
    core_parts: List[str] = parsed["core_parts"]
    landmarks: List[str] = parsed["landmarks"]
    states: List[str] = parsed["states"]
    postal_code: str = parsed["postal_code"]

    if cleaned:
        _add(cleaned)
        if core_parts:
            core_joined = ", ".join(core_parts)
            if postal_code:
                _add(f"{core_joined} {postal_code}")
            _add(core_joined)

        if len(core_parts) >= 3:
            city = core_parts[-1]
            building = core_parts[0]
            _add(f"{building}, {core_parts[-2]}, {city}")
            _add(", ".join(core_parts[-3:]))
        if len(core_parts) >= 2:
            city = core_parts[-1]
            for seg in core_parts[:-1]:
                if _ROAD_TOKEN_RE.search(seg):
                    _add(f"{seg}, {city}")
            _add(", ".join(core_parts[-2:]))
            for seg in core_parts[:-2]:
                _add(f"{seg}, {city}")

            # Try explicit landmarks (e.g. Opp. Seema Hall -> Seema Hall, city)
            for lm in landmarks:
                if postal_code:
                    _add(f"{lm}, {city} {postal_code}")
                _add(f"{lm}, {city}")

        if core_parts and states:
            _add(f"{core_parts[-1]}, {states[-1]}")
        elif len(core_parts) >= 2:
            _add(", ".join(core_parts[-2:]))

        if core_parts:
            _add(core_parts[-1])

    norm_area = _normalize_spacing_for_geocoding(area)
    if norm_area:
        _add(norm_area)
    if company and norm_area:
        _add(f"{company.strip()}, {norm_area}")
    elif company and not cleaned and not norm_area:
        _add(company.strip())
    return queries


def _build_poi_and_gmaps_queries(
    address: str,
    area: str = "",
    company: str = "",
) -> List[str]:
    """Build targeted place queries for ArcGIS/Photon and Playwright Google Maps."""
    queries: List[str] = []

    def _add(q: str) -> None:
        cleaned_q = " ".join(q.split()).strip(" ,.-")
        if cleaned_q and cleaned_q not in queries:
            queries.append(cleaned_q)

    parsed = _extract_address_components(address)
    cleaned = parsed["cleaned"]
    core_parts: List[str] = parsed["core_parts"]
    landmarks: List[str] = parsed["landmarks"]
    postal_code: str = parsed["postal_code"]
    norm_area = _normalize_spacing_for_geocoding(area)
    clean_company = " ".join((company or "").split()).strip()

    # 1. Building + road/locality + city (+ pin), avoiding plot number & landmark ambiguity
    if core_parts:
        building_query = ", ".join(core_parts)
        if postal_code:
            _add(f"{building_query} {postal_code}")
        _add(building_query)
        if len(core_parts) >= 2:
            building_area = f"{core_parts[0]}, {core_parts[-2]}, {core_parts[-1]}"
            if postal_code:
                _add(f"{building_area} {postal_code}")
            _add(building_area)

    # 2. Full normalized address
    if cleaned:
        _add(cleaned)

    # 3. Company + building/area (when company has a Maps business listing)
    if clean_company:
        city_or_area = norm_area or (core_parts[-1] if core_parts else "")
        if core_parts and core_parts[0].lower() not in clean_company.lower():
            _add(f"{clean_company}, {core_parts[0]}, {city_or_area}".strip(" ,"))
        if city_or_area:
            _add(f"{clean_company}, {city_or_area}")
        elif not cleaned:
            _add(clean_company)

    # 4. Landmark fallback (when building itself isn't indexed)
    if landmarks and core_parts:
        city = core_parts[-1]
        for lm in landmarks:
            _add(f"{lm}, {city}" + (f" {postal_code}" if postal_code else ""))

    return queries


def _classify_nominatim_precision(item: Dict[str, Any]) -> str:
    cls = str(item.get("class") or "").strip().lower()
    osm_type = str(item.get("type") or "").strip().lower()
    addr_type = str(item.get("addresstype") or "").strip().lower()

    if cls in _EXACT_OSM_CLASSES or osm_type in _EXACT_OSM_TYPES or addr_type in _EXACT_OSM_ADDRTYPES:
        return "exact"
    if cls in {"junction", "railway"}:
        return "landmark"
    if cls == "highway" or addr_type == "road":
        return "street"
    if osm_type in {"suburb", "neighbourhood", "quarter", "residential", "village", "town", "hamlet"} or addr_type in {
        "suburb",
        "neighbourhood",
        "quarter",
        "residential",
    }:
        return "locality"
    return "city"


def _tokenize_significant(text: str) -> set[str]:
    tokens = set(re.findall(r"[a-z0-9]{3,}", (text or "").lower()))
    stopwords = {
        "road",
        "street",
        "marg",
        "opposite",
        "opp",
        "near",
        "behind",
        "plot",
        "india",
        "gujarat",
        "maharashtra",
        "rajasthan",
        "delhi",
        "karnataka",
        "the",
        "and",
        "for",
    }
    return tokens - stopwords


def _is_candidate_plausible(
    candidate_text: str,
    *,
    address: str,
    area: str,
    company: str,
    city_hint: str,
    postal_code: str,
) -> bool:
    """Reject cross-city or unrelated postal code matches."""
    cand_lower = (candidate_text or "").lower()
    cand_pin = _extract_postal_code(candidate_text)
    if postal_code and cand_pin and len(postal_code) >= 5 and len(cand_pin) >= 5:
        if postal_code[:3] != cand_pin[:3]:
            return False

    city_lower = (city_hint or "").strip().lower()
    if city_lower and cand_lower:
        # If candidate explicitly mentions cities/states via commas, ensure it does not conflict badly
        tokens = _tokenize_significant(f"{address} {area} {company}")
        cand_tokens = _tokenize_significant(candidate_text)
        if cand_tokens and tokens and not (cand_tokens & tokens):
            return False
    return True


async def _query_nominatim_candidates(
    client: httpx.AsyncClient,
    queries: List[str],
    *,
    address: str,
    area: str,
    company: str,
) -> Optional[Tuple[float, float, str, str]]:
    """Query OpenStreetMap Nominatim and track coordinate precision."""
    parsed = _extract_address_components(address)
    city_hint = parsed["core_parts"][-1] if parsed["core_parts"] else ""
    postal_code = parsed["postal_code"]
    url = "https://nominatim.openstreetmap.org/search"

    best: Optional[Tuple[float, float, str, str]] = None
    best_rank = -1
    non_city_attempts = 0

    for q in queries:
        if best is not None and precision_rank(best[2]) >= PRECISION_RANK["street"] and q.lower() == city_hint.lower():
            # Do not dilute a street/locality hit down to bare city centroid
            break
        if non_city_attempts >= 8 and best is not None:
            break
        non_city_attempts += 1

        resp = await client.get(url, params={"q": q, "format": "json", "limit": 1})
        if resp.status_code != 200:
            continue
        data = resp.json()
        if not (isinstance(data, list) and data):
            continue
        first = data[0]
        try:
            lat = float(first["lat"])
            lng = float(first["lon"])
        except (KeyError, TypeError, ValueError):
            continue
        if not _is_valid_lat_lng(lat, lng):
            continue

        display_name = str(first.get("display_name") or "")
        if not _is_candidate_plausible(
            display_name,
            address=address,
            area=area,
            company=company,
            city_hint=city_hint,
            postal_code=postal_code,
        ):
            continue

        prec = _classify_nominatim_precision(first)
        # If query explicitly targeted an address landmark (Opp. Seema Hall -> Seema Hall), classify POI as landmark
        if prec == "exact" and any(
            lm.lower() in q.lower() and lm.lower() not in (parsed["core_parts"][0].lower() if parsed["core_parts"] else "")
            for lm in parsed["landmarks"]
        ):
            prec = "landmark"

        rank = precision_rank(prec)
        if rank > best_rank:
            best = (lat, lng, prec, "nominatim")
            best_rank = rank
        if prec == "exact":
            return best

    return best


async def _query_arcgis_poi(
    client: httpx.AsyncClient,
    queries: List[str],
    *,
    address: str,
    area: str,
    company: str,
    anchor_coords: Optional[Tuple[float, float]] = None,
) -> Optional[Tuple[float, float, str, str]]:
    """Query ArcGIS World Geocoder ONLY for verified POI / PointAddress hits."""
    parsed = _extract_address_components(address)
    city_hint = parsed["core_parts"][-1] if parsed["core_parts"] else ""
    postal_code = parsed["postal_code"]
    target_tokens = _tokenize_significant(
        " ".join(parsed["core_parts"][:2] + ([company] if company else []))
    )

    url = "https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates"
    for q in queries[:3]:
        try:
            resp = await client.get(
                url,
                params={
                    "SingleLine": q,
                    "f": "json",
                    "maxLocations": 3,
                    "outFields": "Addr_type,Type,PlaceName,Match_addr",
                },
            )
            if resp.status_code != 200:
                continue
            candidates = resp.json().get("candidates") or []
        except Exception:
            continue

        for cand in candidates:
            score = float(cand.get("score") or 0)
            attrs = cand.get("attributes") or {}
            addr_type = str(attrs.get("Addr_type") or "").strip()
            if score < 85 or addr_type not in {"POI", "PointAddress"}:
                continue
            loc = cand.get("location") or {}
            try:
                lat = float(loc["y"])
                lng = float(loc["x"])
            except (KeyError, TypeError, ValueError):
                continue
            if not _is_valid_lat_lng(lat, lng):
                continue

            match_addr = str(attrs.get("Match_addr") or cand.get("address") or "")
            place_name = str(attrs.get("PlaceName") or "")
            cand_label = f"{place_name} {match_addr}".strip()
            if not _is_candidate_plausible(
                cand_label,
                address=address,
                area=area,
                company=company,
                city_hint=city_hint,
                postal_code=postal_code,
            ):
                continue

            cand_tokens = _tokenize_significant(cand_label)
            if target_tokens and not (cand_tokens & target_tokens):
                continue

            if anchor_coords is not None and _haversine_km(lat, lng, anchor_coords[0], anchor_coords[1]) > 25.0:
                continue

            return lat, lng, "exact", "arcgis_poi"
    return None


async def _query_photon_poi(
    client: httpx.AsyncClient,
    queries: List[str],
    *,
    address: str,
    area: str,
    company: str,
    anchor_coords: Optional[Tuple[float, float]] = None,
) -> Optional[Tuple[float, float, str, str]]:
    """Query OSM Photon specifically for building or landmark POIs missing in Nominatim."""
    parsed = _extract_address_components(address)
    city_hint = parsed["core_parts"][-1] if parsed["core_parts"] else ""
    postal_code = parsed["postal_code"]
    target_tokens = _tokenize_significant(
        " ".join(parsed["core_parts"][:1] + parsed["landmarks"] + ([company] if company else []))
    )

    for q in queries[:4]:
        try:
            resp = await client.get(
                "https://photon.komoot.io/api/",
                params={"q": q, "limit": 3},
            )
            if resp.status_code != 200:
                continue
            features = resp.json().get("features") or []
        except Exception:
            continue

        for feat in features:
            props = feat.get("properties") or {}
            geom = (feat.get("geometry") or {}).get("coordinates") or []
            if len(geom) < 2:
                continue
            try:
                lng = float(geom[0])
                lat = float(geom[1])
            except (TypeError, ValueError):
                continue
            if not _is_valid_lat_lng(lat, lng):
                continue

            osm_key = str(props.get("osm_key") or "").lower()
            osm_val = str(props.get("osm_value") or "").lower()
            feat_type = str(props.get("type") or "").lower()
            if osm_key == "highway" or feat_type in {"city", "state", "country", "district"}:
                continue

            label = " ".join(
                str(props.get(k) or "")
                for k in ("name", "street", "city", "state", "postcode")
            ).strip()
            if not _is_candidate_plausible(
                label,
                address=address,
                area=area,
                company=company,
                city_hint=city_hint,
                postal_code=postal_code,
            ):
                continue
            name_tokens = _tokenize_significant(str(props.get("name") or ""))
            if not name_tokens or not (name_tokens & target_tokens):
                continue
            if anchor_coords is not None and _haversine_km(lat, lng, anchor_coords[0], anchor_coords[1]) > 25.0:
                continue

            # Require strong match for exact vs landmark
            is_building = osm_key in _EXACT_OSM_CLASSES or osm_val in _EXACT_OSM_TYPES
            prec = "exact" if is_building else "landmark"
            if any(lm.lower() in str(props.get("name") or "").lower() for lm in parsed["landmarks"]):
                prec = "landmark"
            return lat, lng, prec, "photon"
    return None


async def geocode_with_nominatim_detailed(
    address: str,
    area: str = "",
    company: str = "",
) -> Optional[Tuple[float, float, str, str]]:
    """
    Geocode an address with precision metadata: `(lat, lng, precision, source)`.
    Checks Nominatim first; if Nominatim only hits a coarse street/locality/city,
    validates against ArcGIS POI and Photon before settling on coarse coords.
    """
    nom_queries = _build_nominatim_queries(address=address, area=area, company=company)
    poi_queries = _build_poi_and_gmaps_queries(address=address, area=area, company=company)
    if not nom_queries and not poi_queries:
        return None

    cache_key = "||".join(q.lower() for q in nom_queries)
    if cache_key in _nominatim_cache:
        return _nominatim_cache[cache_key]

    settings = get_settings()
    headers = {
        "User-Agent": settings.NOMINATIM_USER_AGENT,
        "Accept": "application/json",
    }

    best: Optional[Tuple[float, float, str, str]] = None
    try:
        async with httpx.AsyncClient(
            timeout=settings.NOMINATIM_TIMEOUT_SECONDS,
            headers=headers,
        ) as client:
            best = await _query_nominatim_candidates(
                client,
                nom_queries,
                address=address,
                area=area,
                company=company,
            )

            if best is None or precision_rank(best[2]) < PRECISION_RANK["exact"]:
                anchor = (best[0], best[1]) if best is not None else None
                if settings.ARCGIS_GEOCODER_ENABLED:
                    arcgis_hit = await _query_arcgis_poi(
                        client,
                        poi_queries,
                        address=address,
                        area=area,
                        company=company,
                        anchor_coords=anchor,
                    )
                    if arcgis_hit is not None and (
                        best is None or precision_rank(arcgis_hit[2]) > precision_rank(best[2])
                    ):
                        best = arcgis_hit

                if (
                    settings.PHOTON_GEOCODER_ENABLED
                    and (best is None or precision_rank(best[2]) < PRECISION_RANK["exact"])
                ):
                    photon_hit = await _query_photon_poi(
                        client,
                        poi_queries,
                        address=address,
                        area=area,
                        company=company,
                        anchor_coords=anchor,
                    )
                    if photon_hit is not None and (
                        best is None or precision_rank(photon_hit[2]) > precision_rank(best[2])
                    ):
                        best = photon_hit
    except Exception as exc:
        logger.warning("HTTP geocoding failed: %s", exc)

    _nominatim_cache[cache_key] = best
    return best


async def geocode_with_nominatim(
    address: str,
    area: str = "",
    company: str = "",
) -> Optional[Tuple[float, float]]:
    """Geocode an address to (latitude, longitude) using OpenStreetMap Nominatim (+ POI refinement)."""
    hit = await geocode_with_nominatim_detailed(address=address, area=area, company=company)
    if hit is None:
        return None
    return hit[0], hit[1]


def build_gemini_maps_prompt(contact: Dict[str, Any]) -> str:
    """Fill the fixed Gemini prompt template with contact details."""
    phones = contact.get("phone_numbers") or []
    phone_str = ", ".join(str(p) for p in phones if str(p).strip()) or "N/A"
    return GEMINI_MAP_PROMPT_TEMPLATE.format(
        company=(contact.get("company") or "N/A").strip() or "N/A",
        full_name=(contact.get("full_name") or "N/A").strip() or "N/A",
        designation=(contact.get("designation") or "N/A").strip() or "N/A",
        address=(contact.get("address") or "N/A").strip() or "N/A",
        area=(contact.get("area") or "N/A").strip() or "N/A",
        plot_no=(contact.get("plot_no") or "N/A").strip() or "N/A",
        website=(contact.get("website") or "N/A").strip() or "N/A",
        phone=phone_str,
    )


def _find_installed_chromium_executable() -> Optional[str]:
    """Locate an installed Chromium / chrome-headless-shell binary across common Playwright caches."""
    backend_playwright = Path(__file__).resolve().parents[2] / ".playwright"
    if backend_playwright.exists():
        os.environ.setdefault("PLAYWRIGHT_BROWSERS_PATH", str(backend_playwright))

    candidate_roots: List[Path] = []
    env_path = os.environ.get("PLAYWRIGHT_BROWSERS_PATH", "").strip()
    if env_path:
        candidate_roots.append(Path(env_path))
    candidate_roots.append(backend_playwright)
    candidate_roots.append(Path.home() / ".cache" / "ms-playwright")
    candidate_roots.append(Path("/opt/render/.cache/ms-playwright"))
    local_app_data = os.environ.get("LOCALAPPDATA", "").strip()
    if local_app_data:
        candidate_roots.append(Path(local_app_data) / "ms-playwright")

    exe_names = (
        "chrome-headless-shell.exe",
        "chrome-headless-shell",
        "chrome.exe",
        "chrome",
    )
    for root in candidate_roots:
        if not root.exists():
            continue
        for folder_glob in ("chromium_headless_shell-*", "chromium-*"):
            for subdir in sorted(root.glob(folder_glob), reverse=True):
                for exe_name in exe_names:
                    matches = list(subdir.rglob(exe_name))
                    if matches:
                        return str(matches[0])
    return None


async def _launch_playwright_browser(pw: Any, headless: bool) -> Any:
    """Launch Playwright Chromium using default binary or fallback cached executable."""
    launch_args = ["--no-sandbox", "--disable-dev-shm-usage", "--disable-gpu"]
    local_browsers = Path(__file__).resolve().parents[2] / ".playwright"
    if local_browsers.exists():
        os.environ.setdefault("PLAYWRIGHT_BROWSERS_PATH", str(local_browsers))

    try:
        return await pw.chromium.launch(headless=headless, args=launch_args)
    except Exception as primary_exc:
        fallback_exe = _find_installed_chromium_executable()
        if fallback_exe:
            logger.info("Using discovered Playwright Chromium binary: %s", fallback_exe)
            return await pw.chromium.launch(
                headless=headless,
                executable_path=fallback_exe,
                args=launch_args,
            )
        raise primary_exc


async def _query_gemini_via_page(
    page: Any,
    contact: Dict[str, Any],
    *,
    need_coords: bool,
    timeout_ms: int,
) -> Tuple[str, Optional[Tuple[float, float]]]:
    """Submit prompt to gemini.google.com and read strictly from the model response node."""
    prompt_text = build_gemini_maps_prompt(contact)
    map_url = ""
    coords: Optional[Tuple[float, float]] = None

    await page.goto("https://gemini.google.com/app", wait_until="domcontentloaded")
    input_locator = page.locator(
        'div[role="textbox"], rich-textarea div[contenteditable="true"], textarea'
    ).first
    await input_locator.wait_for(state="visible", timeout=min(15000, timeout_ms))
    await input_locator.click()
    await input_locator.fill(prompt_text)

    send_btn = page.locator(
        'button[aria-label*="Send"], button[mattooltip*="Send"], button.send-button'
    ).first
    if await send_btn.count() > 0 and await send_btn.is_visible():
        await send_btn.click()
    else:
        await input_locator.press("Enter")

    # Wait strictly for Gemini's model response element (never match our own prompt's COORDS:)
    await page.wait_for_function(
        """() => {
            const nodes = document.querySelectorAll(
                'model-response, message-content, [data-message-author-role="model"], .model-response-text'
            );
            if (!nodes.length) return false;
            const last = nodes[nodes.length - 1];
            const txt = (last.innerText || '').trim();
            const stopBtn = document.querySelector('button[aria-label*="Stop"]');
            return txt.length > 5 && !stopBtn;
        }""",
        timeout=min(20000, timeout_ms),
    )

    response_data = await page.evaluate(
        """() => {
            const nodes = document.querySelectorAll(
                'model-response, message-content, [data-message-author-role="model"], .model-response-text'
            );
            if (!nodes.length) return {text: '', hrefs: []};
            const last = nodes[nodes.length - 1];
            const hrefs = Array.from(last.querySelectorAll('a[href*="maps"]'))
                .map(a => a.href)
                .filter(Boolean);
            return {text: last.innerText || '', hrefs};
        }"""
    )
    resp_text = str(response_data.get("text") or "")
    if "not verified" in resp_text.lower() or "could not verify" in resp_text.lower():
        return "", None

    for href in response_data.get("hrefs") or []:
        candidate = extract_google_maps_url(href)
        if candidate:
            map_url = candidate
            break
    if not map_url:
        map_url = extract_google_maps_url(resp_text)

    if need_coords:
        coords = extract_coords_from_text(map_url) or extract_coords_from_text(resp_text)
        if coords is None and map_url:
            try:
                await page.goto(map_url, wait_until="domcontentloaded", timeout=15000)
                await page.wait_for_function(
                    "() => /!3d-?\\d+\\.\\d+!4d-?\\d+\\.\\d+|@-?\\d+\\.\\d+,-?\\d+\\.\\d+/.test(window.location.href)",
                    timeout=10000,
                )
                coords = extract_coords_from_text(page.url)
            except Exception:
                pass
    return map_url, coords


def _score_gmaps_candidate(
    label: str,
    href: str,
    *,
    building_tokens: set[str],
    address_tokens: set[str],
    landmark_tokens: set[str],
) -> int:
    combined_tokens = _tokenize_significant(f"{label} {urllib.parse.unquote(href)}")
    score = 0
    if building_tokens:
        score += 12 * len(combined_tokens & building_tokens)
    score += 3 * len(combined_tokens & address_tokens)
    if landmark_tokens and not (combined_tokens & building_tokens) and (combined_tokens & landmark_tokens):
        score -= 4
    return score


async def _dismiss_consent_if_present(page: Any) -> None:
    if "consent.google." not in (page.url or ""):
        return
    try:
        btn = page.locator(
            'button:has-text("Accept all"), button:has-text("Reject all"), form button[type="submit"]'
        ).first
        if await btn.count() > 0 and await btn.is_visible():
            await btn.click()
            await page.wait_for_timeout(1500)
    except Exception:
        pass


async def _query_google_maps_via_page(
    page: Any,
    contact: Dict[str, Any],
    *,
    timeout_ms: int,
) -> Tuple[str, Optional[Tuple[float, float]]]:
    """
    Search Google Maps directly in Playwright for the contact's address/company
    and return `(canonical_place_url, (lat, lng))` for the matching pin.
    """
    address = str(contact.get("address") or "").strip()
    area = str(contact.get("area") or "").strip()
    company = str(contact.get("company") or "").strip()
    queries = _build_poi_and_gmaps_queries(address=address, area=area, company=company)
    if not queries:
        return "", None

    parsed = _extract_address_components(address)
    building_tokens = _tokenize_significant(parsed["core_parts"][0]) if parsed["core_parts"] else set()
    landmark_tokens = _tokenize_significant(" ".join(parsed["landmarks"]))
    address_tokens = _tokenize_significant(f"{address} {area}")

    for q in queries[:4]:
        search_url = f"https://www.google.com/maps/search/{urllib.parse.quote(q)}?hl=en"
        try:
            await page.goto(search_url, wait_until="domcontentloaded", timeout=min(20000, timeout_ms))
            await _dismiss_consent_if_present(page)
            page_text = await page.inner_text("body")
            if "unusual traffic" in page_text.lower() or "sorry/index" in (page.url or "").lower():
                logger.warning("Google Maps requested bot verification; stopping Playwright lookup.")
                return "", None

            await page.wait_for_function(
                """() => {
                    const href = window.location.href;
                    const directPlace = href.includes('/maps/place/')
                        && (/!3d-?\\d+\\.\\d+!4d-?\\d+\\.\\d+/.test(href) || /@-?\\d+\\.\\d+,-?\\d+\\.\\d+/.test(href));
                    const listLinks = document.querySelectorAll('a[href*="/maps/place/"]').length > 0;
                    return directPlace || listLinks;
                }""",
                timeout=min(12000, timeout_ms),
            )
            await page.wait_for_timeout(800)
        except Exception:
            continue

        cur_url = page.url or ""
        if "/maps/place/" in cur_url:
            place_coords = extract_coords_from_text(cur_url)
            if place_coords is not None:
                # Validate company-only hits so an unrelated fuzzy result is never accepted
                if not address and not area and company:
                    comp_tokens = _tokenize_significant(company)
                    url_tokens = _tokenize_significant(urllib.parse.unquote(cur_url))
                    if comp_tokens and not (comp_tokens <= url_tokens):
                        continue
                return cur_url, place_coords

        raw_links: List[Dict[str, str]] = await page.eval_on_selector_all(
            'a[href*="/maps/place/"]',
            'els => els.map(e => ({href: e.href || "", label: e.getAttribute("aria-label") || e.innerText || ""}))',
        )
        scored: List[Tuple[int, int, str, Tuple[float, float]]] = []
        for idx, item in enumerate(raw_links[:8]):
            href = str(item.get("href") or "")
            label = str(item.get("label") or "")
            coords = extract_coords_from_text(href)
            if not href or coords is None:
                continue
            score = _score_gmaps_candidate(
                label,
                href,
                building_tokens=building_tokens,
                address_tokens=address_tokens,
                landmark_tokens=landmark_tokens,
            )
            scored.append((score, -idx, href, coords))

        if scored:
            scored.sort(reverse=True)
            best_score, _, best_href, best_coords = scored[0]
            # Accept if candidate matched target tokens OR we had no stricter building tokens to verify
            if best_score > 0 or not building_tokens:
                return best_href, best_coords

    return "", None


async def fetch_location_via_playwright_gemini(
    contact: Dict[str, Any],
    *,
    need_coords: bool = True,
) -> Tuple[str, Optional[Tuple[float, float]]]:
    """
    Resolve accurate Google Maps URL (`map_url`) and pin coordinates via Playwright:
    - Submits the prompt template to `gemini.google.com` when configured/authenticated
      (strictly reading the model response node, never the prompt bubble).
    - Uses Google Maps Playwright search in the same browser session whenever Gemini
      is unauthenticated or unable to return a verified Google Maps link & coordinates.
    """
    settings = get_settings()
    if not settings.PLAYWRIGHT_LOCATION_ENABLED:
        return "", None

    if not (contact.get("address") or contact.get("company")):
        return "", None

    try:
        from playwright.async_api import async_playwright
    except ImportError:
        logger.warning("Playwright package is not installed; skipping Playwright lookup.")
        return "", None

    timeout_ms = max(10, settings.PLAYWRIGHT_TIMEOUT_SECONDS) * 1000
    state_path = (settings.PLAYWRIGHT_STORAGE_STATE_PATH or "").strip()
    has_auth_state = bool(state_path and os.path.exists(state_path))
    run_gemini = settings.PLAYWRIGHT_GEMINI_ENABLED and (
        not settings.PLAYWRIGHT_GEMINI_REQUIRE_AUTH or has_auth_state
    )

    map_url = ""
    coords: Optional[Tuple[float, float]] = None

    try:
        async with _playwright_semaphore:
            async with async_playwright() as pw:
                browser = await _launch_playwright_browser(
                    pw, headless=settings.PLAYWRIGHT_GEMINI_HEADLESS
                )
                context = None
                page = None
                try:
                    context_kwargs: Dict[str, Any] = {
                        "locale": "en-US",
                        "user_agent": (
                            "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
                            "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
                        ),
                        "viewport": {"width": 1280, "height": 800},
                    }
                    if has_auth_state:
                        context_kwargs["storage_state"] = state_path

                    context = await browser.new_context(**context_kwargs)
                    page = await context.new_page()
                    page.set_default_timeout(timeout_ms)

                    if run_gemini:
                        try:
                            map_url, coords = await _query_gemini_via_page(
                                page,
                                contact,
                                need_coords=need_coords,
                                timeout_ms=timeout_ms,
                            )
                        except Exception as gemini_exc:
                            logger.warning(
                                "Playwright Gemini lookup skipped/failed: %s", gemini_exc
                            )

                    if settings.PLAYWRIGHT_GOOGLE_MAPS_ENABLED and (
                        not map_url or (need_coords and coords is None)
                    ):
                        gm_url, gm_coords = await _query_google_maps_via_page(
                            page,
                            contact,
                            timeout_ms=timeout_ms,
                        )
                        if gm_url and not map_url:
                            map_url = gm_url
                        if gm_coords is not None and (coords is None or need_coords):
                            coords = gm_coords
                finally:
                    # Always close Playwright page, context, and Chromium immediately to free memory/CPU
                    if page is not None:
                        try:
                            await page.close()
                        except Exception:
                            pass
                    if context is not None:
                        try:
                            await context.close()
                        except Exception:
                            pass
                    try:
                        await browser.close()
                    except Exception:
                        pass
    except Exception as exc:
        logger.warning("Playwright location lookup unavailable: %s", exc)

    return map_url, coords


async def resolve_contact_location(
    contact: Dict[str, Any],
    *,
    run_nominatim: bool = True,
    run_playwright: bool = True,
    force: bool = False,
) -> Dict[str, Any]:
    """
    Resolve area, plot_no, latitude, longitude, map_url, location_precision, and location_source.
    - Never treats coarse road/locality/city coordinates as exact.
    - Upgrades coarse HTTP coordinates using Playwright Google Maps / Gemini exact place pins.
    """
    address = str(contact.get("address") or "").strip()
    company = str(contact.get("company") or "").strip()
    area, plot_no = extract_plot_and_area(
        address=address,
        existing_area="" if force else str(contact.get("area") or ""),
        existing_plot_no="" if force else str(contact.get("plot_no") or ""),
    )

    lat = None if force else contact.get("latitude")
    lng = None if force else contact.get("longitude")
    has_coords = isinstance(lat, (int, float)) and isinstance(lng, (int, float))
    resolved_lat: Optional[float] = float(lat) if has_coords else None
    resolved_lng: Optional[float] = float(lng) if has_coords else None
    resolved_precision = "" if force else str(contact.get("location_precision") or "").strip().lower()
    resolved_source = "" if force else str(contact.get("location_source") or "").strip().lower()
    map_url = "" if force else str(contact.get("map_url") or "").strip()

    if run_nominatim and (address or area) and (
        not has_coords or resolved_precision != "exact" or force
    ):
        nom_hit = await _resolve_http_with_compat(address=address, area=area, company=company)

        if nom_hit is not None:
            cand_lat, cand_lng, cand_prec, cand_src = nom_hit
            if resolved_lat is None or precision_rank(cand_prec) > precision_rank(resolved_precision):
                resolved_lat, resolved_lng = cand_lat, cand_lng
                resolved_precision = cand_prec
                resolved_source = cand_src

    need_exact_coords = resolved_lat is None or resolved_lng is None or resolved_precision != "exact"
    if run_playwright and (not map_url or need_exact_coords or force) and (address or area):
        enriched = {
            **contact,
            "area": area,
            "plot_no": plot_no,
        }
        pw_url, pw_coords = await fetch_location_via_playwright_gemini(
            enriched,
            need_coords=need_exact_coords,
        )
        if pw_url:
            map_url = pw_url
        if pw_coords is not None and (need_exact_coords or force):
            resolved_lat, resolved_lng = pw_coords
            resolved_precision = "exact"
            resolved_source = "google_maps_playwright"

    return {
        "area": area,
        "plot_no": plot_no,
        "latitude": resolved_lat,
        "longitude": resolved_lng,
        "map_url": map_url,
        "location_precision": resolved_precision,
        "location_source": resolved_source,
    }


_DEFAULT_GEOCODE_WITH_NOMINATIM = geocode_with_nominatim


async def _resolve_http_with_compat(
    address: str,
    area: str = "",
    company: str = "",
) -> Optional[Tuple[float, float, str, str]]:
    """Support test monkeypatching of `geocode_with_nominatim` cleanly."""
    if geocode_with_nominatim is not _DEFAULT_GEOCODE_WITH_NOMINATIM:
        coords = await geocode_with_nominatim(address=address, area=area, company=company)
        if coords is None:
            return None
        return coords[0], coords[1], "street", "nominatim"
    return await geocode_with_nominatim_detailed(address=address, area=area, company=company)
