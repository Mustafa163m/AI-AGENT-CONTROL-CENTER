# Claude Desktop connection

This repository exposes a local MCP stdio server. Claude launches it on the same computer where Claude Desktop runs.

1. Install Python 3.11+.
2. In this repository create and activate a virtual environment, then run: pip install -e .
3. Copy .env.example to .env and set OPENROUTER_API_KEY locally. Never commit or paste keys into chats.
4. Add an MCP server entry to Claude Desktop's configuration, replacing the executable path with the absolute path on your machine:

~~~json
{
  "mcpServers": {
    "agent-control-center": {
      "command": "/ABSOLUTE/PATH/TO/REPOSITORY/.venv/bin/agent-center-mcp"
    }
  }
}
~~~

On Windows use .venv/Scripts/agent-center-mcp.exe. Ensure OPENROUTER_API_KEY is available in the process environment. MCP tools: submit_task, get_task, list_tasks, list_agent_pools, cancel_task.

This is a local process, not a hosted always-on endpoint. The computer and process must be running.
