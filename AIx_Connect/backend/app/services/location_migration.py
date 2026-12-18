import argparse
import asyncio
import logging
from datetime import datetime, timezone
from typing import Any, Dict

from motor.motor_asyncio import AsyncIOMotorDatabase

from app.database.mongodb import mongodb
from app.models.contact import generate_share_token
from app.services.location_service import (
    extract_plot_and_area,
    precision_rank,
    resolve_contact_location,
)

logger = logging.getLogger("aix_connect.location_migration")


async def migrate_contacts_schema(db: AsyncIOMotorDatabase) -> int:
    """
    Backfill missing optional location fields (area, plot_no, latitude,
    longitude, map_url, location_precision, location_source) on existing
    contact documents and auto-extract area/plot_no from address when unset.
    """
    contacts = db["contacts"]
    query = {
        "$or": [
            {"area": {"$exists": False}},
            {"plot_no": {"$exists": False}},
            {"latitude": {"$exists": False}},
            {"longitude": {"$exists": False}},
            {"map_url": {"$exists": False}},
            {"location_precision": {"$exists": False}},
            {"location_source": {"$exists": False}},
            {"share_token": {"$exists": False}},
            {"share_token": ""},
            {"area": ""},
            {"plot_no": ""},
        ]
    }
    updated_count = 0
    cursor = contacts.find(query)
    async for doc in cursor:
        address = str(doc.get("address") or "")
        existing_area = str(doc.get("area") or "")
        existing_plot = str(doc.get("plot_no") or "")
        area, plot_no = extract_plot_and_area(
            address=address,
            existing_area=existing_area,
            existing_plot_no=existing_plot,
        )

        updates: Dict[str, Any] = {}
        if "area" not in doc or (not existing_area and area):
            updates["area"] = area
        if "plot_no" not in doc or (not existing_plot and plot_no):
            updates["plot_no"] = plot_no
        if "latitude" not in doc:
            updates["latitude"] = None
        if "longitude" not in doc:
            updates["longitude"] = None
        if "map_url" not in doc:
            updates["map_url"] = ""
        if "location_precision" not in doc:
            updates["location_precision"] = ""
        if "location_source" not in doc:
            updates["location_source"] = ""
        if not doc.get("share_token"):
            updates["share_token"] = generate_share_token()

        if updates:
            updates["updated_at"] = datetime.now(timezone.utc)
            await contacts.update_one({"_id": doc["_id"]}, {"$set": updates})
            updated_count += 1

    if updated_count:
        logger.info("Migrated location schema fields on %d contact(s).", updated_count)
    return updated_count


async def enrich_single_contact(
    db: AsyncIOMotorDatabase,
    *,
    contact_id: Any,
    user_id: str,
    run_nominatim: bool = True,
    run_playwright: bool = True,
    force: bool = False,
) -> Dict[str, Any] | None:
    """Resolve and persist location fields for a single contact document."""
    contacts = db["contacts"]
    doc = await contacts.find_one({"_id": contact_id, "user_id": user_id})
    if doc is None:
        return None

    resolved = await resolve_contact_location(
        doc,
        run_nominatim=run_nominatim,
        run_playwright=run_playwright,
        force=force,
    )
    existing_prec = str(doc.get("location_precision") or "")
    new_prec = str(resolved.get("location_precision") or "")
    updates: Dict[str, Any] = {}

    if resolved["area"] and (force or resolved["area"] != (doc.get("area") or "")):
        updates["area"] = resolved["area"]
    if resolved["plot_no"] and (force or resolved["plot_no"] != (doc.get("plot_no") or "")):
        updates["plot_no"] = resolved["plot_no"]

    if resolved["latitude"] is not None and resolved["longitude"] is not None:
        should_update_coords = (
            force
            or doc.get("latitude") is None
            or doc.get("longitude") is None
            or (
                precision_rank(new_prec) > precision_rank(existing_prec)
                and (
                    resolved["latitude"] != doc.get("latitude")
                    or resolved["longitude"] != doc.get("longitude")
                    or new_prec != existing_prec
                )
            )
            or (new_prec == "exact" and existing_prec != "exact")
        )
        if should_update_coords:
            updates["latitude"] = resolved["latitude"]
            updates["longitude"] = resolved["longitude"]
            updates["location_precision"] = new_prec
            updates["location_source"] = resolved.get("location_source") or ""

    if resolved["map_url"] and (force or resolved["map_url"] != (doc.get("map_url") or "")):
        updates["map_url"] = resolved["map_url"]

    if updates:
        updates["updated_at"] = datetime.now(timezone.utc)
        doc = await contacts.find_one_and_update(
            {"_id": contact_id, "user_id": user_id},
            {"$set": updates},
            return_document=True,
        )
    return doc


