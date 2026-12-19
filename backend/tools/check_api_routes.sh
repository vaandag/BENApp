#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: bash backend/tools/check_api_routes.sh https://api.example.com/api" >&2
  exit 2
fi

API_ROOT="${1%/}"
if [[ ! "$API_ROOT" =~ ^https?://[^/]+(/.+)?/api$ ]]; then
  echo "API root must be an HTTP(S) URL ending exactly in /api." >&2
  exit 2
fi

command -v curl >/dev/null 2>&1 || { echo "curl is required." >&2; exit 2; }
TMP_BODY="$(mktemp)"
trap 'rm -f "$TMP_BODY"' EXIT

check_status() {
  local method="$1"
  local path="$2"
  local expected="$3"
  local label="$4"
  local actual

  actual="$(curl --silent --show-error --max-time 15 \
    --request "$method" \
    --output "$TMP_BODY" \
    --write-out '%{http_code}' \
    "$API_ROOT$path")" || {
      echo "FAIL  $label — bağlantı kurulamadı."
      return 1
    }

  if [[ "$actual" != "$expected" ]]; then
    echo "FAIL  $label — HTTP $actual geldi, HTTP $expected bekleniyordu."
    if [[ "$actual" == "404" ]]; then
      echo "      Bu, Nginx yönlendirmesinin veya endpoint yolunun kontrol edilmesi gerektiğini gösterir."
    fi
    if [[ -s "$TMP_BODY" ]]; then
      head -c 500 "$TMP_BODY"
      echo
    fi
    return 1
  fi

  echo "PASS  $label — HTTP $actual"
}

check_health() {
  local actual
  actual="$(curl --silent --show-error --max-time 15 \
    --output "$TMP_BODY" \
    --write-out '%{http_code}' \
    "$API_ROOT/health")" || {
      echo "FAIL  API health — bağlantı kurulamadı."
      return 1
    }

  if [[ "$actual" != "200" ]] || ! php -r '
    $data = json_decode(file_get_contents($argv[1]), true);
    exit(($data["ok"] ?? false) === true && ($data["version"] ?? null) === "200" ? 0 : 1);
  ' "$TMP_BODY"; then
    echo "FAIL  API health — HTTP $actual veya beklenmeyen JSON yanıtı."
    if [[ -s "$TMP_BODY" ]]; then head -c 500 "$TMP_BODY"; echo; fi
    return 1
  fi

  echo "PASS  API health — HTTP 200, BEN API v200"
}

echo "BEN API route diagnostics: $API_ROOT"
check_health
check_status GET "/auth/me" 401 "Identity: GET /auth/me"
check_status GET "/collections" 401 "Collections: GET /collections"
check_status GET "/messages/conversations" 401 "Messaging: GET /messages/conversations"
check_status GET "/notifications/feed" 401 "Notifications: GET /notifications/feed"
check_status GET "/live/ice-servers" 401 "Live: GET /live/ice-servers"

echo
echo "All selected API routes reached the BEN front controller."
echo "HTTP 401 on protected routes is expected here because this diagnostic sends no bearer token."
