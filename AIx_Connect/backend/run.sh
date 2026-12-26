#!/usr/bin/env bash
set -euo pipefail

PORT="${PORT:-9999}"
exec uvicorn app.main:app --host 0.0.0.0 --port "$PORT"
