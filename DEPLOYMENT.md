# Agent Control Center 1.2.0 — Backend setup

The Python FastAPI backend is included in this repository. The iPhone app is a client; it does not host the backend itself. A backend process must be running and reachable before chat, tasks, agents, or dashboard data can work.

## Quick start on a computer

Requirements:
- Docker Desktop on macOS/Windows, or Docker Engine + Compose v2 on Linux.
- Python 3 for the setup helper.
- An OpenRouter API key. Keep it on the backend only.

From the repository root:

```bash
bash scripts/setup-backend.sh
```

The script:
1. Creates a private local `.env` file from `.env.example`.
2. Prompts for the OpenRouter key without echoing it.
3. Generates a strong random `AGENT_API_KEY`.
4. Starts the backend using Docker Compose.
5. Checks `/api/health` and prints a LAN URL when it can detect one.

Do not upload or share `.env`. It contains secrets.

## Connect the iPhone

Keep the iPhone and computer on the same Wi-Fi network. In the app's Settings:
- Server URL: `http://<computer-LAN-IPv4>:8787`
- Backend API Key: the value printed by `grep '^AGENT_API_KEY=' .env`

Use the computer's LAN IPv4 address, not `127.0.0.1`, `localhost`, a GitHub URL, or the phone's own address. Then tap **اختبار الاتصال بالخادم**.

If the computer firewall asks, allow incoming connections to Docker/port 8787 on the private network only. Do not expose port 8787 directly to the public internet.

## Always-on remote hosting

For access away from home, deploy the included Docker image to a trusted VPS/container host with:
- HTTPS/TLS in front of the service.
- Persistent storage mounted at `/app/data` (SQLite database).
- `HOST=0.0.0.0`, `PORT=8787`, `DATABASE_PATH=/app/data/agent_center.db`.
- A strong secret `AGENT_API_KEY` and your `OPENROUTER_API_KEY` stored as host-side environment secrets.

A ZIP or GitHub Release cannot create a cloud server or hosting account. No hosting provider is preconfigured in this release, and no server URL is fabricated. The app can only connect after you deploy the backend to a host you control.

## v3 personal account

The v3 app includes a personal account sign-in:
- The first account is created from the app's Settings screen.
- When the backend is exposed on a network, account creation must be authorized with the server's `AGENT_API_KEY` in the Backend API Key field.
- The server allows one personal owner account per database. Use the account email and password to sign in afterward.
- Passwords are stored as salted PBKDF2-HMAC-SHA256 hashes; they are never stored as plaintext.
- Sign-in sessions expire after 30 days, are stored hashed on the server, and are kept in the iOS Keychain on the phone. Login attempts are throttled.
- The email is an account identifier; this release does not send email verification or password-reset messages. Keep the password safe.
- Use HTTPS for remote hosting. The account system does not replace the required server-side `AGENT_API_KEY` protection.

## Troubleshooting

- `401`: the app's Backend API Key does not exactly match `AGENT_API_KEY`.
- `503` mentioning `OPENROUTER_API_KEY`: add the provider key to the backend environment and restart the service.
- Timeout / cannot connect: verify both devices share Wi-Fi, the LAN IP is correct, Docker is running, and port 8787 is allowed on the private network.
- To inspect logs: `docker compose logs -f agent-center`.
- To stop: `docker compose down`. Data remains in the named Docker volume.
