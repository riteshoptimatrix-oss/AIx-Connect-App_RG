from datetime import datetime, timezone

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError

from app.models.contact import new_contact_document, serialize_contact_document
from app.schemas.scan_card import (
    ScannedContactCreate,
    ScannedContactResponse,
    ScannedContactUpdate,
)


class ScanCardService:
    """Manages persistence and retrieval of scanned business card contacts."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.contacts = db["contacts"]

    async def save_contact(
        self,
        user_id: str,
        payload: ScannedContactCreate,
    ) -> ScannedContactResponse:
        if payload.client_request_id:
            existing = await self.contacts.find_one(
                {
                    "user_id": user_id,
                    "client_request_id": payload.client_request_id,
                }
            )
            if existing is not None:
                return ScannedContactResponse(**serialize_contact_document(existing))

        doc = new_contact_document(
            user_id=user_id,
            full_name=payload.full_name,
            company=payload.company,
            designation=payload.designation,
            phone_numbers=payload.phone_numbers,
            email=payload.email,
            website=payload.website,
            address=payload.address,
            other_info=payload.other_info,
            raw_front_text=payload.raw_front_text,
            raw_back_text=payload.raw_back_text,
            client_request_id=payload.client_request_id,
        )

        try:
            result = await self.contacts.insert_one(doc)
        except DuplicateKeyError:
            if payload.client_request_id:
                existing = await self.contacts.find_one(
                    {
                        "user_id": user_id,
                        "client_request_id": payload.client_request_id,
                    }
                )
                if existing is not None:
                    return ScannedContactResponse(
                        **serialize_contact_document(existing)
                    )
            raise

        doc["_id"] = result.inserted_id
        return ScannedContactResponse(**serialize_contact_document(doc))

    async def get_contact(
        self,
        user_id: str,
        contact_id: str,
    ) -> ScannedContactResponse:
        object_id = self._parse_object_id(contact_id)
        doc = await self.contacts.find_one({"_id": object_id, "user_id": user_id})
        if doc is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Scanned contact not found.",
            )
        return ScannedContactResponse(**serialize_contact_document(doc))

    async def update_contact(
        self,
        user_id: str,
        contact_id: str,
        payload: ScannedContactUpdate,
    ) -> ScannedContactResponse:
        object_id = self._parse_object_id(contact_id)
        updated = await self.contacts.find_one_and_update(
            {"_id": object_id, "user_id": user_id},
            {
                "$set": {
                    "full_name": payload.full_name,
                    "company": payload.company.strip(),
                    "designation": payload.designation.strip(),
                    "phone_numbers": payload.phone_numbers,
                    "email": payload.email,
                    "website": payload.website.strip(),
                    "address": payload.address.strip(),
                    "other_info": payload.other_info.strip(),
                    "updated_at": datetime.now(timezone.utc),
                }
            },
            return_document=ReturnDocument.AFTER,
        )
        if updated is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Scanned contact not found.",
            )
        return ScannedContactResponse(**serialize_contact_document(updated))

    @staticmethod
    def _parse_object_id(contact_id: str) -> ObjectId:
        try:
            return ObjectId(contact_id)
        except InvalidId as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid contact ID format.",
            ) from exc
