from datetime import datetime, timezone
import json
from typing import Any, Dict, List

import httpx
import pytest
from httpx import AsyncClient

from app.core.config import get_settings
from app.database.mongodb import mongodb
from app.services import leadfinder_service


async def _register_and_auth(
    client: AsyncClient, full_name: str, email: str, password: str = "Pass12345"
) -> Dict[str, Any]:
    res = await client.post(
        "/api/v1/auth/register",
        json={"full_name": full_name, "email": email, "password": password},
    )
    assert res.status_code == 201, res.text
    data = res.json()
    return {
        "user": data["user"],
        "token": data["access_token"],
        "headers": {"Authorization": f"Bearer {data['access_token']}"},
    }


async def _seed_and_login_admin(
    client: AsyncClient,
    monkeypatch: pytest.MonkeyPatch,
    email: str = "admin_lf@optiinfo.com",
    password: str = "AdminTestPassword99",
) -> Dict[str, Any]:
    monkeypatch.setenv("ADMIN_EMAIL", email)
    monkeypatch.setenv("ADMIN_PASSWORD", password)
    get_settings.cache_clear()
    await mongodb._ensure_admin_user()

    login_res = await client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login_res.status_code == 200, login_res.text
    data = login_res.json()
    assert data["user"]["role"] == "admin"
    return {
        "user": data["user"],
        "token": data["access_token"],
        "headers": {"Authorization": f"Bearer {data['access_token']}"},
    }


_ORIG_ASYNC_CLIENT = httpx.AsyncClient


def _patch_upstream_httpx(
    monkeypatch: pytest.MonkeyPatch,
    handler: Any,
) -> None:
    """Patch httpx.AsyncClient inside leadfinder_service to route to MockTransport."""

    def _factory(*args: Any, **kwargs: Any) -> httpx.AsyncClient:
        kwargs["transport"] = httpx.MockTransport(handler)
        return _ORIG_ASYNC_CLIENT(*args, **kwargs)

    monkeypatch.setattr(leadfinder_service.httpx, "AsyncClient", _factory)


