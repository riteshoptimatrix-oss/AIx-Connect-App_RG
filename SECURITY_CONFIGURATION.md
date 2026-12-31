# Security Configuration Guide — AIx Connect (BRBR)

## 1. Backend Environment Variables (`AIx_Connect/backend/.env` / `render.yaml`)

| Variable | Recommended Production Value | Purpose |
| :--- | :--- | :--- |
| `ENVIRONMENT` | `production` | Enables HSTS, disables `/docs`, `/redoc`, `/openapi.json`, forces `DEBUG=false` |
| `DEBUG` | `false` | Disables FastAPI debug tracebacks |
| `MONGODB_URL` | `mongodb+srv://<user>:<pass>@<cluster>.mongodb.net/?retryWrites=true&w=majority` | TLS-encrypted MongoDB connection |
| `MONGODB_DB_NAME` | `aix_connect` | Target MongoDB database |
| `JWT_SECRET_KEY` | 64-char hex (`openssl rand -hex 32`) | HS256 JWT signing key |
| `JWT_ALGORITHM` | `HS256` | JWT signing algorithm |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | `240` (or `1440` if long mobile sessions required) | JWT access token TTL |
| `INTEGRATION_ENCRYPTION_KEY` | Fernet key (`python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`) | Encrypts per-user LeadFinder / EasyAdServer API keys at rest |
| `CORS_ORIGINS` | `https://aix-connect-app-rg.onrender.com` | Comma-separated allowed web origins |
| `RATE_LIMIT_ENABLED` | `true` | Enables sliding-window rate limiting on `/auth/login` and `/auth/register` |
| `LOGIN_RATE_LIMIT_PER_MINUTE` | `10` | Max login attempts per minute per `(IP, email)` |
| `REGISTER_RATE_LIMIT_PER_MINUTE` | `15` | Max registrations per minute per `IP` |
| `MAX_REQUEST_BODY_BYTES` | `26214400` (25 MB) | Maximum allowed `Content-Length` |

---

## 2. Frontend Build Configuration (`AIx_Connect/frontend`)

- **Production Release Build:**
  ```bash
  flutter build apk --release --dart-define=API_BASE_URL=https://aix-connect-app-rg.onrender.com/api/v1
  ```
- **Local Development (Android Emulator):**
  For local HTTP development against `http://10.0.2.2:8000/api/v1`, use a debug-only `network_security_config.xml` rather than enabling `usesCleartextTraffic="true"` globally in `AndroidManifest.xml`.

---

## 3. HTTP Security Headers Applied

All API responses include:
- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: DENY`
- `X-XSS-Protection: 0`
- `Permissions-Policy: camera=(), microphone=(), geolocation=()`
- `Referrer-Policy: strict-origin-when-cross-origin` (`no-referrer` on `/api/v1/media/*`)
- `Content-Security-Policy: default-src 'self'; img-src 'self' data: https:; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'`
- `Cache-Control: no-store` and `Pragma: no-cache` on `/api/v1/auth/*` and `/api/v1/admin/*`
- `Strict-Transport-Security: max-age=31536000; includeSubDomains` (when `ENVIRONMENT=production`)
