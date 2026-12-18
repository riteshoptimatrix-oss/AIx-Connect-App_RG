from datetime import datetime, timezone
from typing import Any, Dict

import pytest
from httpx import AsyncClient

from app.database.mongodb import mongodb
from app.services import location_service
from app.services.location_migration import migrate_contacts_schema


def test_extract_plot_and_area_from_addresses() -> None:
    area1, plot1 = location_service.extract_plot_and_area(
        "409,Pushpam Complex,Opp.Seema Hall. AnandNagarRoad,Ahmedabad-380015"
    )
    assert plot1 == "409"
    assert area1 == "Anand Nagar Road, Ahmedabad"

    area_corp, plot_corp = location_service.extract_plot_and_area(
        "Indraprastha Corporate, 706, Corporate Rd, opposite Shell Petrol Pump, "
        "Chinar Bungalows, Prahlad Nagar, Ahmedabad, Gujarat 380015"
    )
    assert plot_corp == "706"
    assert area_corp == "Prahlad Nagar, Ahmedabad"

    queries = location_service._build_nominatim_queries(
        "Indraprastha Corporate, 706, Corporate Rd, opposite Shell Petrol Pump, "
        "Chinar Bungalows, Prahlad Nagar, Ahmedabad, Gujarat 380015",
        area=area_corp,
    )
    assert "Corporate Rd, Ahmedabad" in queries
    assert "Prahlad Nagar, Ahmedabad" in queries
    assert queries.index("Corporate Rd, Ahmedabad") < queries.index("Ahmedabad, Gujarat")

    area2, plot2 = location_service.extract_plot_and_area(
        "Plot No. 42, GIDC Phase 2, Vatva, Ahmedabad"
    )
    assert plot2 == "Plot 42"
    assert area2 == "Vatva, Ahmedabad"

    # Existing values are preserved when already set
    area3, plot3 = location_service.extract_plot_and_area(
        "Plot No. 99, Naroda, Ahmedabad",
        existing_area="Naroda GIDC",
        existing_plot_no="Plot 99",
    )
    assert area3 == "Naroda GIDC"
    assert plot3 == "Plot 99"


def test_extract_google_maps_url_and_coords() -> None:
    sample_text = (
        "MAP_URL: https://www.google.com/maps/place/OptiMatrix/@23.01234,72.52345,17z\n"
        "COORDS: 23.01234, 72.52345"
    )
    url = location_service.extract_google_maps_url(sample_text)
    assert url == "https://www.google.com/maps/place/OptiMatrix/@23.01234,72.52345,17z"
    coords = location_service.extract_coords_from_text(sample_text)
    assert coords == (23.01234, 72.52345)

    # Prefer exact !3d!4d pin coordinates over camera center @lat,lng in Google Maps URLs
    place_url = (
        "https://www.google.com/maps/place/Indraprastha+Corporate/"
        "@23.0127608,72.5119428,17z/data=!3m1!4b1!8m2!3d23.0127638!4d72.5119773"
    )
    assert location_service.extract_coords_from_text(place_url) == (23.0127638, 72.5119773)


