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
async def test_leadfinder_per_user_rbac_encryption_and_status_states(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    user1 = await _register_and_auth(client, "User One", "lf_user1@example.com")
    user2 = await _register_and_auth(client, "User Two", "lf_user2@example.com")
    admin = await _seed_and_login_admin(client, monkeypatch)
    u1_id = user1["user"]["id"]

    # Regular user cannot access admin integration endpoints
    for method, url in (
        ("GET", "/api/v1/admin/integrations/leadfinder"),
        ("PUT", f"/api/v1/admin/integrations/leadfinder/users/{u1_id}"),
        ("POST", f"/api/v1/admin/integrations/leadfinder/users/{u1_id}/validate"),
        ("POST", f"/api/v1/admin/integrations/leadfinder/users/{u1_id}/sync"),
        ("DELETE", f"/api/v1/admin/integrations/leadfinder/users/{u1_id}"),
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
        f"/api/v1/admin/integrations/leadfinder/users/{u1_id}",
        json={"api_key": bad_key, "is_enabled": True, "validate_connection": True},
        headers=admin["headers"],
    )
    assert bad_save.status_code == 200, bad_save.text
    bad_body = bad_save.json()
    assert bad_body["total_configured_users"] == 1
    assert bad_body["user_configs"][0]["connection_status"] == "invalid_api_key"
    assert bad_body["user_configs"][0]["has_api_key"] is True
    assert bad_key not in json.dumps(bad_body)

    # Verify DB stores encrypted key and NEVER plaintext
    db = mongodb.get_database()
    cfg_doc = await db["user_leadfinder_configs"].find_one({"user_id": u1_id})
    assert cfg_doc is not None
    assert cfg_doc["api_key_encrypted"] != bad_key
    assert bad_key not in json.dumps(cfg_doc, default=str)

    # Verify activity logs never contain raw API key
    logs = await db["activity_logs"].find({}).to_list(length=50)
    assert bad_key not in json.dumps(logs, default=str)

    # 2. Upstream timeout -> status "connection_failed"
    def _timeout_handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("Upstream timed out", request=request)

    _patch_upstream_httpx(monkeypatch, _timeout_handler)
    timeout_res = await client.post(
        f"/api/v1/admin/integrations/leadfinder/users/{u1_id}/validate",
        json={},
        headers=admin["headers"],
    )
    assert timeout_res.status_code == 200
    assert timeout_res.json()["user_configs"][0]["connection_status"] == "connection_failed"

    # 3. Valid distinct API keys for user1 and user2
    secret_key_u1 = "aix_live_user1_secret_abc123xyz"
    secret_key_u2 = "aix_live_user2_secret_qrs987uvw"

    def _valid_multi_key_handler(request: httpx.Request) -> httpx.Response:
        auth = request.headers.get("Authorization")
        assert request.headers.get("Accept") == "application/json"
        if auth == f"Bearer {secret_key_u1}":
            data = [
                {
                    "id": "u1-lead-1",
                    "name": "User1 Exclusive Co",
                    "business_name": "User1 Exclusive Co",
                    "category": "SaaS",
                    "primary_phone": "+919811111111",
                    "email": "contact@u1exclusive.com",
                    "address": "Prahlad Nagar, Ahmedabad",
                    "city": "Ahmedabad",
                    "state": "Gujarat",
                    "country": "India",
                    "latitude": 23.012,
                    "longitude": 72.512,
                }
            ]
        elif auth == f"Bearer {secret_key_u2}":
            data = [
                {
                    "id": "u2-lead-1",
                    "name": "User2 Distinct Ltd",
                    "business_name": "User2 Distinct Ltd",
                    "category": "FinTech",
                    "primary_phone": "+919822222222",
                    "email": "hello@u2distinct.com",
                    "address": "BKC, Mumbai",
                    "city": "Mumbai",
                    "state": "Maharashtra",
                    "country": "India",
                    "latitude": 19.065,
                    "longitude": 72.868,
                }
            ]
        else:
            return httpx.Response(401, json={"success": False, "message": "Unauthorized"})
        return httpx.Response(
            200,
            json={
                "success": True,
                "message": "Leads fetched successfully",
                "data": data,
                "pagination": {"current_page": 1, "per_page": 100, "total_records": 1, "total_pages": 1},
            },
        )

    _patch_upstream_httpx(monkeypatch, _valid_multi_key_handler)
    ok_u1 = await client.put(
        f"/api/v1/admin/integrations/leadfinder/users/{u1_id}",
        json={"api_key": secret_key_u1, "is_enabled": True, "validate_connection": True},
        headers=admin["headers"],
    )
    assert ok_u1.status_code == 200
    ok_u2 = await client.put(
        f"/api/v1/admin/integrations/leadfinder/users/{user2['user']['id']}",
        json={"api_key": secret_key_u2, "is_enabled": True, "validate_connection": True},
        headers=admin["headers"],
    )
    assert ok_u2.status_code == 200
    overview = ok_u2.json()
    assert overview["total_configured_users"] == 2
    assert overview["connected_users_count"] == 2
    by_email = {item["user_email"]: item for item in overview["user_configs"]}
    assert by_email["lf_user1@example.com"]["api_key_masked"].endswith("3xyz")
    assert by_email["lf_user2@example.com"]["api_key_masked"].endswith("7uvw")
    assert secret_key_u1 not in json.dumps(overview)
    assert secret_key_u2 not in json.dumps(overview)

    # Verify each user syncs ONLY their own API key leads
    u1_contacts = await client.get("/api/v1/contacts", headers=user1["headers"])
    assert [c["full_name"] for c in u1_contacts.json()["items"]] == ["User1 Exclusive Co"]
    u2_contacts = await client.get("/api/v1/contacts", headers=user2["headers"])
    assert [c["full_name"] for c in u2_contacts.json()["items"]] == ["User2 Distinct Ltd"]

    # 4. Disable integration for user1 -> status "disabled" & blocks user1 sync while user2 keeps working
    dis_u1 = await client.put(
        f"/api/v1/admin/integrations/leadfinder/users/{u1_id}",
        json={"is_enabled": False, "validate_connection": False},
        headers=admin["headers"],
    )
    assert dis_u1.status_code == 200
    dis_map = {item["user_email"]: item for item in dis_u1.json()["user_configs"]}
    assert dis_map["lf_user1@example.com"]["connection_status"] == "disabled"
    assert dis_map["lf_user2@example.com"]["connection_status"] == "connected"

    user1_sync_disabled = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user1["headers"],
    )
    assert user1_sync_disabled.status_code == 403
    assert "disabled" in user1_sync_disabled.json()["detail"].lower()

    user2_sync_ok = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user2["headers"],
    )
    assert user2_sync_ok.status_code == 200

    # 5. Remove user1 key mapping cleanly
    del_u1 = await client.delete(
        f"/api/v1/admin/integrations/leadfinder/users/{u1_id}",
        headers=admin["headers"],
    )
    assert del_u1.status_code == 200
    assert del_u1.json()["total_configured_users"] == 1
    assert del_u1.json()["user_configs"][0]["user_email"] == "lf_user2@example.com"


