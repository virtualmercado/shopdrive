#!/usr/bin/env bash
# Phases 6.4.2/6.4.3: tests the PROPOSED merchant issue path of asaas-manage-charge in a staged copy.
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted to the tests.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-merchant-charge-XXXXXX)"
mkdir -p "$STAGE/supabase/functions"
cp -r "$ROOT/supabase/functions/_shared" "$ROOT/supabase/functions/asaas-manage-customer" "$STAGE/supabase/functions/"
cp -r "$ROOT/docs/asaas-phase642-643-proposal/asaas-manage-charge" "$STAGE/supabase/functions/"
cp "$ROOT"/docs/asaas-phase63-proposal/asaas-manage-charge/*_test.ts "$STAGE/supabase/functions/asaas-manage-charge/"
cd "$STAGE/supabase/functions"
PERMS=(--allow-read="$STAGE" --allow-env --no-lock)
echo "== merchant issue orchestration (simulated database and provider) =="
deno test "${PERMS[@]}" asaas-manage-charge/merchant_test.ts
echo "== homologation path preserved (existing suites over the proposed folder) =="
deno test "${PERMS[@]}" asaas-manage-charge/charge_test.ts asaas-manage-charge/operations_test.ts
echo "== entry point type-check (never executed) =="
deno check --no-lock asaas-manage-charge/index.ts
