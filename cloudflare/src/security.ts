import type { Env, D1Database } from "./types";
import { HttpError } from "./types";

export const encoder = new TextEncoder();
export function isoNow(): string { return new Date().toISOString(); }
export function hex(bytes: Uint8Array): string {
  return Array.from(bytes, value => value.toString(16).padStart(2, "0")).join("");
}
function fromHex(value: string): Uint8Array {
  const output = new Uint8Array(value.length / 2);
  for (let i = 0; i < output.length; i++) output[i] = Number.parseInt(value.slice(i * 2, i * 2 + 2), 16);
  return output;
}
export function randomToken(size = 32): string {
  const bytes = crypto.getRandomValues(new Uint8Array(size));
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}
export async function sha256(value: string): Promise<string> {
  return hex(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))));
}
export async function passwordHash(password: string, saltHex: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", encoder.encode(password), "PBKDF2", false, ["deriveBits"]);
  // Use an ArrayBuffer-backed view: TypeScript's newer typed-array generics
  // correctly distinguish ArrayBuffer from SharedArrayBuffer-backed views.
  const salt = new Uint8Array(new ArrayBuffer(16));
  salt.set(fromHex(saltHex));
  const derived = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 310_000, hash: "SHA-256" },
    key, 256
  );
  return hex(new Uint8Array(derived));
}
export function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return difference === 0;
}
export function fail(status: number, message: string): never { throw new HttpError(status, message); }
export function normalizedEmail(input: unknown): string {
  if (typeof input !== "string") fail(422, "Enter a valid email address.");
  const email = input.trim().toLowerCase();
  if (email.length < 5 || email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    fail(422, "Enter a valid email address.");
  }
  return email;
}
export async function readBody<T>(request: Request): Promise<T> {
  try { return await request.json() as T; }
  catch { fail(400, "Request body must be valid JSON."); }
}
export async function dbRun(db: D1Database, sql: string, ...values: unknown[]): Promise<number> {
  const statement = db.prepare(sql);
  const result = await (values.length ? statement.bind(...values) : statement).run();
  return Number(result.meta?.changes ?? 0);
}
export async function dbFirst<T>(db: D1Database, sql: string, ...values: unknown[]): Promise<T | null> {
  const statement = db.prepare(sql);
  return (values.length ? statement.bind(...values) : statement).first<T>();
}
export async function dbAll<T>(db: D1Database, sql: string, ...values: unknown[]): Promise<T[]> {
  const statement = db.prepare(sql);
  const result = await (values.length ? statement.bind(...values) : statement).all<T>();
  return result.results ?? [];
}
export interface Actor { kind: "admin" | "user"; id: string; email?: string }
export async function getActor(request: Request, env: Env): Promise<Actor> {
  const key = request.headers.get("X-Agent-Key") ?? "";
  if (env.AGENT_API_KEY && key && constantTimeEqual(env.AGENT_API_KEY, key)) {
    return { kind: "admin", id: "admin" };
  }
  if (key) {
    const tokenHash = await sha256(key);
    const user = await dbFirst<{ id: string; email: string }>(env.DB,
      "SELECT users.id, users.email FROM sessions JOIN users ON users.id=sessions.user_id WHERE sessions.token_hash=? AND sessions.expires_at>?",
      tokenHash, isoNow());
    if (user) return { kind: "user", id: user.id, email: user.email };
  }
  if (!env.AGENT_API_KEY) fail(503, "AGENT_API_KEY is not configured on the Worker.");
  fail(401, "Invalid or expired session.");
}
export async function requireActor(request: Request, env: Env): Promise<Actor> {
  return getActor(request, env);
}
export async function createSession(env: Env, user: { id: string; email: string }): Promise<Record<string, unknown>> {
  const token = randomToken(36);
  const expires = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();
  await dbRun(env.DB, "INSERT INTO sessions(token_hash,user_id,created_at,expires_at) VALUES(?,?,?,?)",
    await sha256(token), user.id, isoNow(), expires);
  return { access_token: token, token_type: "bearer", expires_at: expires, user };
}
export async function registerAccount(request: Request, env: Env): Promise<Response> {
  await requireActor(request, env);
  const body = await readBody<{ email?: unknown; password?: unknown }>(request);
  const email = normalizedEmail(body.email);
  if (typeof body.password !== "string" || body.password.length < 10 || body.password.length > 128) {
    fail(422, "Password must contain between 10 and 128 characters.");
  }
  const salt = hex(crypto.getRandomValues(new Uint8Array(16)));
  const changes = await dbRun(env.DB,
    "INSERT INTO users(id,email,password_salt,password_hash,created_at) SELECT ?,?,?,?,? WHERE NOT EXISTS (SELECT 1 FROM users)",
    crypto.randomUUID(), email, salt, await passwordHash(body.password, salt), isoNow());
  if (changes !== 1) fail(409, "This server already has its owner account.");
  const user = await dbFirst<{ id: string; email: string }>(env.DB, "SELECT id,email FROM users WHERE email=?", email);
  return new Response(JSON.stringify({ created: true, user }), { status: 201, headers: { "content-type": "application/json" } });
}
export async function loginAccount(request: Request, env: Env): Promise<Response> {
  const body = await readBody<{ email?: unknown; password?: unknown }>(request);
  const email = normalizedEmail(body.email);
  if (typeof body.password !== "string" || body.password.length > 128) fail(401, "Email or password is incorrect.");
  const ipHash = await sha256(request.headers.get("CF-Connecting-IP") ?? "unknown");
  const cutoff = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
  await dbRun(env.DB, "DELETE FROM auth_attempts WHERE attempted_at<?", cutoff);
  await dbRun(env.DB, "DELETE FROM sessions WHERE expires_at<?", isoNow());
  const windowStart = new Date(Date.now() - 15 * 60 * 1000).toISOString();
  const attempts = await dbFirst<{ count: number }>(env.DB,
    "SELECT COUNT(*) AS count FROM auth_attempts WHERE ip_hash=? AND attempted_at>=?", ipHash, windowStart);
  if (Number(attempts?.count ?? 0) >= 8) fail(429, "Too many sign-in attempts. Try again in 15 minutes.");
  const user = await dbFirst<{ id: string; email: string; password_salt: string; password_hash: string }>(
    env.DB, "SELECT * FROM users WHERE email=?", email);
  const candidate = user
    ? await passwordHash(body.password, user.password_salt)
    : await passwordHash(body.password, "00112233445566778899aabbccddeeff");
  if (!user || !constantTimeEqual(candidate, user.password_hash)) {
    await dbRun(env.DB, "INSERT INTO auth_attempts(ip_hash,attempted_at) VALUES(?,?)", ipHash, isoNow());
    fail(401, "Email or password is incorrect.");
  }
  await dbRun(env.DB, "DELETE FROM auth_attempts WHERE ip_hash=?", ipHash);
  return new Response(JSON.stringify(await createSession(env, { id: user.id, email: user.email })),
    { headers: { "content-type": "application/json" } });
}
export async function logoutAccount(request: Request, env: Env): Promise<Response> {
  const actor = await requireActor(request, env);
  if (actor.kind === "user") {
    await dbRun(env.DB, "DELETE FROM sessions WHERE token_hash=?", await sha256(request.headers.get("X-Agent-Key") ?? ""));
  }
  return new Response(JSON.stringify({ logged_out: true }), { headers: { "content-type": "application/json" } });
}
