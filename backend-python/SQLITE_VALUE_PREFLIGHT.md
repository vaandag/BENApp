# BENApp SQLite Value Preflight

This report-only stage combines the SQLite inventory, PHP-to-ORM column audit,
and physical media reconciliation into one value-level migration check.

## Safety boundary

- Use only an offline, transactionally consistent SQLite backup. Never point
  the command at the active PHP database.
- Use the same immutable snapshot for all four evidence reports and this scan.
- The tool recomputes the entire deterministic SQLite inventory and compares
  schema metadata, row counts, and row fingerprints to the supplied inventory.
- SQLite is opened with read-only URI mode, query-only enabled, and a read
  transaction. The tool does not write to SQLite or source media.
- It does not connect to PostgreSQL, create target rows, copy/rename files, or
  export row values. Reports contain counts, table/column names and issue codes,
  never session tokens, user content, media URLs, or raw field values.
- A successful value preflight is not an import and never marks the rehearsal
  ready. Restore, foreign-key, sequence, PostGIS, media-copy, rollback and
  staging acceptance remain separate gates.

## Run order

Run commands from the backend-python directory. Use a single copied snapshot
and copied media directories for every report.

1. Create the source inventory:

   python .\scripts\sqlite_inventory.py C:\migration-snapshot\ben.sqlite --output C:\migration-reports\inventory.json

2. Validate the source/target table contract:

   python .\scripts\sqlite_import_preflight.py C:\migration-reports\inventory.json --output C:\migration-reports\structure.json

3. Audit all PHP migration columns against Python ORM metadata:

   python .\scripts\sqlite_schema_column_audit.py --output C:\migration-reports\columns.json

4. Reconcile physical files using SQLITE_MEDIA_PREFLIGHT.md and save the
   resulting report as C:\migration-reports\media.json.

5. Scan source values and verify that all evidence belongs to the same snapshot:

   python .\scripts\sqlite_value_preflight.py C:\migration-snapshot\ben.sqlite --acknowledge-offline-backup --inventory C:\migration-reports\inventory.json --structural-report C:\migration-reports\structure.json --column-audit C:\migration-reports\columns.json --media-report C:\migration-reports\media.json --output C:\migration-reports\value-preflight.json

The explicit acknowledgement flag is mandatory. The output file must not
overwrite the SQLite database or any evidence input.

## What is checked

- Recomputes the full deterministic inventory and compares schema metadata,
  table row counts, table fingerprints, and integrity evidence.
- Stores the source schema fingerprint and a SHA-256 fingerprint of the exact
  media preflight JSON. The transform dry-run refuses a changed media report.
- Confirms that the structural import report, the 46-table column audit, and
  media report all passed and agree with the supplied source inventory.
- Scans each source column marked by the column audit for timestamp parsing,
  timezone ambiguity, integer range, text length, boolean domain, JSON parsing
  and other declared conversion checks.
- Rejects naive timestamps. Do not assume UTC or the server's local timezone.
  The PHP source's actual timestamp convention must be proven before a
  timezone-normalization policy can be approved.
- Checks session tokens without printing them: a valid SHA-256 digest is
  preserved; another non-empty UTF-8 bearer token is planned to be hashed.
- Verifies the explicit legacy review to Python pending status mapping,
  media file hashes, target stored-name derivation, avatar ownership, and all
  non-empty memory/avatar URL references against the media report.
- Confirms null lives.place values can be normalized to an empty string and
  that text values satisfy target column limits.

## Acceptance status

The tool is covered by synthetic SQLite tests only. No actual BENApp offline
backup, real source media directory, or PostgreSQL target was inspected by
those tests. Run the complete four-report chain on an approved offline copy
before any real migration rehearsal. Do not remove the PHP backend or source
media until import parity, restore, media parity and rollback have all passed.
