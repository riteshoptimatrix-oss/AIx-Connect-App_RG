from typing import Any, Dict, Optional, Tuple

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from fastapi.responses import Response
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.core.config import get_settings
from app.core.rate_limit import auth_rate_limiter, get_client_ip
from app.database.mongodb import get_database
from app.models.user import ROLE_ADMIN
from app.schemas.admin import (
    AdminActivityLogsResponse,
    AdminBroadcastRequest,
    AdminBroadcastResponse,
    AdminCategoriesResponse,
    AdminCategoryCreateRequest,
    AdminCategoryItem,
    AdminCategoryUpdateRequest,
    AdminChangePasswordRequest,
    AdminConnectionsMonitorResponse,
    AdminContactsResponse,
    AdminDashboardResponse,
    AdminMediaResponse,
    AdminMessagesStatsResponse,
    AdminSystemHealthResponse,
    AdminUserCreateRequest,
    AdminUserDetailResponse,
    AdminUserLeadFinderAccessRequest,
    AdminUserListItem,
    AdminUsersListResponse,
    AdminUserStatusUpdateRequest,
    AdminUserUpdateRequest,
)
from app.schemas.auth import MessageResponse, UserResponse
from app.schemas.leadfinder import (
    AdminLeadFinderConfigResponse,
    AdminLeadFinderSyncResponse,
    AdminLeadFinderValidateRequest,
    AdminUserLeadFinderKeyUpdateRequest,
)
from app.services.admin_service import AdminService
from app.services.easyadserver_service import EasyAdServerService
from app.services.leadfinder_service import LeadFinderService

router = APIRouter(prefix="/admin", tags=["Admin"])


def require_admin(
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
) -> UserResponse:
    user, _ = session
    if user.role != ROLE_ADMIN:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Admin privileges required.",
        )
    return user


def _svc(db: AsyncIOMotorDatabase) -> AdminService:
    return AdminService(db)


