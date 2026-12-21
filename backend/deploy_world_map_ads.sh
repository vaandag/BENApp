#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'USAGE'
Usage:
  bash backend/deploy_world_map_ads.sh /absolute/path/to/backend https://api.bicanem.store/api --dry-run
  bash backend/deploy_world_map_ads.sh /absolute/path/to/backend https://api.bicanem.store/api --apply

Run this on the Ubuntu API server from a checkout of:
  vaandag/BENApp, branch ui/ben-design-system-v1

The API root is the directory that contains public/index.php, core/, modules/ and data/.
--dry-run is the default. --apply creates code + SQLite backups, updates only the
World map-ad and featured-place route files, applies their additive migrations, and verifies
the public endpoints. It never replaces the database or media/upload directories.
USAGE
}

if [[ $# -lt 1 || $# -gt 3 ]]; then
  usage
  exit 2
fi

API_ROOT_INPUT="$1"
API_BASE="${2:-https://api.bicanem.store/api}"
MODE="${3:---dry-run}"

if [[ "$MODE" != "--dry-run" && "$MODE" != "--apply" ]]; then
  usage
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
BRANCH="$(git -c safe.directory="$REPO_ROOT" -C "$REPO_ROOT" branch --show-current 2>/dev/null || true)"
COMMIT="$(git -c safe.directory="$REPO_ROOT" -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || true)"

if [[ "$BRANCH" != "ui/ben-design-system-v1" ]]; then
  echo "ABORT: expected branch ui/ben-design-system-v1, found '${BRANCH:-detached HEAD}'." >&2
  exit 3
fi

if [[ ! "$API_BASE" =~ ^https://[^/]+(/.+)?/api$ ]]; then
  echo "ABORT: API base must be HTTPS and end exactly in /api." >&2
  exit 3
fi

for command_name in php curl git realpath systemctl; do
  command -v "$command_name" >/dev/null 2>&1 || {
    echo "ABORT: required command not found: $command_name" >&2
    exit 3
  }
done

FPM_SERVICE="${BEN_PHP_FPM_SERVICE:-}"
if [[ -z "$FPM_SERVICE" ]]; then
  for candidate in php8.5-fpm php8.4-fpm php8.3-fpm php8.2-fpm php8.1-fpm php8.0-fpm; do
    if systemctl is-active --quiet "$candidate"; then
      FPM_SERVICE="$candidate"
      break
    fi
  done
fi
if [[ -z "$FPM_SERVICE" ]] || ! systemctl is-active --quiet "$FPM_SERVICE"; then
  echo "ABORT: no active PHP-FPM service found. Set BEN_PHP_FPM_SERVICE explicitly." >&2
  exit 3
fi

API_ROOT="$(realpath "$API_ROOT_INPUT")"
DB_FILE="$API_ROOT/data/ben.sqlite"

required_server_paths=(
  "public/index.php"
  "public/lib/world.php"
  "public/lib/schema.php"
  "core/api_router.php"
  "core/schema.php"
  "modules/world/routes.php"
  "modules/world/region_service.php"
  "modules/world/migrations.php"
)

for relative_path in "${required_server_paths[@]}"; do
  if [[ ! -f "$API_ROOT/$relative_path" ]]; then
    echo "ABORT: live backend layout is not the expected modular BEN API; missing $API_ROOT/$relative_path" >&2
    echo "No files have been changed. Do not apply a partial patch to a different backend layout." >&2
    exit 4
  fi
done

if [[ ! -f "$DB_FILE" ]]; then
  echo "ABORT: expected SQLite database not found at $DB_FILE." >&2
  echo "No files have been changed. Locate the active BEN database before deployment." >&2
  exit 4
fi

PATCH_FILES=(
  "core/api_router.php"
  "modules/trust/content_filter.php"
  "modules/progression/routes.php"
  "modules/progression/service.php"
  "modules/world/routes.php"
  "modules/world/map_ads.php"
  "modules/world/featured_places.php"
  "modules/world/migrations.php"
)

for relative_path in "${PATCH_FILES[@]}"; do
  if [[ ! -f "$REPO_ROOT/backend/$relative_path" ]]; then
    echo "ABORT: patch source missing: backend/$relative_path" >&2
    exit 4
  fi
  php -l "$REPO_ROOT/backend/$relative_path" >/dev/null
done

echo "Running isolated World map-ad, featured-place and route tests..."
php "$REPO_ROOT/backend/tests/map_ads_test.php"
php "$REPO_ROOT/backend/tests/featured_places_test.php"
php "$REPO_ROOT/backend/tests/world_routes_test.php"

HEALTH_BODY="$(mktemp)"
ROUTE_BODY="$(mktemp)"
trap 'rm -f "$HEALTH_BODY" "$ROUTE_BODY"' EXIT

HEALTH_STATUS="$(curl --silent --show-error --max-time 15 \
  --output "$HEALTH_BODY" --write-out '%{http_code}' "$API_BASE/health")"

if [[ "$HEALTH_STATUS" != "200" ]] || ! php -r '
  $data = json_decode(file_get_contents($argv[1]), true);
  exit(($data["ok"] ?? false) === true && (string)($data["version"] ?? "") === "200" ? 0 : 1);
' "$HEALTH_BODY"; then
  echo "ABORT: live API health check is not BEN API v200 (HTTP $HEALTH_STATUS)." >&2
  exit 5
fi

MAP_ADS_ALREADY_ACTIVE=false
ADMIN_STATUS="$(curl --silent --show-error --max-time 15 \
  --output "$ROUTE_BODY" --write-out '%{http_code}' "$API_BASE/admin/map-ads")"

if [[ "$ADMIN_STATUS" == "401" || "$ADMIN_STATUS" == "403" ]]; then
  MAP_ADS_ALREADY_ACTIVE=true
  MAP_STATUS="$(curl --silent --show-error --max-time 15 \
    --output "$ROUTE_BODY" --write-out '%{http_code}' \
    "$API_BASE/map/ads?south=40.9&west=28.8&north=41.2&east=29.1")"
  if [[ "$MAP_STATUS" != "200" ]] || ! php -r '
    $data = json_decode(file_get_contents($argv[1]), true);
    exit(($data["ok"] ?? false) === true && is_array($data["items"] ?? null) ? 0 : 1);
  ' "$ROUTE_BODY"; then
    echo "ABORT: admin route is active but the public map-ad route is unhealthy (HTTP $MAP_STATUS)." >&2
    if [[ -s "$ROUTE_BODY" ]]; then head -c 500 "$ROUTE_BODY"; echo; fi
    exit 5
  fi
  echo "Existing map-ad routes are active (admin authorization HTTP $ADMIN_STATUS; public route HTTP 200)."
elif [[ "$ADMIN_STATUS" == "404" ]]; then
  MAP_STATUS="$(curl --silent --show-error --max-time 15 \
    --output "$ROUTE_BODY" --write-out '%{http_code}' \
    "$API_BASE/map/ads?south=40.9&west=28.8&north=41.2&east=29.1")"
  if [[ "$MAP_STATUS" != "404" ]]; then
    echo "ABORT: admin route is missing but map/ads returned unexpected HTTP $MAP_STATUS." >&2
    if [[ -s "$ROUTE_BODY" ]]; then head -c 500 "$ROUTE_BODY"; echo; fi
    exit 5
  fi
else
  echo "ABORT: unexpected current admin/map-ads response: HTTP $ADMIN_STATUS." >&2
  if [[ -s "$ROUTE_BODY" ]]; then head -c 500 "$ROUTE_BODY"; echo; fi
  exit 5
fi
MIGRATION_STATE="$(php -r '
require $argv[1] . "/modules/world/migrations.php";
$pdo = new PDO("sqlite:" . $argv[2]);
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$plan = ben_world_schema_migrations();
$checks = [
  "021_world_map_ads" => ["map_ad_campaigns", 3],
  "022_world_featured_places" => ["world_featured_places", 3],
];
$parts = [];
foreach ($checks as $version => [$tableName, $statementCount]) {
  if (!isset($plan[$version]) || count($plan[$version]) !== $statementCount) {
    fwrite(STDERR, "Unexpected migration definition: " . $version . "\\n");
    exit(10);
  }
  $check = $pdo->prepare("SELECT 1 FROM schema_migrations WHERE version = ?");
  $check->execute([$version]);
  $applied = (bool)$check->fetchColumn();
  $check = $pdo->prepare("SELECT 1 FROM sqlite_master WHERE type = ? AND name = ?");
  $check->execute(["table", $tableName]);
  $table = (bool)$check->fetchColumn();
  if ($applied && $table) {
    $parts[] = $version . "=ALREADY_APPLIED";
  } elseif (!$applied && !$table) {
    $parts[] = $version . "=PENDING";
  } else {
    fwrite(STDERR, "Migration record/table mismatch: " . $version . "\\n");
    exit(12);
  }
}
echo implode(";", $parts);
' "$REPO_ROOT/backend" "$DB_FILE")"

if [[ "$MAP_ADS_ALREADY_ACTIVE" == "true" ]]; then
  echo "Live preflight: API v200, World routes and map-ad endpoints already active."
else
  echo "Live preflight: API v200, World routes present, map-ad routes missing."
fi
echo "Database preflight: $MIGRATION_STATE"
echo "Source branch: $BRANCH"
echo "Source commit: $COMMIT"
echo "Only these code files will be updated:"
printf '  - %s\n' "${PATCH_FILES[@]}"
echo "The live database, public uploads and private media directory will not be replaced."

if [[ "$MODE" == "--dry-run" ]]; then
  echo
  echo "DRY RUN ONLY — the route patch and World map migrations were not installed."
  echo "HTTP probes can still invoke the live API's existing startup logic."
  echo "Re-run with --apply to back up the target files and install both World map layers."
  exit 0
fi

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP_DIR="$API_ROOT/.deploy-backups/world-map-ads-$STAMP"
mkdir -p "$BACKUP_DIR/files"

echo "Creating a rollback copy at: $BACKUP_DIR"
for relative_path in "${PATCH_FILES[@]}"; do
  destination="$BACKUP_DIR/files/$relative_path"
  mkdir -p "$(dirname "$destination")"
  if [[ -f "$API_ROOT/$relative_path" ]]; then
    cp -p "$API_ROOT/$relative_path" "$destination"
  else
    printf 'missing\n' > "$destination.missing"
  fi
done

php -r '
$source = new PDO("sqlite:" . $argv[1]);
$source->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$source->exec("VACUUM INTO " . $source->quote($argv[2]));
' "$DB_FILE" "$BACKUP_DIR/ben.sqlite.before"

restore_code() {
  echo "Restoring the previous deployment code files..."
  for relative_path in "${PATCH_FILES[@]}"; do
    saved="$BACKUP_DIR/files/$relative_path"
    if [[ -f "$saved.missing" ]]; then
      rm -f "$API_ROOT/$relative_path"
    elif [[ -f "$saved" ]]; then
      install -D -m 0644 "$saved" "$API_ROOT/$relative_path"
    fi
  done
  if ! systemctl reload "$FPM_SERVICE"; then
    echo "WARNING: PHP-FPM reload failed after code rollback; cached opcodes may remain active." >&2
  fi
  echo "Code rollback finished. The additive World map database migrations, if applied, are retained."
}

echo "Installing the World map-ad route patch..."
for relative_path in "${PATCH_FILES[@]}"; do
  install -D -m 0644 "$REPO_ROOT/backend/$relative_path" "$API_ROOT/$relative_path"
done

echo "Reloading PHP-FPM service: $FPM_SERVICE"
if ! systemctl reload "$FPM_SERVICE"; then
  echo "ABORT: PHP-FPM reload failed; restoring previous code files." >&2
  restore_code
  exit 6
fi

echo "Applying the additive 021_world_map_ads and 022_world_featured_places migrations..."
if ! php -r '
require $argv[1] . "/modules/world/migrations.php";
$plan = ben_world_schema_migrations();
$checks = [
  "021_world_map_ads" => [
    "map_ad_campaigns", 3,
    ["id", "business_name", "category", "address", "description", "lat", "lng",
      "image_url", "website_url", "starts_at", "ends_at", "status", "created_by",
      "created_at", "updated_at"],
  ],
  "022_world_featured_places" => [
    "world_featured_places", 3,
    ["id", "title", "kind", "category", "address", "description", "lat", "lng",
      "image_url", "action_label", "action_url", "starts_at", "ends_at", "status",
      "created_by", "created_at", "updated_at"],
  ],
];
$pdo = new PDO("sqlite:" . $argv[2]);
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->exec("PRAGMA busy_timeout = 5000");
$pdo->beginTransaction();
try {
  foreach ($checks as $version => [$tableName, $statementCount, $requiredColumns]) {
    if (!isset($plan[$version]) || count($plan[$version]) !== $statementCount) {
      throw new RuntimeException("Unexpected migration definition: " . $version);
    }
    $check = $pdo->prepare("SELECT 1 FROM schema_migrations WHERE version = ?");
    $check->execute([$version]);
    $applied = (bool)$check->fetchColumn();
    $check = $pdo->prepare("SELECT 1 FROM sqlite_master WHERE type = ? AND name = ?");
    $check->execute(["table", $tableName]);
    $table = (bool)$check->fetchColumn();

    if ($applied && $table) {
      echo $version . " was already applied\\n";
      continue;
    }
    if ($applied || $table) {
      throw new RuntimeException("Migration record and table are inconsistent: " . $version);
    }

    foreach ($plan[$version] as $sql) {
      $pdo->exec($sql);
    }
    $columns = $pdo->query("PRAGMA table_info(" . $tableName . ")")
      ->fetchAll(PDO::FETCH_COLUMN, 1);
    foreach ($requiredColumns as $column) {
      if (!in_array($column, $columns, true)) {
        throw new RuntimeException($tableName . " is missing column: " . $column);
      }
    }
    $pdo->prepare("INSERT INTO schema_migrations(version) VALUES(?)")
      ->execute([$version]);
    echo $version . " applied successfully\\n";
  }
  $pdo->commit();
} catch (Throwable $error) {
  if ($pdo->inTransaction()) $pdo->rollBack();
  throw $error;
}
' "$API_ROOT" "$DB_FILE"; then
  restore_code
  exit 6
fi

echo "Checking the live admin route..."
ADMIN_STATUS="$(curl --silent --show-error --max-time 20 \
  --output "$ROUTE_BODY" --write-out '%{http_code}' "$API_BASE/admin/map-ads")"

if [[ "$ADMIN_STATUS" != "401" && "$ADMIN_STATUS" != "403" ]]; then
  echo "FAIL: admin/map-ads expected HTTP 401/403 without a session, got HTTP $ADMIN_STATUS." >&2
  if [[ -s "$ROUTE_BODY" ]]; then head -c 500 "$ROUTE_BODY"; echo; fi
  restore_code
  exit 7
fi

echo "Checking the public map-ad route..."
MAP_STATUS="$(curl --silent --show-error --max-time 20 \
  --output "$ROUTE_BODY" --write-out '%{http_code}' \
  "$API_BASE/map/ads?south=40.9&west=28.8&north=41.2&east=29.1")"

if [[ "$MAP_STATUS" != "200" ]]; then
  echo "FAIL: map/ads expected HTTP 200, got HTTP $MAP_STATUS." >&2
  if [[ -s "$ROUTE_BODY" ]]; then head -c 500 "$ROUTE_BODY"; echo; fi
  restore_code
  exit 8
fi

if ! php -r '
$data = json_decode(file_get_contents($argv[1]), true);
exit(($data["ok"] ?? false) === true && is_array($data["items"] ?? null) ? 0 : 1);
' "$ROUTE_BODY"; then
  echo "FAIL: map/ads returned an unexpected JSON envelope." >&2
  restore_code
  exit 8
fi

echo "Checking the admin featured-place route..."
FEATURED_ADMIN_STATUS="$(curl --silent --show-error --max-time 20 \
  --output "$ROUTE_BODY" --write-out '%{http_code}' "$API_BASE/admin/map/featured-places")"
if [[ "$FEATURED_ADMIN_STATUS" != "401" && "$FEATURED_ADMIN_STATUS" != "403" ]]; then
  echo "FAIL: admin/map/featured-places expected HTTP 401/403 without a session, got HTTP $FEATURED_ADMIN_STATUS." >&2
  if [[ -s "$ROUTE_BODY" ]]; then head -c 500 "$ROUTE_BODY"; echo; fi
  restore_code
  exit 9
fi

echo "Checking the public featured-place route..."
FEATURED_STATUS="$(curl --silent --show-error --max-time 20 \
  --output "$ROUTE_BODY" --write-out '%{http_code}' \
  "$API_BASE/map/featured-places?south=40.9&west=28.8&north=41.2&east=29.1")"
if [[ "$FEATURED_STATUS" != "200" ]] || ! php -r '
$data = json_decode(file_get_contents($argv[1]), true);
exit(($data["ok"] ?? false) === true && is_array($data["items"] ?? null) ? 0 : 1);
' "$ROUTE_BODY"; then
  echo "FAIL: map/featured-places expected valid HTTP 200 JSON, got HTTP $FEATURED_STATUS." >&2
  if [[ -s "$ROUTE_BODY" ]]; then head -c 500 "$ROUTE_BODY"; echo; fi
  restore_code
  exit 9
fi

echo
echo "SUCCESS: BEN World map-ad and featured-place endpoints are active."
echo "  GET $API_BASE/admin/map-ads             -> HTTP $ADMIN_STATUS (expected without login)"
echo "  GET $API_BASE/map/ads                   -> HTTP $MAP_STATUS"
echo "  GET $API_BASE/admin/map/featured-places -> HTTP $FEATURED_ADMIN_STATUS (expected without login)"
echo "  GET $API_BASE/map/featured-places       -> HTTP $FEATURED_STATUS"
echo "Backup retained at: $BACKUP_DIR"
echo "No user database or media/upload directory was replaced."
