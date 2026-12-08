from datetime import datetime, timezone
from fastapi import FastAPI
import socket

app = FastAPI(title="AI Network Lab API")

@app.get("/api/health")
def health():
    return {
        "status": "healthy"
    }

@app.get("/api/status")
def status():
    return {
        "status": "running",
        "hostname": socket.gethostname(),
        "timestamp": datetime.now(timezone.utc).isoformat()
    }


