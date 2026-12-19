#!/usr/bin/env bash
# Prepare a local LibreChat preview without committing secrets.
# Usage: PREVIEW_URL=http://localhost:3000 bash preview/setup-local.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PREVIEW_URL="${PREVIEW_URL:-http://localhost:3000}"
PREVIEW_URL="${PREVIEW_URL%/}"

for command in node npm openssl; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Missing required command: $command" >&2
    exit 1
  fi
done

if [ ! -f preview/env.preview.example ] || [ ! -f preview/librechat.preview.yaml ]; then
  echo "Run this script from a complete checkout of the repository." >&2
  exit 1
fi

if [ -f .env ]; then
  echo "Keeping existing .env (secrets are left unchanged)."
else
  JWT_SECRET="$(openssl rand -hex 32)"
  JWT_REFRESH_SECRET="$(openssl rand -hex 32)"
  CREDS_KEY="$(openssl rand -hex 32)"
  CREDS_IV="$(openssl rand -hex 16)"

  sed \
    -e "s|__PREVIEW_URL__|${PREVIEW_URL}|g" \
    -e "s|__JWT_SECRET__|${JWT_SECRET}|g" \
    -e "s|__JWT_REFRESH_SECRET__|${JWT_REFRESH_SECRET}|g" \
    -e "s|__CREDS_KEY__|${CREDS_KEY}|g" \
    -e "s|__CREDS_IV__|${CREDS_IV}|g" \
    preview/env.preview.example > .env
  chmod 600 .env
  echo "Created .env with new local secrets."
fi

if [ -f librechat.yaml ]; then
  if cmp -s preview/librechat.preview.yaml librechat.yaml; then
    echo "librechat.yaml already matches the preview configuration."
  else
    echo "Keeping existing librechat.yaml because it differs from the preview configuration."
    echo "To reset it, run: cp preview/librechat.preview.yaml librechat.yaml"
  fi
else
  cp preview/librechat.preview.yaml librechat.yaml
  echo "Installed preview configuration as librechat.yaml."
fi

if [ ! -d node_modules ]; then
  echo "Installing dependencies from package-lock.json..."
  npm ci --no-audit --no-fund
fi

if [ ! -f client/dist/index.html ] || [ ! -d packages/api/dist ]; then
  echo "Building packages and web client..."
  npm run frontend
fi

# Read MONGO_URI through dotenv so arithmetic values such as SESSION_EXPIRY stay intact.
if ! node -e "
  require('dotenv').config();
  const { MongoClient } = require('mongodb');
  const client = new MongoClient(process.env.MONGO_URI || 'mongodb://127.0.0.1:27017/LibreChat', {
    serverSelectionTimeoutMS: 4000,
  });
  client.connect()
    .then(() => client.db().command({ ping: 1 }))
    .then(() => client.close())
    .catch((error) => {
      console.error(error.message);
      process.exit(1);
    });
"; then
  echo "MongoDB is not reachable. Start MongoDB 8.0 on the MONGO_URI in .env, then run this script again." >&2
  exit 1
fi

cat <<'NEXT'

Preview setup is ready.

1. Start the local echo model:   node preview/mock-model-server.mjs &
2. Create the admin account:    npm run create-user -- you@example.com "Preview Admin" preview 'choose-a-strong-password' --email-verified=true
3. Start LibreChat:             npm run backend

LibreChat listens on PORT (3000) and HOST (0.0.0.0) from .env.
Use preview/smoke-test.sh with PREVIEW_ADMIN_EMAIL and PREVIEW_ADMIN_PASSWORD to check it.
NEXT
