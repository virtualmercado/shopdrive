#!/usr/bin/env bash
# Phase 6.2 integration: tests the PROPOSED asaas-webhook entrypoint in a staged copy.
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-routing-XXXXXX)"
mkdir -p "$STAGE/supabase/functions" "$STAGE/docs"
cp -r "$ROOT/supabase/functions/_shared" "$ROOT/supabase/functions/asaas-webhook" "$STAGE/supabase/functions/"
cp "$ROOT"/docs/asaas-phase62-entrypoint-proposal/*.ts "$STAGE/supabase/functions/asaas-webhook/"
cp "$ROOT/docs/asaas-phase62-migration-0100-proposal.sql" "$STAGE/docs/"
cd "$STAGE/supabase/functions"
PERMS=(--allow-read="$STAGE" --allow-env --no-lock)
echo "== account webhooks (existing, unchanged) =="
deno test "${PERMS[@]}" asaas-webhook/asaasWebhook_test.ts _shared/asaasAccountReconciliation_test.ts
echo "== financial handler: authentication, routing, recovery (existing) =="
deno test "${PERMS[@]}" --filter "/token|authenticate|store comes|routing|recovery|reconciliation|stored before|storage failure|processing failure/" asaas-webhook/financialWebhook_test.ts
echo "== proposed wiring =="
deno test "${PERMS[@]}" asaas-webhook/financialWiring_test.ts
echo "== proposed entrypoint =="
deno test "${PERMS[@]}" asaas-webhook/entrypoint_test.ts
