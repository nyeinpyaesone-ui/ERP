import logging
import uuid
from contextlib import contextmanager
from datetime import UTC, datetime

from sqlalchemy.exc import OperationalError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.models import TransactionLog

logger = logging.getLogger(__name__)


class TransactionService:
    """Synchronous transaction helper with audit logging."""

    @staticmethod
    @contextmanager
    def transaction(db: Session):
        """Commit on success and roll back on any error."""
        try:
            yield db
            db.commit()
        except SQLAlchemyError as exc:
            db.rollback()
            logger.error("Transaction failed: %s", exc)
            raise
        except Exception as exc:
            db.rollback()
            logger.error("Unexpected error in transaction: %s", exc)
            raise

    @staticmethod
    def execute_atomic(db: Session, operations: list):
        """Execute callables atomically in a single transaction."""
        with TransactionService.transaction(db):
            return [operation(db) for operation in operations]

    @staticmethod
    def retry_on_deadlock(db: Session, func, max_retries: int = 3):
        """Retry a callable when PostgreSQL reports a deadlock."""
        for attempt in range(max_retries):
            try:
                result = func(db)
                db.commit()
                return result
            except OperationalError as exc:
                db.rollback()
                if "deadlock" in str(exc).lower() and attempt < max_retries - 1:
                    logger.warning(
                        "Deadlock detected, retrying... (%s/%s)",
                        attempt + 1,
                        max_retries,
                    )
                    continue
                raise

    @staticmethod
    def log_transaction(
        db: Session,
        entity_type: str,
        entity_id: int,
        action: str,
        old_values: dict | None = None,
        new_values: dict | None = None,
        user_id: int | None = None,
        tenant_id: int | None = None,
        status: str = "completed",
        error_message: str | None = None,
    ) -> str:
        """Add an audit-log record and return its generated transaction id."""
        transaction_id = (
            f"{entity_type}_{entity_id}_"
            f"{datetime.now(UTC).isoformat()}_{uuid.uuid4().hex[:8]}"
        )
        db.add(
            TransactionLog(
                transaction_id=transaction_id,
                entity_type=entity_type,
                entity_id=entity_id,
                action=action,
                old_values=old_values,
                new_values=new_values,
                user_id=user_id,
                tenant_id=tenant_id,
                status=status,
                error_message=error_message,
            )
        )
        db.flush()
        return transaction_id


class CompensationTransaction:
    """Compensating-transaction helper kept in sync with ``Session``."""

    def __init__(self, db: Session):
        self.db = db
        self.compensations = []
        self.logger = logging.getLogger(__name__)

    def add_operation(self, operation, compensation):
        """Run an operation and remember its compensation."""
        try:
            operation()
            self.compensations.append(compensation)
        except Exception:
            self.rollback()
            raise

    def rollback(self):
        """Run compensations in reverse order without masking the first error."""
        for compensation in reversed(self.compensations):
            try:
                compensation()
            except Exception as exc:
                self.logger.error("Compensation failed: %s", exc)
