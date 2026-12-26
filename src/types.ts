export interface D1Result<T = Record<string, unknown>> {
  success: boolean;
  results: T[];
  meta: { changes: number; duration?: number };
}
export interface D1Statement {
  bind(...values: unknown[]): D1Statement;
  run<T = Record<string, unknown>>(): Promise<D1Result<T>>;
  first<T = Record<string, unknown>>(columnName?: string): Promise<T | null>;
  all<T = Record<string, unknown>>(): Promise<D1Result<T>>;
}
export interface D1Database {
  prepare(query: string): D1Statement;
  batch<T = unknown>(statements: D1Statement[]): Promise<D1Result<T>[]>;
}
export interface QueueBinding<T> {
  send(body: T, options?: { delaySeconds?: number }): Promise<void>;
}
export interface TaskMessage { task_id: string; attempt: number }
export interface QueueMessage<T> {
  body: T;
  attempts: number;
  ack(): void;
  retry(options?: { delaySeconds?: number }): void;
}
export interface QueueBatch<T> { messages: QueueMessage<T>[]; queue: string }
export interface Env {
  DB: D1Database;
  TASK_QUEUE: QueueBinding<TaskMessage>;
  AGENT_API_KEY?: string;
  OPENROUTER_API_KEY?: string;
  OPENROUTER_BASE_URL?: string;
  AGENT_MODEL?: string;
  GITHUB_TOKEN?: string;
  GITHUB_API_URL?: string;
  GITHUB_ALLOWED_REPOSITORIES?: string;
  TAVILY_API_KEY?: string;
  MAX_CONCURRENCY?: string;
  MAX_INFLIGHT_TASKS?: string;
}
export interface TaskRow {
  id: string; title: string; prompt: string; status: string;
  result: string | null; error: string | null;
  created_at: string; updated_at: string; max_steps: number;
  attempts: number; stage: string; progress_index: number;
  plan_json: string | null; lease_token: string | null;
  lease_expires_at: string | null;
}
export interface PlanStep {
  role: string; instruction: string; tool: string; tool_input: Record<string, unknown>;
}
export interface StepRow {
  id: string; task_id: string; attempt: number; ordinal: number;
  agent_id: string; role: string; instruction: string; tool: string;
  tool_result: string | null; result: string | null; error: string | null;
  status: string; started_at: string | null; completed_at: string | null;
}
export class HttpError extends Error {
  constructor(public status: number, message: string, public headers: Record<string, string> = {}) {
    super(message);
    this.name = "HttpError";
  }
}
