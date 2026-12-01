"""Request correlation, JSON access logs, and Prometheus HTTP metrics."""

from __future__ import annotations

import json
import logging
import re
import time
from contextvars import ContextVar
from datetime import datetime, timezone
from uuid import uuid4

from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Histogram,
    REGISTRY,
    generate_latest,
)
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import Response

_CORRELATION_ID: ContextVar[str] = ContextVar("erp_correlation_id", default="-")
_VALID_CORRELATION_ID = re.compile(r"^[A-Za-z0-9._:-]{1,128}$")

HTTP_REQUESTS = Counter(
    "erp_http_requests",
    "Total HTTP requests handled by the ERP API.",
    ("method", "route", "status_code"),
)
HTTP_REQUEST_DURATION = Histogram(
    "erp_http_request_duration_seconds",
    "HTTP request duration in seconds.",
    ("method", "route"),
)


class _JsonFormatter(logging.Formatter):
    """Emit one structured JSON object per application access-log event."""

    def format(self, record: logging.LogRecord) -> str:
        payload: dict[str, object] = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "level": record.levelname.lower(),
            "logger": record.name,
            "message": record.getMessage(),
            "correlation_id": _CORRELATION_ID.get(),
        }
        event_data = getattr(record, "event_data", None)
        if isinstance(event_data, dict):
            payload.update(event_data)
        if record.exc_info:
            payload["exception"] = self.formatException(record.exc_info)
        return json.dumps(payload, default=str, separators=(",", ":"))


def configure_observability_logging() -> None:
    """Configure the ERP access logger without replacing host/Uvicorn handlers."""
    logger = logging.getLogger("erp.access")
    logger.setLevel(logging.INFO)
    logger.propagate = False
    if not any(
        getattr(handler, "_erp_json_handler", False) for handler in logger.handlers
    ):
        handler = logging.StreamHandler()
        handler.setFormatter(_JsonFormatter())
        handler._erp_json_handler = True  # type: ignore[attr-defined]
        logger.addHandler(handler)


class ObservabilityMiddleware(BaseHTTPMiddleware):
    """Attach a validated request ID and record low-cardinality HTTP metrics."""

    async def dispatch(self, request: Request, call_next) -> Response:
        supplied_id = request.headers.get("x-request-id", "")
        correlation_id = (
            supplied_id
            if _VALID_CORRELATION_ID.fullmatch(supplied_id)
            else str(uuid4())
        )
        token = _CORRELATION_ID.set(correlation_id)
        request.state.correlation_id = correlation_id
        started = time.perf_counter()
        status_code = 500
        route = "unmatched"

        try:
            response = await call_next(request)
            status_code = response.status_code
            route_object = request.scope.get("route")
            route = getattr(route_object, "path", "unmatched")
            response.headers["X-Request-ID"] = correlation_id
            return response
        finally:
            elapsed = time.perf_counter() - started
            # Do not let Prometheus scrapes inflate the application's request rate.
            if request.url.path != "/metrics":
                HTTP_REQUESTS.labels(
                    request.method, route, str(status_code)
                ).inc()
                HTTP_REQUEST_DURATION.labels(request.method, route).observe(elapsed)
            logging.getLogger("erp.access").info(
                "http_request",
                extra={
                    "event_data": {
                        "http_method": request.method,
                        "http_route": route,
                        "http_status_code": status_code,
                        "duration_ms": round(elapsed * 1000, 3),
                    }
                },
            )
            _CORRELATION_ID.reset(token)


async def prometheus_metrics() -> Response:
    """Expose Prometheus text exposition without requiring database access."""
    return Response(
        content=generate_latest(REGISTRY),
        media_type=CONTENT_TYPE_LATEST,
    )
