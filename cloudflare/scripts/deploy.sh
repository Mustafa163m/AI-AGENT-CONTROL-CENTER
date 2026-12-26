#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

python - <<'PY'
import json
import re
from pathlib import Path

config = json.loads(Path("wrangler.jsonc").read_text(encoding="utf-8"))
database_id = config["d1_databases"][0]["database_id"]
if database_id == "REPLACE_WITH_D1_DATABASE_ID":
    raise SystemExit(
        "D1 database ID is not configured. Create the production D1 database, "
        "then set its real ID in wrangler.jsonc before deployment."
    )
if not re.fullmatch(r"[0-9a-fA-F-]{36}", database_id):
    raise SystemExit("D1 database ID is not a valid UUID.")
if not config.get("workflows"):
    raise SystemExit("No durable Workflow binding is configured.")
PY

uv run pywrangler d1 migrations apply agent-control-center-v4 --remote
uv run pywrangler deploy
