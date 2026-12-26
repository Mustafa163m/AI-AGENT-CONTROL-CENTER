#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

npm run typecheck
npm test

node --input-type=module <<'NODE'
import fs from "node:fs";
const required = ["AGENT_API_KEY", "OPENROUTER_API_KEY"];
for (const key of required) {
  if (!process.env[key] || !process.env[key].trim()) {
    throw new Error("Required Workers Builds secret is missing: " + key);
  }
}
const config = JSON.parse(fs.readFileSync("wrangler.jsonc", "utf8"));
if (!config.d1_databases?.[0] || config.d1_databases[0].binding !== "DB") {
  throw new Error("The production D1 binding is missing from wrangler.jsonc.");
}
if (!config.queues?.producers?.some(item => item.binding === "TASK_QUEUE")) {
  throw new Error("The TASK_QUEUE producer binding is missing.");
}
NODE

DB_NAME="agent-control-center-v4"
DB_ID="$(node --input-type=module <<'NODE'
import { execFileSync } from "node:child_process";
import fs from "node:fs";
const name = "agent-control-center-v4";
const config = JSON.parse(fs.readFileSync("wrangler.jsonc", "utf8"));
const raw = execFileSync("npx", ["wrangler", "d1", "list", "--json"], { encoding: "utf8" });
const parsed = JSON.parse(raw);
const databases = Array.isArray(parsed) ? parsed : (parsed.result ?? parsed.databases ?? []);
let database = databases.find(item => item.name === name);
let id = database?.uuid ?? database?.database_id ?? database?.id;
if (!id) {
  const output = execFileSync("npx", ["wrangler", "d1", "create", name, "--location", "eeur"], { encoding: "utf8" });
  const match = output.match(/"database_id"\s*:\s*"([^"]+)"/) ??
    output.match(/database_id\s*=\s*"([^"]+)"/) ??
    output.match(/"uuid"\s*:\s*"([^"]+)"/);
  if (!match) throw new Error("Wrangler created the D1 database but did not return a parseable database ID.");
  id = match[1];
}
if (!/^[0-9a-f-]{36}$/i.test(id)) throw new Error("Cloudflare returned an invalid D1 database UUID.");
config.d1_databases[0].database_id = id;
fs.writeFileSync("wrangler.jsonc", JSON.stringify(config, null, 2) + "\n");
process.stdout.write(id);
NODE
)"
test -n "$DB_ID"

ensure_queue() {
  local queue_name="$1"
  local existing
  existing="$(npx wrangler queues list)"
  if ! grep -Fq "$queue_name" <<< "$existing"; then
    npx wrangler queues create "$queue_name" --message-retention-period-secs 86400
  fi
}
ensure_queue "agent-control-center-v4-tasks"
ensure_queue "agent-control-center-v4-dead-letter"

npx wrangler d1 migrations apply "$DB_NAME" --remote --yes

SECRET_FILE="$(mktemp)"
trap 'rm -f "$SECRET_FILE"' EXIT
node --input-type=module - "$SECRET_FILE" <<'NODE'
import fs from "node:fs";
const file = process.argv[2];
const secrets = {};
for (const key of ["AGENT_API_KEY", "OPENROUTER_API_KEY", "GITHUB_TOKEN", "TAVILY_API_KEY"]) {
  if (process.env[key] && process.env[key].trim()) secrets[key] = process.env[key];
}
fs.writeFileSync(file, JSON.stringify(secrets), { mode: 0o600 });
NODE
if ! DEPLOY_OUTPUT="$(npx wrangler deploy 2>&1)"; then
  printf '%s\n' "$DEPLOY_OUTPUT"
  exit 1
fi
printf '%s\n' "$DEPLOY_OUTPUT"
if ! npx wrangler secret bulk "$SECRET_FILE"; then
  echo "Worker deployed, but runtime secret upload failed; health check will not be attempted." >&2
  exit 1
fi
rm -f "$SECRET_FILE"
trap - EXIT

WORKER_URL="$(printf '%s\n' "$DEPLOY_OUTPUT" | grep -Eo 'https://[A-Za-z0-9.-]+\.workers\.dev' | tail -n 1)"
if [[ -z "$WORKER_URL" ]]; then
  echo "Deployment completed but Wrangler did not report a workers.dev URL; live health could not be verified." >&2
  exit 1
fi
HEALTH_RESPONSE=""
for attempt in 1 2 3 4 5 6; do
  if HEALTH_RESPONSE="$(curl --fail --silent --show-error --max-time 20 "$WORKER_URL/api/health" 2>/dev/null)"; then
    if node -e 'const h=JSON.parse(process.argv[1]); if (h.ok && h.database === "D1" && h.configuration?.admin_key && h.configuration?.model_provider && h.configuration?.task_queue) process.exit(0); process.exit(1);' "$HEALTH_RESPONSE"; then
      echo "Live production health check passed: $WORKER_URL"
      exit 0
    fi
  fi
  echo "Waiting for Worker health check ($attempt/6)..."
  sleep 5
done
printf 'Worker health check did not pass. Last response: %s\n' "$HEALTH_RESPONSE" >&2
exit 1
