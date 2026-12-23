#!/usr/bin/env bash
# Phases 6.4.2/6.4.3: browser validation of the PROPOSED order-panel change (docs/asaas-phase642-643-proposal/frontend).
# The proposal is applied only to a temporary copy of the app, served on its own port; src/ is never modified.
# Local fixtures only: every request outside that copy is aborted (no backend, Asaas, account, order or charge).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COPY="$(mktemp -d /tmp/asaas-order-boleto-XXXXXX)"
rsync -a --exclude node_modules --exclude .git --exclude .oj-cache --exclude dist "$ROOT/" "$COPY/"
ln -s "$ROOT/node_modules" "$COPY/node_modules"
cp -r "$ROOT/docs/asaas-phase642-643-proposal/frontend/src/." "$COPY/src/"
(cd "$COPY" && patch -p1 --quiet < "$ROOT/docs/asaas-phase642-643-proposal/frontend/orders-panel.patch")
(cd "$COPY" && exec node_modules/.bin/vite --port 8092 --strictPort > "$COPY/vite.log" 2>&1) &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do curl -sf http://localhost:8092/ > /dev/null && break; sleep 1; done
python3 -u "$ROOT/e2e/asaas-order-boleto.browser.py" "$@"
