from datetime import UTC, datetime, timedelta

from sqlalchemy import exists, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.connect import Notification, NotificationDevice, NotificationPushDelivery
from app.services.push_notifications import (
    PushConfigurationError,
    PushDeliveryError,
    decrypt_push_token,
    send_push_notification,
)


async def _enqueue_recent_notifications(db: AsyncSession, *, limit: int) -> int:
    cutoff = datetime.now(UTC) - timedelta(days=7)
    rows = (
        await db.execute(
            select(
                Notification.id,
                NotificationDevice.id,
                NotificationDevice.push_provider,
            )
            .join(NotificationDevice, NotificationDevice.user_id == Notification.user_id)
            .where(
                Notification.created_at >= cutoff,
                NotificationDevice.enabled.is_(True),
                NotificationDevice.push_provider.in_(("fcm", "apns")),
                NotificationDevice.push_token_hash.is_not(None),
                NotificationDevice.push_token_encrypted.is_not(None),
                ~exists().where(
                    NotificationPushDelivery.notification_id == Notification.id,
                    NotificationPushDelivery.device_id == NotificationDevice.id,
                ),
            )
            .order_by(Notification.id.asc(), NotificationDevice.id.asc())
            .limit(limit)
        )
    ).all()
    for notification_id, device_id, provider in rows:
        db.add(
            NotificationPushDelivery(
                notification_id=notification_id,
                device_id=device_id,
                provider=provider,
                status="pending",
                attempts=0,
                next_attempt_at=datetime.now(UTC),
            )
        )
    if rows:
        await db.flush()
    return len(rows)


async def dispatch_pending_push_notifications(
    db: AsyncSession,
    *,
    limit: int = 100,
    max_attempts: int = 5,
) -> dict[str, int]:
    if limit < 1 or limit > 500 or max_attempts < 1 or max_attempts > 10:
        raise ValueError("invalid_push_dispatch_limits")

    queued = await _enqueue_recent_notifications(db, limit=max(limit * 10, 100))
    now = datetime.now(UTC)
    deliveries = (
        await db.scalars(
            select(NotificationPushDelivery)
            .where(
                NotificationPushDelivery.status == "pending",
                NotificationPushDelivery.next_attempt_at <= now,
            )
            .order_by(
                NotificationPushDelivery.next_attempt_at.asc(),
                NotificationPushDelivery.id.asc(),
            )
            .limit(limit)
            .with_for_update(skip_locked=True)
        )
    ).all()

    accepted = 0
    failed = 0
    skipped = 0
    deferred = 0
    for delivery in deliveries:
        notification = await db.get(Notification, delivery.notification_id)
        device = await db.get(NotificationDevice, delivery.device_id)
        if (
            notification is None
            or device is None
            or not device.enabled
            or not device.push_token_encrypted
            or not device.push_provider
        ):
            delivery.status = "skipped"
            delivery.last_error = "device_or_notification_unavailable"
            skipped += 1
            continue

        try:
            token = decrypt_push_token(device.push_token_encrypted)
            message_id = await send_push_notification(
                delivery.provider,
                token,
                notification,
            )
        except PushConfigurationError as exc:
            # Credentials and encryption keys are deployment configuration.
            # Keep the row pending and stop the current batch without recording
            # a false delivery or burning retry attempts.
            delivery.last_error = str(exc)[:255]
            deferred += 1
            break
        except PushDeliveryError as exc:
            delivery.attempts += 1
            delivery.last_attempt_at = datetime.now(UTC)
            delivery.last_error = str(exc)[:255]
            if exc.invalid_token:
                device.enabled = False
                device.push_provider = None
                device.push_token_hash = None
                device.push_token_encrypted = None
                delivery.status = "failed"
                failed += 1
            elif exc.retryable and delivery.attempts < max_attempts:
                delay_seconds = min(3600, 30 * (2 ** (delivery.attempts - 1)))
                delivery.next_attempt_at = datetime.now(UTC) + timedelta(seconds=delay_seconds)
                deferred += 1
            else:
                delivery.status = "failed"
                failed += 1
            continue

        delivery.attempts += 1
        delivery.status = "accepted"
        delivery.provider_message_id = message_id[:255]
        delivery.last_error = ""
        delivery.last_attempt_at = datetime.now(UTC)
        delivery.accepted_at = delivery.last_attempt_at
        accepted += 1

    await db.commit()
    return {
        "queued": queued,
        "processed": len(deliveries),
        "accepted": accepted,
        "failed": failed,
        "skipped": skipped,
        "deferred": deferred,
    }
