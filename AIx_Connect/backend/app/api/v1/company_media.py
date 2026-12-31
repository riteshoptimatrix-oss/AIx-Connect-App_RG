from typing import Any, Dict, Optional, Tuple
import urllib.parse

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    Header,
    HTTPException,
    Query,
    UploadFile,
    status,
)
from fastapi.responses import StreamingResponse
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.core.upload_security import is_safe_inline_content_type
from app.database.mongodb import get_database
from app.schemas.auth import MessageResponse, UserResponse
from app.schemas.company_media import (
    CompanyMediaItem,
    CompanyMediaListResponse,
    CompanyMediaUpdateRequest,
    PersonCompanyMediaExplorerResponse,
)
from app.services.auth_service import AuthService
from app.services.company_media_service import CompanyMediaService

router = APIRouter(prefix="/media", tags=["Company Documents & Media"])


def _service(db: AsyncIOMotorDatabase) -> CompanyMediaService:
    return CompanyMediaService(db)


async def _resolve_stream_viewer(
    authorization: Optional[str] = Header(default=None),
    token: Optional[str] = Query(default=None),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> UserResponse:
    raw_token = (token or "").strip()
    if not raw_token and authorization:
        if authorization.lower().startswith("bearer "):
            raw_token = authorization[7:].strip()
    if not raw_token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required to access media.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    user, _ = await AuthService(db).verify_token_and_get_user(raw_token)
    return user


@router.post(
    "/upload",
    response_model=CompanyMediaItem,
    status_code=status.HTTP_201_CREATED,
    summary="Upload a company document, image, video, or other file to MongoDB GridFS",
)
async def upload_company_media(
    file: UploadFile = File(...),
    title: str = Form(default=""),
    description: str = Form(default=""),
    media_type: str = Form(default=""),
    visibility: str = Form(default="network"),
    contact_id: Optional[str] = Form(default=None),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> CompanyMediaItem:
    current_user, _ = session
    return await _service(db).upload_media(
        owner_user_id=current_user.id,
        file=file,
        title=title,
        description=description,
        media_type=media_type,
        visibility=visibility,
        contact_id=contact_id,
    )


@router.get(
    "/my",
    response_model=CompanyMediaListResponse,
    status_code=status.HTTP_200_OK,
    summary="List authenticated user's uploaded company documents and media",
)
async def list_my_company_media(
    media_type: Optional[str] = Query(default=None),
    contact_id: Optional[str] = Query(default=None),
    include_contact_attachments: bool = Query(default=False),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> CompanyMediaListResponse:
    current_user, _ = session
    return await _service(db).list_my_media(
        owner_user_id=current_user.id,
        media_type=media_type,
        contact_id=contact_id,
        include_contact_attachments=include_contact_attachments,
    )


@router.get(
    "/explorer",
    response_model=PersonCompanyMediaExplorerResponse,
    status_code=status.HTTP_200_OK,
    summary="Explore company info, documents, images, and videos for a selected connection or contact",
)
async def explore_person_company_media(
    owner_user_id: Optional[str] = Query(default=None),
    contact_id: Optional[str] = Query(default=None),
    media_type: Optional[str] = Query(default=None),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> PersonCompanyMediaExplorerResponse:
    current_user, _ = session
    return await _service(db).explore_person_or_company_media(
        viewer_id=current_user.id,
        owner_user_id=owner_user_id,
        contact_id=contact_id,
        media_type=media_type,
    )


@router.patch(
    "/{media_id}",
    response_model=CompanyMediaItem,
    status_code=status.HTTP_200_OK,
    summary="Update metadata or visibility for an owned company document or media item",
)
async def update_company_media(
    media_id: str,
    payload: CompanyMediaUpdateRequest,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> CompanyMediaItem:
    current_user, _ = session
    return await _service(db).update_media(
        media_id=media_id,
        current_user_id=current_user.id,
        payload=payload,
    )


@router.delete(
    "/{media_id}",
    response_model=MessageResponse,
    status_code=status.HTTP_200_OK,
    summary="Delete an uploaded company document or media item and its GridFS binary",
)
async def delete_company_media(
    media_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> MessageResponse:
    current_user, _ = session
    await _service(db).delete_media(media_id=media_id, current_user_id=current_user.id)
    return MessageResponse(message="Company media deleted.")


@router.get(
    "/{media_id}/file",
    status_code=status.HTTP_200_OK,
    summary="Stream or download an authorized company document, image, or video",
)
async def stream_company_media_file(
    media_id: str,
    viewer: UserResponse = Depends(_resolve_stream_viewer),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> StreamingResponse:
    item, chunk_iter = await _service(db).open_authorized_stream(
        media_id=media_id,
        viewer_id=viewer.id,
    )
    quoted_name = urllib.parse.quote(item.filename)
    disposition = "inline" if is_safe_inline_content_type(item.content_type) else "attachment"
    headers = {
        "Content-Disposition": f"{disposition}; filename*=UTF-8''{quoted_name}",
        "Cache-Control": "private, max-age=3600",
        "X-Content-Type-Options": "nosniff",
    }
    return StreamingResponse(
        chunk_iter,
        media_type=item.content_type or "application/octet-stream",
        headers=headers,
    )
