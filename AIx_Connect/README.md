# AIx Connect

A full-stack application built with **Flutter**, **Python FastAPI**, and **MongoDB**, featuring a brand-driven Material 3 design system and real Argon2 + JWT authentication.

## Project Structure

```text
AIx_Connect/
├── frontend/          # Flutter application (Material 3, Provider, Secure Storage)
│   ├── lib/
│   ├── assets/
│   ├── test/
│   └── pubspec.yaml
├── backend/           # Python FastAPI application (Motor, Argon2, PyJWT)
│   ├── app/
│   ├── tests/
│   ├── requirements.txt
│   └── .env.example
└── logo/              # Original brand assets
```

## Quick Start

### 1. Backend (FastAPI + MongoDB)

Ensure MongoDB is running locally (default `mongodb://localhost:27017`), then:

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
# Edit .env and set a strong JWT_SECRET_KEY (e.g. `openssl rand -hex 32`)
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Run backend tests:

```bash
cd backend
.venv/bin/pytest -v
```

### 2. Frontend (Flutter)

```bash
cd frontend
flutter pub get
flutter run
```

To point Flutter at a custom backend URL:

```bash
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

## Authentication Flow

- **Registration**: `POST /api/v1/auth/register` — validates input, checks unique email index in MongoDB, hashes passwords with Argon2id, and returns a signed JWT.
- **Login**: `POST /api/v1/auth/login` — verifies credentials and issues a signed JWT access token.
- **Session Restore**: `GET /api/v1/auth/me` — validates Bearer JWT (including revocation check) and returns the authenticated user profile.
- **Logout**: `POST /api/v1/auth/logout` — revokes the token's `jti` in MongoDB (`revoked_tokens` with TTL auto-cleanup) and clears `FlutterSecureStorage`.
