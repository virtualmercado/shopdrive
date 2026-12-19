#!/usr/bin/env bash
# Phase 6.4.1: browser validation of the PROPOSED checkout change (docs/asaas-phase641-proposal/frontend/Checkout.tsx.patch).
# The patch is applied only to a temporary copy of the app, served on its own port; src/ is never modified.
# Local fixtures only: every request outside that copy is aborted (no backend, provider, account, order or payment).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COPY="$(mktemp -d /tmp/checkout-legacy-capability-XXXXXX)"
rsync -a --exclude node_modules --exclude .git --exclude .oj-cache --exclude dist "$ROOT/" "$COPY/"
ln -s "$ROOT/node_modules" "$COPY/node_modules"
(cd "$COPY" && patch -p1 --quiet < "$ROOT/docs/asaas-phase641-proposal/frontend/Checkout.tsx.patch")
(cd "$COPY" && exec node_modules/.bin/vite --port 8091 --strictPort > "$COPY/vite.log" 2>&1) &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do curl -sf http://localhost:8091/ > /dev/null && break; sleep 1; done
python3 "$ROOT/e2e/checkout-legacy-capability.browser.py" "$@"
