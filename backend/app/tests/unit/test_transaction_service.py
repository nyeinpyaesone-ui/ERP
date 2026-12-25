from unittest.mock import Mock

import pytest
from sqlalchemy.exc import OperationalError, SQLAlchemyError

from app.models import TransactionLog
from app.services.transaction_service import (
    CompensationTransaction,
    TransactionService,
)

pytestmark = pytest.mark.unit


def test_transaction_commits_on_success() -> None:
    db = Mock()
    with TransactionService.transaction(db) as session:
        assert session is db
    db.commit.assert_called_once_with()
    db.rollback.assert_not_called()


@pytest.mark.parametrize(
    "exc", [SQLAlchemyError("failure"), RuntimeError("unexpected")]
)
def test_transaction_rolls_back_and_reraises(exc: Exception) -> None:
    db = Mock()
    with pytest.raises(type(exc)):
        with TransactionService.transaction(db):
            raise exc
    db.rollback.assert_called_once_with()
    db.commit.assert_not_called()


def test_execute_atomic_runs_operations_in_single_transaction() -> None:
    db = Mock()
    ops = [Mock(return_value=1), Mock(return_value=2)]
    result = TransactionService.execute_atomic(db, ops)
    assert result == [1, 2]
    db.commit.assert_called_once_with()


def test_log_transaction_adds_utc_audit_record() -> None:
    db = Mock()
    tx_id = TransactionService.log_transaction(
        db=db,
        entity_type="purchase_order",
        entity_id=11,
        action="create",
        old_values=None,
        new_values={"total": "10.00"},
        user_id=42,
        tenant_id=7,
    )
    record = db.add.call_args.args[0]
    assert isinstance(record, TransactionLog)
    assert record.transaction_id == tx_id
    assert record.transaction_id.startswith("purchase_order_11_")
    assert record.tenant_id == 7
    assert record.user_id == 42
    assert record.status == "completed"
    assert record.new_values == {"total": "10.00"}
    db.flush.assert_called_once_with()


def test_retry_on_deadlock_retries_then_succeeds() -> None:
    db = Mock()
    attempts = []

    def operation(session):
        attempts.append(session)
        if len(attempts) == 1:
            raise OperationalError("stmt", {}, Exception("deadlock detected"))
        return "ok"

    assert TransactionService.retry_on_deadlock(db, operation, max_retries=3) == "ok"
    assert len(attempts) == 2
    db.rollback.assert_called_once_with()
    db.commit.assert_called_once_with()


def test_retry_on_deadlock_does_not_retry_other_errors() -> None:
    db = Mock()

    def operation(session):
        raise OperationalError("stmt", {}, Exception("connection refused"))

    with pytest.raises(OperationalError):
        TransactionService.retry_on_deadlock(db, operation, max_retries=3)
    db.rollback.assert_called_once_with()
    db.commit.assert_not_called()


def test_compensation_runs_in_reverse_order_on_rollback() -> None:
    db = Mock()
    executed = []
    tx = CompensationTransaction(db)
    tx.add_operation(lambda: executed.append("op1"), lambda: executed.append("c1"))
    tx.add_operation(lambda: executed.append("op2"), lambda: executed.append("c2"))
    tx.rollback()
    assert executed == ["op1", "op2", "c2", "c1"]