@pytest.mark.asyncio
async def test_leadfinder_pagination_dedupe_geocoding_and_map_contacts_sync(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_allowed = await _register_and_auth(client, "Allowed User", "allowed@example.com")
    user_unassigned = await _register_and_auth(client, "Unassigned User", "other@example.com")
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

    # Configure key for allowed@example.com
    uid_allowed = user_allowed["user"]["id"]
    cfg_res = await client.put(
        f"/api/v1/admin/integrations/leadfinder/users/{uid_allowed}",
        json={
            "api_key": "aix_live_paginated_key_0001",
            "is_enabled": True,
            "validate_connection": True,
        },
        headers=admin["headers"],
    )
    assert cfg_res.status_code == 200
    assert cfg_res.json()["connected_users_count"] == 1
    assert cfg_res.json()["cached_leads_count"] == 4
    assert cfg_res.json()["last_synced_at"] is not None
    assert len(geocode_calls) == 1

    # Events alerts endpoint used by Home Dashboard must return 200 (not 400)
    alerts_res = await client.get(
        "/api/v1/events/alerts",
        headers=user_allowed["headers"],
    )
    assert alerts_res.status_code == 200
    assert isinstance(alerts_res.json()["items"], list)

    # Admin manual per-user sync refreshes idempotently without re-geocoding
    admin_sync = await client.post(
        f"/api/v1/admin/integrations/leadfinder/users/{uid_allowed}/sync",
        headers=admin["headers"],
    )
    assert admin_sync.status_code == 200
    assert admin_sync.json()["summary"]["total_fetched"] == 4
    assert admin_sync.json()["summary"]["skipped_count"] == 4
    assert len(geocode_calls) == 1

    # Unassigned user has no key and cannot sync
    unassigned_sync = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user_unassigned["headers"],
    )
    assert unassigned_sync.status_code == 400

    # Authorized user clicks "LeadFinderAgent's Leads" / "Fetch LeadFinder Leads"
    user_sync = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user_allowed["headers"],
    )
    assert user_sync.status_code == 200, user_sync.text
    sbody = user_sync.json()
    assert sbody["total_fetched"] == 4
    assert sbody["imported_count"] == 0
    assert sbody["updated_count"] == 0
    assert sbody["skipped_count"] == 4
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

    # Source filter on /api/v1/contacts includes contacts merged from LeadFinderAgent via lead_sources
    lf_filtered = await client.get(
        "/api/v1/contacts",
        params={"lead_source": "leadfinder_agent"},
        headers=user_allowed["headers"],
    )
    assert lf_filtered.status_code == 200
    assert len(lf_filtered.json()["items"]) == 4

    # Verify Map endpoint includes LeadFinder leads with coordinates & graceful handling for invalid coords
    map_res = await client.get("/api/v1/map/contacts", headers=user_allowed["headers"])
    assert map_res.status_code == 200
    m_data = map_res.json()
    assert m_data["total_count"] == 4
    assert m_data["geocoded_count"] == 3

    # Verify Dashboard summary & leads feed reflect the synced leads
    dash_res = await client.get("/api/v1/dashboard/summary", headers=user_allowed["headers"])
    assert dash_res.status_code == 200
    assert dash_res.json()["total_contacts"] == 4
    assert dash_res.json()["new_leads"] == 3

    feed_res = await client.get("/api/v1/leads/feed", headers=user_allowed["headers"])
    assert feed_res.status_code == 200
    assert len(feed_res.json()["items"]) == 3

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


