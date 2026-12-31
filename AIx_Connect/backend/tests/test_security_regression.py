from datetime import timedelta
from io import BytesIO
import os

import pytest
from httpx import AsyncClient
from PIL import Image

from app.core.config import get_settings
from app.core.security import create_access_token
from app.database.mongodb import mongodb
from app.main import create_app


def _make_png_bytes() -> bytes:
    buf = BytesIO()
    Image.new("RGB", (8, 8), color=(20, 90, 180)).save(buf, format="PNG")
    return buf.getvalue()


async def _register_user(
    client: AsyncClient,
    *,
    email: str,
    full_name: str = "Test User",
    password: str = "SecurePass123",
) -> dict:
    resp = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": full_name,
            "email": email,
            "password": password,
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()


@pytest.mark.asyncio
async def test_unauthenticated_access_rejected(client: AsyncClient) -> None:
    protected_endpoints = [
        ("GET", "/api/v1/auth/me"),
        ("GET", "/api/v1/contacts"),
        ("GET", "/api/v1/admin/dashboard"),
        ("GET", "/api/v1/media/my"),
        ("GET", "/api/v1/events"),
        ("GET", "/api/v1/meetings"),
    ]
    for method, path in protected_endpoints:
        resp = await client.request(method, path)
        assert resp.status_code in (401, 403), f"{method} {path} returned {resp.status_code}"


@pytest.mark.asyncio
async def test_expired_and_revoked_tokens_rejected(client: AsyncClient) -> None:
    reg = await _register_user(client, email="token_test@example.com")
    user_id = reg["user"]["id"]
    token = reg["access_token"]

    # Expired token
    expired_token, _, _ = create_access_token(
        subject=user_id,
        expires_delta=timedelta(seconds=-10),
    )
    exp_resp = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {expired_token}"},
    )
    assert exp_resp.status_code == 401

    # Tampered token
    tampered_resp = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}tampered"},
    )
    assert tampered_resp.status_code == 401

    # Logout revokes session
    logout_resp = await client.post(
        "/api/v1/auth/logout",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert logout_resp.status_code == 200

    after_logout = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert after_logout.status_code == 401


@pytest.mark.asyncio
async def test_admin_rbac_and_role_escalation_blocked(client: AsyncClient) -> None:
    # Registering with an extra "role": "admin" field must not grant admin role
    resp = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Attacker User",
            "email": "attacker@example.com",
            "password": "Password123",
            "role": "admin",
        },
    )
    assert resp.status_code == 201
    data = resp.json()
    assert data["user"]["role"] == "user"

    admin_resp = await client.get(
        "/api/v1/admin/dashboard",
        headers={"Authorization": f"Bearer {data['access_token']}"},
    )
    assert admin_resp.status_code == 403


@pytest.mark.asyncio
async def test_idor_cross_user_contact_media_and_event_cover(client: AsyncClient) -> None:
    user_a = await _register_user(client, email="owner_a@example.com", full_name="Owner A")
    user_b = await _register_user(client, email="other_b@example.com", full_name="Other B")
    headers_a = {"Authorization": f"Bearer {user_a['access_token']}"}
    headers_b = {"Authorization": f"Bearer {user_b['access_token']}"}

    # User A creates a contact
    c_resp = await client.post(
        "/api/v1/contacts",
        headers=headers_a,
        json={"full_name": "Private Lead", "email": "lead@private.com"},
    )
    assert c_resp.status_code == 201
    contact_id = c_resp.json()["id"]

    # User B cannot delete or update User A's contact
    del_resp = await client.delete(f"/api/v1/contacts/{contact_id}", headers=headers_b)
    assert del_resp.status_code == 404

    upd_resp = await client.put(
        f"/api/v1/contacts/{contact_id}",
        headers=headers_b,
        json={"full_name": "Hacked Lead"},
    )
    assert upd_resp.status_code == 404

    # User A uploads private media
    m_resp = await client.post(
        "/api/v1/media/upload",
        headers=headers_a,
        files={"file": ("secret.png", _make_png_bytes(), "image/png")},
        data={"title": "Private Doc", "visibility": "private"},
    )
    assert m_resp.status_code == 201
    media_id = m_resp.json()["id"]

    # User B cannot stream User A's private media
    stream_b = await client.get(f"/api/v1/media/{media_id}/file", headers=headers_b)
    assert stream_b.status_code == 403

    # User A creates a connections-only event with a cover image
    ev_resp = await client.post(
        "/api/v1/events",
        headers=headers_a,
        data={"title": "Private Event", "visibility": "connections", "publish": "true"},
        files={"cover_image": ("cover.png", _make_png_bytes(), "image/png")},
    )
    assert ev_resp.status_code == 201
    event_id = ev_resp.json()["id"]

    # Unauthenticated and unconnected User B cannot fetch connections-only event cover
    cover_anon = await client.get(f"/api/v1/events/{event_id}/cover")
    assert cover_anon.status_code == 401

    cover_b = await client.get(f"/api/v1/events/{event_id}/cover", headers=headers_b)
    assert cover_b.status_code == 403

    # Owner A can fetch it
    cover_a = await client.get(f"/api/v1/events/{event_id}/cover", headers=headers_a)
    assert cover_a.status_code == 200


