# LibreChat preview setup

This directory keeps the preview changes separate from upstream source files so
that `upstream/main` can be merged cleanly. LibreChat is MIT licensed. The
official `LICENSE`, copyright notices, and commit history stay unchanged.

## Files

- `librechat.preview.yaml`: preview config with a clean welcome screen, no terms popup, and a local echo model.
- `env.preview.example`: environment template with placeholders only. Real secrets stay in gitignored `.env`.
- `mock-model-server.mjs`: local OpenAI-compatible echo model. It is a demo fixture, not an AI model.
- `setup-local.sh`: creates `.env` and `librechat.yaml` if absent, installs dependencies, builds, and checks MongoDB.
- `smoke-test.sh`: checks health, readiness, frontend HTML, startup config, login, user API, and conversation API.

## Local setup

Requirements: Node.js from `.nvmrc`, npm, OpenSSL, and MongoDB 8.0 on port 27017.

```bash
PREVIEW_URL=http://localhost:3000 bash preview/setup-local.sh
node preview/mock-model-server.mjs &
npm run create-user -- you@example.com "Preview Admin" preview 'choose-a-strong-password' --email-verified=true
npm run backend
```

Open the URL in `DOMAIN_CLIENT`, sign in with the account you created, and
select **Preview Echo (local demo)** to test chat without an API key. To use a
real provider, select the OpenAI endpoint and add your key in Settings.

Run the smoke test against the running app:

```bash
PREVIEW_ADMIN_EMAIL=you@example.com PREVIEW_ADMIN_PASSWORD='choose-a-strong-password' bash preview/smoke-test.sh
```

## Fork CI

- `.github/workflows/fork-ci.yml` builds packages and client, runs config loader tests, starts MongoDB and the preview app, seeds an account, runs the smoke test, audits production dependencies, and runs CodeQL.
- `.github/dependabot.yml` enables weekly npm and GitHub Actions update pull requests. Dependabot alerts and security updates are enabled in repository settings.
- `.github/workflows/upstream-sync.yml` checks `LibreChat-AI/LibreChat` daily and merges `upstream/main` into fork `main`. A conflict stops the workflow so the fork can be fixed by hand.
- Secret scanning and push protection are enabled in repository settings.

Never commit `.env`, real API keys, or real account passwords.
