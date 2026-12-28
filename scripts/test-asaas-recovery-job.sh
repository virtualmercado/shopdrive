#!/usr/bin/env bash
# Phase 10: tests the PROPOSED scheduled-recovery entry of asaas-webhook in a staged copy (prepared and off).
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-recovery-job-XXXXXX)"
mkdir -p "$STAGE/supabase/functions"
cp -r "$ROOT/supabase/functions/_shared" "$ROOT/supabase/functions/asaas-webhook" "$STAGE/supabase/functions/"
cp "$ROOT"/docs/asaas-phases-7-9-10-proposal/asaas-webhook/*.ts "$STAGE/supabase/functions/asaas-webhook/"
cd "$STAGE/supabase/functions"
PERMS=(--allow-read="$STAGE" --allow-env --no-lock)
echo "== proposed scheduled recovery entry (off) =="
deno test "${PERMS[@]}" asaas-webhook/financialRecoveryJob_test.ts
echo "== existing notification handling over the staged copy (unchanged files) =="
deno test "${PERMS[@]}" asaas-webhook/financialWebhook_test.ts asaas-webhook/asaasWebhook_test.ts
echo "== type check of the proposed entrypoint =="
deno check --no-lock asaas-webhook/index.ts
