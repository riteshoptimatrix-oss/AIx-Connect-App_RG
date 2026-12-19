import pytest

from app.core.config import get_settings
from app.database.mongodb import mongodb


async def _register_and_auth(client, full_name: str, email: str, password: str = "Pass12345"):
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


async def _seed_and_login_admin(client, monkeypatch, email="info@optiinfo.com", password="AdminTestPassword99"):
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


@pytest.mark.asyncio
async def test_admin_auth_rbac_and_all_admin_modules(client, monkeypatch):
    # Regular user cannot access admin routes
    user1 = await _register_and_auth(client, "Ritesh User", "ritesh_user@example.com")
    assert user1["user"]["role"] == "user"
    forbidden = await client.get("/api/v1/admin/dashboard", headers=user1["headers"])
    assert forbidden.status_code == 403

    # Seed & login admin
    admin = await _seed_and_login_admin(client, monkeypatch)

    # Create a contact & upload a media item as regular user
    c_res = await client.post(
        "/api/v1/contacts",
        json={
            "full_name": "Test Lead",
            "company": "LeadCo",
            "phone_numbers": ["9898011223"],
            "address": "Prahlad Nagar, Ahmedabad",
            "latitude": 23.012,
            "longitude": 72.512,
            "is_scanned_card": True,
        },
        headers=user1["headers"],
    )
    assert c_res.status_code == 201
    contact_id = c_res.json()["id"]

    m_res = await client.post(
        "/api/v1/media/upload",
        files={"file": ("deck.pdf", b"%PDF-admin-test", "application/pdf")},
        data={"title": "Admin Test PDF", "media_type": "document", "visibility": "network"},
        headers=user1["headers"],
    )
    assert m_res.status_code == 201
    media_id = m_res.json()["id"]

    # 1. Dashboard KPIs
    dash = await client.get("/api/v1/admin/dashboard", headers=admin["headers"])
    assert dash.status_code == 200
    d = dash.json()
    assert d["total_users"] == 2
    assert d["total_contacts"] == 1
    assert d["manual_contacts_count"] == 1
    assert d["geocoded_contacts_count"] == 1
    assert d["total_media_files"] == 1
    assert d["total_logs"] >= 2

    # 2. Users list, detail, block & unblock
    users_res = await client.get("/api/v1/admin/users", headers=admin["headers"])
    assert users_res.status_code == 200
    assert users_res.json()["total_count"] == 2

    detail_res = await client.get(
        f"/api/v1/admin/users/{user1['user']['id']}",
        headers=admin["headers"],
    )
    assert detail_res.status_code == 200
    assert detail_res.json()["contacts_count"] == 1
    assert detail_res.json()["media_count"] == 1

    # Admin cannot block self
    self_block = await client.patch(
        f"/api/v1/admin/users/{admin['user']['id']}/status",
        json={"is_active": False},
        headers=admin["headers"],
    )
    assert self_block.status_code == 400

    # Block user -> blocked user cannot login
    block_res = await client.patch(
        f"/api/v1/admin/users/{user1['user']['id']}/status",
        json={"is_active": False},
        headers=admin["headers"],
    )
    assert block_res.status_code == 200
    assert block_res.json()["is_active"] is False

    blocked_login = await client.post(
        "/api/v1/auth/login",
        json={"email": "ritesh_user@example.com", "password": "Pass12345"},
    )
    assert blocked_login.status_code == 403

    # Unblock user
    unblock_res = await client.patch(
        f"/api/v1/admin/users/{user1['user']['id']}/status",
        json={"is_active": True},
        headers=admin["headers"],
    )
    assert unblock_res.status_code == 200
    assert unblock_res.json()["is_active"] is True

    # 3. Activity Logs & CSV Export
    logs_res = await client.get("/api/v1/admin/logs", headers=admin["headers"])
    assert logs_res.status_code == 200
    actions = set(logs_res.json()["available_actions"])
    assert "REGISTER" in actions
    assert "LOGIN_SUCCESS" in actions
    assert "LOGIN_BLOCKED" in actions
    assert "ADMIN_USER_BLOCKED" in actions

    csv_res = await client.get("/api/v1/admin/logs/export", headers=admin["headers"])
    assert csv_res.status_code == 200
    assert "text/csv" in csv_res.headers["content-type"]
    assert "Timestamp (UTC)" in csv_res.text

    # 4. Contacts Moderation
    contacts_res = await client.get("/api/v1/admin/contacts", headers=admin["headers"])
    assert contacts_res.status_code == 200
    assert contacts_res.json()["total_count"] == 1

    del_contact = await client.delete(
        f"/api/v1/admin/contacts/{contact_id}",
        headers=admin["headers"],
    )
    assert del_contact.status_code == 200

    # 5. Business Categories CRUD
    cat_create = await client.post(
        "/api/v1/admin/categories",
        json={"name": "Solar Energy", "keywords": ["solar", "renewable"], "sort_order": 20},
        headers=admin["headers"],
    )
    assert cat_create.status_code == 201
    slug = cat_create.json()["slug"]
    assert slug == "solar_energy"

    cat_upd = await client.patch(
        f"/api/v1/admin/categories/{slug}",
        json={"is_enabled": False},
        headers=admin["headers"],
    )
    assert cat_upd.status_code == 200
    assert cat_upd.json()["is_enabled"] is False

    cat_del = await client.delete(
        f"/api/v1/admin/categories/{slug}",
        headers=admin["headers"],
    )
    assert cat_del.status_code == 200

    # 6. Connections Monitor
    conn_res = await client.get("/api/v1/admin/connections", headers=admin["headers"])
    assert conn_res.status_code == 200
    assert conn_res.json()["total_connections"] == 0

    # 7. Company Media Moderation
    media_res = await client.get("/api/v1/admin/media", headers=admin["headers"])
    assert media_res.status_code == 200
    assert media_res.json()["total_count"] == 1

    del_media = await client.delete(
        f"/api/v1/admin/media/{media_id}",
        headers=admin["headers"],
    )
    assert del_media.status_code == 200

    # 8. Broadcast Notification
    bc_res = await client.post(
        "/api/v1/admin/notifications/broadcast",
        json={
            "audience": "all",
            "title": "Maintenance Notice",
            "body": "Scheduled update tonight at 11 PM.",
        },
        headers=admin["headers"],
    )
    assert bc_res.status_code == 200
    assert bc_res.json()["sent_count"] == 1

    user_notifs = await client.get("/api/v1/notifications", headers=user1["headers"])
    assert user_notifs.status_code == 200
    assert any(n["title"] == "Maintenance Notice" for n in user_notifs.json()["items"])

    # 9. Messages Stats (privacy-preserving)
    msg_stats = await client.get("/api/v1/admin/messages/stats", headers=admin["headers"])
    assert msg_stats.status_code == 200
    assert msg_stats.json()["total_messages"] == 0

    # 10. System Health & Admin Password Change
    health = await client.get("/api/v1/admin/system/health", headers=admin["headers"])
    assert health.status_code == 200
    assert health.json()["database_status"] == "connected"

    pw_res = await client.post(
        "/api/v1/admin/settings/change-password",
        json={"current_password": "AdminTestPassword99", "new_password": "NewAdminPassword99"},
        headers=admin["headers"],
    )
    assert pw_res.status_code == 200
    relogin = await client.post(
        "/api/v1/auth/login",
        json={"email": "info@optiinfo.com", "password": "NewAdminPassword99"},
    )
    assert relogin.status_code == 200
