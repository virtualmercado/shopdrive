#!/usr/bin/env bash
# Phase 6.3: tests the PROPOSED asaas-manage-charge function in a staged copy.
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-charge-issue-XXXXXX)"
mkdir -p "$STAGE/supabase/functions"
cp -r "$ROOT/supabase/functions/_shared" "$STAGE/supabase/functions/"
cp -r "$ROOT/docs/asaas-phase63-proposal/asaas-manage-charge" "$STAGE/supabase/functions/"
cd "$STAGE/supabase/functions"
PERMS=(--allow-read="$STAGE" --allow-env --no-lock)
echo "== pure rules and HTTP entry =="
deno test "${PERMS[@]}" asaas-manage-charge/charge_test.ts
echo "== issue orchestration (simulated database and provider) =="
deno test "${PERMS[@]}" asaas-manage-charge/operations_test.ts
echo "== reconciliation-only window and read-only diagnosis (simulated) =="
deno test "${PERMS[@]}" asaas-manage-charge/reconciliationOnly_test.ts
echo "== payment id format, earlier and new (migration 0102) =="
deno test "${PERMS[@]}" asaas-manage-charge/paymentIdFormat_test.ts
echo "== Sandbox payment-simulation window (simulated) =="
deno test "${PERMS[@]}" asaas-manage-charge/sandboxConfirmation_test.ts
echo "== entry point type-check (never executed) =="
deno check --no-lock asaas-manage-charge/index.ts
