#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is required. Install Docker Desktop (macOS/Windows) or Docker Engine (Linux), then run this script again."
  exit 1
fi
if ! docker compose version >/dev/null 2>&1; then
  echo "Docker Compose v2 is required."
  exit 1
fi
if [[ ! -f .env ]]; then
  cp .env.example .env
fi

python3 - <<'PY'
from pathlib import Path
from getpass import getpass
import secrets

path = Path(".env")
lines = path.read_text().splitlines()
values = {}
for line in lines:
    if "=" in line and not line.lstrip().startswith("#"):
        key, value = line.split("=", 1)
        values[key] = value

api_key = getpass("Paste your OpenRouter API key (input hidden): ").strip()
if not api_key:
    raise SystemExit("OPENROUTER_API_KEY is required; no configuration was changed.")
values["OPENROUTER_API_KEY"] = api_key
if not values.get("AGENT_API_KEY"):
    values["AGENT_API_KEY"] = secrets.token_urlsafe(36)
values["HOST"] = "0.0.0.0"
values["PORT"] = "8787"
values["DATABASE_PATH"] = "/app/data/agent_center.db"

updated = []
seen = set()
for line in lines:
    if "=" in line and not line.lstrip().startswith("#"):
        key = line.split("=", 1)[0]
        if key in values:
            updated.append(f"{key}={values[key]}")
            seen.add(key)
        else:
            updated.append(line)
    else:
        updated.append(line)
for key, value in values.items():
    if key not in seen:
        updated.append(f"{key}={value}")
path.write_text("\n".join(updated) + "\n")
print("Created .env with a generated AGENT_API_KEY. Keep this file private.")
PY

docker compose up --build -d
echo
echo "Backend health check:"
docker compose exec -T agent-center python -c "import urllib.request; print(urllib.request.urlopen('http://127.0.0.1:8787/api/health', timeout=10).read().decode())"
echo
echo "Backend is running on port 8787."
if command -v ipconfig >/dev/null 2>&1; then
  LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || true)"
elif command -v hostname >/dev/null 2>&1; then
  LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
else
  LAN_IP=""
fi
if [[ -n "$LAN_IP" ]]; then
  echo "On the same Wi-Fi, enter this Server URL in the iPhone app: http://${LAN_IP}:8787"
else
  echo "Find this computer's LAN IPv4 address and use http://<LAN-IP>:8787 in the iPhone app."
fi
echo "To read the backend key, run: grep '^AGENT_API_KEY=' .env"
echo "Do not share .env or commit it to Git."