@pytest.mark.asyncio
async def test_resolve_contact_location_uses_playwright_fallback_when_nominatim_fails(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def _fake_nominatim(*args: Any, **kwargs: Any) -> None:
        return None

    async def _fake_playwright(
        contact: Dict[str, Any], *, need_coords: bool = True
    ) -> tuple[str, tuple[float, float]]:
        assert need_coords is True
        return (
            "https://www.google.com/maps/place/TestCo/@23.015,72.515,17z",
            (23.015, 72.515),
        )

    monkeypatch.setattr(location_service, "geocode_with_nominatim_detailed", _fake_nominatim)
    monkeypatch.setattr(
        location_service,
        "fetch_location_via_playwright_gemini",
        _fake_playwright,
    )

    resolved = await location_service.resolve_contact_location(
        {
            "company": "TestCo",
            "address": "Plot 12, Vatva GIDC, Ahmedabad",
        }
    )
    assert resolved["plot_no"] == "Plot 12"
    assert resolved["area"] == "Vatva GIDC, Ahmedabad"
    assert resolved["latitude"] == 23.015
    assert resolved["longitude"] == 72.515
    assert resolved["location_precision"] == "exact"
    assert resolved["map_url"].startswith("https://www.google.com/maps/")


@pytest.mark.asyncio
async def test_resolve_contact_location_upgrades_coarse_street_coords(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def _coarse_http(*args: Any, **kwargs: Any) -> tuple[float, float, str, str]:
        # Simulate Nominatim hitting only the road centroid (~1 km away)
        return (23.0020112, 72.5026919, "street", "nominatim")

    async def _exact_playwright(
        contact: Dict[str, Any], *, need_coords: bool = True
    ) -> tuple[str, tuple[float, float]]:
        assert need_coords is True
        return (
            "https://www.google.com/maps/place/Indraprastha+Corporate/@23.0127608,72.5119428,17z/data=!8m2!3d23.0127638!4d72.5119773",
            (23.0127638, 72.5119773),
        )

    monkeypatch.setattr(location_service, "geocode_with_nominatim_detailed", _coarse_http)
    monkeypatch.setattr(
        location_service,
        "fetch_location_via_playwright_gemini",
        _exact_playwright,
    )

    resolved = await location_service.resolve_contact_location(
        {
            "company": "RG Tech World",
            "address": "Indraprastha Corporate, 706, Corporate Rd, Prahlad Nagar, Ahmedabad 380015",
            "latitude": 23.0020112,
            "longitude": 72.5026919,
            "location_precision": "street",
        }
    )
    assert resolved["latitude"] == 23.0127638
    assert resolved["longitude"] == 72.5119773
    assert resolved["location_precision"] == "exact"
    assert resolved["location_source"] == "google_maps_playwright"
    assert "Indraprastha+Corporate" in resolved["map_url"]


@pytest.mark.asyncio
async def test_areas_and_map_contacts_endpoints_and_migration(
    client: AsyncClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def _fake_nominatim(*args: Any, **kwargs: Any) -> tuple[float, float]:
        return (23.012, 72.523)

    monkeypatch.setattr(
        "app.api.v1.map_leads.geocode_with_nominatim",
        _fake_nominatim,
    )
    reg = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Map Tester",
            "email": "maptester@example.com",
            "password": "Password123",
        },
    )
    assert reg.status_code == 201
    token = reg.json()["access_token"]
    user_id = reg.json()["user"]["id"]
    headers = {"Authorization": f"Bearer {token}"}

    db = mongodb.get_database()
    now = datetime.now(timezone.utc)
    # Insert legacy doc without new schema fields + geocoded doc + distant doc
    await db["contacts"].insert_many(
        [
            {
                "user_id": user_id,
                "full_name": "Vishal Shah",
                "company": "OptiInfo",
                "designation": "Entrepreneur",
                "phone_numbers": ["+919427950645"],
                "email": "info@optinfo.com",
                "website": "",
                "address": "409, Pushpam Complex, Anand Nagar Road, Ahmedabad-380015",
                "other_info": "",
                "is_scanned_card": True,
                "client_request_id": "legacy-req-1",
                "created_at": now,
                "updated_at": now,
            },
            {
                "user_id": user_id,
                "full_name": "Near Lead",
                "company": "Vatva Industries",
                "designation": "Director",
                "phone_numbers": ["+919999900001"],
                "email": "near@vatva.in",
                "website": "https://vatva.in",
                "address": "Plot No. 42, Vatva, Ahmedabad",
                "area": "Vatva, Ahmedabad",
                "plot_no": "Plot 42",
                "latitude": 23.025,
                "longitude": 72.575,
                "map_url": "https://www.google.com/maps/place/Vatva/@23.025,72.575,17z",
                "is_scanned_card": True,
                "client_request_id": "near-req-2",
                "created_at": now,
                "updated_at": now,
            },
            {
                "user_id": user_id,
                "full_name": "Far Lead",
                "company": "Surat Exports",
                "designation": "Owner",
                "phone_numbers": ["+919999900002"],
                "email": "",
                "website": "",
                "address": "Plot 9, Ring Road, Surat",
                "area": "Ring Road, Surat",
                "plot_no": "Plot 9",
                "latitude": 21.1702,
                "longitude": 72.8311,
                "map_url": "https://www.google.com/maps/place/Surat/@21.1702,72.8311,17z",
                "is_scanned_card": True,
                "client_request_id": "far-req-3",
                "created_at": now,
                "updated_at": now,
            },
        ]
    )

    migrated = await migrate_contacts_schema(db)
    assert migrated >= 1

    # 1. Verify /api/v1/leads/areas returns live areas + plots breakdown
    areas_resp = await client.get("/api/v1/leads/areas", headers=headers)
    assert areas_resp.status_code == 200
    areas = areas_resp.json()["items"]
    area_names = {a["area_name"]: a for a in areas}
    assert "Anand Nagar Road, Ahmedabad" in area_names
    assert area_names["Vatva, Ahmedabad"]["plots"] == [
        {"plot_no": "Plot 42", "lead_count": 1}
    ]

    # 2. Verify /api/v1/map/contacts returns unresolved + filtered contacts
    map_resp = await client.get(
        "/api/v1/map/contacts",
        params={"user_lat": 23.0225, "user_lng": 72.5714, "radius_km": 7.0},
        headers=headers,
    )
    assert map_resp.status_code == 200
    payload = map_resp.json()
    names = {c["full_name"] for c in payload["items"]}
    # Near Lead is within 7 km; Far Lead (>200 km) is excluded; Vishal Shah (unresolved) remains in list
    assert "Near Lead" in names
    assert "Vishal Shah" in names
    assert "Far Lead" not in names

    # 3. Verify /api/v1/contacts?area=...&plot_no=... filtering
    filtered_resp = await client.get(
        "/api/v1/contacts",
        params={"area": "Vatva", "plot_no": "Plot 42"},
        headers=headers,
    )
    assert filtered_resp.status_code == 200
    assert len(filtered_resp.json()["items"]) == 1
    assert filtered_resp.json()["items"][0]["full_name"] == "Near Lead"


@pytest.mark.asyncio
async def test_manual_contact_create_appears_on_map(
    client: AsyncClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def _fake_nominatim(*args: Any, **kwargs: Any) -> tuple[float, float]:
        return (23.0301, 72.5177)

    monkeypatch.setattr(
        "app.services.scan_card_service.geocode_with_nominatim",
        _fake_nominatim,
    )

    reg = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Manual Adder",
            "email": "manual@example.com",
            "password": "Password123",
        },
    )
    assert reg.status_code == 201
    headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}

    create_resp = await client.post(
        "/api/v1/contacts",
        headers=headers,
        json={
            "full_name": "Suresh Patel",
            "company": "Patel Engineering",
            "designation": "Founder",
            "phone_numbers": ["+919825011223"],
            "email": "suresh@pateleng.in",
            "address": "Plot No. 18, GIDC Odhav, Ahmedabad-382415",
            "client_request_id": "manual-001",
        },
    )
    assert create_resp.status_code == 201
    created = create_resp.json()
    assert created["is_scanned_card"] is False
    assert created["plot_no"] == "Plot 18"
    assert created["area"] == "GIDC Odhav, Ahmedabad"
    assert created["latitude"] == 23.0301
    assert created["longitude"] == 72.5177

    # Must immediately appear in /api/v1/map/contacts as a geocoded pin
    map_resp = await client.get("/api/v1/map/contacts", headers=headers)
    assert map_resp.status_code == 200
    items = map_resp.json()["items"]
    assert len(items) == 1
    assert items[0]["full_name"] == "Suresh Patel"
    assert items[0]["has_coordinates"] is True


