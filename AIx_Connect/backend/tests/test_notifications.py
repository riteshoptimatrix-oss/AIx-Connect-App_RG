import pytest
from httpx import AsyncClient

from app.database.mongodb import mongodb
from app.models.notification import NOTIFICATION_TYPE_NEW_MESSAGE
from app.services.notifications_service import NotificationsService


async def _register(
    client: AsyncClient,
    *,
    full_name: str,
    email: str,
    username: str,
    password: str = "Password123",
):
    res = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": full_name,
            "email": email,
            "password": password,
            "username": username,
        },
    )
    assert res.status_code == 201, res.text
    data = res.json()
    return data["user"], {"Authorization": f"Bearer {data['access_token']}"}


@pytest.mark.asyncio
async def test_connection_request_accept_reject_and_message_notifications(
    client: AsyncClient,
) -> None:
    user_a, headers_a = await _register(
        client, full_name="Alice Patel", email="alice_notif@example.com", username="alicep"
    )
    user_b, headers_b = await _register(
        client, full_name="Bob Mehta", email="bob_notif@example.com", username="bobm"
    )
    user_c, headers_c = await _register(
        client, full_name="Charlie Shah", email="charlie_notif@example.com", username="charlies"
    )

    # 1. A sends connection request to B -> ONLY B gets a notification
    req_ab = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": user_b["id"]},
        headers=headers_a,
    )
    assert req_ab.status_code == 201
    req_ab_id = req_ab.json()["request_id"]

    notifs_a_1 = await client.get("/api/v1/notifications", headers=headers_a)
    assert notifs_a_1.status_code == 200
    assert notifs_a_1.json()["unread_count"] == 0

    notifs_b_1 = await client.get("/api/v1/notifications", headers=headers_b)
    assert notifs_b_1.status_code == 200
    b_body = notifs_b_1.json()
    assert b_body["unread_count"] == 1
    assert len(b_body["items"]) == 1
    b_req_notif = b_body["items"][0]
    assert b_req_notif["type"] == "connection_request"
    assert b_req_notif["sender_id"] == user_a["id"]
    assert b_req_notif["sender_name"] == "Alice Patel"
    assert b_req_notif["sender_username"] == "alicep"
    assert b_req_notif["request_id"] == req_ab_id
    assert b_req_notif["is_read"] is False

    # Security: User A cannot mark User B's notification as read
    unauth_mark = await client.post(
        f"/api/v1/notifications/{b_req_notif['id']}/read",
        headers=headers_a,
    )
    assert unauth_mark.status_code == 403

    # 2. B accepts A's request -> A gets connection_accepted notification
    acc_res = await client.post(
        f"/api/v1/connections/requests/{req_ab_id}/accept",
        headers=headers_b,
    )
    assert acc_res.status_code == 200

    # 3. B sends a private message to A -> A gets new_message notification with preview
    conv_res = await client.post(
        f"/api/v1/chat/conversations/with/{user_a['id']}",
        headers=headers_b,
    )
    assert conv_res.status_code == 200
    conv_id = conv_res.json()["id"]

    msg_res = await client.post(
        f"/api/v1/chat/conversations/{conv_id}/messages",
        json={"content": "Hi Alice, looking forward to collaborating!"},
        headers=headers_b,
    )
    assert msg_res.status_code == 201
    msg_id = msg_res.json()["id"]

    # Sender B must NOT receive a notification for own sent message
    b_unread = await client.get("/api/v1/notifications/unread-count", headers=headers_b)
    assert b_unread.status_code == 200
    assert b_unread.json()["unread_count"] == 1  # only the earlier connection_request

    # Recipient A has BOTH unread notifications persisted (new_message + connection_accepted)
    a_list = await client.get("/api/v1/notifications", headers=headers_a)
    assert a_list.status_code == 200
    a_data = a_list.json()
    assert a_data["unread_count"] == 2
    assert [it["type"] for it in a_data["items"]] == [
        "new_message",
        "connection_accepted",
    ]
    msg_notif = a_data["items"][0]
    assert msg_notif["conversation_id"] == conv_id
    assert msg_notif["message_preview"] == "Hi Alice, looking forward to collaborating!"
    assert msg_notif["sender_name"] == "Bob Mehta"

    # 4. C sends request to B, B rejects -> C gets connection_rejected notification
    req_cb = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": user_b["id"]},
        headers=headers_c,
    )
    assert req_cb.status_code == 201
    req_cb_id = req_cb.json()["request_id"]
    rej_res = await client.post(
        f"/api/v1/connections/requests/{req_cb_id}/reject",
        headers=headers_b,
    )
    assert rej_res.status_code == 200

    c_list = await client.get("/api/v1/notifications", headers=headers_c)
    assert c_list.status_code == 200
    assert c_list.json()["unread_count"] == 1
    assert c_list.json()["items"][0]["type"] == "connection_rejected"
    assert c_list.json()["items"][0]["sender_id"] == user_b["id"]

    # 5. Deduplication check: inserting duplicate dedupe_key is ignored safely
    dup = await NotificationsService(mongodb.get_database()).create_and_emit_notification(
        recipient_id=user_a["id"],
        sender_id=user_b["id"],
        notif_type=NOTIFICATION_TYPE_NEW_MESSAGE,
        title="Duplicate",
        message_preview="Duplicate",
        dedupe_key=f"msg:{msg_id}",
        conversation_id=conv_id,
    )
    assert dup is None

    # 6. Persistence across fresh login
    login_a = await client.post(
        "/api/v1/auth/login",
        json={"email": "alice_notif@example.com", "password": "Password123"},
    )
    assert login_a.status_code == 200
    headers_a2 = {"Authorization": f"Bearer {login_a.json()['access_token']}"}
    a_reloaded = await client.get("/api/v1/notifications", headers=headers_a2)
    assert a_reloaded.status_code == 200
    assert a_reloaded.json()["unread_count"] == 2

    # 7. Mark single read & Mark all read
    mark_one = await client.post(
        f"/api/v1/notifications/{msg_notif['id']}/read",
        headers=headers_a2,
    )
    assert mark_one.status_code == 200
    assert mark_one.json()["notification"]["is_read"] is True
    assert mark_one.json()["unread_count"] == 1

    unread_only = await client.get(
        "/api/v1/notifications?unread_only=true",
        headers=headers_a2,
    )
    assert unread_only.status_code == 200
    assert len(unread_only.json()["items"]) == 1
    assert unread_only.json()["items"][0]["type"] == "connection_accepted"

    mark_all = await client.post(
        "/api/v1/notifications/read-all",
        headers=headers_a2,
    )
    assert mark_all.status_code == 200
    assert mark_all.json()["unread_count"] == 0
    assert mark_all.json()["marked_count"] == 1

    final_count = await client.get(
        "/api/v1/notifications/unread-count",
        headers=headers_a2,
    )
    assert final_count.json()["unread_count"] == 0
