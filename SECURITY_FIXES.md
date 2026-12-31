# Security Fixes Log — AIx Connect (BRBR)

**Date:** 2026-12-30  
**Scope:** Summary of all security remediations implemented across Backend, Frontend, Database, and Deployment configuration.

---

## 1. Authentication & Session Hardening

1. **Sliding-Window Rate Limiting (`SEC-004`)**
   - **Files:** `AIx_Connect/backend/app/core/rate_limit.py`, `AIx_Connect/backend/app/api/v1/auth.py`, `AIx_Connect/backend/app/core/config.py`
   - **Change:** Added `SlidingWindowRateLimiter` (`auth_rate_limiter`) enforced on `POST /api/v1/auth/login` (per `(IP, email)` and per `IP`) and `POST /api/v1/auth/register` (per `IP`). Exceeding limits returns `429 Too Many Requests` with a `Retry-After` header.
   - **Status:** Fixed and verified.

2. **JWT `token_version` Invalidation on Password Change/Reset (`SEC-005`)**
   - **Files:** `AIx_Connect/backend/app/core/security.py`, `AIx_Connect/backend/app/models/user.py`, `AIx_Connect/backend/app/services/auth_service.py`, `AIx_Connect/backend/app/services/admin_service.py`
   - **Change:** Embedded `tv` (`token_version`) in JWT access tokens, added `token_version: 0` to new user documents, verified `tv` in `AuthService.verify_token_and_get_user`, and atomically incremented `token_version` (`$inc: {"token_version": 1}`) whenever an admin changes their password or updates a user's password.
   - **Status:** Fixed and verified.

3. **Admin Password Complexity Enforcement (`SEC-008`)**
   - **Files:** `AIx_Connect/backend/app/schemas/admin.py`
   - **Change:** Added `_check_password_complexity` validator (at least one letter and one digit, 8–128 chars) to `AdminUserCreateRequest`, `AdminUserUpdateRequest`, and `AdminChangePasswordRequest`.
   - **Status:** Fixed and verified.

---

## 2. Authorization & IDOR Prevention

4. **Event Cover Image Access Control (`SEC-003`)**
   - **Files:** `AIx_Connect/backend/app/api/v1/events.py`, `AIx_Connect/backend/app/services/events_service.py`
   - **Change:** Updated `GET /api/v1/events/{event_id}/cover` to resolve the optional Bearer viewer and enforce `_can_view_event` for all non-public or unpublished events (`401` if unauthenticated, `403` if not owner/connected).
   - **Status:** Fixed and verified.

---

## 3. API, File Upload & Injection Hardening

5. **Company Media Upload Allowlist, Safe Serving & Bounded Reads (`SEC-002`, `SEC-011`)**
   - **Files:** `AIx_Connect/backend/app/core/upload_security.py`, `AIx_Connect/backend/app/services/company_media_service.py`, `AIx_Connect/backend/app/api/v1/company_media.py`
   - **Change:** Added `read_upload_with_limit` (chunked read aborting on size overflow), `validate_company_media_upload` (blocks `.html`, `.htm`, `.svg`, `.js`, `.exe`, `.sh`, `.php`, `.apk`, etc. and validates image magic bytes via Pillow), and `is_safe_inline_content_type` so only safe raster images, PDF, and MP4/WebM are served `inline` while other files force `Content-Disposition: attachment` with `X-Content-Type-Options: nosniff` and `Referrer-Policy: no-referrer`.
   - **Status:** Fixed and verified.

6. **Image Magic-Byte Verification for Avatars & Event Covers (`SEC-009`)**
   - **Files:** `AIx_Connect/backend/app/services/profile_service.py`, `AIx_Connect/backend/app/services/events_service.py`, `AIx_Connect/backend/app/api/v1/contacts.py`
   - **Change:** Replaced raw `file.read()` and header-only checks with `read_upload_with_limit` and `validate_image_bytes` (Pillow `Image.open` + `verify()`).
   - **Status:** Fixed and verified.

7. **CSV / Excel Formula Injection Neutralization (`SEC-006`)**
   - **Files:** `AIx_Connect/backend/app/core/upload_security.py`, `AIx_Connect/backend/app/services/contact_io_service.py`, `AIx_Connect/backend/app/services/admin_service.py`
   - **Change:** Added `sanitize_spreadsheet_cell` to prefix `'` on cells starting with `=`, `+`, `-`, `@`, `\t`, or `\r` in both contact exports (CSV/XLSX) and admin audit log CSV exports.
   - **Status:** Fixed and verified.

8. **HTTP Security Headers, Request Size Limit & Production Docs Disable (`SEC-007`, `SEC-011`)**
   - **Files:** `AIx_Connect/backend/app/core/security_middleware.py`, `AIx_Connect/backend/app/main.py`
   - **Change:** Added `SecurityHeadersMiddleware` (`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `X-XSS-Protection: 0`, `Referrer-Policy`, `Permissions-Policy`, `Content-Security-Policy`, `Cache-Control: no-store` on `/auth/` and `/admin/`, and `Strict-Transport-Security` in production), `RequestSizeLimitMiddleware` (25 MB default), and disabled `/docs`, `/redoc`, and `/openapi.json` when `ENVIRONMENT=production`.
   - **Status:** Fixed and verified.

9. **Shared Lead HTML `map_url` Scheme Guard**
   - **Files:** `AIx_Connect/backend/app/api/v1/shared_leads.py`
   - **Change:** Added explicit `http://` / `https://` scheme check before rendering `map_url` into `<a href="...">` in `render_shared_lead_html`.
   - **Status:** Fixed and verified.

---

## 4. Frontend, Database & Deployment Hardening

10. **HTTPS Default URL & Android Cleartext/Backup Hardening (`SEC-001`)**
    - **Files:** `AIx_Connect/frontend/lib/core/config/app_config.dart`, `AIx_Connect/frontend/android/app/src/main/AndroidManifest.xml`
    - **Change:** Updated `defaultProductionApiBaseUrl` to `https://aix-connect-app-rg.onrender.com/api/v1`, set `android:usesCleartextTraffic="false"`, and set `android:allowBackup="false"`.
    - **Status:** Fixed (Android build/runtime verification on device recommended before store release).

11. **Deployment & MongoDB Connection Hardening (`SEC-013`)**
    - **Files:** `render.yaml`, `AIx_Connect/backend/app/database/mongodb.py`, `AIx_Connect/backend/app/main.py`
    - **Change:** Added `INTEGRATION_ENCRYPTION_KEY` (`generateValue: true`) and `CORS_ORIGINS` to `render.yaml`, added startup warning if `INTEGRATION_ENCRYPTION_KEY` is unset in production, and configured MongoDB connection pooling (`maxPoolSize=50`, `minPoolSize=5`).
    - **Status:** Fixed; requires setting `CORS_ORIGINS` and `MONGODB_URL` in Render dashboard.