@pytest.mark.asyncio
async def test_card_qr_share_token_lookup_and_save(
    client: AsyncClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def _fake_nominatim(*args: Any, **kwargs: Any) -> tuple[float, float]:
        return (23.0126, 72.5119)

    monkeypatch.setattr(
        "app.services.scan_card_service.geocode_with_nominatim",
        _fake_nominatim,
    )

    owner_reg = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Owner User",
            "email": "qrowner@example.com",
            "password": "Password123",
        },
    )
    assert owner_reg.status_code == 201
    owner_headers = {"Authorization": f"Bearer {owner_reg.json()['access_token']}"}

    create_resp = await client.post(
        "/api/v1/contacts",
        headers=owner_headers,
        json={
            "full_name": "Neha Mehta",
            "company": "Mehta Plastics",
            "phone_numbers": ["+919825099887"],
            "address": "Plot 21, Prahlad Nagar, Ahmedabad",
            "client_request_id": "qr-001",
        },
    )
    assert create_resp.status_code == 201
    created = create_resp.json()
    token = created["share_token"]
    assert token
    assert created["share_url"].endswith(f"/lead/{token}")

    # Shared lead endpoint works cleanly for any QR scanner
    shared_resp = await client.get(f"/api/v1/leads/shared/{token}")
    assert shared_resp.status_code == 200
    shared = shared_resp.json()
    assert shared["full_name"] == "Neha Mehta"
    assert shared["latitude"] == 23.0126

    # Web fallback HTML page works
    html_resp = await client.get(f"/lead/{token}")
    assert html_resp.status_code == 200
    assert f"aixconnect://lead/{token}" in html_resp.text

    # Second user scanning the QR can save it to their contacts idempotently
    scanner_reg = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Scanner User",
            "email": "qrscanner@example.com",
            "password": "Password123",
        },
    )
    assert scanner_reg.status_code == 201
    scanner_headers = {"Authorization": f"Bearer {scanner_reg.json()['access_token']}"}

    save_resp = await client.post(
        f"/api/v1/leads/shared/{token}/save",
        headers=scanner_headers,
    )
    assert save_resp.status_code == 201
    saved = save_resp.json()
    assert saved["full_name"] == "Neha Mehta"
    assert saved["share_token"] != token

    # Repeating save is idempotent
    save_again = await client.post(
        f"/api/v1/leads/shared/{token}/save",
        headers=scanner_headers,
    )
    assert save_again.status_code == 201
    assert save_again.json()["id"] == saved["id"]


