import json
import logging
import socket
import sys
import time
import psycopg
from fastapi import HTTPException
from datetime import datetime, timezone

from fastapi import FastAPI, Request


class JsonFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        return json.dumps(record.msg, ensure_ascii=False, separators=(",", ":"))


logger = logging.getLogger("lab_api")
logger.setLevel(logging.INFO)
logger.propagate = False
if not logger.handlers:
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JsonFormatter())
    logger.addHandler(handler)

app = FastAPI(title="AI Network Lab API")


@app.middleware("http")
async def log_http_request(request: Request, call_next):
    start = time.perf_counter()
    status_code = 500
    try:
        response = await call_next(request)
        status_code = response.status_code
        return response
    finally:
        duration_ms = round((time.perf_counter() - start) * 1000, 2)
        success = status_code < 400
        logger.info({
            "schema_version": "1.0",
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "level": "INFO" if success else "ERROR",
            "hostname": socket.gethostname(),
            "service": "lab-api",
            "event": "http_request",
            "status": "success" if success else "failed",
            "client_ip": request.client.host if request.client else None,
            "method": request.method,
            "path": request.url.path,
            "http_status": status_code,
            "duration_ms": duration_ms,
        })


@app.get("/api/health")
def health():
    return {"status": "healthy"}


@app.get("/api/status")
def status():
    return {
        "status": "running",
        "hostname": socket.gethostname(),
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }
@app.get("/api/db/health")

def database_health():
    try:
        with psycopg.connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
                result = cur.fetchone()

        if result != (1,):
            raise RuntimeError("Unexpected database response")

        return {
            "status": "healthy",
            "database": "connected"
        }

    except Exception:
        raise HTTPException(
            status_code=503,
            detail="Database unavailable"
        )
