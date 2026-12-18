# AIx Connect — FastAPI Backend

Modular asynchronous FastAPI backend with MongoDB (`motor`), Argon2id password hashing (`argon2-cffi`), and JWT authentication (`PyJWT`).

## Setup

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
```

Generate a secure `JWT_SECRET_KEY`:

```bash
openssl rand -hex 32
```

Start the API server:

```bash
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

## Endpoints

- `GET /health` — Server and MongoDB ping check
- `POST /api/v1/auth/register` — Register user and return JWT + profile
- `POST /api/v1/auth/login` — Authenticate user and return JWT + profile
- `GET /api/v1/auth/me` — Return current authenticated user (Bearer token required)
- `POST /api/v1/auth/logout` — Revoke current JWT `jti` in MongoDB

## Tests

```bash
.venv/bin/pytest -v
```
