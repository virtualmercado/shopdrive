#!/usr/bin/env bash
# Phases 7, 9 and 10: validation of the PROPOSED screens (docs/asaas-phases-7-9-10-proposal/frontend).
# The proposal is copied only into a temporary copy of the app, served on its own port; src/ is never modified.
# Local fixtures only: every request outside that copy is aborted (no backend, Asaas, WhatsApp, account, order or charge).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COPY="$(mktemp -d /tmp/asaas-receivables-ui-XXXXXX)"
rsync -a --exclude node_modules --exclude .git --exclude .oj-cache --exclude dist "$ROOT/" "$COPY/"
ln -s "$ROOT/node_modules" "$COPY/node_modules"
cp -r "$ROOT/docs/asaas-phases-7-9-10-proposal/frontend/src/." "$COPY/src/"
(cd "$COPY" && patch -p1 --no-backup-if-mismatch < "$ROOT/docs/asaas-phases-7-9-10-proposal/frontend/shared-files.patch")
echo "== screen rules (unit) =="
(cd "$COPY" && node_modules/.bin/vitest run src/lib/asaasBoletoShare.test.ts src/lib/asaasReceivables.test.ts src/lib/asaasMasterManagement.test.ts src/lib/asaasOrderBoleto.test.ts --maxWorkers=2)
echo "== type check of the app with the proposed screens =="
(cd "$COPY" && oj typecheck -b --noEmit && echo "typecheck: no errors")
[ "${1:-}" = "--unit-only" ] && exit 0
echo "== browser, desktop and mobile =="
(cd "$COPY" && exec node_modules/.bin/vite --port 8094 --strictPort > "$COPY/vite.log" 2>&1) &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do curl -sf http://localhost:8094/ > /dev/null && break; sleep 1; done
python3 -u "$ROOT/e2e/asaas-receivables-master.browser.py"