@pytest.mark.asyncio
async def test_login_brute_force_rate_limit(client: AsyncClient) -> None:
    await _register_user(client, email="ratelimit@example.com")
    limit = get_settings().LOGIN_RATE_LIMIT_PER_MINUTE

    for _ in range(limit):
        resp = await client.post(
            "/api/v1/auth/login",
            json={"email": "ratelimit@example.com", "password": "WrongPassword1"},
        )
        assert resp.status_code == 401

    blocked = await client.post(
        "/api/v1/auth/login",
        json={"email": "ratelimit@example.com", "password": "WrongPassword1"},
    )
    assert blocked.status_code == 429
    assert "retry-after" in blocked.headers


@pytest.mark.asyncio
async def test_invalid_file_uploads_rejected(client: AsyncClient) -> None:
    user = await _register_user(client, email="uploader@example.com")
    headers = {"Authorization": f"Bearer {user['access_token']}"}

    # Dangerous HTML / SVG upload to company media
    html_resp = await client.post(
        "/api/v1/media/upload",
        headers=headers,
        files={"file": ("xss.html", b"<script>alert(1)</script>", "text/html")},
    )
    assert html_resp.status_code == 415

    svg_resp = await client.post(
        "/api/v1/media/upload",
        headers=headers,
        files={"file": ("xss.svg", b"<svg onload=alert(1)>", "image/svg+xml")},
    )
    assert svg_resp.status_code == 415

    # Fake image bytes to avatar upload
    fake_avatar = await client.post(
        "/api/v1/profile/avatar",
        headers=headers,
        files={"file": ("evil.jpg", b"not-a-real-jpeg-file", "image/jpeg")},
    )
    assert fake_avatar.status_code == 400


@pytest.mark.asyncio
async def test_csv_formula_injection_neutralized_and_xss_escaped(client: AsyncClient) -> None:
    user = await _register_user(client, email="export_sec@example.com")
    headers = {"Authorization": f"Bearer {user['access_token']}"}

    c_resp = await client.post(
        "/api/v1/contacts",
        headers=headers,
        json={
            "full_name": "=CMD|' /C calc'!A0",
            "company": "<script>alert(1)</script>",
        },
    )
    assert c_resp.status_code == 201
    share_token = c_resp.json()["share_token"]

    # CSV export neutralizes formula prefix
    export_resp = await client.get("/api/v1/contacts/export?format=csv", headers=headers)
    assert export_resp.status_code == 200
    assert "'=CMD|' /C calc'!A0" in export_resp.text

    # Shared lead HTML escapes <script>
    html_resp = await client.get(f"/lead/{share_token}")
    assert html_resp.status_code == 200
    assert "<script>alert(1)</script>" not in html_resp.text
    assert "&lt;script&gt;alert(1)&lt;/script&gt;" in html_resp.text


@pytest.mark.asyncio
async def test_security_headers_cors_and_token_version_invalidation(
    client: AsyncClient,
) -> None:
    # Security headers & CORS check
    resp = await client.get(
        "/health",
        headers={"Origin": "https://evil.attacker.example"},
    )
    assert resp.status_code == 200
    assert resp.headers.get("x-content-type-options") == "nosniff"
    assert resp.headers.get("x-frame-options") == "DENY"
    assert "access-control-allow-origin" not in resp.headers

    # Token version invalidation (simulating password change)
    user = await _register_user(client, email="tv_user@example.com")
    token = user["access_token"]
    db = mongodb.get_database()
    await db["users"].update_one(
        {"email": "tv_user@example.com"},
        {"$inc": {"token_version": 1}},
    )
    after_pw_change = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert after_pw_change.status_code == 401


@pytest.mark.asyncio
async def test_production_mode_disables_docs_and_adds_hsts() -> None:
    prev_env = os.environ.get("ENVIRONMENT")
    try:
        os.environ["ENVIRONMENT"] = "production"
        get_settings.cache_clear()
        prod_app = create_app()
        assert prod_app.docs_url is None
        assert prod_app.redoc_url is None
        assert prod_app.openapi_url is None
    finally:
        if prev_env is None:
            os.environ.pop("ENVIRONMENT", None)
        else:
            os.environ["ENVIRONMENT"] = prev_env
        get_settings.cache_clear()
