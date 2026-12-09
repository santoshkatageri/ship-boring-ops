"""Minimal workload used to exercise the KubeNivarak DevOps + FinOps loop."""

import os
import time

from fastapi import FastAPI

app = FastAPI(title="sample-api")

STARTED_AT = time.time()


@app.get("/healthz")
def healthz() -> dict:
    return {"status": "ok"}


@app.get("/readyz")
def readyz() -> dict:
    return {"status": "ready"}


@app.get("/work")
def work(iterations: int = 1000) -> dict:
    bounded = max(0, min(iterations, 100_000))
    checksum = sum(i * i for i in range(bounded))
    return {"iterations": bounded, "checksum": checksum}


@app.get("/")
def root() -> dict:
    return {
        "service": "sample-api",
        "version": os.getenv("APP_VERSION", "dev"),
        "uptime_seconds": round(time.time() - STARTED_AT, 1),
    }
