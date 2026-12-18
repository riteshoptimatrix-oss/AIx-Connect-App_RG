import pytest
from httpx import AsyncClient


async def _register(
    client: AsyncClient,
    *,
    full_name: str,
    email: str,
    username: str = "",
) -> tuple[str, str, dict]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": full_name,
            "email": email,
            "password": "Password123",
            "username": username,
        },
    )
    assert resp.status_code == 201
    data = resp.json()
    return data["user"]["id"], data["access_token"], data["user"]


@pytest.mark.asyncio
async def test_fresh_connections_discovery_and_search(client: AsyncClient) -> None:
    user_a_id, token_a, user_a = await _register(
        client, full_name="Alice Johnson", email="alice@example.com", username="alicej"
    )
    user_b_id, token_b, user_b = await _register(
        client, full_name="Bob Sharma", email="bob@example.com", username="bobsharma"
    )
    assert user_a["username"] == "alicej"
    assert user_b["username"] == "bobsharma"

    headers_a = {"Authorization": f"Bearer {token_a}"}
    headers_b = {"Authorization": f"Bearer {token_b}"}

    # Both users start with ZERO connections and ZERO requests
    summary_a = await client.get("/api/v1/connections/summary", headers=headers_a)
    assert summary_a.status_code == 200
    assert summary_a.json() == {
        "connections_count": 0,
        "received_pending_count": 0,
        "sent_pending_count": 0,
    }
    conns_b = await client.get("/api/v1/connections", headers=headers_b)
    assert conns_b.status_code == 200
    assert conns_b.json()["items"] == []

    # Discover excludes current user and finds other registered users by name, username, or email
    disc_all = await client.get("/api/v1/connections/discover", headers=headers_a)
    assert disc_all.status_code == 200
    ids = [u["id"] for u in disc_all.json()["items"]]
    assert user_a_id not in ids
    assert user_b_id in ids

    by_username = await client.get(
        "/api/v1/connections/discover", params={"q": "bobsharma"}, headers=headers_a
    )
    assert by_username.status_code == 200
    assert len(by_username.json()["items"]) == 1
    assert by_username.json()["items"][0]["full_name"] == "Bob Sharma"
    assert by_username.json()["items"][0]["relationship_status"] == "NONE"

    by_email = await client.get(
        "/api/v1/connections/discover", params={"q": "bob@example.com"}, headers=headers_a
    )
    assert len(by_email.json()["items"]) == 1


