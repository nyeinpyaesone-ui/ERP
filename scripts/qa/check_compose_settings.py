#!/usr/bin/env python3
"""Static guard: production Compose forwards every documented backend setting."""

from __future__ import annotations

import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
COMPOSE = ROOT / "docker-compose.prod.yml"

EXPECTED_KEYS = {
    "DATABASE_URL",
    "REDIS_URL",
    "SECRET_KEY",
    "ENVIRONMENT",
    "ALGORITHM",
    "ACCESS_TOKEN_EXPIRE_MINUTES",
    "REFRESH_TOKEN_EXPIRE_DAYS",
    "CORS_ORIGINS",
    "SMTP_HOST",
    "SMTP_PORT",
    "SMTP_USER",
    "SMTP_PASSWORD",
    "SMTP_FROM",
    "OLLAMA_BASE_URL",
    "OLLAMA_MODEL",
    "STRIPE_SECRET_KEY",
    "STRIPE_WEBHOOK_SECRET",
    "STRIPE_PUBLISHABLE_KEY",
    "UPLOAD_DIR",
    "MAX_UPLOAD_SIZE",
    "WS_HEARTBEAT_INTERVAL",
}


def main() -> int:
    compose = yaml.safe_load(COMPOSE.read_text(encoding="utf-8"))
    errors: list[str] = []
    for service_name in ("backend", "backend-green"):
        service = compose.get("services", {}).get(service_name)
        if not service:
            errors.append(f"missing service {service_name}")
            continue
        environment = service.get("environment", {})
        if isinstance(environment, list):
            environment = {
                item.split("=", 1)[0]: item.split("=", 1)[1] if "=" in item else ""
                for item in environment
            }
        keys = set(environment)
        missing = EXPECTED_KEYS - keys
        if missing:
            errors.append(f"{service_name} missing settings: {sorted(missing)}")
        if environment.get("ENVIRONMENT") != "${ENVIRONMENT:-prod}":
            errors.append(
                f"{service_name} ENVIRONMENT must interpolate ${{ENVIRONMENT:-prod}}"
            )
        healthcheck = " ".join(service.get("healthcheck", {}).get("test", []))
        if "urllib.request" not in healthcheck or "/ready" not in healthcheck:
            errors.append(f"{service_name} healthcheck must probe /ready with Python urllib")

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1
    print("Production Compose Settings forwarding check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
