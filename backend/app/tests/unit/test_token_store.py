from unittest.mock import Mock

import pytest

from app.services import token_store

pytestmark = pytest.mark.unit


@pytest.fixture(autouse=True)
def _reset_token_store():
    token_store.reset_for_tests()
    yield
    token_store.reset_for_tests()


def test_revoke_rejects_empty_jti_and_non_positive_ttl(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    from_url = Mock(side_effect=AssertionError("Redis must not be contacted"))
    monkeypatch.setattr(token_store.redis_lib, "from_url", from_url)

    assert token_store.revoke("", 10) is False
    assert token_store.revoke("jti", 0) is False
    assert token_store.revoke("jti", -1) is False
    from_url.assert_not_called()


def test_get_backs_off_then_recovers_after_one_failed_connection(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    bad = Mock()
    bad.ping.side_effect = ConnectionError("offline")
    good = Mock()
    from_url = Mock(side_effect=[bad, good])
    monkeypatch.setattr(token_store.redis_lib, "from_url", from_url)
    monkeypatch.setattr(token_store.time, "monotonic", lambda: 100.0)

    assert token_store._get() is None
    assert token_store._disabled_until == 105.0
    assert token_store._get() is None
    assert token_store.revoke("jti", 10) is False
    from_url.assert_called_once()

    monkeypatch.setattr(token_store.time, "monotonic", lambda: 105.1)
    assert token_store._get() is good
    assert from_url.call_count == 2


def test_revoke_sets_expiring_key(monkeypatch: pytest.MonkeyPatch) -> None:
    client = Mock()
    monkeypatch.setattr(token_store, "_client", client)

    assert token_store.revoke("abc", 30) is True

    client.set.assert_called_once_with("auth:revoked:abc", "1", ex=30)


def test_revoke_failure_disables_redis(monkeypatch: pytest.MonkeyPatch) -> None:
    client = Mock()
    client.set.side_effect = RuntimeError("write failed")
    monkeypatch.setattr(token_store, "_client", client)

    assert token_store.revoke("abc", 30) is False

    assert token_store._client is None
    assert token_store._disabled_until > 0


def test_is_revoked_handles_empty_key_and_existing_key(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client = Mock()
    client.exists.return_value = 1
    monkeypatch.setattr(token_store, "_client", client)

    assert token_store.is_revoked("") is False
    assert token_store.is_revoked("abc") is True
    client.exists.assert_called_once_with("auth:revoked:abc")


def test_is_revoked_failure_disables_redis(monkeypatch: pytest.MonkeyPatch) -> None:
    client = Mock()
    client.exists.side_effect = RuntimeError("read failed")
    monkeypatch.setattr(token_store, "_client", client)

    assert token_store.is_revoked("abc") is False
    assert token_store._client is None
    assert token_store._disabled_until > 0
