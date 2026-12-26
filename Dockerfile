FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 HOST=0.0.0.0
WORKDIR /app
COPY pyproject.toml README.md ./
COPY agent ./agent
RUN pip install --no-cache-dir .
RUN useradd --create-home --uid 10001 agent && mkdir -p /app/data && chown -R agent:agent /app
USER agent
EXPOSE 8787
CMD ["sh","-c","exec uvicorn agent.api:app --host 0.0.0.0 --port ${PORT:-8787}"]
