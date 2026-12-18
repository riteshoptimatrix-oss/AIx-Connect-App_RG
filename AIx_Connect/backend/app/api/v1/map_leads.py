import math
from collections import defaultdict
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import APIRouter, Depends, HTTPException, Query, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pydantic import BaseModel, Field
from pymongo import DESCENDING

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.models.contact import serialize_contact_document
from app.schemas.auth import UserResponse
from app.schemas.scan_card import ScannedContactResponse
from app.services.location_migration import enrich_contacts_locations, enrich_single_contact
from app.services.location_service import (
    extract_plot_and_area,
    geocode_with_nominatim,
    geocode_with_nominatim_detailed,
)

_DEFAULT_MAP_NOMINATIM = geocode_with_nominatim

router = APIRouter(tags=["Map & Area Leads"])


class PlotCountItem(BaseModel):
    plot_no: str
    lead_count: int


class AreaLeadSnapshotItem(BaseModel):
    area_name: str
    lead_count: int
    plots: List[PlotCountItem] = Field(default_factory=list)


class AreaLeadSnapshotListResponse(BaseModel):
    items: List[AreaLeadSnapshotItem]


class MapContactItem(ScannedContactResponse):
    distance_km: Optional[float] = None
    has_coordinates: bool = False


class MapContactsResponse(BaseModel):
    items: List[MapContactItem]
    available_areas: List[str] = Field(default_factory=list)
    available_plots: List[str] = Field(default_factory=list)
    total_count: int = 0
    geocoded_count: int = 0


class EnrichContactsResponse(BaseModel):
    updated_count: int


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


def _doc_to_map_contact(
    doc: Dict[str, Any],
    *,
    user_lat: Optional[float] = None,
    user_lng: Optional[float] = None,
) -> MapContactItem:
    serialized = serialize_contact_document(doc)
    if not serialized["area"] or not serialized["plot_no"]:
        area, plot_no = extract_plot_and_area(
            address=serialized["address"],
            existing_area=serialized["area"],
            existing_plot_no=serialized["plot_no"],
        )
        serialized["area"] = area
        serialized["plot_no"] = plot_no

    lat = serialized.get("latitude")
    lng = serialized.get("longitude")
    has_coords = lat is not None and lng is not None
    dist: Optional[float] = None
    if has_coords and user_lat is not None and user_lng is not None:
        dist = round(_haversine_km(user_lat, user_lng, float(lat), float(lng)), 2)

    return MapContactItem(
        **serialized,
        distance_km=dist,
        has_coordinates=has_coords,
    )


