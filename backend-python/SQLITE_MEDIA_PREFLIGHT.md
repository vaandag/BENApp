# BENApp SQLite Media Preflight

This report-only tool is the physical-file companion to
\`sqlite_inventory.py\`, \`sqlite_import_preflight.py\` and
\`sqlite_schema_column_audit.py\`.

## Safety boundary

- Supply only a transactionally consistent, offline SQLite backup. Do not point
  the command at the active PHP database.
- If SQLite WAL mode is enabled, create the backup with SQLite's backup API;
  copying only the main \`.sqlite\` file is not a consistent snapshot.
- Supply copied media directories, not writable production directories.
- The command opens SQLite with \`mode=ro\` and \`PRAGMA query_only=ON\`.
- It hashes files in place but never copies, renames, deletes or edits them.
- It does not connect to PostgreSQL, insert rows, or make the migration
  rehearsal ready. An output report is evidence for review, not a migration.

## Example

Run from the repository root, after creating an offline snapshot and read-only
copies of the relevant PHP media directories. The script is run from the
\`backend-python\` working directory so its imports and relative paths resolve:

\`\`\`powershell
Set-Location .\\backend-python
python .\\scripts\\sqlite_media_preflight.py C:\\migration-snapshot\\ben.sqlite --acknowledge-offline-backup --approved-media-root C:\\migration-snapshot\\storage\\media --quarantine-media-root C:\\migration-snapshot\\storage\\media_quarantine --legacy-media-root C:\\migration-snapshot\\public\\uploads\\media --avatars-root C:\\migration-snapshot\\public\\uploads\\avatars --output C:\\migration-reports\\media-preflight.json
\`\`\`

Omit any root whose directory does not exist in that backup. Do not create an
empty directory just to satisfy the command: the report should describe the
actual copied source. At least one of the approved, quarantine or legacy media
roots is required. The avatars root is required when the database contains
non-empty avatar URLs.

## What it verifies

- Every \`media_moderation_assets\` row has one unambiguous physical file in the
  status-appropriate source root.
- The physical file byte size and SHA-256 match the legacy row's SHA-256.
- File magic bytes identify a MIME type that matches both the legacy mime
  column and the filename extension. Avatar files must be real JPEG, PNG or
  WebP images; renaming a different file type is a blocker.
- Legacy \`review\` status maps to Python \`pending\`; approved and rejected
  statuses retain their meaning.
- The stable target name follows the import contract:
  first 32 lowercase hex characters of SHA-256 of the exact legacy filename,
  followed by its verified extension. The extension must also be accepted by
  the current Python media route.
- Every non-empty \`memories.media_url\` points to a media filename with a
  verified source row and physical file.
- Every non-empty avatar URL has an owner-matching \`u_<user-id>_...\` filename
  and exactly one physical avatar file. Its byte size and SHA-256 are computed
  for the later target media record.
- Missing, duplicate, ambiguous, unsafe, unreadable, or hash-mismatched files
  are explicit reconciliation errors.
- Every scanned physical file must match a verified database row. Orphan files,
  files in the wrong status directory, and unsupported target extensions block
  the preflight rather than being silently ignored.

The report intentionally includes legacy filenames and target mappings so a
migration reviewer can reconcile them. Treat the report as sensitive
operational data and do not publish it with user-facing release artifacts.

## Acceptance status

The implementation is covered by synthetic SQLite and temporary-file tests.
No production database, backup, media directory or PostgreSQL target has been
inspected by these tests. A clean synthetic test run does not prove that the
actual BENApp media tree is complete. The real backup and physical-file
reconciliation remains an open cutover gate.