@pytest.mark.asyncio
async def test_admin_users_leadfinder_access_and_toggle(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    user1 = await _register_and_auth(client, "Alpha User", "alpha@example.com")
    user2 = await _register_and_auth(client, "Beta User", "beta@example.com")
    admin = await _seed_and_login_admin(client, monkeypatch)

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "success": True,
                "data": [
                    {
                        "id": "ext-acc-1",
                        "user_id": "src-1",
                        "name": "Alpha Lead Co",
                        "business_name": "Alpha Lead Co",
                        "category": "SaaS",
                        "primary_phone": "+919800001111",
                        "all_phones": ["+919800001111"],
                        "email": "lead@alphalead.com",
                        "address": "SG Highway, Ahmedabad, Gujarat",
                        "city": "Ahmedabad",
                        "state": "Gujarat",
                        "country": "India",
                        "latitude": 23.0225,
                        "longitude": 72.5714,
                    }
                ],
                "pagination": {"current_page": 1, "total_pages": 1},
            },
        )

    _patch_upstream_httpx(monkeypatch, handler)

    # Assigning/toggling access without key fails cleanly with 400
    no_key_toggle = await client.patch(
        f"/api/v1/admin/users/{user2['user']['id']}/leadfinder-access",
        headers=admin["headers"],
        json={"has_access": True},
    )
    assert no_key_toggle.status_code == 400

    # Assign API key only to Alpha User
    put_res = await client.put(
        f"/api/v1/admin/integrations/leadfinder/users/{user1['user']['id']}",
        headers=admin["headers"],
        json={
            "api_key": "aix_live_alpha_key_7890",
            "is_enabled": True,
            "validate_connection": True,
        },
    )
    assert put_res.status_code == 200, put_res.text

    # Admin users list reflects has_leadfinder_access + masked key + leads count per user
    users_res = await client.get("/api/v1/admin/users", headers=admin["headers"])
    assert users_res.status_code == 200, users_res.text
    by_email = {u["email"]: u for u in users_res.json()["items"]}
    assert by_email["alpha@example.com"]["has_leadfinder_access"] is True
    assert by_email["alpha@example.com"]["leadfinder_leads_count"] == 1
    assert by_email["alpha@example.com"]["leadfinder_api_key_masked"].endswith("7890")
    assert by_email["alpha@example.com"]["leadfinder_connection_status"] == "connected"
    assert by_email["beta@example.com"]["has_leadfinder_access"] is False
    assert by_email["beta@example.com"]["leadfinder_api_key_masked"] == ""
    assert by_email["beta@example.com"]["leadfinder_connection_status"] == "not_configured"

    # Disable Alpha via Users page toggle
    revoke_alpha = await client.patch(
        f"/api/v1/admin/users/{user1['user']['id']}/leadfinder-access",
        headers=admin["headers"],
        json={"has_access": False},
    )
    assert revoke_alpha.status_code == 200, revoke_alpha.text
    assert revoke_alpha.json()["has_leadfinder_access"] is False
    assert revoke_alpha.json()["leadfinder_connection_status"] == "disabled"

    alpha_status = await client.get(
        "/api/v1/integrations/leadfinder/status",
        headers=user1["headers"],
    )
    assert alpha_status.status_code == 200
    assert alpha_status.json()["is_authorized"] is False

    # Re-enable Alpha via Users page toggle
    grant_alpha = await client.patch(
        f"/api/v1/admin/users/{user1['user']['id']}/leadfinder-access",
        headers=admin["headers"],
        json={"has_access": True},
    )
    assert grant_alpha.status_code == 200, grant_alpha.text
    assert grant_alpha.json()["has_leadfinder_access"] is True

    alpha_status_after = await client.get(
        "/api/v1/integrations/leadfinder/status",
        headers=user1["headers"],
    )
    assert alpha_status_after.json()["is_authorized"] is True


