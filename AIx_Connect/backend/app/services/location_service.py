import asyncio
import logging
import os
from pathlib import Path
import re
from typing import Any, Dict, List, Optional, Tuple

import httpx

from app.core.config import get_settings

logger = logging.getLogger("aix_connect.location")
_playwright_semaphore = asyncio.Semaphore(1)
_nominatim_cache: Dict[str, Optional[Tuple[float, float]]] = {}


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
_LANDMARK_RE = re.compile(
    r"^(?:opp\.?|opposite|near|nr\.?|behind|beside|above|below|b/h)\b",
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
_URL_AT_COORDS_RE = re.compile(r"@(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)")
_URL_Q_COORDS_RE = re.compile(r"[?&](?:q|ll|query)=(-?\d{1,2}\.\d+),\s*(-?\d{1,3}\.\d+)")
_COORDS_LINE_RE = re.compile(
    r"(?:COORDS?|LAT(?:ITUDE)?[,/ ]+LON(?:GITUDE)?)\s*[:=]\s*(-?\d{1,2}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)",
    re.IGNORECASE,
)
_GENERIC_COORDS_RE = re.compile(r"\b(-?\d{1,2}\.\d{3,8})\s*,\s*(-?\d{1,3}\.\d{3,8})\b")


def _split_address_segments(address: str) -> List[str]:
    """Split an address on commas, newlines, and landmark sentence dots."""
    normalized = _normalize_spacing_for_geocoding((address or "").replace("\n", ", "))
    # Split ". " boundaries (except abbreviations like "Opp.", "No.", "St.", "Rd.", "Dr.", "Nr.")
    normalized = re.sub(
        r"(?<!\bOpp)(?<!\bNo)(?<!\bSt)(?<!\bRd)(?<!\bDr)(?<!\bNr)\.\s+",
        ", ",
        normalized,
        flags=re.IGNORECASE,
    )
    return [seg.strip() for seg in normalized.split(",") if seg.strip()]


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

    # 1. Extract plot_no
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

    # 2. Extract area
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


def extract_google_maps_url(text: str) -> str:
    """Extract the first valid Google Maps URL from text."""
    if not text:
        return ""
    match = _GOOGLE_MAPS_URL_RE.search(text)
    if not match:
        return ""
    return match.group(0).rstrip(".,;)]}>\"'")


def extract_coords_from_text(text: str) -> Optional[Tuple[float, float]]:
    """Extract (latitude, longitude) from a Google Maps URL or Gemini response text."""
    if not text:
        return None
    for pattern in (_URL_AT_COORDS_RE, _URL_Q_COORDS_RE, _COORDS_LINE_RE, _GENERIC_COORDS_RE):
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
    queries: List[str] = []

    def _add(q: str) -> None:
        cleaned_q = " ".join(q.split()).strip(" ,.-")
        if cleaned_q and cleaned_q not in queries:
            queries.append(cleaned_q)

    cleaned = _normalize_spacing_for_geocoding((address or "").replace("\n", ", "))
    if cleaned:
        _add(cleaned)
        parts = _split_address_segments(cleaned)
        filtered_parts = [
            _PIN_RE.sub("", p).strip(" ,.-")
            for p in parts
            if not _LANDMARK_RE.match(p)
            and not _LEADING_UNIT_RE.match(p)
            and not _PLOT_EXPLICIT_RE.fullmatch(p)
        ]
        filtered_parts = [
            p
            for p in filtered_parts
            if p and p.lower() not in _IGNORED_AREA_TOKENS
        ]

        # Separate non-state parts so we query street/locality + city BEFORE bare city/state
        non_state = [p for p in filtered_parts if p.lower() not in _STATE_TOKENS]
        if filtered_parts:
            _add(", ".join(filtered_parts))
        if len(non_state) >= 3:
            _add(", ".join(non_state[-3:]))
        if len(non_state) >= 2:
            city = non_state[-1]
            # Try street/road + city (e.g. "Corporate Rd, Ahmedabad" or "Anand Nagar Road, Ahmedabad")
            for seg in non_state[:-1]:
                if re.search(r"\b(road|rd|street|st|marg|nagar|gidc|estate|phase|sector|circle|cross)\b", seg, re.IGNORECASE):
                    _add(f"{seg}, {city}")
            # Locality + city (e.g. "Prahlad Nagar, Ahmedabad")
            _add(", ".join(non_state[-2:]))
            for seg in reversed(non_state[:-2]):
                _add(f"{seg}, {city}")
        if len(filtered_parts) >= 2:
            _add(", ".join(filtered_parts[-2:]))
        if non_state:
            _add(non_state[-1])

    norm_area = _normalize_spacing_for_geocoding(area)
    if norm_area:
        _add(norm_area)
    if company and norm_area:
        _add(f"{company.strip()}, {norm_area}")
    elif company and not cleaned and not norm_area:
        _add(company.strip())
    return queries


async def geocode_with_nominatim(
    address: str,
    area: str = "",
    company: str = "",
) -> Optional[Tuple[float, float]]:
    """Geocode an address to (latitude, longitude) using OpenStreetMap Nominatim."""
    queries = _build_nominatim_queries(address=address, area=area, company=company)
    if not queries:
        return None

    cache_key = "||".join(q.lower() for q in queries)
    if cache_key in _nominatim_cache:
        return _nominatim_cache[cache_key]

    settings = get_settings()
    headers = {
        "User-Agent": settings.NOMINATIM_USER_AGENT,
        "Accept": "application/json",
    }
    url = "https://nominatim.openstreetmap.org/search"

    try:
        async with httpx.AsyncClient(
            timeout=settings.NOMINATIM_TIMEOUT_SECONDS,
            headers=headers,
        ) as client:
            for q in queries:
                resp = await client.get(
                    url,
                    params={"q": q, "format": "json", "limit": 1},
                )
                if resp.status_code != 200:
                    continue
                data = resp.json()
                if isinstance(data, list) and data:
                    first = data[0]
                    try:
                        lat = float(first["lat"])
                        lng = float(first["lon"])
                    except (KeyError, TypeError, ValueError):
                        continue
                    if _is_valid_lat_lng(lat, lng):
                        _nominatim_cache[cache_key] = (lat, lng)
                        return lat, lng
    except Exception as exc:
        logger.warning("Nominatim geocoding failed: %s", exc)
    _nominatim_cache[cache_key] = None
    return None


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


async def fetch_location_via_playwright_gemini(
    contact: Dict[str, Any],
    *,
    need_coords: bool = True,
) -> Tuple[str, Optional[Tuple[float, float]]]:
    """
    Open gemini.google.com via Playwright, submit the fixed prompt template
    for the contact, extract the Google Maps link (`map_url`), and extract
    fallback (latitude, longitude) when Nominatim could not resolve the address.
    """
    settings = get_settings()
    if not settings.PLAYWRIGHT_LOCATION_ENABLED:
        return "", None

    if not (contact.get("address") or contact.get("company")):
        return "", None

    local_browsers = Path(__file__).resolve().parents[2] / ".playwright"
    if local_browsers.exists():
        os.environ.setdefault("PLAYWRIGHT_BROWSERS_PATH", str(local_browsers))

    try:
        from playwright.async_api import async_playwright
    except ImportError:
        logger.warning("Playwright package is not installed; skipping Playwright lookup.")
        return "", None

    prompt_text = build_gemini_maps_prompt(contact)
    timeout_ms = max(10, settings.PLAYWRIGHT_TIMEOUT_SECONDS) * 1000
    map_url = ""
    coords: Optional[Tuple[float, float]] = None

    try:
        async with _playwright_semaphore:
            async with async_playwright() as pw:
                browser = await pw.chromium.launch(
                    headless=settings.PLAYWRIGHT_GEMINI_HEADLESS
                )
                context = None
                page = None
                try:
                    context_kwargs: Dict[str, Any] = {}
                    state_path = (settings.PLAYWRIGHT_STORAGE_STATE_PATH or "").strip()
                    if state_path and os.path.exists(state_path):
                        context_kwargs["storage_state"] = state_path

                    context = await browser.new_context(**context_kwargs)
                    page = await context.new_page()
                    page.set_default_timeout(timeout_ms)

                    await page.goto(
                        "https://gemini.google.com/app", wait_until="domcontentloaded"
                    )

                    # Locate the prompt input box in Gemini web UI
                    input_locator = page.locator(
                        'div[role="textbox"], rich-textarea div[contenteditable="true"], textarea'
                    ).first
                    await input_locator.wait_for(
                        state="visible", timeout=min(15000, timeout_ms)
                    )
                    await input_locator.click()
                    await input_locator.fill(prompt_text)

                    # Submit prompt
                    send_btn = page.locator(
                        'button[aria-label*="Send"], button[mattooltip*="Send"], button.send-button'
                    ).first
                    if await send_btn.count() > 0 and await send_btn.is_visible():
                        await send_btn.click()
                    else:
                        await input_locator.press("Enter")

                    # Wait for Gemini response containing a Maps URL or COORDS
                    await page.wait_for_function(
                        """() => {
                            const txt = document.body ? document.body.innerText : '';
                            return txt.includes('google.com/maps')
                                || txt.includes('maps.app.goo.gl')
                                || txt.includes('maps.google.')
                                || /COORDS\\s*:/i.test(txt);
                        }""",
                        timeout=timeout_ms,
                    )

                    # Extract anchor hrefs first (often cleaner than innerText), then full text
                    hrefs: List[str] = await page.eval_on_selector_all(
                        'a[href*="maps"]',
                        "els => els.map(e => e.href).filter(Boolean)",
                    )
                    body_text = await page.inner_text("body")

                    for href in hrefs:
                        candidate = extract_google_maps_url(href)
                        if candidate:
                            map_url = candidate
                            break
                    if not map_url:
                        map_url = extract_google_maps_url(body_text)

                    if need_coords:
                        coords = extract_coords_from_text(
                            map_url
                        ) or extract_coords_from_text(body_text)
                        # If we got a short/search Google Maps URL without coordinates, resolve via Maps page
                        if coords is None and map_url:
                            try:
                                await page.goto(
                                    map_url,
                                    wait_until="domcontentloaded",
                                    timeout=15000,
                                )
                                await page.wait_for_function(
                                    "() => /@-?\\d+\\.\\d+,-?\\d+\\.\\d+/.test(window.location.href)",
                                    timeout=10000,
                                )
                                coords = extract_coords_from_text(page.url)
                            except Exception:
                                pass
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
        logger.warning("Playwright Gemini location lookup unavailable: %s", exc)

    return map_url, coords


async def resolve_contact_location(
    contact: Dict[str, Any],
    *,
    run_nominatim: bool = True,
    run_playwright: bool = True,
) -> Dict[str, Any]:
    """
    Resolve area, plot_no, latitude, longitude, and map_url for a contact.
    - Auto-extracts area and plot_no from address if missing.
    - Geocodes via OpenStreetMap Nominatim first.
    - Runs Playwright Gemini pipeline to obtain map_url and fallback coordinates.
    """
    address = str(contact.get("address") or "").strip()
    company = str(contact.get("company") or "").strip()
    area, plot_no = extract_plot_and_area(
        address=address,
        existing_area=str(contact.get("area") or ""),
        existing_plot_no=str(contact.get("plot_no") or ""),
    )

    lat = contact.get("latitude")
    lng = contact.get("longitude")
    has_coords = isinstance(lat, (int, float)) and isinstance(lng, (int, float))
    resolved_lat: Optional[float] = float(lat) if has_coords else None
    resolved_lng: Optional[float] = float(lng) if has_coords else None
    map_url = str(contact.get("map_url") or "").strip()

    if run_nominatim and not has_coords and (address or area):
        nom_coords = await geocode_with_nominatim(address=address, area=area, company=company)
        if nom_coords is not None:
            resolved_lat, resolved_lng = nom_coords

    need_coords = resolved_lat is None or resolved_lng is None
    if run_playwright and (not map_url or need_coords) and (address or company):
        enriched = {
            **contact,
            "area": area,
            "plot_no": plot_no,
        }
        pw_url, pw_coords = await fetch_location_via_playwright_gemini(
            enriched,
            need_coords=need_coords,
        )
        if pw_url and not map_url:
            map_url = pw_url
        if need_coords and pw_coords is not None:
            resolved_lat, resolved_lng = pw_coords

    return {
        "area": area,
        "plot_no": plot_no,
        "latitude": resolved_lat,
        "longitude": resolved_lng,
        "map_url": map_url,
    }
