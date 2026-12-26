import type { Env } from "./types";

export async function openRouter(env: Env, messages: Array<{ role: string; content: string }>): Promise<string> {
  if (!env.OPENROUTER_API_KEY) throw new Error("OPENROUTER_API_KEY is not configured.");
  const base = (env.OPENROUTER_BASE_URL || "https://openrouter.ai/api/v1").replace(/\/+$/, "");
  const response = await fetch(base + "/chat/completions", {
    method: "POST",
    headers: {
      authorization: "Bearer " + env.OPENROUTER_API_KEY,
      "content-type": "application/json",
      "X-Title": "Agent Control Center"
    },
    body: JSON.stringify({ model: env.AGENT_MODEL || "openrouter/auto", messages, temperature: 0.2 }),
    signal: AbortSignal.timeout(90_000)
  });
  if (!response.ok) {
    const detail = (await response.text()).slice(0, 500);
    throw new Error("AI provider returned HTTP " + response.status + ": " + detail);
  }
  const data = await response.json() as { choices?: Array<{ message?: { content?: string } }> };
  return data.choices?.[0]?.message?.content ?? "";
}
export function extractJsonObject(value: string): Record<string, unknown> {
  const start = value.indexOf("{");
  const end = value.lastIndexOf("}");
  if (start < 0 || end <= start) return {};
  try {
    const parsed = JSON.parse(value.slice(start, end + 1));
    return parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? parsed as Record<string, unknown> : {};
  } catch { return {}; }
}
