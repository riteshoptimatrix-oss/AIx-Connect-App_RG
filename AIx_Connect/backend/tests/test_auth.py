from datetime import timedelta

import pytest
from httpx import AsyncClient

from app.core.security import create_access_token
from app.database.mongodb import mongodb


@pytest.mark.asyncio
async def test_health_check(client: AsyncClient) -> None:
    response = await client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "database": "connected"}


@pytest.mark.asyncio
async def test_register_success_and_argon2_hash(client: AsyncClient) -> None:
    payload = {
        "full_name": "Ada Lovelace",
        "email": "Ada@Example.com",
        "password": "Password123",
    }
    response = await client.post("/api/v1/auth/register", json=payload)
    assert response.status_code == 201
    data = response.json()

    assert data["token_type"] == "bearer"
    assert isinstance(data["access_token"], str) and len(data["access_token"]) > 20
    assert data["user"]["email"] == "ada@example.com"
    assert data["user"]["full_name"] == "Ada Lovelace"
    assert "password_hash" not in data["user"]
    assert "password" not in data["user"]

    # Verify password is stored as Argon2 hash in MongoDB, never plaintext
    db = mongodb.get_database()
    stored = await db["users"].find_one({"email": "ada@example.com"})
    assert stored is not None
    assert stored["password_hash"].startswith("$argon2")
    assert stored["password_hash"] != payload["password"]


@pytest.mark.asyncio
async def test_register_duplicate_email_rejected(client: AsyncClient) -> None:
    payload = {
        "full_name": "Alan Turing",
        "email": "alan@example.com",
        "password": "Password123",
    }
    first = await client.post("/api/v1/auth/register", json=payload)
    assert first.status_code == 201

    second = await client.post("/api/v1/auth/register", json=payload)
    assert second.status_code == 409
    assert "already exists" in second.json()["detail"].lower()


@pytest.mark.asyncio
async def test_login_valid_and_invalid_credentials(client: AsyncClient) -> None:
    await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Grace Hopper",
            "email": "grace@example.com",
            "password": "Password123",
        },
    )

    valid_resp = await client.post(
        "/api/v1/auth/login",
        json={"email": "grace@example.com", "password": "Password123"},
    )
    assert valid_resp.status_code == 200
    assert "access_token" in valid_resp.json()

    bad_pw = await client.post(
        "/api/v1/auth/login",
        json={"email": "grace@example.com", "password": "WrongPassword1"},
    )
    assert bad_pw.status_code == 401

    unknown_user = await client.post(
        "/api/v1/auth/login",
        json={"email": "nobody@example.com", "password": "Password123"},
    )
    assert unknown_user.status_code == 401


@pytest.mark.asyncio
async def test_me_requires_auth_and_returns_profile(client: AsyncClient) -> None:
    unauth = await client.get("/api/v1/auth/me")
    assert unauth.status_code in (401, 403)

    bad_token = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": "Bearer not-a-valid-jwt"},
    )
    assert bad_token.status_code == 401

    reg = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Katherine Johnson",
            "email": "katherine@example.com",
            "password": "Password123",
        },
    )
    token = reg.json()["access_token"]

    me = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert me.status_code == 200
    assert me.json()["email"] == "katherine@example.com"
    assert me.json()["full_name"] == "Katherine Johnson"


@pytest.mark.asyncio
async def test_logout_revokes_token(client: AsyncClient) -> None:
    reg = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Margaret Hamilton",
            "email": "margaret@example.com",
            "password": "Password123",
        },
    )
    token = reg.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    logout_resp = await client.post("/api/v1/auth/logout", headers=headers)
    assert logout_resp.status_code == 200

    # Token must no longer work on /me
    me_after = await client.get("/api/v1/auth/me", headers=headers)
    assert me_after.status_code == 401
    assert "revoked" in me_after.json()["detail"].lower()


@pytest.mark.asyncio
async def test_expired_token_rejected(client: AsyncClient) -> None:
    reg = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Tim Berners-Lee",
            "email": "tim@example.com",
            "password": "Password123",
        },
    )
    user_id = reg.json()["user"]["id"]
    expired_token, _, _ = create_access_token(
        subject=user_id,
        expires_delta=timedelta(seconds=-10),
    )

    resp = await client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {expired_token}"},
    )
    assert resp.status_code == 401
    assert "expired" in resp.json()["detail"].lower()
