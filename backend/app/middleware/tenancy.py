"""Fail-closed tenant context extraction.

Tenant identity is never accepted from caller-controlled X-Tenant-ID headers.
API-key authentication is disabled until tenants have a dedicated hashed-key
column and rotation/revocation lifecycle.
"""

import logging

from fastapi import HTTPException, Request, status
from starlette.concurrency import run_in_threadpool
from starlette.middleware.base import BaseHTTPMiddleware

logger = logging.getLogger(__name__)

PUBLIC_PATHS = (
    "/api/v1/auth/login",
    "/api/v1/auth/register",
    "/api/v1/auth/forgot-password",
    "/api/v1/health",
    "/docs",
    "/openapi.json",
)


class TenancyMiddleware(BaseHTTPMiddleware):
    """Resolve tenant context from a verified tenant subdomain only."""

    async def dispatch(self, request: Request, call_next):
        if request.headers.get("X-Tenant-ID"):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="X-Tenant-ID is not a trusted tenant identity source",
            )
        if request.headers.get("X-API-Key"):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="API-key authentication is not configured",
            )

        host = request.headers.get("host", "").split(":", 1)[0].lower()
        labels = host.split(".")
        subdomain = labels[0] if len(labels) >= 3 else None

        if subdomain:
            tenant = await run_in_threadpool(self.get_tenant_by_subdomain, subdomain)
            if tenant is None or not tenant.is_active or tenant.deleted_at is not None:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Invalid or inactive tenant",
                )
            request.state.tenant_id = tenant.id
            request.state.tenant_schema = tenant.schema_name
        elif not any(request.url.path.startswith(path) for path in PUBLIC_PATHS):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Tenant subdomain is required",
            )

        return await call_next(request)

    @staticmethod
    def get_tenant_by_subdomain(subdomain: str):
        from app.database import SessionLocal
        from app.models import Tenant

        with SessionLocal() as db:
            return db.query(Tenant).filter(Tenant.subdomain == subdomain).first()
