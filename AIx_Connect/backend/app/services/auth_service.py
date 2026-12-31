from datetime import datetime, timezone
from typing import Any, Dict, Tuple

import jwt
from bson import ObjectId
from bson.errors import InvalidId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo.errors import DuplicateKeyError

from app.core.config import get_settings
from app.core.security import (
    create_access_token,
    decode_access_token,
    hash_password,
    needs_rehash,
    verify_password,
)
from app.models.user import (
    generate_username_candidate,
    new_user_document,
    normalize_username,
    serialize_user_document,
)
from app.schemas.auth import (
    AuthTokenResponse,
    UserLoginRequest,
    UserRegisterRequest,
    UserResponse,
)
from app.services.activity_log_service import log_activity


class AuthService:
    """Business logic for user registration, login, session validation, and logout."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.revoked_tokens = db["revoked_tokens"]

    async def register_user(self, payload: UserRegisterRequest) -> AuthTokenResponse:
        existing = await self.users.find_one({"email": payload.email})
        if existing is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="An account with this email already exists.",
            )

        requested_username = normalize_username(payload.username)
        if payload.username.strip():
            if len(requested_username) < 3:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail="Username must be at least 3 alphanumeric characters.",
                )
            dup_user = await self.users.find_one({"username": requested_username})
            if dup_user is not None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="This username is already taken.",
                )
            unique_username = requested_username
        else:
            unique_username = await self._allocate_unique_username(
                generate_username_candidate(payload.full_name, payload.email)
            )

        password_hash = hash_password(payload.password)
        user_doc = new_user_document(
            full_name=payload.full_name,
            email=payload.email,
            password_hash=password_hash,
            username=unique_username,
            headline=payload.headline,
            company=payload.company,
        )

        try:
            result = await self.users.insert_one(user_doc)
        except DuplicateKeyError as exc:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="An account with this email already exists.",
            ) from exc

        user_doc["_id"] = result.inserted_id
        user_data = serialize_user_document(user_doc)
        await log_activity(
            self.db,
            action="REGISTER",
            module="auth",
            status="success",
            user_id=user_data["id"],
            user_email=user_data["email"],
            user_name=user_data["full_name"],
            detail="New user account registered.",
        )
        return self._build_token_response(user_data, token_version=0)

    async def authenticate_user(self, payload: UserLoginRequest) -> AuthTokenResponse:
        user_doc = await self.users.find_one({"email": payload.email})
        if user_doc is None or not verify_password(
            payload.password, user_doc.get("password_hash", "")
        ):
            await log_activity(
                self.db,
                action="LOGIN_FAILED",
                module="auth",
                status="failed",
                user_id=str(user_doc["_id"]) if user_doc else None,
                user_email=payload.email,
                user_name=str(user_doc.get("full_name") or "") if user_doc else "",
                detail="Invalid email or password attempt.",
            )
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid email or password.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        if not user_doc.get("is_active", True):
            await log_activity(
                self.db,
                action="LOGIN_BLOCKED",
                module="auth",
                status="failed",
                user_id=str(user_doc["_id"]),
                user_email=str(user_doc.get("email") or ""),
                user_name=str(user_doc.get("full_name") or ""),
                detail="Blocked/deactivated user attempted login.",
            )
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="This account has been deactivated.",
            )

        if needs_rehash(user_doc["password_hash"]):
            await self.users.update_one(
                {"_id": user_doc["_id"]},
                {
                    "$set": {
                        "password_hash": hash_password(payload.password),
                        "updated_at": datetime.now(timezone.utc),
                    }
                },
            )

        user_data = serialize_user_document(user_doc)
        await log_activity(
            self.db,
            action="LOGIN_SUCCESS",
            module="auth",
            status="success",
            user_id=user_data["id"],
            user_email=user_data["email"],
            user_name=user_data["full_name"],
            detail=f"Signed in ({user_data.get('role', 'user')}).",
        )
        return self._build_token_response(
            user_data,
            token_version=int(user_doc.get("token_version", 0)),
        )

    async def verify_token_and_get_user(
        self, token: str
    ) -> Tuple[UserResponse, Dict[str, Any]]:
        credentials_exc = HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Could not validate credentials.",
            headers={"WWW-Authenticate": "Bearer"},
        )

        try:
            payload = decode_access_token(token)
        except jwt.ExpiredSignatureError as exc:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Session has expired. Please sign in again.",
                headers={"WWW-Authenticate": "Bearer"},
            ) from exc
        except jwt.InvalidTokenError as exc:
            raise credentials_exc from exc

        jti = payload.get("jti")
        sub = payload.get("sub")
        if not jti or not sub:
            raise credentials_exc

        revoked = await self.revoked_tokens.find_one({"jti": jti}, {"_id": 1})
        if revoked is not None:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Token has been revoked. Please sign in again.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        try:
            object_id = ObjectId(sub)
        except InvalidId as exc:
            raise credentials_exc from exc

        user_doc = await self.users.find_one({"_id": object_id})
        if user_doc is None:
            raise credentials_exc

        if not user_doc.get("is_active", True):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="This account has been deactivated.",
            )

        if int(payload.get("tv", 0)) != int(user_doc.get("token_version", 0)):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Session has been invalidated. Please sign in again.",
                headers={"WWW-Authenticate": "Bearer"},
            )

        user_data = serialize_user_document(user_doc)
        return UserResponse(**user_data), payload

    async def logout_token(self, token_payload: Dict[str, Any]) -> None:
        jti = token_payload["jti"]
        exp_ts = token_payload["exp"]
        expires_at = datetime.fromtimestamp(exp_ts, tz=timezone.utc)
        await self.revoked_tokens.update_one(
            {"jti": jti},
            {
                "$setOnInsert": {
                    "jti": jti,
                    "expires_at": expires_at,
                    "revoked_at": datetime.now(timezone.utc),
                }
            },
            upsert=True,
        )
        sub = token_payload.get("sub")
        if sub:
            await log_activity(
                self.db,
                action="LOGOUT",
                module="auth",
                status="success",
                user_id=str(sub),
                detail="User signed out.",
            )

    async def _allocate_unique_username(self, base: str) -> str:
        clean_base = normalize_username(base) or "user"
        candidate = clean_base
        suffix = 1
        while await self.users.find_one({"username": candidate}, {"_id": 1}) is not None:
            suffix += 1
            candidate = f"{clean_base[:28]}_{suffix}"
        return candidate

    @staticmethod
    def _build_token_response(
        user_data: Dict[str, Any],
        *,
        token_version: int = 0,
    ) -> AuthTokenResponse:
        settings = get_settings()
        token, _, _ = create_access_token(
            subject=user_data["id"],
            token_version=token_version,
        )
        return AuthTokenResponse(
            access_token=token,
            token_type="bearer",
            expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
            user=UserResponse(**user_data),
        )
