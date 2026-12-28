#!/usr/bin/env bash
# Phase 6.4.4: validation of the PROPOSED change of the Boleto Asaas block (docs/asaas-phase644-proposal/frontend).
# The proposal is copied only into a temporary copy of the app, served on its own port; src/ is never modified.
# Local fixtures only: every request outside that copy is aborted (no backend, Asaas, account, order or charge).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COPY="$(mktemp -d /tmp/asaas-order-lifecycle-XXXXXX)"
rsync -a --exclude node_modules --exclude .git --exclude .oj-cache --exclude dist "$ROOT/" "$COPY/"
ln -s "$ROOT/node_modules" "$COPY/node_modules"
cp -r "$ROOT/docs/asaas-phase644-proposal/frontend/src/." "$COPY/src/"
echo "== screen rules (unit) =="
(cd "$COPY" && node_modules/.bin/vitest run src/lib/asaasOrderBoleto.test.ts --maxWorkers=2)
[ "${1:-}" = "--unit-only" ] && exit 0
echo "== browser, desktop and mobile =="
(cd "$COPY" && exec node_modules/.bin/vite --port 8093 --strictPort > "$COPY/vite.log" 2>&1) &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do curl -sf http://localhost:8093/ > /dev/null && break; sleep 1; done
python3 -u "$ROOT/e2e/asaas-order-lifecycle.browser.py"
