#!/usr/bin/env bash
# Phases 6.4.2/6.4.3: tests the PROPOSED financial webhook wiring (Sandbox subaccounts authorized one by one) in a staged copy.
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted to the tests.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-webhook-scope-XXXXXX)"
mkdir -p "$STAGE/supabase/functions" "$STAGE/docs"
cp -r "$ROOT/supabase/functions/_shared" "$ROOT/supabase/functions/asaas-webhook" "$STAGE/supabase/functions/"
cp "$ROOT"/docs/asaas-phase642-643-proposal/asaas-webhook/*.ts "$STAGE/supabase/functions/asaas-webhook/"
cp "$ROOT/docs/asaas-phase642-643-migration-0104-proposal.sql" "$STAGE/docs/"
cd "$STAGE/supabase/functions"
PERMS=(--allow-read="$STAGE" --allow-env --no-lock)
echo "== proposed wiring: scope per authorized Sandbox subaccount (simulated database and provider) =="
deno test "${PERMS[@]}" asaas-webhook/financialScope_test.ts
echo "== financial handler (deployed, unchanged): authentication, storage before success, routing =="
deno test "${PERMS[@]}" asaas-webhook/financialWebhook_test.ts
echo "== deployed entry point with the proposed wiring: type-check (never executed) =="
deno check --no-lock asaas-webhook/index.ts
