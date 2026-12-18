#!/usr/bin/env bash
# Phase 6.2 activation: tests the PROPOSED files in a staged copy.
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-activation-XXXXXX)"
mkdir -p "$STAGE/supabase/functions" "$STAGE/docs"
cp -r "$ROOT/supabase/functions/_shared" "$ROOT/supabase/functions/asaas-webhook" "$ROOT/supabase/functions/asaas-manage-subaccount" "$STAGE/supabase/functions/"
cp "$ROOT"/docs/asaas-phase62-activation-proposal/asaas-webhook/*.ts "$STAGE/supabase/functions/asaas-webhook/"
cp "$ROOT"/docs/asaas-phase62-activation-proposal/asaas-manage-subaccount/*.ts "$STAGE/supabase/functions/asaas-manage-subaccount/"
cp "$ROOT/docs/asaas-phase62-entrypoint-proposal/financialWiring_test.ts" "$STAGE/supabase/functions/asaas-webhook/"
cp "$ROOT/docs/asaas-phase62-migration-0100-proposal.sql" "$STAGE/docs/"
cd "$STAGE/supabase/functions"
PERMS=(--allow-read="$STAGE" --allow-env --no-lock)
echo "== account webhooks (existing, unchanged) =="
deno test "${PERMS[@]}" asaas-webhook/asaasWebhook_test.ts _shared/asaasAccountReconciliation_test.ts
echo "== financial handler: authentication, routing, recovery (existing) =="
deno test "${PERMS[@]}" --filter "/token|authenticate|store comes|routing|recovery|reconciliation|stored before|storage failure|processing failure/" asaas-webhook/financialWebhook_test.ts
echo "== wiring with explicit switches (existing; the three default-closed tests no longer apply to the activation file) =="
deno test "${PERMS[@]}" --filter "/^(authentication|store scope|database contract|official reads off|simulated official reads|official read failure|enabled but not exactly)/" asaas-webhook/financialWiring_test.ts
echo "== activation entrypoint and manual recovery (new) =="
deno test "${PERMS[@]}" asaas-webhook/financialActivation_test.ts
echo "== onboarding inspection (existing, unchanged) =="
deno test "${PERMS[@]}" asaas-manage-subaccount/asaasOnboarding_test.ts
echo "== webhook event update and widened inspection (new) =="
deno test "${PERMS[@]}" asaas-manage-subaccount/asaasWebhookEvents_test.ts
echo "== manual recovery header: browser preflight (new) =="
deno test "${PERMS[@]}" asaas-webhook/financialRecoveryCors_test.ts
echo "== payment id format, earlier and new (migration 0102) =="
deno test "${PERMS[@]}" asaas-webhook/paymentIdFormat_test.ts asaas-webhook/financialAccountIdentity_test.ts
echo "== financial handler, whole existing suite with the staged files =="
deno test "${PERMS[@]}" asaas-webhook/financialWebhook_test.ts
