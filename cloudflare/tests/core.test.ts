import { describe, expect, it } from "vitest";
import { constantTimeEqual, normalizedEmail, passwordHash } from "../src/security";
import { normalizePlan, safePublicUrl } from "../src/tools";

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
describe("public URL safety", () => {
  it("accepts public HTTPS URLs", () => {
    expect(safePublicUrl("https://example.com/path")).toBe("https://example.com/path");
  });
  it.each([
    "file:///etc/passwd", "http://localhost/", "http://127.0.0.1/",
    "http://10.0.0.1/", "http://192.168.1.1/", "http://service.local/",
    "http://service.internal/", "http://user:pass@example.com/"
  ])("blocks unsafe URL %s", value => {
    expect(() => safePublicUrl(value)).toThrow();
  });
});
