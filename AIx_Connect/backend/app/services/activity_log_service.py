import logging
from typing import Any, Dict, Optional

from motor.motor_asyncio import AsyncIOMotorDatabase

from app.models.activity_log import new_activity_log_document

logger = logging.getLogger("aix_connect.audit")


async def log_activity(
    db: AsyncIOMotorDatabase,
    *,
    action: str,
    module: str,
    status: str = "success",
    user_id: Optional[str] = None,
    user_email: str = "",
    user_name: str = "",
    detail: str = "",
    metadata: Optional[Dict[str, Any]] = None,
    ip_address: str = "",
) -> None:
    """Persist an audit log entry safely without failing the caller."""
    try:
        doc = new_activity_log_document(
            action=action,
            module=module,
            status=status,
            user_id=user_id,
            user_email=user_email,
            user_name=user_name,
            detail=detail,
            metadata=metadata,
            ip_address=ip_address,
        )
        await db["activity_logs"].insert_one(doc)
    except Exception as exc:
        logger.warning("Failed to write activity log (%s): %s", action, exc)