async def enrich_contacts_locations(
    db: AsyncIOMotorDatabase,
    *,
    user_id: str | None = None,
    run_nominatim: bool = True,
    run_playwright: bool = False,
    force: bool = False,
    limit: int = 100,
) -> int:
    """Resolve missing or imprecise coordinates, area/plot, and map_url across contacts."""
    contacts = db["contacts"]
    if force:
        query: Dict[str, Any] = {
            "$or": [
                {"address": {"$ne": ""}},
                {"area": {"$ne": ""}},
            ]
        }
    else:
        query = {
            "$and": [
                {
                    "$or": [
                        {"address": {"$ne": ""}},
                        {"area": {"$ne": ""}},
                    ]
                },
                {
                    "$or": [
                        {"latitude": None},
                        {"longitude": None},
                        {"map_url": ""},
                        {"map_url": {"$exists": False}},
                        {"location_precision": {"$ne": "exact"}},
                        {"location_precision": {"$exists": False}},
                    ]
                },
            ]
        }
    if user_id:
        query["user_id"] = user_id

    enriched_count = 0
    cursor = contacts.find(query).limit(limit)
    async for doc in cursor:
        target_doc = dict(doc)
        if force:
            target_doc["area"] = ""
            target_doc["plot_no"] = ""
            target_doc["latitude"] = None
            target_doc["longitude"] = None
            target_doc["location_precision"] = ""
            target_doc["location_source"] = ""
            target_doc["map_url"] = ""

        resolved = await resolve_contact_location(
            target_doc,
            run_nominatim=run_nominatim,
            run_playwright=run_playwright,
            force=force,
        )
        existing_prec = str(doc.get("location_precision") or "")
        new_prec = str(resolved.get("location_precision") or "")
        updates: Dict[str, Any] = {}

        if resolved["area"] and (force or not doc.get("area")):
            updates["area"] = resolved["area"]
        if resolved["plot_no"] and (force or not doc.get("plot_no")):
            updates["plot_no"] = resolved["plot_no"]

        if resolved["latitude"] is not None and resolved["longitude"] is not None:
            should_update_coords = (
                force
                or doc.get("latitude") is None
                or doc.get("longitude") is None
                or precision_rank(new_prec) > precision_rank(existing_prec)
                or (new_prec == "exact" and existing_prec != "exact")
            )
            if should_update_coords:
                updates["latitude"] = resolved["latitude"]
                updates["longitude"] = resolved["longitude"]
                updates["location_precision"] = new_prec
                updates["location_source"] = resolved.get("location_source") or ""

        if resolved["map_url"] and (force or not doc.get("map_url")):
            updates["map_url"] = resolved["map_url"]

        if updates:
            updates["updated_at"] = datetime.now(timezone.utc)
            await contacts.update_one({"_id": doc["_id"]}, {"$set": updates})
            enriched_count += 1
    return enriched_count


async def _run_cli(geocode: bool, playwright: bool, force: bool, limit: int) -> None:
    await mongodb.connect()
    try:
        db = mongodb.get_database()
        migrated = await migrate_contacts_schema(db)
        print(f"Schema fields migrated on {migrated} contact(s).")
        if geocode or playwright:
            enriched = await enrich_contacts_locations(
                db,
                run_nominatim=geocode,
                run_playwright=playwright,
                force=force,
                limit=limit,
            )
            print(f"Location coordinates/map_url enriched on {enriched} contact(s).")
    finally:
        await mongodb.disconnect()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="Migrate existing contacts with area, plot_no, latitude, longitude, and map_url."
    )
    parser.add_argument("--geocode", action="store_true", help="Run Nominatim/HTTP geocoding")
    parser.add_argument(
        "--playwright",
        action="store_true",
        help="Run Playwright Google Maps/Gemini lookup for exact pin coordinates and map_url",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Re-resolve coordinates even if approximate coordinates already exist",
    )
    parser.add_argument("--limit", type=int, default=100, help="Max contacts to enrich")
    args = parser.parse_args()
    asyncio.run(_run_cli(args.geocode, args.playwright, args.force, args.limit))
