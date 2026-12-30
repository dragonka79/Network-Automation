import json
import logging
import socket
import sys
import time
import psycopg
from fastapi import HTTPException
from datetime import datetime, timezone
from fastapi import FastAPI, Request
from typing import Any, Literal
from pydantic import BaseModel, Field, field_validator
from psycopg.types.json import Jsonb
from psycopg.rows import dict_row
import os
import hmac

from fastapi import Depends
from fastapi.security import APIKeyHeader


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

api_key_header = APIKeyHeader(
    name="X-API-Key",
    auto_error=False,
)


def verify_telemetry_api_key(
    api_key: str | None = Depends(api_key_header),
):
    expected_key = os.environ.get("TELEMETRY_API_KEY")

    if not expected_key:
        raise HTTPException(
            status_code=503,
            detail="Telemetry authentication unavailable",
        )

    if not api_key or not hmac.compare_digest(
        api_key,
        expected_key,
    ):
        raise HTTPException(
            status_code=401,
            detail="Invalid or missing API key",
        )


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

def classify_database_error(exc: Exception) -> str:
    if not isinstance(exc, psycopg.Error):
        return "unexpected_error"
    
    if isinstance(exc, psycopg.errors.ConnectionTimeout):
        return "connection_timeout"
    
    sqlstate = exc.sqlstate

    if sqlstate == "28P01":
        return "authentication_failed"

    if sqlstate == "08001":
        return "connection_failed"

    if sqlstate == "08006":
        return "connection_failure"

    # Connection failures may have no SQLSTATE.
    message = str(exc).lower()

    if "timeout expired" in message or "timed out" in message:
        return "connection_timeout"

    if "connection refused" in message:
        return "connection_refused"

    if "network is unreachable" in message:
        return "network_unreachable"
    if isinstance(exc, psycopg.OperationalError):
        return "connection_error"
    
    return "database_error"

@app.get("/api/db/health")
def database_health():
    start = time.perf_counter()
    error_category = None
    exception_type = None
    sqlstate = None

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

    except Exception as exc:
        error_category = classify_database_error(exc)
        exception_type = type(exc).__name__
        sqlstate = exc.sqlstate if isinstance(exc, psycopg.Error) else None

        raise HTTPException(
            status_code=503,
            detail="Database unavailable"
        ) from None

    finally:
        duration_ms = round(
            (time.perf_counter() - start) * 1000,
            2
        )

        success = error_category is None

        logger.info({
            "schema_version": "1.0",
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "level": "INFO" if success else "ERROR",
            "hostname": socket.gethostname(),
            "service": "lab-api",
            "event": "database_health_check",
            "status": "success" if success else "failed",
            "error_category": error_category,
            "exception_type": exception_type,
            "sqlstate": sqlstate,
            "duration_ms": duration_ms,
        })

class TelemetryEvent(BaseModel):
    schema_version: Literal["1.0"]
    timestamp: datetime
    source: str = Field(min_length=1, max_length=100)
    event: str = Field(min_length=1, max_length=100)
    status: str = Field(min_length=1, max_length=50)
    details: dict[str, Any] = Field(default_factory=dict)

    @field_validator("timestamp")
    @classmethod
    def validate_timestamp(cls, value: datetime) -> datetime:
        if value.tzinfo is None or value.utcoffset() is None:
            raise ValueError("Timestamp must include a timezone")
        return value.astimezone(timezone.utc)

@app.post(
    "/api/telemetry/events",
    status_code=201,
    dependencies=[Depends(verify_telemetry_api_key)],
)
def create_telemetry_event(data: TelemetryEvent):
    try:
        with psycopg.connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    INSERT INTO telemetry.events
                        (timestamp, source, event, status, details)
                    VALUES (%s, %s, %s, %s, %s)
                    RETURNING id
                    """,
                    (
                        data.timestamp,
                        data.source,
                        data.event,
                        data.status,
                        Jsonb(data.details),
                    ),
                )

                event_id = cur.fetchone()[0]

        return {
            "status": "created",
            "id": event_id,
        }
    except psycopg.Error:
        raise HTTPException(
            status_code=503,
            detail="Database unavailable",
        )

@app.get(
    "/api/telemetry/events",
    dependencies=[Depends(verify_telemetry_api_key)],
)
def get_telemetry_events(
    limit: int = 20,
):
    if not 1 <= limit <= 100:
        raise HTTPException(
            status_code=422,
            detail="Limit must be between 1 and 100",
        )

    try:
        with psycopg.connect(row_factory=dict_row) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT
                        id,
                        timestamp,
                        source,
                        event,
                        status,
                        details
                    FROM telemetry.events
                    ORDER BY id DESC
                    LIMIT %s
                    """,
                    (limit,),
                )

                events = cur.fetchall()

        return {
            "count": len(events),
            "events": events,
        }

    except psycopg.Error:
        raise HTTPException(
            status_code=503,
            detail="Database unavailable",
        )

