from datetime import datetime, timezone
from typing import Any, Dict, Optional

NOTIFICATION_TYPE_NEW_MESSAGE = "new_message"
NOTIFICATION_TYPE_CONNECTION_REQUEST = "connection_request"
NOTIFICATION_TYPE_CONNECTION_ACCEPTED = "connection_accepted"
NOTIFICATION_TYPE_CONNECTION_REJECTED = "connection_rejected"
NOTIFICATION_TYPE_ADMIN_BROADCAST = "admin_broadcast"

VALID_NOTIFICATION_TYPES = {
    NOTIFICATION_TYPE_NEW_MESSAGE,
    NOTIFICATION_TYPE_CONNECTION_REQUEST,
    NOTIFICATION_TYPE_CONNECTION_ACCEPTED,
    NOTIFICATION_TYPE_CONNECTION_REJECTED,
    NOTIFICATION_TYPE_ADMIN_BROADCAST,
}


def new_notification_document(
    *,
    recipient_id: str,
    sender_id: str,
    sender_name: str,
    sender_username: str = "",
    sender_avatar_url: str = "",
    notif_type: str,
    title: str,
    message_preview: str = "",
    dedupe_key: str,
    conversation_id: Optional[str] = None,
    request_id: Optional[str] = None,
    connection_id: Optional[str] = None,
) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    return {
        "recipient_id": recipient_id,
        "sender_id": sender_id,
        "sender_name": sender_name.strip(),
        "sender_username": sender_username.strip(),
        "sender_avatar_url": sender_avatar_url.strip(),
        "type": notif_type,
        "title": title.strip(),
        "message_preview": message_preview.strip()[:220],
        "dedupe_key": dedupe_key.strip(),
        "conversation_id": conversation_id,
        "request_id": request_id,
        "connection_id": connection_id,
        "is_read": False,
        "read_at": None,
        "created_at": now,
    }
