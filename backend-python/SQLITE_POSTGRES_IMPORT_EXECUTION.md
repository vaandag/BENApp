# Guarded SQLite → PostgreSQL import execution

The importer is implemented in \`scripts/sqlite_postgres_import.py\`. It is a
one-time staging rehearsal tool, not a production cutover command.

## Safety gates

- It requires a transactionally consistent offline SQLite backup and all five
  reports: inventory, structural preflight, column audit, value preflight and
  physical media preflight.
- It independently reruns the streaming transform dry-run and verifies that
  the database still matches the supplied inventory before inserting records.
- The destination URL must be supplied only as \`BEN_IMPORT_TARGET_URL\`.
  \`BEN_DATABASE_URL\` is deliberately ignored. Known production domains and
  production-looking database names are rejected. Remote destinations require
  an explicit flag and a database name identifying staging, sandbox, test or dev.
- The target must be at the current Alembic head, have PostGIS enabled, and have
  every application table empty. The importer refuses to merge into an existing
  application database.
- A PostgreSQL transaction-scoped advisory lock and exclusive locks on all
  mapped application tables serialize the one-time import and protect the empty
  target while rows and files are staged.
- The target media path must be a fresh, empty directory whose path visibly
  identifies staging, test, sandbox, development or rehearsal, and it must be
  separate from all copied source roots. This blocks accidental writes into the
  active PHP media tree.
- Source files are re-hashed while copied. Approved media and avatars go to the
  normal private media root; pending/rejected files go to \`.quarantine\`.
  Existing destination files are reused only when size and SHA-256 match.
- Record inserts, FK checks and the import audit marker are in one
  PostgreSQL transaction. Integer sequence synchronization uses PostgreSQL
  `setval`, which is non-transactional: sequence values may advance even if a
  later database statement rolls back. Gaps are expected and harmless; source
  IDs and row data remain the authority.
- Newly copied media files are removed after a confirmed database rollback. If
  the connection is lost during COMMIT and the outcome cannot be confirmed, the
  importer retains verified files and requires an audit-marker check before retry.
- Source tables are flushed in target FK dependency order; self-referential
  comment replies are inserted with a temporary null parent and restored after
  all comments exist. The complete SQLite inventory is recomputed before
  commit to detect source-row changes during the import.
- If PostgreSQL COMMIT succeeds but writing the JSON result report
  fails, the CLI returns a distinct status and explicitly says the import is
  already committed; it does not describe the import as rolled back. Do not
  retry the source snapshot until the `legacy_import_runs` audit row is checked.
- The source SQLite backup is opened read-only/query-only and never modified.
  The PHP database, production API, production media and Flutter configuration
  are not accessed or changed.

## Required local invocation

First generate the five reports using the existing read-only tools. Then set a
dedicated staging connection string in \`BEN_IMPORT_TARGET_URL\`; do not reuse
\`BEN_DATABASE_URL\`.

The importer requires all three explicit acknowledgements:

\`\`\`bash
python -m scripts.sqlite_postgres_import /path/to/offline.sqlite \\
  --acknowledge-offline-backup \\
  --acknowledge-empty-staging-target \\
  --acknowledge-media-copy \\
  --inventory /path/to/inventory.json \\
  --structural-report /path/to/structural.json \\
  --column-audit /path/to/column-audit.json \\
  --value-report /path/to/value-preflight.json \\
  --media-report /path/to/media-preflight.json \\
  --approved-media-root /path/to/approved-media \\
  --quarantine-media-root /path/to/quarantine-media \\
  --legacy-media-root /path/to/legacy-media \\
  --avatars-root /path/to/avatars \\
  --target-media-root /path/to/benapp-staging-media \\
  --as-of 2026-12-24T12:00:00+00:00 \\
  --output /path/to/import-report.json
\`\`\`

Only pass the source-root flags that were included in the media preflight report.
For a remote staging database, add \`--allow-remote-staging-target\` and ensure
the database name explicitly contains \`staging\`, \`sandbox\`, \`test\` or \`dev\`.

## CI verification

The isolated PostgreSQL/PostGIS workflow applies the full Alembic chain and
runs two kinds of synthetic integration evidence:

- A rollback-only rehearsal inserts transformed users, sessions, memories and
  verified media into a disposable CI database, checks constraints and counts,
  rolls back, and proves the target tables are empty again.
- A separate staging-import integration test commits a synthetic PHP-schema
  SQLite snapshot into the disposable CI database. It verifies user/session
  relationships, memory media URLs, self-referential comment replies, copied
  avatar/media file hashes, sequence behavior and the one-time audit row.

These tests exercise the import code but do not use real BENApp users or
production files.

## What this does not prove

A successful synthetic import is not a release sign-off. A real transactionally
consistent SQLite backup and corresponding copied media roots must still be
provided for a real rehearsal. A separate destination restore test, per-table
source/target row and checksum parity, full media URL/hash reconciliation,
API compatibility/security acceptance, PostGIS query tests, load testing,
operational rollback and production cutover approval remain mandatory.
No real source snapshot has been imported by the CI tests.
