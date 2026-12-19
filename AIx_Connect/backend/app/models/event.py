from datetime import datetime, timezone
from typing import Any, Dict, Optional

EVENT_STATUS_DRAFT = "draft"
EVENT_STATUS_PUBLISHED = "published"

EVENT_VISIBILITY_CONNECTIONS = "connections"
EVENT_VISIBILITY_PUBLIC = "public"

VALID_EVENT_STATUSES = {EVENT_STATUS_DRAFT, EVENT_STATUS_PUBLISHED}
VALID_EVENT_VISIBILITIES = {EVENT_VISIBILITY_CONNECTIONS, EVENT_VISIBILITY_PUBLIC}


def new_event_document(
    *,
    creator_id: str,
    title: str,
    description: str = "",
    location_text: str = "",
    area: str = "",
    latitude: Optional[float] = None,
    longitude: Optional[float] = None,
    start_at: Optional[datetime] = None,
    end_at: Optional[datetime] = None,
    visibility: str = EVENT_VISIBILITY_CONNECTIONS,
    status: str = EVENT_STATUS_PUBLISHED,
) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    normalized_visibility = (
        visibility.strip().lower()
        if visibility and visibility.strip().lower() in VALID_EVENT_VISIBILITIES
        else EVENT_VISIBILITY_CONNECTIONS
    )
    normalized_status = (
        status.strip().lower()
        if status and status.strip().lower() in VALID_EVENT_STATUSES
        else EVENT_STATUS_PUBLISHED
    )
    return {
        "creator_id": creator_id,
        "title": title.strip(),
        "description": description.strip(),
        "location_text": location_text.strip(),
        "area": area.strip(),
        "latitude": latitude,
        "longitude": longitude,
        "start_at": start_at,
        "end_at": end_at,
        "cover_image_file_id": None,
        "cover_image_url": "",
        "visibility": normalized_visibility,
        "status": normalized_status,
        "published_at": now if normalized_status == EVENT_STATUS_PUBLISHED else None,
        "notifications_sent_at": None,
        "created_at": now,
        "updated_at": now,
    }
