#!/usr/bin/env bash
# Check a running LibreChat preview: health, frontend, auth, and user APIs.
# Usage: PREVIEW_ADMIN_EMAIL=... PREVIEW_ADMIN_PASSWORD=... bash preview/smoke-test.sh
set -euo pipefail

APP_URL="${APP_URL:-http://127.0.0.1:3000}"
APP_URL="${APP_URL%/}"
EMAIL="${PREVIEW_ADMIN_EMAIL:-}"
PASSWORD="${PREVIEW_ADMIN_PASSWORD:-}"

if [ -z "$EMAIL" ] || [ -z "$PASSWORD" ]; then
  echo "Set PREVIEW_ADMIN_EMAIL and PREVIEW_ADMIN_PASSWORD first." >&2
  exit 2
fi

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

health="$(curl -fsS "$APP_URL/health")"
[ "$health" = "OK" ] || fail "health returned: $health"
echo "OK: health endpoint"

ready="$(curl -fsS "$APP_URL/readyz")"
[ "$ready" = "OK" ] || fail "readiness returned: $ready"
echo "OK: readiness endpoint"

html="$(curl -fsS "$APP_URL/")"
case "$html" in
  *'<div id="root">'*) ;;
  *) fail "frontend index does not contain the app root" ;;
esac
echo "OK: frontend HTML"

config_json="$(curl -fsS "$APP_URL/api/config")"
node -e '
  const config = JSON.parse(process.argv[1]);
  if (!config.emailLoginEnabled) throw new Error("email login is disabled");
  if (!config.serverDomain) throw new Error("serverDomain is missing");
' "$config_json" || fail "startup config check failed"
echo "OK: public startup config"

login_payload="$(PREVIEW_EMAIL="$EMAIL" PREVIEW_PASSWORD="$PASSWORD" node -e '
  process.stdout.write(JSON.stringify({
    email: process.env.PREVIEW_EMAIL,
    password: process.env.PREVIEW_PASSWORD,
  }));
')"
login_json="$(curl -fsS -H 'Content-Type: application/json' --data "$login_payload" "$APP_URL/api/auth/login")"
token="$(node -e '
  const body = JSON.parse(process.argv[1]);
  if (!body.token || !body.user) throw new Error("login response has no token or user");
  process.stdout.write(body.token);
' "$login_json")" || fail "login failed"
echo "OK: email/password login"

user_json="$(curl -fsS -H "Authorization: Bearer $token" "$APP_URL/api/user")"
node -e '
  const expected = process.argv[2];
  const payload = JSON.parse(process.argv[1]);
  const user = payload.user || payload;
  if (user.email !== expected) throw new Error("unexpected user: " + user.email);
' "$user_json" "$EMAIL" || fail "authenticated user check failed"
echo "OK: authenticated user API"

convos_code="$(curl -sS -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $token" "$APP_URL/api/convos?isArchived=false&limit=1")"
[ "$convos_code" = "200" ] || fail "conversation list returned HTTP $convos_code"
echo "OK: conversation API"

echo "Preview smoke test passed."
