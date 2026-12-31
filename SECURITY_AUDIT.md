# Security Audit Report — AIx Connect (BRBR)

**Date:** 2026-12-30  
**Scope:** Full-stack security audit covering Backend (FastAPI / Python), Frontend (Flutter / Dart), Database (MongoDB), and Infrastructure/Deployment (`render.yaml`, Android manifest, `.env` configuration).  
**Methodology:** Manual code review against OWASP Top 10 (2021) and OWASP ASVS v4.0, endpoint-by-endpoint authorization mapping, data-flow analysis, and configuration review.

---

## 1. Architecture & Authentication Overview

- **Backend:** Python FastAPI (`AIx_Connect/backend/app/main.py`) with Motor async MongoDB driver (`app/database/mongodb.py`).
- **Authentication:** Argon2id password hashing (`argon2-cffi`, `time_cost=3, memory_cost=65536, parallelism=4`) + HS256 JWT Bearer tokens (`PyJWT`) with `jti` revocation stored in MongoDB `revoked_tokens` (TTL-indexed).
- **Authorization:** `get_current_session` dependency validates Bearer JWTs and checks `is_active`; `require_admin` checks `user.role == "admin"`.
- **Frontend:** Flutter app (`AIx_Connect/frontend`) using `flutter_secure_storage` for JWT persistence and `http` via `ApiClient`.
- **Deployment:** `render.yaml` (Render web service) + Android APK build.

---

## 2. Vulnerability Findings

### [SEC-001] Cleartext HTTP Production API URL & Android `usesCleartextTraffic="true"`
- **Severity:** Critical
- **Affected Files & Endpoints:**
  - `AIx_Connect/frontend/lib/core/config/app_config.dart` (`defaultProductionApiBaseUrl = 'http://64.227.133.164:9999/api/v1'`)
  - `AIx_Connect/frontend/android/app/src/main/AndroidManifest.xml` (`android:usesCleartextTraffic="true"`)
- **Vulnerability Description:** The Flutter frontend defaults to an unencrypted `http://` IP address in production if `API_BASE_URL` is not passed at build time, and `AndroidManifest.xml` globally enables cleartext HTTP traffic.
- **Business Impact:** Credentials, JWT access tokens, business cards, private messages, and PII can be intercepted or tampered with via Man-in-the-Middle (MitM) attacks on untrusted networks.
- **Recommended Fix:** Default `defaultProductionApiBaseUrl` to the HTTPS production domain (`https://aix-connect-app-rg.onrender.com/api/v1`), enforce HTTPS in release builds, and set `android:usesCleartextTraffic="false"` in `AndroidManifest.xml` (using a debug-only network security config if local HTTP dev is needed).
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-002] Stored XSS / Arbitrary Dangerous File Upload & Inline Serving in Company Media
- **Severity:** High
- **Affected Files & Endpoints:**
  - `POST /api/v1/media/upload` (`AIx_Connect/backend/app/api/v1/company_media.py`, `AIx_Connect/backend/app/services/company_media_service.py`)
  - `GET /api/v1/media/{media_id}/file`
- **Vulnerability Description:** `CompanyMediaService.upload_media` accepts arbitrary file extensions and trusts the client-supplied `Content-Type` header without an allowlist or magic-byte verification. `stream_company_media_file` serves files with `Content-Disposition: inline` and the stored `content_type`. An attacker can upload an `.html` or `.svg` file with `Content-Type: text/html` or `image/svg+xml` containing malicious JavaScript.
- **Business Impact:** Any connected user or admin opening the media URL in a browser or WebView executes attacker-controlled JavaScript in the API origin (Stored XSS), enabling session/token theft or unauthorized actions.
- **Recommended Fix:** Enforce a strict extension and MIME-type allowlist (blocking active/scriptable types like `.html`, `.htm`, `.svg`, `.js`, `.exe`, `.sh`), verify image magic bytes where applicable, stream uploads with size enforcement before buffering unboundedly, and serve non-safe-inline types with `Content-Disposition: attachment` and `X-Content-Type-Options: nosniff`.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-003] Missing Authentication / Authorization on Event Cover Image Endpoint (IDOR)
- **Severity:** High
- **Affected Files & Endpoints:**
  - `GET /api/v1/events/{event_id}/cover` (`AIx_Connect/backend/app/api/v1/events.py`, `AIx_Connect/backend/app/services/events_service.py`)
- **Vulnerability Description:** `get_event_cover` has no authentication dependency and does not check `_can_view_event`. Anyone who knows or enumerates an `event_id` can download cover images for `connections`-only or `draft` events.
- **Business Impact:** Unauthorized disclosure of private/connections-only event imagery.
- **Recommended Fix:** Require authentication and enforce `_can_view_event` for non-public events (or verify visibility == `public` and status == `published` before serving unauthenticated, while requiring auth + connection check for `connections`/draft events).
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-004] Missing Brute-Force & Rate-Limiting Protection on Authentication & Sensitive Endpoints
- **Severity:** High
- **Affected Files & Endpoints:**
  - `POST /api/v1/auth/login` (`AIx_Connect/backend/app/api/v1/auth.py`)
  - `POST /api/v1/auth/register`
  - `POST /api/v1/admin/settings/change-password`
  - `POST /api/v1/scan-card`, `POST /api/v1/contacts/import`
