from dataclasses import dataclass
import os
from dotenv import load_dotenv

load_dotenv()


def flag(k, default=False):
    return os.getenv(k, str(default)).lower() in {"1", "true", "yes", "on"}


@dataclass(frozen=True)
class Settings:
    api_key: str = os.getenv("OPENROUTER_API_KEY", "")
    base_url: str = os.getenv("OPENROUTER_BASE_URL", "https://openrouter.ai/api/v1").rstrip("/")
    model: str = os.getenv("AGENT_MODEL", "openrouter/auto")
    fallbacks: tuple = tuple(x.strip() for x in os.getenv("AGENT_FALLBACK_MODELS", "").split(",") if x.strip())
    auth: str = os.getenv("AGENT_API_KEY", "")
    github_token: str = os.getenv("GITHUB_TOKEN", "")
    github_allowed_repositories: tuple = tuple(
        repo.strip().lower()
        for repo in os.getenv("GITHUB_ALLOWED_REPOSITORIES", "").split(",")
        if repo.strip()
    )
    github_api_url: str = os.getenv("GITHUB_API_URL", "https://api.github.com").rstrip("/")
    database: str = os.getenv("DATABASE_PATH", "./data/agent_center.db")
    host: str = os.getenv("HOST", "127.0.0.1")
    port: int = int(os.getenv("PORT", "8787"))
    concurrency: int = max(1, min(64, int(os.getenv("MAX_CONCURRENCY", "8"))))
    max_inflight_tasks: int = max(1, min(10000, int(os.getenv("MAX_INFLIGHT_TASKS", "256"))))
    pool_size: int = max(1, min(5000, int(os.getenv("AGENT_POOL_SIZE", "5000"))))
    max_steps: int = max(1, min(20, int(os.getenv("MAX_STEPS_PER_TASK", "12"))))
    max_output: int = max(1000, int(os.getenv("MAX_TOOL_OUTPUT_CHARS", "12000")))
    timeout: float = max(10, float(os.getenv("REQUEST_TIMEOUT_SECONDS", "90")))
    web_enabled: bool = flag("ENABLE_WEB_SEARCH")
    tavily_key: str = os.getenv("TAVILY_API_KEY", "")


settings = Settings()