@pytest.mark.asyncio
async def test_leadfinder_admin_rbac_encryption_and_status_states(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    user1 = await _register_and_auth(client, "User One", "lf_user1@example.com")
    admin = await _seed_and_login_admin(client, monkeypatch)

    # Regular user cannot access admin integration endpoints
    for method, url in (
        ("GET", "/api/v1/admin/integrations/leadfinder"),
        ("PUT", "/api/v1/admin/integrations/leadfinder"),
        ("POST", "/api/v1/admin/integrations/leadfinder/validate"),
        ("POST", "/api/v1/admin/integrations/leadfinder/sync"),
    ):
        resp = await client.request(method, url, headers=user1["headers"])
        assert resp.status_code == 403

    # Unconfigured status for user
    u_status = await client.get(
        "/api/v1/integrations/leadfinder/status",
        headers=user1["headers"],
    )
    assert u_status.status_code == 200
    assert u_status.json()["is_configured"] is False
    assert u_status.json()["is_authorized"] is False

    # 1. Invalid API key validation -> status "invalid_api_key"
    def _invalid_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            401,
            json={
                "success": False,
                "status": "error",
                "message": "Invalid API key.",
                "error": {"code": "UNAUTHORIZED", "message": "Invalid API key."},
            },
        )

    _patch_upstream_httpx(monkeypatch, _invalid_handler)
    bad_key = "aix_test_invalid_secret_99999"
    bad_save = await client.put(
        "/api/v1/admin/integrations/leadfinder",
        json={"api_key": bad_key, "is_enabled": True, "allow_all_users": True},
        headers=admin["headers"],
    )
    assert bad_save.status_code == 200
    bad_body = bad_save.json()
    assert bad_body["connection_status"] == "invalid_api_key"
    assert bad_body["has_api_key"] is True
    assert bad_key not in json.dumps(bad_body)

    # Verify DB stores encrypted key and NEVER plaintext
    db = mongodb.get_database()
    cfg_doc = await db["integration_configs"].find_one({"provider": "leadfinder_agent"})
    assert cfg_doc is not None
    assert cfg_doc["api_key_encrypted"] != bad_key
    assert bad_key not in json.dumps(cfg_doc, default=str)

    # Verify activity logs never contain raw API key
    logs = await db["activity_logs"].find({}).to_list(length=50)
    assert bad_key not in json.dumps(logs, default=str)

    # 2. Upstream timeout / 500 -> status "connection_failed"
    def _timeout_handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("Upstream timed out", request=request)

    _patch_upstream_httpx(monkeypatch, _timeout_handler)
    timeout_res = await client.post(
        "/api/v1/admin/integrations/leadfinder/validate",
        json={},
        headers=admin["headers"],
    )
    assert timeout_res.status_code == 200
    assert timeout_res.json()["connection_status"] == "connection_failed"

    # 3. Valid API key -> status "connected"
    secret_key = "aix_live_valid_secret_abc123xyz"

    def _valid_handler(request: httpx.Request) -> httpx.Response:
        assert request.headers.get("Authorization") == f"Bearer {secret_key}"
        assert request.headers.get("Accept") == "application/json"
        return httpx.Response(
            200,
            json={
                "success": True,
                "message": "Leads fetched successfully",
                "data": [],
                "pagination": {
                    "current_page": 1,
                    "per_page": 100,
                    "total_records": 0,
                    "total_pages": 1,
                },
            },
        )

    _patch_upstream_httpx(monkeypatch, _valid_handler)
    ok_save = await client.put(
        "/api/v1/admin/integrations/leadfinder",
        json={"api_key": secret_key, "is_enabled": True, "allow_all_users": True},
        headers=admin["headers"],
    )
    assert ok_save.status_code == 200
    ok_body = ok_save.json()
    assert ok_body["connection_status"] == "connected"
    assert ok_body["api_key_masked"].endswith("3xyz")
    assert secret_key not in json.dumps(ok_body)

    # 4. Disable integration -> status "disabled" & blocks user sync
    dis_save = await client.put(
        "/api/v1/admin/integrations/leadfinder",
        json={"is_enabled": False, "allow_all_users": True},
        headers=admin["headers"],
    )
    assert dis_save.status_code == 200
    assert dis_save.json()["connection_status"] == "disabled"

    user_sync_disabled = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user1["headers"],
    )
    assert user_sync_disabled.status_code == 400
    assert "disabled" in user_sync_disabled.json()["detail"].lower()


