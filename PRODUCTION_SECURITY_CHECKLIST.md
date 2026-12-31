# Production Security Checklist — AIx Connect (BRBR)

Use this checklist before every production deployment.

## 1. Secrets & Environment Configuration
- [ ] `ENVIRONMENT=production` and `DEBUG=false` are set in production environment variables.
- [ ] `JWT_SECRET_KEY` is a unique, cryptographically random secret (>= 32 bytes, e.g., `openssl rand -hex 32`), never committed to Git.
- [ ] `INTEGRATION_ENCRYPTION_KEY` is set to an independent Fernet/random key (separate from `JWT_SECRET_KEY`).
- [ ] `ADMIN_EMAIL` and `ADMIN_PASSWORD` are set to strong, unique credentials; rotate default bootstrap password after first login.
- [ ] `GEMINI_API_KEY` and `MONGODB_URL` are stored only in Render/hosting secret manager (never in client apps or Git).
- [ ] `CORS_ORIGINS` is restricted to exact production web origins (no `*` wildcard).

## 2. Authentication & Session Controls
- [ ] Argon2id password hashing is active (`time_cost=3, memory_cost=65536, parallelism=4`).
- [ ] Rate limiting (`RATE_LIMIT_ENABLED=true`) is enabled on `/api/v1/auth/login` and `/api/v1/auth/register`.
- [ ] `ACCESS_TOKEN_EXPIRE_MINUTES` is set appropriately for your risk profile (consider lowering from `1440` to `60`–`240` once refresh-token rotation is added).
- [ ] Password changes/resets increment `token_version` and invalidate old JWTs.
- [ ] Logout revokes token `jti` in MongoDB `revoked_tokens` (TTL-indexed).

## 3. Authorization & Data Isolation
- [ ] Every protected endpoint uses `get_current_session`; every admin endpoint uses `require_admin`.
- [ ] Ownership is verified on all `contacts`, `company_media`, `events`, `meetings`, `chat`, and `connections` operations.
- [ ] Non-public event covers require authentication and `_can_view_event`.

## 4. API & File Upload Hardening
- [ ] `SecurityHeadersMiddleware` is active (`X-Content-Type-Options`, `X-Frame-Options`, `CSP`, `Referrer-Policy`, `HSTS` in production).
- [ ] `RequestSizeLimitMiddleware` is active (`MAX_REQUEST_BODY_BYTES`).
- [ ] `/docs`, `/redoc`, and `/openapi.json` are disabled in production.
- [ ] Company media uploads block `.html`, `.svg`, `.js`, executables, and verify image magic bytes.
- [ ] CSV/XLSX exports neutralize formula injection (`=`, `+`, `-`, `@`, `\t`, `\r`).

## 5. Mobile / Frontend Security
- [ ] Release builds point to `https://` (`API_BASE_URL` or `defaultProductionApiBaseUrl`).
- [ ] `android:usesCleartextTraffic="false"` and `android:allowBackup="false"` are set in `AndroidManifest.xml`.
- [ ] JWT tokens are stored exclusively in `FlutterSecureStorage` (never `SharedPreferences`).
- [ ] No hardcoded API keys, admin passwords, or private keys exist in `AIx_Connect/frontend/lib/`.

## 6. Database & Infrastructure
- [ ] MongoDB uses TLS (`mongodb+srv://` with `certifi`) and a least-privilege database user.
- [ ] MongoDB Atlas IP Access List restricts connections to Render egress IPs / VPC.
- [ ] Automated daily MongoDB backups with encryption at rest are enabled.
- [ ] Dependency vulnerability scanning (`pip-audit`, `flutter pub outdated`) is run on CI/CD.