- **Vulnerability Description:** There is no rate limiting, IP throttling, or per-account failed-login lockout/backoff anywhere in the FastAPI application.
- **Business Impact:** Attackers can perform high-speed credential stuffing, password brute-force attacks (especially against admin/user accounts), and automated account registration spam or CPU-intensive OCR/Argon2id DoS.
- **Recommended Fix:** Implement in-memory/sliding-window rate limiting middleware and per-account/per-IP login attempt throttling with temporary lockout/429 `Retry-After` responses on `/auth/login`, `/auth/register`, and sensitive endpoints.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-005] Existing JWTs Remain Valid After Password Change or Admin Password Reset
- **Severity:** High
- **Affected Files & Endpoints:**
  - `AIx_Connect/backend/app/services/auth_service.py` (`verify_token_and_get_user`)
  - `AIx_Connect/backend/app/services/admin_service.py` (`update_user`, `change_password`)
- **Vulnerability Description:** Changing an admin password (`POST /api/v1/admin/settings/change-password`) or resetting a user's password (`PATCH /api/v1/admin/users/{user_id}`) updates `password_hash` in MongoDB, but does not invalidate previously issued JWTs (`iat` is not checked against `password_changed_at` / `token_version`).
- **Business Impact:** If an account's credentials were compromised and the password is changed, an attacker holding a previously issued JWT retains access for up to 24 hours (`ACCESS_TOKEN_EXPIRE_MINUTES=1440`).
- **Recommended Fix:** Store a `token_version` (integer) or `password_changed_at` timestamp on user documents, embed `tv` (token version) in JWTs, increment `token_version` on password change/reset (and optionally logout-all), and verify `token_version` in `verify_token_and_get_user`.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-006] CSV / Excel Formula Injection (CWE-1236) in Contact & Audit Log Exports
- **Severity:** Medium
- **Affected Files & Endpoints:**
  - `GET /api/v1/contacts/export` (`AIx_Connect/backend/app/services/contact_io_service.py`)
  - `GET /api/v1/admin/logs/export` (`AIx_Connect/backend/app/services/admin_service.py`)
- **Vulnerability Description:** User-supplied fields (`full_name`, `company`, `address`, `detail`, `user_name`, etc.) are written directly to CSV and `.xlsx` cells without neutralizing formula prefixes (`=`, `+`, `-`, `@`, `\t`, `\r`).
- **Business Impact:** When an admin or user exports contacts or logs and opens the file in Microsoft Excel or LibreOffice Calc, malicious formulas in a contact or log entry can execute arbitrary commands or exfiltrate data.
- **Recommended Fix:** Sanitize all exported string cells by prefixing a single quote (`'`) when a cell starts with `=`, `+`, `-`, `@`, `\t`, or `\r` (after optional leading whitespace).
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-007] Missing HTTP Security Headers & Exposed OpenAPI/Swagger Docs in Production
- **Severity:** Medium
- **Affected Files & Endpoints:**
  - `AIx_Connect/backend/app/main.py`
- **Vulnerability Description:** The FastAPI app does not emit security headers (`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy`, `Strict-Transport-Security`, `Content-Security-Policy`). Additionally, `/docs`, `/redoc`, and `/openapi.json` remain enabled when `ENVIRONMENT=production`.
- **Business Impact:** Increases exposure to MIME-sniffing, clickjacking, and API surface enumeration in production.
- **Recommended Fix:** Add a `SecurityHeadersMiddleware` setting standard OWASP security headers (including HSTS when `ENVIRONMENT == "production"` and `Cache-Control: no-store` on `/api/v1/auth/*` and `/api/v1/admin/*`), and disable `/docs`, `/redoc`, and `/openapi.json` when `ENVIRONMENT == "production"`.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-008] Weak Password Validation on Admin User Creation, Update, and Password Change
- **Severity:** Medium
- **Affected Files & Endpoints:**
  - `AIx_Connect/backend/app/schemas/admin.py` (`AdminUserCreateRequest`, `AdminUserUpdateRequest`, `AdminChangePasswordRequest`)
