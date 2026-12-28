#!/usr/bin/env bash
# Phase 6.4.4: tests the PROPOSED lifecycle path of asaas-manage-charge (cancel, refund, check, Master release) in a staged copy.
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted to the tests.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-charge-lifecycle-XXXXXX)"
mkdir -p "$STAGE/supabase/functions" "$STAGE/docs"
cp "$ROOT/docs/asaas-phase642-643-migration-0104-proposal.sql" "$STAGE/docs/"
cp -r "$ROOT/supabase/functions/_shared" "$ROOT/supabase/functions/asaas-manage-customer" "$ROOT/supabase/functions/asaas-webhook" "$STAGE/supabase/functions/"
cp -r "$ROOT/docs/asaas-phase644-proposal/asaas-manage-charge" "$STAGE/supabase/functions/"
cp "$ROOT/docs/asaas-phase644-proposal/_shared/asaasFinancialEvents.ts" "$STAGE/supabase/functions/_shared/"
cp "$ROOT/docs/asaas-phase644-proposal/asaas-webhook/financialEvents.ts" "$STAGE/supabase/functions/asaas-webhook/"
cp "$ROOT/docs/asaas-phase642-643-proposal/asaas-webhook/financialScope_test.ts" "$STAGE/supabase/functions/asaas-webhook/"
cp "$ROOT/docs/asaas-phase642-643-proposal/asaas-manage-charge/merchant_test.ts" "$ROOT"/docs/asaas-phase63-proposal/asaas-manage-charge/*_test.ts "$STAGE/supabase/functions/asaas-manage-charge/"
cd "$STAGE/supabase/functions"
sed -i '/^Deno.test("proposal constants: single first issue, controlled Master"/,/^});/d' asaas-manage-charge/operations_test.ts
PERMS=(--allow-read="$STAGE" --allow-env --no-lock)
echo "== lifecycle: cancellation, refund, follow-up and Master release (simulated database and provider) =="
deno test "${PERMS[@]}" asaas-manage-charge/lifecycle_test.ts
echo "== issue paths preserved (merchant and homologation suites over the proposed folder) =="
# One Phase 6.3 test asserts the issuing window of that phase open; it is closed since 18/12/2026 (deployed value false), so it is left out.
deno test "${PERMS[@]}" asaas-manage-charge/merchant_test.ts asaas-manage-charge/charge_test.ts asaas-manage-charge/operations_test.ts
echo "== charge webhook preserved with the sanitizers moved to the shared module =="
deno test "${PERMS[@]}" asaas-webhook/financialWebhook_test.ts asaas-webhook/financialScope_test.ts
echo "== entry points type-check (never executed) =="
deno check --no-lock asaas-manage-charge/index.ts asaas-webhook/index.ts
