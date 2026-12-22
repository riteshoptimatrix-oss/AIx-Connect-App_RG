import json
from typing import Any, Dict

import httpx
import pytest
from httpx import AsyncClient

from app.core.config import get_settings
from app.database.mongodb import mongodb
from app.services import easyadserver_service

_ORIG_ASYNC_CLIENT = httpx.AsyncClient


def _patch_upstream_httpx(monkeypatch: pytest.MonkeyPatch, handler: Any) -> None:
    def _factory(*args: Any, **kwargs: Any) -> httpx.AsyncClient:
        kwargs["transport"] = httpx.MockTransport(handler)
        return _ORIG_ASYNC_CLIENT(*args, **kwargs)

    monkeypatch.setattr(easyadserver_service.httpx, "AsyncClient", _factory)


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
        "headers": {"Authorization": f"Bearer {data['access_token']}"},
    }


async def _seed_and_login_admin(
    client: AsyncClient,
    monkeypatch: pytest.MonkeyPatch,
    email: str = "admin_eas@optiinfo.com",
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
    return {
        "user": data["user"],
        "headers": {"Authorization": f"Bearer {data['access_token']}"},
    }


@pytest.mark.asyncio
async def test_easyadserver_admin_rbac_encryption_errors_and_sync(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    user1 = await _register_and_auth(client, "EAS User One", "eas_u1@example.com")
    user2 = await _register_and_auth(client, "EAS User Two", "eas_u2@example.com")
    admin = await _seed_and_login_admin(client, monkeypatch)
    u1_id = user1["user"]["id"]

    # Regular user forbidden on admin endpoints
    for method, url in (
        ("GET", "/api/v1/admin/integrations/easyadserver"),
        ("PUT", f"/api/v1/admin/integrations/easyadserver/users/{u1_id}"),
        ("POST", f"/api/v1/admin/integrations/easyadserver/users/{u1_id}/validate"),
        ("POST", f"/api/v1/admin/integrations/easyadserver/users/{u1_id}/sync"),
        ("DELETE", f"/api/v1/admin/integrations/easyadserver/users/{u1_id}"),
    ):
        resp = await client.request(method, url, headers=user1["headers"])
        assert resp.status_code == 403

    # 1. Invalid token (HTTP 401)
    def _invalid_handler(request: httpx.Request) -> httpx.Response:
        assert request.method == "POST"
        assert "get_contacts.php" in str(request.url)
        return httpx.Response(401, json={"success": False, "message": "Invalid token"})

    _patch_upstream_httpx(monkeypatch, _invalid_handler)
    bad_token = "eas_secret_invalid_token_1111"
    res_bad = await client.put(
        f"/api/v1/admin/integrations/easyadserver/users/{u1_id}",
        json={"api_key": bad_token, "is_enabled": True, "validate_connection": True},
        headers=admin["headers"],
    )
    assert res_bad.status_code == 200
    assert res_bad.json()["user_configs"][0]["connection_status"] == "invalid_api_key"
    assert bad_token not in json.dumps(res_bad.json())

    # Encrypted at rest
    db = mongodb.get_database()
    cfg_doc = await db["user_easyadserver_configs"].find_one({"user_id": u1_id})
    assert cfg_doc is not None
    assert cfg_doc["api_key_encrypted"] != bad_token
    assert bad_token not in json.dumps(cfg_doc, default=str)

    # 2. Timeout / network failure
    def _timeout_handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("timeout", request=request)

    _patch_upstream_httpx(monkeypatch, _timeout_handler)
    res_to = await client.post(
        f"/api/v1/admin/integrations/easyadserver/users/{u1_id}/validate",
        json={},
        headers=admin["headers"],
    )
    assert res_to.status_code == 200
    assert res_to.json()["user_configs"][0]["connection_status"] == "connection_failed"

    # 3. Valid token returning POST JSON contacts with pagination
    valid_token = "eas_live_valid_token_987654"

    def _valid_handler(request: httpx.Request) -> httpx.Response:
        assert request.method == "POST"
        assert request.headers.get("X-API-Key") == valid_token
        body = json.loads(request.content.decode("utf-8")) if request.content else {}
        page = body.get("page", 1)
        if page == 1:
            return httpx.Response(
                200,
                json={
                    "success": True,
                    "contacts": [
                        {
                            "id": "101",
                            "first_name": "Priya",
                            "last_name": "Shah",
                            "company_name": "AdBoost Digital",
                            "email": "priya@adboost.in",
                            "mobile": "+919812345678",
                            "campaign": "Meta Summer Ads",
                            "city": "Ahmedabad",
                            "state": "Gujarat",
                            "latitude": 23.0225,
                            "longitude": 72.5714,
                        }
                    ],
                    "pagination": {"current_page": 1, "total_pages": 2},
                },
            )
        return httpx.Response(
            200,
            json={
                "success": True,
                "contacts": [
                    {
                        "id": "102",
                        "full_name": "Vikram Mehta",
                        "company": "ScaleAds Media",
                        "email": "vikram@scaleads.in",
                        "phone": "+919898001122",
                    }
                ],
                "pagination": {"current_page": 2, "total_pages": 2},
            },
        )

    _patch_upstream_httpx(monkeypatch, _valid_handler)
    res_ok = await client.put(
        f"/api/v1/admin/integrations/easyadserver/users/{u1_id}",
        json={"api_key": valid_token, "is_enabled": True, "validate_connection": True},
        headers=admin["headers"],
    )
    assert res_ok.status_code == 200
    assert res_ok.json()["connected_users_count"] == 1
    assert res_ok.json()["total_synced_leads_count"] == 2
    assert valid_token not in json.dumps(res_ok.json())

    # Persistent notification created for user1 when enabled
    notif_res = await client.get("/api/v1/notifications", headers=user1["headers"])
    assert notif_res.status_code == 200
    assert any(n["type"] == "easyadserver_update" for n in notif_res.json()["items"])

    # Contacts list & source filter work
    u1_eas = await client.get(
        "/api/v1/contacts",
        params={"lead_source": "easyadserver"},
        headers=user1["headers"],
    )
    assert u1_eas.status_code == 200
    assert len(u1_eas.json()["items"]) == 2
    names = {c["full_name"] for c in u1_eas.json()["items"]}
    assert names == {"Priya Shah", "Vikram Mehta"}

    # Re-sync produces zero duplicates
    sync_again = await client.post(
        "/api/v1/integrations/easyadserver/sync",
        headers=user1["headers"],
    )
    assert sync_again.status_code == 200
    assert sync_again.json()["imported_count"] == 0
    assert sync_again.json()["skipped_count"] == 2

    # User2 without token cannot sync
    u2_sync = await client.post(
        "/api/v1/integrations/easyadserver/sync",
        headers=user2["headers"],
    )
    assert u2_sync.status_code == 400
    assert "no easyadserver" in u2_sync.json()["detail"].lower()

    # Delete token revokes cleanly
    del_res = await client.delete(
        f"/api/v1/admin/integrations/easyadserver/users/{u1_id}",
        headers=admin["headers"],
    )
    assert del_res.status_code == 200
    assert del_res.json()["total_configured_users"] == 0
