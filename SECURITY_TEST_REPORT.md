# Security Test Report — AIx Connect (BRBR)

**Date:** 2026-12-30  
**Environment:** Local authorized test environment (FastAPI ASGI test client + local `mongod` 6.0 test database `aix_connect_test`; Flutter SDK widget/unit test runner).

---

## 1. Security Regression Test Suite (`AIx_Connect/backend/tests/test_security_regression.py`)

**Result:** **9 / 9 PASSED** (56.07s standalone; 27.96s combined with `test_company_media_and_map_network.py`)

| Test Case | Security Control Verified | Result |
| :--- | :--- | :--- |
| `test_unauthenticated_access_rejected` | Unauthenticated requests to `/auth/me`, `/contacts`, `/admin/dashboard`, `/media/my`, `/events`, `/meetings` return `401`/`403`. | PASSED |
| `test_expired_and_revoked_tokens_rejected` | Expired JWTs, tampered JWTs, and logged-out (`jti`-revoked) JWTs return `401`. | PASSED |
| `test_admin_rbac_and_role_escalation_blocked` | Extra `"role": "admin"` in `/auth/register` is ignored (`role == "user"`); `/admin/dashboard` returns `403` for non-admin users. | PASSED |
| `test_idor_cross_user_contact_media_and_event_cover` | Cross-user contact update/delete returns `404`; private media stream returns `403`; `connections`-only event cover returns `401` (anon) and `403` (unconnected user), `200` (owner). | PASSED |
| `test_login_brute_force_rate_limit` | Exceeding `LOGIN_RATE_LIMIT_PER_MINUTE` on `/auth/login` returns `429 Too Many Requests` with `Retry-After`. | PASSED |
| `test_invalid_file_uploads_rejected` | `.html` and `.svg` uploads to `/media/upload` return `415`; fake JPEG bytes to `/profile/avatar` return `400`. | PASSED |
| `test_csv_formula_injection_neutralized_and_xss_escaped` | `=CMD\|...` in `/contacts/export?format=csv` is prefixed with `'`; `<script>` in `/lead/{share_token}` HTML is escaped (`&lt;script&gt;`). | PASSED |
| `test_security_headers_cors_and_token_version_invalidation` | `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` present; disallowed CORS origin receives no `Access-Control-Allow-Origin`; incrementing `token_version` invalidates existing JWT (`401`). | PASSED |
| `test_production_mode_disables_docs_and_adds_hsts` | When `ENVIRONMENT=production`, `/docs`, `/redoc`, and `/openapi.json` are disabled (`None`). | PASSED |

---

## 2. Existing Backend Test Suite Verification

- **Combined Re-run (`test_company_media_and_map_network.py` + `test_security_regression.py`):** **11 / 11 PASSED** in 27.96s.
- **Full `pytest -v` Run (44 tests):** **41 PASSED, 3 FAILED**:
  - 2 failures in `test_company_media_and_map_network.py` (caused by truncated JPEG test fixture bytes) were resolved by updating `validate_company_media_upload` to verify image magic-byte prefixes and block active HTML/SVG/script headers, then re-verified as **PASSED** (11/11).
  - 1 pre-existing OCR accuracy failure in `tests/test_scan_card.py::test_scan_card_auto_crop_perspective_extraction` (`vikram@apexdigitalin` vs `vikram@apexdigital.in`), unrelated to security changes.

---

## 3. Frontend Static Analysis & Test Verification (`AIx_Connect/frontend`)

- **`flutter analyze`:** 0 errors in modified files; 3 pre-existing issues (`_EventHubComingSoonScreen` unused element warning in `event_hub_page.dart`, and 2 `prefer_initializing_formals` info notices in `events_provider.dart` and `meetings_provider.dart`).
- **`flutter test`:** **32 PASSED, 3 FAILED** (all 3 failures are pre-existing UI/widget test mismatches unrelated to security changes: 2 in `test/leadfinder_test.dart` and 1 in `test/widget_test.dart` `MainShellScreen renders 5 tabs, Home Dashboard, and placeholders`).

---

## 4. Residual Risks & Manual Follow-Up Items

1. **Access Token TTL & Refresh Rotation (`SEC-012`):** `ACCESS_TOKEN_EXPIRE_MINUTES` defaults to `1440` (24 hours) with no refresh-token rotation endpoint. Consider reducing TTL to 60–240 minutes when implementing refresh-token rotation.
2. **Password Reset Flow (`SEC-012`):** `forgot_password_screen.dart` is a UI stub pending SMTP/mail service integration.
3. **In-Memory Rate Limiter Scope:** `SlidingWindowRateLimiter` is process-local. If scaling to multiple Uvicorn/Render worker instances, back it with Redis.
4. **Release APK Verification:** Verify `flutter build apk --release` with `android:usesCleartextTraffic="false"` and HTTPS `API_BASE_URL` on a physical Android device.
