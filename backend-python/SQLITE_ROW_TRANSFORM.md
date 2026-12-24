# BENApp SQLite Row Transformations

The pure transformation layer is the next stage after the structural, column,
value and physical-media preflight reports.

## Safety boundary

- Functions accept one source row and return a target table name plus a
  dictionary of target column values.
- They do not open SQLite, PostgreSQL, Redis or any network service.
- They do not write databases, copy or rename media, or alter source files.
- They require a passing physical media report for file-backed URL and media
  transformations.
- Import orchestration must keep PostgreSQL writes in an explicit transaction
  and must not run until the offline value preflight passes.

## Implemented row rules

- Preserve source primary keys and foreign-key values for mapped domain tables.
  media_assets.id is omitted so PostgreSQL generates a new target ID.
- Preserve PHP password hashes byte-for-byte.
- Preserve an existing lowercase SHA-256 session token; otherwise hash the exact
  legacy bearer token's UTF-8 bytes.
- Convert timezone-aware ISO timestamps to UTC. Reject timestamps without an
  explicit timezone rather than guessing the PHP server timezone.
- Set users.updated_at from the historical created_at value.
- Set comments.created_at from the historical updated_at value.
- Normalize legacy NULL lives.place to an empty string.
- Rewrite memories.media_url and users.avatar_url to /api/media/<stored_name>
  only when the referenced file is in a passing evidence report and is approved.
- Convert media moderation rows into media_assets, including the explicit
  filename, user_id, mime, provider, category and moderation timestamp mappings.
- Map legacy review to pending; preserve approved and rejected.
  Rejected media is marked flagged, approved media unflagged, and pending media
  remains undecided.
- Convert legacy moderation category arrays into deterministic JSON boolean
  maps. Generate upload_id as legacy- plus the first 32 lowercase SHA-256
  hex characters of the exact legacy filename's UTF-8 bytes.
- Create a corresponding approved media_assets row for each verified avatar.
  The avatar file's physical signature, MIME and extension must already have
  passed media preflight.

## Example use

Run from the backend-python directory in a Python process after loading the
versioned import contract and the passing media preflight JSON:

    from scripts.sqlite_import_preflight import load_contract
    from scripts.sqlite_row_transform import transform_source_row

    target_table, target_values = transform_source_row(
        "sessions",
        source_row,
        contract=load_contract(),
        media_report=media_report,
    )

The function validates target ORM columns and basic target types. It does not
replace source value preflight, FK checks, unique-key collision checks, target
sequence advancement, or the importer transaction.

## Acceptance status

The functions are covered by synthetic unit tests only. No real user rows,
production SQLite database, physical media directory, or PostgreSQL target has
been transformed or imported. Keep the PHP backend and source media unchanged
until a real offline rehearsal, row-count/checksum parity, FK validation,
restore drill and rollback rehearsal all pass.
