# DEAD AIR: 03:17 - lobby / matchmaking backend
FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN groupadd --system --gid 10001 deadair \
 && useradd --system --uid 10001 --gid deadair --home-dir /app --shell /usr/sbin/nologin deadair

WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt

COPY app ./app
RUN mkdir -p /app/logs /app/data && chown -R deadair:deadair /app

USER deadair
EXPOSE 8317

HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8317/health', timeout=2).status == 200 else 1)"]

# Exactly one worker: port pool, child processes, rate limiter and session lock are in-memory.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8317", "--workers", "1"]
