# BENApp SQLite Transform Dry Run

This stage streams every mapped source row through the deterministic row
transformers after the inventory, structure, column, value and media checks
have passed. It is a report-only rehearsal, not a data importer.

## Safety boundary

- Use one immutable, transactionally consistent offline SQLite backup for
  every evidence report and for this dry-run.
- The command requires the explicit offline-backup acknowledgement flag.
- SQLite is opened in read-only/query-only mode and scanned in bounded batches.
- The command does not open PostgreSQL, create target records, copy or rename
  media, replay notifications, send push messages, debit wallets, issue gifts,
  dispatch reminders, or export raw row values.
- Output contains per-table row counts, skipped/rejected counts, sanitized
  issue codes, target table counts and dependency order only.
- A passing dry-run does not mean data has been imported and does not mark
  migration rehearsal or release readiness as complete.

## Run order

Run from the backend-python directory. The inventory, structure, column,
value and media reports must all come from the same offline backup and copied
media directories.

    python .\scripts\sqlite_transform_dry_run.py C:\migration-snapshot\ben.sqlite --acknowledge-offline-backup --inventory C:\migration-reports\inventory.json --structural-report C:\migration-reports\structure.json --column-audit C:\migration-reports\columns.json --value-report C:\migration-reports\value-preflight.json --media-report C:\migration-reports\media.json --as-of 2026-12-24T12:00:00+00:00 --batch-size 500 --output C:\migration-reports\transform-dry-run.json

The --as-of value is mandatory and must include an explicit UTC offset. It
makes expiry decisions repeatable across reruns; do not substitute the local
machine's implicit timezone.

## What it verifies

- Recomputes the SQLite inventory and confirms the source schema, row counts,
  table fingerprints and integrity evidence match the supplied inventory.
- Requires passing structural, PHP-to-ORM column, source-value and physical
  media reports. The value report includes the schema fingerprint and a
  SHA-256 fingerprint of the exact media report; changing the media report
  after value validation is a blocker.
- Derives a stable target import order from SQLAlchemy foreign-key dependencies.
  Unresolved dependency cycles are reported as blockers.
- Streams every mapped table in bounded batches through the same pure
  transformation functions intended for the later importer.
- Verifies required target fields are supplied by source mappings or target
  defaults before counting a row as planned.
- Creates no target IDs or sequence state. The media transform omits the
  target-generated media_assets primary key.

## Conditional-copy policies

- Expired password-recovery and account-deletion codes are skipped. An
  ambiguous or timezone-naive expiry timestamp is rejected, not guessed.
- Expired auth rate-limit buckets are skipped using the explicit --as-of time.
- Live peer presence is transient and is not migrated without a separately
  approved retention policy.
- WebRTC signaling rows are never replayed into a new live session.
- Notification-device metadata may be preserved, but historical encrypted
  push tokens are not invented and historical notifications are not resent.
- Historical live gifts, coin transfers, announcements and notification
  records are only counted as transformed data; no side effect is re-executed.
- World-event reminder rows are transformed as history only; this dry-run does
  not call a reminder dispatcher.

## Acceptance status

The tests use synthetic data generated from the PHP migration DDL. They do not
inspect the real BENApp SQLite database, real user media or a PostgreSQL target.
A passing dry-run is the prerequisite for a separate PostgreSQL transaction
rehearsal, media copy and checksum pass, row-count/checksum parity, sequence
advancement, foreign-key validation, restore drill and rollback rehearsal.
Keep the PHP backend and original media intact until those gates pass.
