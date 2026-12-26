import { describe, expect, it } from "vitest";
import { constantTimeEqual, normalizedEmail, passwordHash } from "../src/security";
import { normalizePlan, safePublicUrl, repositoryName, readLimitedText } from "../src/tools";
import { createTask, maxInflightTasks } from "../src/tasks";

describe("authentication primitives", () => {
  it("normalizes email addresses", () => {
    expect(normalizedEmail("  Mustafa@Example.com ")).toBe("mustafa@example.com");
  });
  it("rejects malformed email addresses", () => {
    expect(() => normalizedEmail("not-an-email")).toThrow();
  });
  it("derives stable salted password hashes", async () => {
    const salt = "00112233445566778899aabbccddeeff";
    const first = await passwordHash("a-long-test-password", salt);
    expect(await passwordHash("a-long-test-password", salt)).toBe(first);
    expect(await passwordHash("another-password", salt)).not.toBe(first);
    expect(await passwordHash("a-long-test-password", "ffeeddccbbaa99887766554433221100")).not.toBe(first);
  });
  it("compares secret strings", () => {
    expect(constantTimeEqual("same-secret", "same-secret")).toBe(true);
    expect(constantTimeEqual("same-secret", "other-secret")).toBe(false);
  });
});
describe("task planning", () => {
  it("accepts only known roles and tools", () => {
    const plan = normalizePlan(JSON.stringify({ steps: [
      { role: "coder", instruction: "Write tests", tool: "github_repo_info", tool_input: { repository: "owner/repo" } },
      { role: "attacker", instruction: "Invalid role", tool: "unknown_tool" }
    ] }), 8);
    expect(plan).toHaveLength(2);
    expect(plan[0].role).toBe("coder");
    expect(plan[0].tool).toBe("github_repo_info");
    expect(plan[1].role).toBe("generalist");
    expect(plan[1].tool).toBe("none");
  });
  it("falls back to a generalist for malformed model output", () => {
    const plan = normalizePlan("not json", 8);
    expect(plan).toHaveLength(1);
    expect(plan[0].role).toBe("generalist");
  });
  it("enforces the maximum number of planned steps", () => {
    const plan = normalizePlan(JSON.stringify({ steps: Array.from({ length: 8 }, () => ({
      role: "writer", instruction: "Do a step", tool: "none"
    })) }), 3);
    expect(plan).toHaveLength(3);
  });
});
describe("GitHub repository boundary", () => {
  const token = "test-token";
  it("allows only an explicitly configured repository", () => {
    expect(repositoryName({
      GITHUB_TOKEN: token,
      GITHUB_ALLOWED_REPOSITORIES: "Mustafa163m/AI-AGENT-CONTROL-CENTER"
    } as never, { repository: "mustafa163m/ai-agent-control-center" })).toBe("mustafa163m/ai-agent-control-center");
  });
  it("fails closed when the allowlist is missing or empty", () => {
    expect(() => repositoryName({ GITHUB_TOKEN: token } as never,
      { repository: "owner/repo" })).toThrow(/allowlist/i);
    expect(() => repositoryName({
      GITHUB_TOKEN: token, GITHUB_ALLOWED_REPOSITORIES: " , "
    } as never, { repository: "owner/repo" })).toThrow(/allowlist/i);
  });
  it("rejects dot-segment repository names", () => {
    expect(() => repositoryName({ GITHUB_TOKEN: token, GITHUB_ALLOWED_REPOSITORIES: "../repo" } as never, { repository: "../repo" })).toThrow();
  });
  it("rejects repositories outside the configured allowlist", () => {
    expect(() => repositoryName({
      GITHUB_TOKEN: token, GITHUB_ALLOWED_REPOSITORIES: "owner/allowed"
    } as never, { repository: "owner/other" })).toThrow(/allowlist/i);
  });
});
describe("public URL safety", () => {
  it("accepts public HTTPS URLs", () => {
    expect(safePublicUrl("https://example.com/path")).toBe("https://example.com/path");
  });
  it.each([
    "file:///etc/passwd", "http://localhost/", "http://127.0.0.1/",
    "http://10.0.0.1/", "http://192.168.1.1/", "http://service.local/",
    "http://service.internal/", "http://[::1]/", "http://[::ffff:127.0.0.1]/", "http://192.0.2.1/", "http://198.51.100.10/", "http://203.0.113.10/", "http://service.local./", "http://user:pass@example.com/"
  ])("blocks unsafe URL %s", value => {
    expect(() => safePublicUrl(value)).toThrow();
  });
});
describe("bounded external responses", () => {
  it("reads a response within the configured byte limit", async () => {
    await expect(readLimitedText(new Response("small response"), 32)).resolves.toBe("small response");
  });
  it("rejects oversized external responses", async () => {
    await expect(readLimitedText(new Response("this response is too large"), 8)).rejects.toThrow(/size limit/i);
  });
});
describe("durable task admission", () => {
  it("normalizes capacity limits and atomically rejects overflow", async () => {
    expect(maxInflightTasks({ MAX_INFLIGHT_TASKS: "1" } as never)).toBe(1);
    expect(maxInflightTasks({ MAX_INFLIGHT_TASKS: "999999" } as never)).toBe(10000);
    expect(maxInflightTasks({ MAX_INFLIGHT_TASKS: "invalid" } as never)).toBe(256);

    class MemoryDatabase {
      tasks = new Map<string, Record<string, unknown>>();
      inflight = 0;
      prepare(sql: string) {
        const db = this;
        let values: unknown[] = [];
        return {
          bind(...args: unknown[]) { values = args; return this; },
          async run() {
            if (sql.includes("INSERT INTO tasks")) {
              const limit = Number(values[6]);
              if (db.inflight >= limit) return { meta: { changes: 0 }, results: [], success: true };
              const [id, title, prompt, , created, updated, maxSteps] = values;
              db.tasks.set(String(id), {
                id, title, prompt, status: "queued", created_at: created, updated_at: updated,
                max_steps: maxSteps, attempts: 0, stage: "plan", progress_index: 0,
                result: null, error: null, plan_json: null, lease_token: null, lease_expires_at: null
              });
              db.inflight++;
              return { meta: { changes: 1 }, results: [], success: true };
            }
            if (sql.includes("INSERT INTO events")) {
              return { meta: { changes: db.tasks.has(String(values[0])) ? 1 : 0 }, results: [], success: true };
            }
            return { meta: { changes: 1 }, results: [], success: true };
          },
          async first() {
            if (sql.includes("SELECT * FROM tasks WHERE id=?")) return db.tasks.get(String(values[0])) ?? null;
            return null;
          },
          async all() { return { results: [], success: true, meta: { changes: 0 } }; }
        };
      }
      async batch(statements: Array<{ run: () => Promise<{ meta: { changes: number }; results: unknown[]; success: boolean }> }>) {
        const results = [];
        for (const statement of statements) results.push(await statement.run());
        return results;
      }
    }
    const database = new MemoryDatabase();
    const env = {
      DB: database,
      TASK_QUEUE: { send: async () => undefined },
      OPENROUTER_API_KEY: "test-key",
      MAX_INFLIGHT_TASKS: "1"
    } as never;
    await createTask(env, "first task", "First", 2);
    await expect(createTask(env, "second task", "Second", 2)).rejects.toMatchObject({ status: 429 });
    expect(database.tasks.size).toBe(1);
  });
});