@pytest.mark.asyncio
async def test_full_connection_lifecycle_private_chat_and_security(
    client: AsyncClient,
) -> None:
    user_a_id, token_a, _ = await _register(
        client, full_name="Alice Patel", email="alicep@example.com", username="alicep"
    )
    user_b_id, token_b, _ = await _register(
        client, full_name="Bob Mehta", email="bobm@example.com", username="bobm"
    )
    user_c_id, token_c, _ = await _register(
        client, full_name="Charlie Outsider", email="charlie@example.com", username="charlieo"
    )

    h_a = {"Authorization": f"Bearer {token_a}"}
    h_b = {"Authorization": f"Bearer {token_b}"}
    h_c = {"Authorization": f"Bearer {token_c}"}

    # 1. Self-request rejected
    self_req = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": user_a_id},
        headers=h_a,
    )
    assert self_req.status_code == 400

    # 2. Private chat blocked before connection is accepted
    pre_chat = await client.post(
        f"/api/v1/chat/conversations/with/{user_b_id}",
        headers=h_a,
    )
    assert pre_chat.status_code == 403

    # 3. User A sends request to User B -> PENDING
    send_resp = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": user_b_id},
        headers=h_a,
    )
    assert send_resp.status_code == 201
    req_id = send_resp.json()["request_id"]
    assert send_resp.json()["status"] == "PENDING"

    # Duplicate request rejected
    dup_resp = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": user_b_id},
        headers=h_a,
    )
    assert dup_resp.status_code == 409

    # Pending still does NOT allow messaging
    pending_chat = await client.post(
        f"/api/v1/chat/conversations/with/{user_b_id}",
        headers=h_a,
    )
    assert pending_chat.status_code == 403

    # Authorization checks on pending request:
    # A cannot accept their own sent request; C cannot accept/reject/cancel it; B cannot cancel A's sent request
    assert (
        await client.post(f"/api/v1/connections/requests/{req_id}/accept", headers=h_a)
    ).status_code == 403
    assert (
        await client.post(f"/api/v1/connections/requests/{req_id}/accept", headers=h_c)
    ).status_code == 403
    assert (
        await client.post(f"/api/v1/connections/requests/{req_id}/reject", headers=h_a)
    ).status_code == 403
    assert (
        await client.delete(f"/api/v1/connections/requests/{req_id}", headers=h_b)
    ).status_code == 403

    # A sees Sent Request; B sees Received Request
    sent_a = await client.get("/api/v1/connections/requests/sent", headers=h_a)
    assert len(sent_a.json()["items"]) == 1
    assert sent_a.json()["items"][0]["user"]["id"] == user_b_id

    recv_b = await client.get("/api/v1/connections/requests/received", headers=h_b)
    assert len(recv_b.json()["items"]) == 1
    assert recv_b.json()["items"][0]["user"]["id"] == user_a_id

    # 4. User B accepts the request -> Mutual ACCEPTED connection created
    acc_resp = await client.post(
        f"/api/v1/connections/requests/{req_id}/accept", headers=h_b
    )
    assert acc_resp.status_code == 200
    assert acc_resp.json()["status"] == "ACCEPTED"

    conns_a = await client.get("/api/v1/connections", headers=h_a)
    conns_b = await client.get("/api/v1/connections", headers=h_b)
    assert [c["user"]["id"] for c in conns_a.json()["items"]] == [user_b_id]
    assert [c["user"]["id"] for c in conns_b.json()["items"]] == [user_a_id]

    # 5. Private chat enabled for A <-> B with single canonical conversation
    conv_a = await client.post(
        f"/api/v1/chat/conversations/with/{user_b_id}", headers=h_a
    )
    conv_b = await client.post(
        f"/api/v1/chat/conversations/with/{user_a_id}", headers=h_b
    )
    assert conv_a.status_code == 200
    assert conv_b.status_code == 200
    assert conv_a.json()["id"] == conv_b.json()["id"]
    conv_id = conv_a.json()["id"]

    # Unauthorized User C cannot view or post in A<->B conversation
    assert (
        await client.get(f"/api/v1/chat/conversations/{conv_id}/messages", headers=h_c)
    ).status_code == 403
    assert (
        await client.post(
            f"/api/v1/chat/conversations/{conv_id}/messages",
            json={"content": "Sneak in"},
            headers=h_c,
        )
    ).status_code == 403

    # A & B exchange messages
    msg1 = await client.post(
        f"/api/v1/chat/conversations/{conv_id}/messages",
        json={"content": "Hello Bob!"},
        headers=h_a,
    )
    assert msg1.status_code == 201
    msg2 = await client.post(
        f"/api/v1/chat/conversations/{conv_id}/messages",
        json={"content": "Hi Alice, nice connecting!"},
        headers=h_b,
    )
    assert msg2.status_code == 201

    history = await client.get(
        f"/api/v1/chat/conversations/{conv_id}/messages", headers=h_a
    )
    assert history.status_code == 200
    assert [m["content"] for m in history.json()["items"]] == [
        "Hello Bob!",
        "Hi Alice, nice connecting!",
    ]

    # 6. Remove connection -> removes from both and disables messaging immediately
    rem = await client.delete(f"/api/v1/connections/{user_b_id}", headers=h_a)
    assert rem.status_code == 200
    assert (await client.get("/api/v1/connections", headers=h_a)).json()["items"] == []
    assert (await client.get("/api/v1/connections", headers=h_b)).json()["items"] == []

    post_rem_send = await client.post(
        f"/api/v1/chat/conversations/{conv_id}/messages",
        json={"content": "After removal"},
        headers=h_a,
    )
    assert post_rem_send.status_code == 403


@pytest.mark.asyncio
async def test_reject_cancel_and_reverse_request_accept(client: AsyncClient) -> None:
    user_a_id, token_a, _ = await _register(
        client, full_name="Raj Alpha", email="raja@example.com"
    )
    user_b_id, token_b, _ = await _register(
        client, full_name="Simran Beta", email="simranb@example.com"
    )
    h_a = {"Authorization": f"Bearer {token_a}"}
    h_b = {"Authorization": f"Bearer {token_b}"}

    # 1. Send & Reject
    r1 = await client.post(
        "/api/v1/connections/requests", json={"receiver_id": user_b_id}, headers=h_a
    )
    req1 = r1.json()["request_id"]
    rej = await client.post(
        f"/api/v1/connections/requests/{req1}/reject", headers=h_b
    )
    assert rej.status_code == 200
    assert rej.json()["status"] == "REJECTED"
    assert (await client.get("/api/v1/connections", headers=h_a)).json()["items"] == []
    assert (
        await client.post(f"/api/v1/chat/conversations/with/{user_b_id}", headers=h_a)
    ).status_code == 403

    # 2. Send & Cancel
    r2 = await client.post(
        "/api/v1/connections/requests", json={"receiver_id": user_b_id}, headers=h_a
    )
    req2 = r2.json()["request_id"]
    can = await client.delete(f"/api/v1/connections/requests/{req2}", headers=h_a)
    assert can.status_code == 200
    assert can.json()["status"] == "CANCELLED"
    assert (await client.get("/api/v1/connections/requests/sent", headers=h_a)).json()["items"] == []

    # 3. Intelligent Reverse Request Handling: A sends to B, then B sends to A -> auto-accepts cleanly!
    r3 = await client.post(
        "/api/v1/connections/requests", json={"receiver_id": user_b_id}, headers=h_a
    )
    assert r3.status_code == 201
    reverse_send = await client.post(
        "/api/v1/connections/requests", json={"receiver_id": user_a_id}, headers=h_b
    )
    assert reverse_send.status_code == 201
    assert reverse_send.json()["status"] == "ACCEPTED"
    assert len((await client.get("/api/v1/connections", headers=h_a)).json()["items"]) == 1
    assert len((await client.get("/api/v1/connections", headers=h_b)).json()["items"]) == 1