@pytest.mark.asyncio
async def test_leadfinder_pagination_dedupe_geocoding_and_map_contacts_sync(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_allowed = await _register_and_auth(client, "Allowed User", "allowed@example.com")
    user_blocked = await _register_and_auth(client, "Blocked User", "other@example.com")
    admin = await _seed_and_login_admin(client, monkeypatch)

    # Pre-create one manual contact with the same email as a LeadFinder lead to test duplicate prevention
    await client.post(
        "/api/v1/contacts",
        json={
            "full_name": "Kutch Tour Guide",
            "company": "Kutch Tour Guide",
            "email": "guide@kutchtourguide.com",
            "phone_numbers": ["+917228861116"],
        },
        headers=user_allowed["headers"],
    )

    # Track geocoding calls to verify caching avoids duplicate geocode lookups
    geocode_calls: List[str] = []

    async def _fake_geocode(address: str, area: str = "", company: str = ""):
        geocode_calls.append(address)
        return (23.2512, 69.6711, "street", "nominatim")

    monkeypatch.setattr(leadfinder_service, "geocode_with_nominatim_detailed", _fake_geocode)

    page1_items = [
        {
            "id": "6b26264c129778321a7249cd",
            "user_id": "6b2625b7129778321a72495e",
            "name": "Royal Travels",
            "business_name": "Royal Travels",
            "category": "Travel Agency",
            "primary_phone": None,
            "phone": None,
            "all_phones": [],
            "phones": [],
            "email": None,
            "whatsapp_number": None,
            "website": None,
            "address": "6MXC+GXC, Bus Station Rd, Lal Tekri, Bhuj, Gujarat 370001",
            "area": "Bhuj",
            "city": "Kutch district",
            "state": "Gujarat",
            "country": "India",
            "latitude": None,
            "longitude": None,
        },
        {
            "id": "6b262649129778321a7249cc",
            "user_id": "6b2625b7129778321a72495e",
            "name": "Kutch Tour Guide",
            "business_name": "Kutch Tour Guide",
            "category": "Travel Agency",
            "primary_phone": "+917228861116",
            "phone": "072288 61116",
            "all_phones": ["072288 61116", "+917228861116"],
            "phones": ["072288 61116", "+917228861116"],
            "email": "guide@kutchtourguide.com",
            "whatsapp_number": None,
            "website": "https://www.kutchtourguide.com/",
            "address": None,
            "area": "Bhuj",
            "city": "Kutch district",
            "state": "Gujarat",
            "country": "India",
            "latitude": 23.2457698,
            "longitude": 69.6740214,
        },
    ]
    page2_items = [
        {
            "id": "6b262647129778321a7249c6",
            "user_id": "6b2625b7129778321a72495e",
            "name": "Ajay Modi Travels PVT LTD",
            "business_name": "Ajay Modi Travels PVT LTD",
            "category": "Travel Agency",
            "primary_phone": "+919825096999",
            "phone": "098250 96999",
            "all_phones": ["098250 96999", "+919825096999"],
            "phones": ["098250 96999", "+919825096999"],
            "email": "info@ajaymodi.com",
            "whatsapp_number": None,
            "website": "https://ajaymodi.com/",
            "address": "150 FT Ring Road Branch",
            "area": "Bhuj",
            "city": "Kutch district",
            "state": "Gujarat",
            "country": "India",
            "latitude": 23.248071,
            "longitude": 69.669026,
        },
        {
            "id": "invalid-coords-lead",
            "user_id": "6b2625b7129778321a72495e",
            "name": "Bad Coords Lead",
            "business_name": "Bad Coords Lead",
            "category": "Travel Agency",
            "primary_phone": "+919000000001",
            "email": "badcoords@example.com",
            "address": None,
            "area": "",
            "city": "",
            "state": "",
            "country": "",
            "latitude": 999.0,
            "longitude": 999.0,
        },
    ]

    def _paginated_handler(request: httpx.Request) -> httpx.Response:
        page = int(request.url.params.get("page", "1"))
        data = page1_items if page == 1 else page2_items
        return httpx.Response(
            200,
            json={
                "success": True,
                "message": "Leads fetched successfully",
                "data": data,
                "pagination": {
                    "current_page": page,
                    "per_page": 2,
                    "total_records": 4,
                    "total_pages": 2,
                },
            },
        )

    _patch_upstream_httpx(monkeypatch, _paginated_handler)

    # Configure with specific allowed user email -> also warms cache on save
    cfg_res = await client.put(
        "/api/v1/admin/integrations/leadfinder",
        json={
            "api_key": "aix_live_paginated_key_0001",
            "is_enabled": True,
            "allow_all_users": False,
            "allowed_user_emails": ["allowed@example.com"],
        },
        headers=admin["headers"],
    )
    assert cfg_res.status_code == 200
    assert cfg_res.json()["connection_status"] == "connected"
    assert cfg_res.json()["cached_leads_count"] == 4
    assert cfg_res.json()["last_synced_at"] is not None

    # Events alerts endpoint used by Home Dashboard must return 200 (not 400)
    alerts_res = await client.get(
        "/api/v1/events/alerts",
        headers=user_allowed["headers"],
    )
    assert alerts_res.status_code == 200
    assert isinstance(alerts_res.json()["items"], list)

    # Admin manual sync refreshes shared cache idempotently
    admin_sync = await client.post(
        "/api/v1/admin/integrations/leadfinder/sync",
        headers=admin["headers"],
    )
    assert admin_sync.status_code == 200
    assert admin_sync.json()["summary"]["total_fetched"] == 4
    assert admin_sync.json()["summary"]["skipped_count"] == 4
    assert len(geocode_calls) == 1

    # Unauthorized user blocked
    blocked_sync = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user_blocked["headers"],
    )
    assert blocked_sync.status_code == 403

    # Authorized user clicks "LeadFinderAgent's Leads"
    user_sync = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user_allowed["headers"],
    )
    assert user_sync.status_code == 200, user_sync.text
    sbody = user_sync.json()
    assert sbody["total_fetched"] == 4
    # Kutch Tour Guide already existed manually with same email -> enriched/updated, not duplicated!
    assert sbody["imported_count"] == 3
    assert sbody["updated_count"] == 1
    # Geocoder must NOT be called again since cache already resolved Royal Travels
    assert len(geocode_calls) == 1

    # Verify Contacts list contains all 4 unique records without duplicates
    contacts_res = await client.get("/api/v1/contacts", headers=user_allowed["headers"])
    assert contacts_res.status_code == 200
    c_items = contacts_res.json()["items"]
    assert len(c_items) == 4
    by_name = {c["full_name"]: c for c in c_items}
    assert by_name["Royal Travels"]["lead_source"] == "leadfinder_agent"
    assert by_name["Royal Travels"]["latitude"] == pytest.approx(23.2512, rel=1e-4)
    assert by_name["Bad Coords Lead"]["latitude"] is None
    assert by_name["Ajay Modi Travels PVT LTD"]["website"] == "https://ajaymodi.com/"
    assert "+919825096999" in by_name["Ajay Modi Travels PVT LTD"]["phone_numbers"]

    # Source filter on /api/v1/contacts works
    lf_filtered = await client.get(
        "/api/v1/contacts",
        params={"lead_source": "leadfinder_agent"},
        headers=user_allowed["headers"],
    )
    assert lf_filtered.status_code == 200
    assert len(lf_filtered.json()["items"]) == 3

    # Verify Map endpoint includes LeadFinder leads with coordinates & graceful handling for invalid coords
    map_res = await client.get("/api/v1/map/contacts", headers=user_allowed["headers"])
    assert map_res.status_code == 200
    m_data = map_res.json()
    assert m_data["total_count"] == 4
    assert m_data["geocoded_count"] == 3  # Royal Travels (geocoded), Kutch Tour Guide (enriched), Ajay Modi (API coords)

    # Verify Dashboard summary & leads feed reflect the synced leads
    dash_res = await client.get("/api/v1/dashboard/summary", headers=user_allowed["headers"])
    assert dash_res.status_code == 200
    assert dash_res.json()["total_contacts"] == 4
    assert dash_res.json()["new_leads"] == 3

    feed_res = await client.get("/api/v1/leads/feed", headers=user_allowed["headers"])
    assert feed_res.status_code == 200
    assert len(feed_res.json()["items"]) == 3

    # Second sync with unchanged data -> zero duplicates, zero inserts, zero updates
    second_sync = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user_allowed["headers"],
    )
    assert second_sync.status_code == 200
    assert second_sync.json()["imported_count"] == 0
    assert second_sync.json()["updated_count"] == 0
    assert second_sync.json()["skipped_count"] == 4

    # Modify upstream lead phone -> incremental update updates existing contact cleanly
    page2_items[0]["primary_phone"] = "+919999988888"
    page2_items[0]["all_phones"] = ["+919999988888"]
    third_sync = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user_allowed["headers"],
    )
    assert third_sync.status_code == 200
    assert third_sync.json()["imported_count"] == 0
    assert third_sync.json()["updated_count"] == 1
    contacts_after = await client.get("/api/v1/contacts", headers=user_allowed["headers"])
    assert len(contacts_after.json()["items"]) == 4
    ajay = next(c for c in contacts_after.json()["items"] if c["full_name"] == "Ajay Modi Travels PVT LTD")
    assert ajay["phone_numbers"][0] == "+919999988888"