@pytest.mark.asyncio
async def test_leadfinder_sequential_playwright_gemini_enrichment_updates_map_and_contacts(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    import asyncio

    user = await _register_and_auth(client, "Map Enrich User", "enrich_user@example.com")
    admin = await _seed_and_login_admin(client, monkeypatch)

    def upstream_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "success": True,
                "data": [
                    {
                        "id": "ext-enr-1",
                        "user_id": "src-1",
                        "name": "Missing Coords Enterprise",
                        "business_name": "Missing Coords Enterprise",
                        "category": "IT Services",
                        "primary_phone": "+919877776666",
                        "address": "C.G. Road, Navrangpura, Ahmedabad",
                        "city": "Ahmedabad",
                        "state": "Gujarat",
                        "country": "India",
                        "latitude": None,
                        "longitude": None,
                    },
                    {
                        "id": "ext-enr-2",
                        "user_id": "src-1",
                        "name": "Existing Coords Place",
                        "business_name": "Existing Coords Place",
                        "category": "Design Studio",
                        "primary_phone": "+919877775555",
                        "address": "Sindhu Bhavan Road, Ahmedabad",
                        "city": "Ahmedabad",
                        "state": "Gujarat",
                        "country": "India",
                        "latitude": 23.0401,
                        "longitude": 72.5072,
                    },
                ],
                "pagination": {"current_page": 1, "total_pages": 1},
            },
        )

    _patch_upstream_httpx(monkeypatch, upstream_handler)

    async def fake_inline_geo(**kwargs: Any) -> None:
        return None

    monkeypatch.setattr(
        leadfinder_service,
        "geocode_with_nominatim_detailed",
        fake_inline_geo,
    )

    processed_order: List[str] = []

    async def fake_resolve_contact_location(
        probe: Dict[str, Any],
        *,
        run_nominatim: bool = True,
        run_playwright: bool = True,
        force: bool = False,
    ) -> Dict[str, Any]:
        assert run_playwright is True
        assert "/maps/place/" not in str(probe.get("map_url") or "")
        ext_id = str(probe.get("external_lead_id") or "")
        processed_order.append(ext_id)
        if ext_id == "ext-enr-1":
            return {
                "area": "Navrangpura",
                "plot_no": "",
                "latitude": 23.0305,
                "longitude": 72.5601,
                "map_url": "https://www.google.com/maps/place/Missing+Coords+Enterprise/@23.0305,72.5601,17z",
                "location_precision": "exact",
                "location_source": "gemini_playwright",
            }
        return {
            "area": "Sindhu Bhavan Road",
            "plot_no": "",
            "latitude": 23.9999,
            "longitude": 72.9999,
            "map_url": "https://www.google.com/maps/place/Existing+Coords+Place/@23.0401,72.5072,17z",
            "location_precision": "exact",
            "location_source": "gemini_playwright",
        }

    monkeypatch.setattr(
        leadfinder_service,
        "resolve_contact_location",
        fake_resolve_contact_location,
    )

    put_res = await client.put(
        f"/api/v1/admin/integrations/leadfinder/users/{user['user']['id']}",
        headers=admin["headers"],
        json={
            "api_key": "aix_live_enrich_test_123456",
            "is_enabled": True,
            "validate_connection": True,
        },
    )
    assert put_res.status_code == 200, put_res.text

    sync_res = await client.post(
        "/api/v1/integrations/leadfinder/sync",
        headers=user["headers"],
    )
    assert sync_res.status_code == 200, sync_res.text
    assert sync_res.json()["enrichment_queued_count"] == 2

    final_status = None
    for _ in range(40):
        st_res = await client.get(
            "/api/v1/integrations/leadfinder/status",
            headers=user["headers"],
        )
        assert st_res.status_code == 200
        final_status = st_res.json()
        if not final_status["enrichment_in_progress"] and final_status["enrichment_completed"] == 2:
            break
        await asyncio.sleep(0.05)

    assert final_status is not None
    assert final_status["enrichment_in_progress"] is False
    assert final_status["enrichment_total"] == 2
    assert final_status["enrichment_completed"] == 2
    assert final_status["enrichment_updated"] == 2
    assert processed_order == ["ext-enr-1", "ext-enr-2"]

    contacts_res = await client.get("/api/v1/contacts", headers=user["headers"])
    assert contacts_res.status_code == 200
    by_ext = {c["external_lead_id"]: c for c in contacts_res.json()["items"]}
    assert by_ext["ext-enr-1"]["latitude"] == pytest.approx(23.0305, rel=1e-4)
    assert by_ext["ext-enr-1"]["longitude"] == pytest.approx(72.5601, rel=1e-4)
    assert "/maps/place/Missing+Coords+Enterprise" in by_ext["ext-enr-1"]["map_url"]
    assert by_ext["ext-enr-2"]["latitude"] == pytest.approx(23.0401, rel=1e-4)
    assert by_ext["ext-enr-2"]["longitude"] == pytest.approx(72.5072, rel=1e-4)
    assert "/maps/place/Existing+Coords+Place" in by_ext["ext-enr-2"]["map_url"]

    map_res = await client.get("/api/v1/map/contacts", headers=user["headers"])
    assert map_res.status_code == 200
    assert map_res.json()["geocoded_count"] == 2