@router.get("/dashboard", response_model=AdminDashboardResponse)
async def admin_dashboard(
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminDashboardResponse:
    return await _svc(db).get_dashboard()


@router.get("/users", response_model=AdminUsersListResponse)
async def admin_list_users(
    q: str = Query(default=""),
    user_type: str = Query(default=""),
    is_active: Optional[bool] = Query(default=None),
    role: str = Query(default=""),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminUsersListResponse:
    return await _svc(db).list_users(
        q=q,
        user_type=user_type,
        is_active=is_active,
        role=role,
        limit=limit,
        offset=offset,
    )


@router.get("/users/{user_id}", response_model=AdminUserDetailResponse)
async def admin_user_detail(
    user_id: str,
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminUserDetailResponse:
    return await _svc(db).get_user_detail(user_id)


@router.post("/users", response_model=AdminUserListItem, status_code=status.HTTP_201_CREATED)
async def admin_create_user(
    payload: AdminUserCreateRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminUserListItem:
    return await _svc(db).create_user(payload=payload, admin=admin)


@router.patch("/users/{user_id}", response_model=AdminUserListItem)
async def admin_update_user(
    user_id: str,
    payload: AdminUserUpdateRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminUserListItem:
    return await _svc(db).update_user(
        target_user_id=user_id,
        payload=payload,
        admin=admin,
    )


@router.delete("/users/{user_id}", response_model=MessageResponse)
async def admin_delete_user(
    user_id: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    await _svc(db).delete_user(target_user_id=user_id, admin=admin)
    return MessageResponse(message="User deleted successfully.")


@router.patch("/users/{user_id}/status", response_model=AdminUserListItem)
async def admin_update_user_status(
    user_id: str,
    payload: AdminUserStatusUpdateRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminUserListItem:
    return await _svc(db).update_user_status(
        target_user_id=user_id,
        is_active=payload.is_active,
        admin=admin,
    )


@router.patch("/users/{user_id}/leadfinder-access", response_model=AdminUserListItem)
async def admin_update_user_leadfinder_access(
    user_id: str,
    payload: AdminUserLeadFinderAccessRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminUserListItem:
    return await _svc(db).update_user_leadfinder_access(
        target_user_id=user_id,
        has_access=payload.has_access,
        admin=admin,
    )


@router.get("/logs", response_model=AdminActivityLogsResponse)
async def admin_list_logs(
    q: str = Query(default=""),
    user_id: str = Query(default=""),
    action: str = Query(default=""),
    module: str = Query(default=""),
    status_filter: str = Query(default="", alias="status"),
    limit: int = Query(default=100, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminActivityLogsResponse:
    return await _svc(db).list_logs(
        q=q,
        user_id=user_id,
        action=action,
        module=module,
        log_status=status_filter,
        limit=limit,
        offset=offset,
    )


@router.get("/logs/export")
async def admin_export_logs_csv(
    q: str = Query(default=""),
    user_id: str = Query(default=""),
    action: str = Query(default=""),
    module: str = Query(default=""),
    status_filter: str = Query(default="", alias="status"),
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> Response:
    csv_text = await _svc(db).export_logs_csv(
        q=q,
        user_id=user_id,
        action=action,
        module=module,
        log_status=status_filter,
    )
    return Response(
        content=csv_text,
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": 'attachment; filename="aix_connect_user_logs.csv"'},
    )


@router.get("/contacts", response_model=AdminContactsResponse)
async def admin_list_contacts(
    q: str = Query(default=""),
    is_scanned_card: Optional[bool] = Query(default=None),
    geocoded: Optional[bool] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminContactsResponse:
    return await _svc(db).list_contacts(
        q=q,
        is_scanned_card=is_scanned_card,
        geocoded=geocoded,
        limit=limit,
        offset=offset,
    )


@router.delete("/contacts/{contact_id}", response_model=MessageResponse)
async def admin_delete_contact(
    contact_id: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    await _svc(db).delete_contact(contact_id, admin)
    return MessageResponse(message="Contact deleted.")


@router.get("/categories", response_model=AdminCategoriesResponse)
async def admin_list_categories(
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminCategoriesResponse:
    return await _svc(db).list_categories()


@router.post(
    "/categories",
    response_model=AdminCategoryItem,
    status_code=status.HTTP_201_CREATED,
)
async def admin_create_category(
    payload: AdminCategoryCreateRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminCategoryItem:
    return await _svc(db).create_category(payload, admin)


@router.patch("/categories/{slug}", response_model=AdminCategoryItem)
async def admin_update_category(
    slug: str,
    payload: AdminCategoryUpdateRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminCategoryItem:
    return await _svc(db).update_category(slug, payload, admin)


@router.delete("/categories/{slug}", response_model=MessageResponse)
async def admin_delete_category(
    slug: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    await _svc(db).delete_category(slug, admin)
    return MessageResponse(message="Category deleted.")


@router.get("/connections", response_model=AdminConnectionsMonitorResponse)
async def admin_connections_monitor(
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminConnectionsMonitorResponse:
    return await _svc(db).get_connections_monitor()


@router.get("/media", response_model=AdminMediaResponse)
async def admin_list_media(
    q: str = Query(default=""),
    media_type: str = Query(default=""),
    visibility: str = Query(default=""),
    limit: int = Query(default=100, ge=1, le=200),
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminMediaResponse:
    return await _svc(db).list_media(
        q=q,
        media_type=media_type,
        visibility=visibility,
        limit=limit,
    )


@router.delete("/media/{media_id}", response_model=MessageResponse)
async def admin_delete_media(
    media_id: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    await _svc(db).delete_media(media_id, admin)
    return MessageResponse(message="Media file deleted.")


@router.post("/notifications/broadcast", response_model=AdminBroadcastResponse)
async def admin_broadcast_notification(
    payload: AdminBroadcastRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminBroadcastResponse:
    return await _svc(db).broadcast_notification(payload, admin)


@router.get("/messages/stats", response_model=AdminMessagesStatsResponse)
async def admin_messages_stats(
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminMessagesStatsResponse:
    return await _svc(db).get_messages_stats()


@router.get("/system/health", response_model=AdminSystemHealthResponse)
async def admin_system_health(
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminSystemHealthResponse:
    return await _svc(db).get_system_health()


@router.post("/settings/change-password", response_model=MessageResponse)
async def admin_change_password(
    request: Request,
    payload: AdminChangePasswordRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    if get_settings().RATE_LIMIT_ENABLED:
        await auth_rate_limiter.check(
            f"admin_pw:{get_client_ip(request)}:{admin.id}",
            limit=5,
            window_seconds=60,
            detail="Too many password change attempts. Please try again later.",
        )
    await _svc(db).change_password(payload, admin)
    return MessageResponse(message="Admin password updated successfully.")


@router.get(
    "/integrations/leadfinder",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_get_leadfinder_config(
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await LeadFinderService(db).get_admin_config()


@router.put(
    "/integrations/leadfinder/users/{user_id}",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_update_user_leadfinder_config(
    user_id: str,
    payload: AdminUserLeadFinderKeyUpdateRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await LeadFinderService(db).update_admin_user_config(
        user_id,
        payload,
        admin,
    )


@router.post(
    "/integrations/leadfinder/users/{user_id}/validate",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_validate_user_leadfinder_key(
    user_id: str,
    payload: AdminLeadFinderValidateRequest = AdminLeadFinderValidateRequest(),
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await LeadFinderService(db).validate_admin_user_key(
        user_id,
        admin,
        override_api_key=payload.api_key,
    )


@router.post(
    "/integrations/leadfinder/users/{user_id}/sync",
    response_model=AdminLeadFinderSyncResponse,
)
async def admin_sync_user_leadfinder(
    user_id: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderSyncResponse:
    return await LeadFinderService(db).trigger_admin_user_sync(
        user_id,
        admin,
    )


@router.delete(
    "/integrations/leadfinder/users/{user_id}",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_delete_user_leadfinder_config(
    user_id: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await LeadFinderService(db).delete_admin_user_config(
        user_id,
        admin,
    )


@router.get(
    "/integrations/easyadserver",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_get_easyadserver_config(
    _: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await EasyAdServerService(db).get_admin_config()


@router.put(
    "/integrations/easyadserver/users/{user_id}",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_update_user_easyadserver_config(
    user_id: str,
    payload: AdminUserLeadFinderKeyUpdateRequest,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await EasyAdServerService(db).update_admin_user_config(
        user_id,
        payload,
        admin,
    )


@router.post(
    "/integrations/easyadserver/users/{user_id}/validate",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_validate_user_easyadserver_key(
    user_id: str,
    payload: AdminLeadFinderValidateRequest = AdminLeadFinderValidateRequest(),
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await EasyAdServerService(db).validate_admin_user_key(
        user_id,
        admin,
        override_api_key=payload.api_key,
    )


@router.post(
    "/integrations/easyadserver/users/{user_id}/sync",
    response_model=AdminLeadFinderSyncResponse,
)
async def admin_sync_user_easyadserver(
    user_id: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderSyncResponse:
    return await EasyAdServerService(db).trigger_admin_user_sync(
        user_id,
        admin,
    )


@router.delete(
    "/integrations/easyadserver/users/{user_id}",
    response_model=AdminLeadFinderConfigResponse,
)
async def admin_delete_user_easyadserver_config(
    user_id: str,
    admin: UserResponse = Depends(require_admin),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> AdminLeadFinderConfigResponse:
    return await EasyAdServerService(db).delete_admin_user_config(
        user_id,
        admin,
    )
