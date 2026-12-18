"""CLI entry point to backfill location schema fields and geocode contacts."""

import asyncio
import argparse

from app.services.location_migration import _run_cli


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Migrate contacts schema with area, plot_no, latitude, longitude, and map_url."
    )
    parser.add_argument("--geocode", action="store_true", help="Run Nominatim geocoding")
    parser.add_argument(
        "--playwright",
        action="store_true",
        help="Run Playwright gemini.google.com lookup for map_url and fallback coordinates",
    )
    parser.add_argument("--limit", type=int, default=100, help="Max contacts to enrich")
    args = parser.parse_args()
    asyncio.run(_run_cli(args.geocode, args.playwright, args.limit))


if __name__ == "__main__":
    main()
