from typing import Any

from sqlalchemy.orm import Session

from app.models import AuditLog, Employee, Notification


def audit(db: Session, actor: Employee | None, action: str, entity: str, entity_id: Any = None, **detail: Any) -> None:
    db.add(
        AuditLog(
            actor_id=actor.id if actor else None,
            action=action,
            entity=entity,
            entity_id=None if entity_id is None else str(entity_id),
            detail={k: v for k, v in detail.items() if v is not None},
        )
    )


def notify(db: Session, recipient_id: int | None, title: str, body: str | None = None,
           record_type: str | None = None, record_id: Any = None) -> None:
    if recipient_id is None:
        return
    db.add(
        Notification(
            recipient_id=recipient_id,
            title=title,
            body=body,
            record_type=record_type,
            record_id=None if record_id is None else str(record_id),
        )
    )