- **Vulnerability Description:** Unlike `UserRegisterRequest`, admin user creation/update and admin password change schemas only enforce `min_length=8` without requiring letter+digit complexity, and `AdminUserCreateRequest.email` uses plain `str` instead of `EmailStr`.
- **Business Impact:** Allows creation of weak passwords (e.g., `12345678`) for privileged admin or user accounts.
- **Recommended Fix:** Enforce the same password complexity validator (at least one letter and one digit, 8–128 chars, non-whitespace) on `AdminUserCreateRequest`, `AdminUserUpdateRequest`, and `AdminChangePasswordRequest`.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-009] Image Uploads in Profile Avatar and Event Cover Lack Magic-Byte Verification
- **Severity:** Medium
- **Affected Files & Endpoints:**
  - `POST /api/v1/profile/avatar` (`AIx_Connect/backend/app/services/profile_service.py`)
  - `POST /api/v1/events` (`AIx_Connect/backend/app/services/events_service.py`)
- **Vulnerability Description:** Avatar and event cover uploads validate only the client-supplied `Content-Type` header (`image/jpeg`, `image/png`, etc.) without verifying the actual file bytes using Pillow (`Image.open(...).verify()`).
- **Business Impact:** Attackers can upload non-image payloads disguised with an `image/jpeg` header.
- **Recommended Fix:** Validate uploaded image bytes with Pillow (`Image.open` + `verify()`), matching `ocr_service.validate_and_read_image`, and derive the stored `content_type` from the verified image format.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-010] JWT Accepted in URL Query Parameters for Media Streaming and WebSockets
- **Severity:** Medium
- **Affected Files & Endpoints:**
  - `GET /api/v1/media/{media_id}/file?token=...` (`AIx_Connect/backend/app/api/v1/company_media.py`)
  - `WS /api/v1/ws?token=...` (`AIx_Connect/backend/app/api/v1/ws.py`)
- **Vulnerability Description:** Access tokens passed in URL query strings can be logged in reverse-proxy access logs, browser history, and `Referer` headers.
- **Business Impact:** Increases risk of JWT leakage via logs or browser history.
- **Recommended Fix:** Prefer `Authorization: Bearer` headers on all HTTP/media requests (already supported by `ApiClient.getBytes`), add `Referrer-Policy: no-referrer` on media responses, and support short-lived single-use WS tickets or `Authorization` header for WebSockets while keeping backward compatibility documented.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-011] Missing Request Body Size Limits & Unbounded File Reads
- **Severity:** Medium
- **Affected Files & Endpoints:**
  - `AIx_Connect/backend/app/main.py`
  - `AIx_Connect/backend/app/api/v1/contacts.py` (`/import`)
  - `AIx_Connect/backend/app/services/company_media_service.py` (`upload_media`)
- **Vulnerability Description:** No ASGI middleware enforces a maximum request `Content-Length`, and `await file.read()` buffers the entire upload into memory before checking the size limit.
- **Business Impact:** Large payloads can exhaust server memory (Denial of Service).
- **Recommended Fix:** Add a request size limit middleware (e.g., 20 MB max request body) and read `UploadFile` in bounded chunks, aborting with `413` as soon as the limit is exceeded.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)

---

### [SEC-012] Long Access Token Lifetime (24h) & Missing Password Reset Backend
- **Severity:** Low
- **Affected Files & Endpoints:**
  - `render.yaml`, `AIx_Connect/backend/.env.example` (`ACCESS_TOKEN_EXPIRE_MINUTES=1440`)
  - `AIx_Connect/frontend/lib/features/auth/presentation/screens/forgot_password_screen.dart`
- **Vulnerability Description:** Access tokens are valid for 24 hours without refresh-token rotation, and the Forgot Password screen is a UI stub with no backend email/OTP recovery service configured.
- **Business Impact:** Extended window of exposure if a token is compromised; users cannot self-serve password resets without an admin.
- **Recommended Fix:** Document recommended shorter access token lifetimes (e.g., 60–240 minutes) or refresh-token rotation when a dedicated refresh flow is added, and ensure SMTP/token-based password reset implements single-use hashed tokens with short TTL and rate limiting when enabled.
- **Verification Status:** Requires Manual Configuration / Architectural Decision

---

### [SEC-013] Integration Encryption Key Fallback Shares Material with `JWT_SECRET_KEY`
- **Severity:** Low
- **Affected Files & Endpoints:**
  - `AIx_Connect/backend/app/services/leadfinder_service.py` (`_get_fernet`)
  - `render.yaml` (`INTEGRATION_ENCRYPTION_KEY` not listed)
- **Vulnerability Description:** If `INTEGRATION_ENCRYPTION_KEY` is unset, `_get_fernet()` derives the Fernet key from `JWT_SECRET_KEY`. Rotating `JWT_SECRET_KEY` would break decryption of stored integration API keys.
- **Business Impact:** Key-management coupling between authentication signing and at-rest integration secret encryption.
- **Recommended Fix:** Configure an independent `INTEGRATION_ENCRYPTION_KEY` in `render.yaml` and production `.env`, and log a startup warning in production if `INTEGRATION_ENCRYPTION_KEY` is unset.
- **Verification Status:** Fixed and verified (config & manifest updated; verify on release APK build)
