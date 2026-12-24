#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo '127.0.0.1')"
echo "[*] Starting EASE Backend at http://${LAN_IP}:8000 (and http://127.0.0.1:8000)"
exec "$ROOT_DIR/backend/.venv/bin/python" -m uvicorn backend.app.main:app --host 0.0.0.0 --port 8000
