from datetime import datetime, timezone
from typing import Any, Dict, Optional

MEETING_TYPE_ONLINE = "online"
MEETING_TYPE_IN_PERSON = "in_person"
VALID_MEETING_TYPES = {MEETING_TYPE_ONLINE, MEETING_TYPE_IN_PERSON}

MEETING_STATUS_SCHEDULED = "scheduled"
MEETING_STATUS_RESCHEDULED = "rescheduled"
MEETING_STATUS_CANCELLED = "cancelled"
VALID_MEETING_STATUSES = {
    MEETING_STATUS_SCHEDULED,
    MEETING_STATUS_RESCHEDULED,
    MEETING_STATUS_CANCELLED,
}

INVITE_STATUS_PENDING = "PENDING"
INVITE_STATUS_ACCEPTED = "ACCEPTED"
INVITE_STATUS_DECLINED = "DECLINED"
VALID_INVITE_STATUSES = {
    INVITE_STATUS_PENDING,
    INVITE_STATUS_ACCEPTED,
    INVITE_STATUS_DECLINED,
}


def new_meeting_document(
    *,
    host_id: str,
    title: str,
    description: str = "",
    meeting_type: str = MEETING_TYPE_ONLINE,
    location_or_link: str = "",
    scheduled_at: datetime,
    duration_minutes: int = 30,
    max_participants: Optional[int] = None,
) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    normalized_type = (
        meeting_type.strip().lower()
        if meeting_type and meeting_type.strip().lower() in VALID_MEETING_TYPES
        else MEETING_TYPE_ONLINE
    )
    return {
        "host_id": host_id,
        "title": title.strip(),
        "description": description.strip(),
        "meeting_type": normalized_type,
        "location_or_link": location_or_link.strip(),
        "scheduled_at": scheduled_at,
        "duration_minutes": max(5, min(int(duration_minutes), 1440)),
        "max_participants": max_participants if (max_participants and max_participants > 0) else None,
        "status": MEETING_STATUS_SCHEDULED,
        "created_at": now,
        "updated_at": now,
    }


def new_meeting_invitation_document(
    *,
    meeting_id: str,
    host_id: str,
    user_id: str,
) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    return {
        "meeting_id": meeting_id,
        "host_id": host_id,
        "user_id": user_id,
        "status": INVITE_STATUS_PENDING,
        "responded_at": None,
        "created_at": now,
        "updated_at": now,
    }
