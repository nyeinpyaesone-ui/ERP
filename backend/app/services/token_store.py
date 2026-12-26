"""JWT jti denylist (revocation) backed by Redis.

Redis unavailability fails open for ordinary token validation (availability
over strict revocation), but the unavailable state is retried after a short
bounded backoff instead of latching for the process lifetime. Refresh and
logout callers check the boolean result and fail closed with HTTP 503 when a
revocation write could not be persisted. Keys expire naturally with the token
TTL, so the denylist needs no cleanup job.
"""

import time

import redis as redis_lib

from app.config import settings

_client: redis_lib.Redis | None = None
_disabled_until = 0.0
RETRY_BACKOFF_SECONDS = 5.0


def _backoff() -> None:
    global _disabled_until
    _disabled_until = time.monotonic() + RETRY_BACKOFF_SECONDS


def _get() -> redis_lib.Redis | None:
    global _client
    if time.monotonic() < _disabled_until:
        return None
    if _client is None:
        try:
            client = redis_lib.from_url(
                settings.REDIS_URL, socket_connect_timeout=1, socket_timeout=0.5
            )
            client.ping()
        except Exception:
            _client = None
            _backoff()
            return None
        _client = client
    return _client


def _fail() -> None:
    global _client
    _client = None
    _backoff()


def _key(jti: str) -> str:
    return f"auth:revoked:{jti}"


def revoke(jti: str, ttl_seconds: int) -> bool:
    """Denylist a jti for the remainder of its lifetime."""
    if not jti or ttl_seconds <= 0:
        return False
    client = _get()
    if client is None:
        return False
    try:
        result = client.set(_key(jti), "1", ex=ttl_seconds)
    except Exception:
        _fail()
        return False
    if result is False:
        _fail()
        return False
    return True


def is_revoked(jti: str) -> bool:
    if not jti:
        return False
    client = _get()
    if client is None:
        return False
    try:
        return bool(client.exists(_key(jti)))
    except Exception:
        _fail()
        return False


def reset_for_tests() -> None:
    """Drop the cached client/state so unit tests start clean."""
    global _client, _disabled_until
    _client = None
    _disabled_until = 0.0