@router.get(
    "/leads/areas",
    response_model=AreaLeadSnapshotListResponse,
    status_code=status.HTTP_200_OK,
    summary="List areas with lead counts and plot breakdown for the authenticated user",
)
async def get_leads_areas(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AreaLeadSnapshotListResponse:
    current_user, _ = session
    cursor = db["contacts"].find({"user_id": current_user.id})

    area_totals: Dict[str, int] = defaultdict(int)
    area_plots: Dict[str, Dict[str, int]] = defaultdict(lambda: defaultdict(int))

    async for doc in cursor:
        area, plot_no = extract_plot_and_area(
            address=str(doc.get("address") or ""),
            existing_area=str(doc.get("area") or ""),
            existing_plot_no=str(doc.get("plot_no") or ""),
        )
        area_key = area or "Unassigned"
        area_totals[area_key] += 1
        if plot_no:
            area_plots[area_key][plot_no] += 1

    sorted_areas = sorted(
        area_totals.items(),
        key=lambda item: (item[0] == "Unassigned", -item[1], item[0].lower()),
    )

    items: List[AreaLeadSnapshotItem] = []
    for area_name, count in sorted_areas:
        plots = [
            PlotCountItem(plot_no=plot_name, lead_count=plot_count)
            for plot_name, plot_count in sorted(
                area_plots[area_name].items(),
                key=lambda p: (-p[1], p[0].lower()),
            )
        ]
        items.append(
            AreaLeadSnapshotItem(
                area_name=area_name,
                lead_count=count,
                plots=plots,
            )
        )

    return AreaLeadSnapshotListResponse(items=items)


@router.get(
    "/map/contacts",
    response_model=MapContactsResponse,
    status_code=status.HTTP_200_OK,
    summary="List contacts with coordinates, map_url, area, and plot_no metadata",
)
async def get_map_contacts(
    area: Optional[str] = Query(default=None, max_length=150),
    plot_no: Optional[str] = Query(default=None, max_length=80),
    q: Optional[str] = Query(default=None, max_length=100),
    user_lat: Optional[float] = Query(default=None, ge=-90.0, le=90.0),
    user_lng: Optional[float] = Query(default=None, ge=-180.0, le=180.0),
    radius_km: Optional[float] = Query(default=None, gt=0.0, le=500.0),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MapContactsResponse:
    current_user, _ = session
    cursor = db["contacts"].find({"user_id": current_user.id}).sort("created_at", DESCENDING)

    all_items: List[MapContactItem] = []
    areas_set: set[str] = set()
    plots_set: set[str] = set()

    docs = await cursor.to_list(length=500)

    # Auto-geocode up to 10 existing contacts that have address/area but no coordinates yet
    auto_geocoded = 0
    for doc in docs:
        if auto_geocoded >= 10:
            break
        has_coords = doc.get("latitude") is not None and doc.get("longitude") is not None
        if has_coords:
            continue
        address = str(doc.get("address") or "").strip()
        company = str(doc.get("company") or "").strip()
        extracted_area, extracted_plot = extract_plot_and_area(
            address=address,
            existing_area=str(doc.get("area") or ""),
            existing_plot_no=str(doc.get("plot_no") or ""),
        )
        if not (address or extracted_area):
            continue

        if geocode_with_nominatim is not _DEFAULT_MAP_NOMINATIM:
            raw_coords = await geocode_with_nominatim(
                address=address,
                area=extracted_area,
                company=company,
            )
            hit = (
                (raw_coords[0], raw_coords[1], "street", "nominatim")
                if raw_coords is not None
                else None
            )
        else:
            hit = await geocode_with_nominatim_detailed(
                address=address,
                area=extracted_area,
                company=company,
            )

        auto_geocoded += 1
        updates: Dict[str, Any] = {}
        if extracted_area and not doc.get("area"):
            doc["area"] = extracted_area
            updates["area"] = extracted_area
        if extracted_plot and not doc.get("plot_no"):
            doc["plot_no"] = extracted_plot
            updates["plot_no"] = extracted_plot
        if hit is not None:
            lat_val, lng_val, prec_val, src_val = hit
            doc["latitude"] = lat_val
            doc["longitude"] = lng_val
            doc["location_precision"] = prec_val
            doc["location_source"] = src_val
            updates["latitude"] = lat_val
            updates["longitude"] = lng_val
            updates["location_precision"] = prec_val
            updates["location_source"] = src_val
        if updates:
            updates["updated_at"] = datetime.now(timezone.utc)
            await db["contacts"].update_one({"_id": doc["_id"]}, {"$set": updates})

    for doc in docs:
        item = _doc_to_map_contact(doc, user_lat=user_lat, user_lng=user_lng)
        all_items.append(item)
        if item.area:
            areas_set.add(item.area)
        if item.plot_no:
            plots_set.add(item.plot_no)

    area_filter = (area or "").strip().lower()
    plot_filter = (plot_no or "").strip().lower()
    query_filter = (q or "").strip().lower()

    filtered: List[MapContactItem] = []
    for item in all_items:
        if area_filter and area_filter not in item.area.lower() and area_filter not in item.address.lower():
            continue
        if plot_filter and plot_filter not in item.plot_no.lower() and plot_filter not in item.address.lower():
            continue
        if query_filter:
            haystack = " ".join(
                [
                    item.full_name,
                    item.company,
                    item.designation,
                    item.address,
                    item.area,
                    item.plot_no,
                    item.email,
                    " ".join(item.phone_numbers),
                ]
            ).lower()
            if query_filter not in haystack:
                continue
        if (
            radius_km is not None
            and item.has_coordinates
            and item.distance_km is not None
            and item.distance_km > radius_km
        ):
            continue
        filtered.append(item)

    geocoded_count = sum(1 for item in filtered if item.has_coordinates)
    return MapContactsResponse(
        items=filtered,
        available_areas=sorted(areas_set, key=str.lower),
        available_plots=sorted(plots_set, key=str.lower),
        total_count=len(filtered),
        geocoded_count=geocoded_count,
    )


@router.post(
    "/map/contacts/enrich",
    response_model=EnrichContactsResponse,
    status_code=status.HTTP_200_OK,
    summary="Geocode and enrich contacts missing coordinates or Google Maps URL",
)
async def enrich_all_map_contacts(
    run_playwright: bool = Query(default=False),
    force: bool = Query(default=False),
    limit: int = Query(default=50, ge=1, le=200),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> EnrichContactsResponse:
    current_user, _ = session
    updated = await enrich_contacts_locations(
        db,
        user_id=current_user.id,
        run_nominatim=True,
        run_playwright=run_playwright,
        force=force,
        limit=limit,
    )
    return EnrichContactsResponse(updated_count=updated)


@router.post(
    "/map/contacts/{contact_id}/locate",
    response_model=MapContactItem,
    status_code=status.HTTP_200_OK,
    summary="Resolve coordinates (Nominatim + Playwright fallback) and Google Maps URL for one contact",
)
async def locate_single_contact(
    contact_id: str,
    run_playwright: bool = Query(default=True),
    force: bool = Query(default=True),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MapContactItem:
    current_user, _ = session
    try:
        object_id = ObjectId(contact_id)
    except InvalidId as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid contact ID format.",
        ) from exc

    doc = await enrich_single_contact(
        db,
        contact_id=object_id,
        user_id=current_user.id,
        run_nominatim=True,
        run_playwright=run_playwright,
        force=force,
    )
    if doc is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Contact not found.",
        )
    return _doc_to_map_contact(doc)