@pytest.mark.asyncio
async def test_contacts_csv_and_excel_import_export_user_isolated(
    client: AsyncClient,
) -> None:
    import io
    from openpyxl import Workbook, load_workbook

    reg1 = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Importer One",
            "email": "imp1@example.com",
            "password": "Password123",
        },
    )
    assert reg1.status_code == 201
    headers1 = {"Authorization": f"Bearer {reg1.json()['access_token']}"}

    reg2 = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Other User",
            "email": "imp2@example.com",
            "password": "Password123",
        },
    )
    assert reg2.status_code == 201
    headers2 = {"Authorization": f"Bearer {reg2.json()['access_token']}"}

    # 1. Import CSV
    csv_bytes = (
        "Full Name,Company,Phone Numbers,Email,Address\n"
        'Amit Patel,Patel Tech,+919825012345,amit@pateltech.in,"Plot 15, Vatva GIDC, Ahmedabad-382445"\n'
    ).encode("utf-8")
    csv_resp = await client.post(
        "/api/v1/contacts/import",
        headers=headers1,
        files={"file": ("leads.csv", csv_bytes, "text/csv")},
    )
    assert csv_resp.status_code == 200
    assert csv_resp.json()["imported_count"] == 1
    assert csv_resp.json()["items"][0]["plot_no"] == "Plot 15"

    # 2. Import Excel (.xlsx) with duplicate + new row
    wb = Workbook()
    ws = wb.active
    ws.append(["Name", "Company", "Mobile", "Email", "Address"])
    ws.append(["Amit Patel", "Patel Tech", "+919825012345", "amit@pateltech.in", ""])
    ws.append(["Priya Shah", "Shah Corp", "+919825098765", "priya@shahcorp.in", "409, Pushpam Complex, Anand Nagar Road, Ahmedabad"])
    xlsx_buf = io.BytesIO()
    wb.save(xlsx_buf)

    xlsx_resp = await client.post(
        "/api/v1/contacts/import",
        headers=headers1,
        files={
            "file": (
                "leads.xlsx",
                xlsx_buf.getvalue(),
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            )
        },
    )
    assert xlsx_resp.status_code == 200
    assert xlsx_resp.json()["imported_count"] == 1
    assert xlsx_resp.json()["skipped_count"] == 1

    # User isolation: User 2 must see 0 contacts
    other_list = await client.get("/api/v1/contacts", headers=headers2)
    assert other_list.status_code == 200
    assert other_list.json()["items"] == []

    # 3. Export CSV and XLSX for User 1
    exp_csv = await client.get("/api/v1/contacts/export?format=csv", headers=headers1)
    assert exp_csv.status_code == 200
    assert "Amit Patel" in exp_csv.text
    assert "Priya Shah" in exp_csv.text

    exp_xlsx = await client.get("/api/v1/contacts/export?format=xlsx", headers=headers1)
    assert exp_xlsx.status_code == 200
    loaded_wb = load_workbook(io.BytesIO(exp_xlsx.content))
    sheet_rows = list(loaded_wb.active.iter_rows(values_only=True))
    assert len(sheet_rows) == 3  # header + 2 contacts

