from datetime import datetime, timezone
from typing import Any, Dict, Optional

NOTIFICATION_TYPE_NEW_MESSAGE = "new_message"
NOTIFICATION_TYPE_CONNECTION_REQUEST = "connection_request"
NOTIFICATION_TYPE_CONNECTION_ACCEPTED = "connection_accepted"
NOTIFICATION_TYPE_CONNECTION_REJECTED = "connection_rejected"
NOTIFICATION_TYPE_ADMIN_BROADCAST = "admin_broadcast"
NOTIFICATION_TYPE_NEW_EVENT = "new_event"
NOTIFICATION_TYPE_MEETING_INVITE = "meeting_invite"
NOTIFICATION_TYPE_MEETING_RSVP = "meeting_rsvp"
NOTIFICATION_TYPE_MEETING_UPDATED = "meeting_updated"
NOTIFICATION_TYPE_MEETING_CANCELLED = "meeting_cancelled"
NOTIFICATION_TYPE_LEADFINDER = "leadfinder_update"
NOTIFICATION_TYPE_EASYADSERVER = "easyadserver_update"

VALID_NOTIFICATION_TYPES = {
    NOTIFICATION_TYPE_NEW_MESSAGE,
    NOTIFICATION_TYPE_CONNECTION_REQUEST,
    NOTIFICATION_TYPE_CONNECTION_ACCEPTED,
    NOTIFICATION_TYPE_CONNECTION_REJECTED,
    NOTIFICATION_TYPE_ADMIN_BROADCAST,
    NOTIFICATION_TYPE_NEW_EVENT,
    NOTIFICATION_TYPE_MEETING_INVITE,
    NOTIFICATION_TYPE_MEETING_RSVP,
    NOTIFICATION_TYPE_MEETING_UPDATED,
    NOTIFICATION_TYPE_MEETING_CANCELLED,
    NOTIFICATION_TYPE_LEADFINDER,
    NOTIFICATION_TYPE_EASYADSERVER,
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
    event_id: Optional[str] = None,
    event_title: str = "",
    event_location: str = "",
    event_cover_url: str = "",
    meeting_id: Optional[str] = None,
    meeting_title: str = "",
    meeting_scheduled_at: Optional[datetime] = None,
    meeting_duration_minutes: Optional[int] = None,
    meeting_location_or_link: str = "",
    meeting_type: str = "",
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
        "event_id": event_id,
        "event_title": event_title.strip(),
        "event_location": event_location.strip(),
        "event_cover_url": event_cover_url.strip(),
        "meeting_id": meeting_id,
        "meeting_title": meeting_title.strip(),
        "meeting_scheduled_at": meeting_scheduled_at,
        "meeting_duration_minutes": meeting_duration_minutes,
        "meeting_location_or_link": meeting_location_or_link.strip(),
        "meeting_type": meeting_type.strip(),
        "is_read": False,
        "read_at": None,
        "created_at": now,
    }
