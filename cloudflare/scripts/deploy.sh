#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "\${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

npm run typecheck
npm test

node --input-type=module <<'NODE'
import fs from "node:fs";
const config = JSON.parse(fs.readFileSync("wrangler.jsonc", "utf8"));
const databaseId = config.d1_databases?.[0]?.database_id;
if (!databaseId || databaseId === "REPLACE_WITH_D1_DATABASE_ID") {
  throw new Error("Set the real D1 database ID in wrangler.jsonc before deploying.");
}
if (!/^[0-9a-f-]{36}$/i.test(databaseId)) {
  throw new Error("The D1 database ID must be a UUID.");
}
if (!config.queues?.producers?.some(item => item.binding === "TASK_QUEUE")) {
  throw new Error("The TASK_QUEUE producer binding is missing.");
}
for (const key of ["AGENT_API_KEY", "OPENROUTER_API_KEY"]) {
  if (!process.env[key] || !process.env[key].trim()) {
    throw new Error("Required Workers Builds secret is missing: " + key);
  }
}
NODE

QUEUE_NAME="agent-control-center-v4-tasks"
if ! npx wrangler queues list 2>/dev/null | grep -Fq "$QUEUE_NAME"; then
  npx wrangler queues create "$QUEUE_NAME"
fi

npx wrangler d1 migrations apply agent-control-center-v4 --remote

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
npx wrangler secret bulk "$SECRET_FILE"
rm -f "$SECRET_FILE"
trap - EXIT

npx wrangler deploy
