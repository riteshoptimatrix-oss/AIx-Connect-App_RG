from datetime import datetime, timezone
from typing import Any, Dict, Tuple

from bson import ObjectId

REQUEST_STATUS_PENDING = "PENDING"
REQUEST_STATUS_ACCEPTED = "ACCEPTED"
REQUEST_STATUS_REJECTED = "REJECTED"
REQUEST_STATUS_CANCELLED = "CANCELLED"
REQUEST_STATUS_REMOVED = "REMOVED"


def canonical_user_pair(user_a: str, user_b: str) -> Tuple[str, str]:
    """Return deterministically ordered `(user_one_id, user_two_id)` for undirected uniqueness."""
    a = str(user_a).strip()
    b = str(user_b).strip()
    return (a, b) if a <= b else (b, a)


def new_connection_request_document(sender_id: str, receiver_id: str) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    return {
        "sender_id": str(sender_id),
        "receiver_id": str(receiver_id),
        "status": REQUEST_STATUS_PENDING,
        "created_at": now,
        "updated_at": now,
    }


def new_connection_document(user_a: str, user_b: str) -> Dict[str, Any]:
    u1, u2 = canonical_user_pair(user_a, user_b)
    return {
        "user_one_id": u1,
        "user_two_id": u2,
        "created_at": datetime.now(timezone.utc),
    }


def new_conversation_document(user_a: str, user_b: str) -> Dict[str, Any]:
    p1, p2 = canonical_user_pair(user_a, user_b)
    now = datetime.now(timezone.utc)
    return {
        "participant_one_id": p1,
        "participant_two_id": p2,
        "participants": [p1, p2],
        "last_message_text": "",
        "last_message_sender_id": "",
        "last_message_at": None,
        "created_at": now,
        "updated_at": now,
    }


def new_message_document(
    *,
    conversation_id: str,
    sender_id: str,
    receiver_id: str,
    content: str,
) -> Dict[str, Any]:
    return {
        "conversation_id": str(conversation_id),
        "sender_id": str(sender_id),
        "receiver_id": str(receiver_id),
        "content": content.strip(),
        "created_at": datetime.now(timezone.utc),
        "read_at": None,
    }


def serialize_id(val: Any) -> str:
    return str(val) if isinstance(val, ObjectId) else str(val or "")
