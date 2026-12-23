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
- Source files are re-hashed while copied. Approved media and avatars go to the
  normal private media root; pending/rejected files go to \`.quarantine\`.
  Existing destination files are reused only when size and SHA-256 match.
- All record inserts, FK checks, sequence advancement and the import audit
  marker are in one PostgreSQL transaction. Newly copied media files are
  removed if the database transaction fails.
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

## What this does not prove

A successful import is not a release sign-off. A separate restore test,
per-table source/target parity checks, media URL and hash reconciliation,
API compatibility/security acceptance, PostGIS query tests, load testing,
operational rollback and production cutover approval remain mandatory.
No real source snapshot has been imported by adding this tool.
