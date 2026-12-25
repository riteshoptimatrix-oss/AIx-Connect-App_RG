from typing import Any, Dict, Optional, Tuple

from fastapi import APIRouter, Depends, File, Form, UploadFile, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.api.v1.auth import get_current_session
from app.database.mongodb import get_database
from app.schemas.auth import UserResponse
from app.schemas.scan_card import (
    ScanCardExtractResponse,
    ScannedContactCreate,
    ScannedContactResponse,
    ScannedContactUpdate,
)
from app.services.card_cv_service import validate_and_prepare_card_array
from app.services.ocr_service import (
    extract_card_information,
    validate_and_read_image,
)
from app.services.scan_card_service import ScanCardService

router = APIRouter(prefix="/scan-card", tags=["Scan Card"])


def get_scan_card_service(
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> ScanCardService:
    """Dependency providing ScanCardService bound to the active database."""
    return ScanCardService(db)


@router.post(
    "",
    response_model=ScanCardExtractResponse,
    status_code=status.HTTP_200_OK,
    summary="Extract structured contact details from front and optional back card images",
)
async def scan_business_card(
    front_image: UploadFile = File(...),
    back_image: Optional[UploadFile] = File(None),
    auto_crop: bool = Form(False),
    front_already_cropped: bool = Form(False),
    back_already_cropped: bool = Form(False),
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
) -> ScanCardExtractResponse:
    _ = session
    front_bytes, front_ext = await validate_and_read_image(front_image, "front_image")
    front_array = validate_and_prepare_card_array(
        front_bytes,
        auto_crop=auto_crop,
        already_cropped=front_already_cropped,
    )

    back_array = None
    back_ext: Optional[str] = None
    if back_image is not None and (back_image.filename or "").strip():
        back_bytes, back_ext = await validate_and_read_image(back_image, "back_image")
        back_array = validate_and_prepare_card_array(
            back_bytes,
            auto_crop=auto_crop,
            already_cropped=back_already_cropped,
        )

    return await extract_card_information(
        front_bytes=front_bytes,
        front_ext=front_ext,
        back_ext=back_ext,
        front_array=front_array,
        back_array=back_array,
    )


@router.post(
    "/save",
    response_model=ScannedContactResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Save user-verified business card contact to MongoDB",
)
async def save_scanned_contact(
    payload: ScannedContactCreate,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    service: ScanCardService = Depends(get_scan_card_service),
) -> ScannedContactResponse:
    current_user, _ = session
    return await service.save_contact(user_id=current_user.id, payload=payload)


@router.get(
    "/{contact_id}",
    response_model=ScannedContactResponse,
    status_code=status.HTTP_200_OK,
    summary="Retrieve a saved scanned contact by ID",
)
async def get_scanned_contact(
    contact_id: str,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    service: ScanCardService = Depends(get_scan_card_service),
) -> ScannedContactResponse:
    current_user, _ = session
    return await service.get_contact(user_id=current_user.id, contact_id=contact_id)


@router.put(
    "/{contact_id}",
    response_model=ScannedContactResponse,
    status_code=status.HTTP_200_OK,
    summary="Update an existing saved scanned contact",
)
async def update_scanned_contact(
    contact_id: str,
    payload: ScannedContactUpdate,
    session: Tuple[UserResponse, Dict[str, Any]] = Depends(get_current_session),
    service: ScanCardService = Depends(get_scan_card_service),
) -> ScannedContactResponse:
    current_user, _ = session
    return await service.update_contact(
        user_id=current_user.id,
        contact_id=contact_id,
        payload=payload,
    )
