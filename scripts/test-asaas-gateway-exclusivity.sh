#!/usr/bin/env bash
# Phase 6.4.1: tests the PROPOSED per-order claim of the legacy gateways (generate-boleto, create-infinitepay-checkout) in a staged copy.
# Nothing under supabase/functions is modified (edits there deploy automatically). No network permission is granted.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d /tmp/asaas-gateway-exclusivity-XXXXXX)"
mkdir -p "$STAGE/supabase/functions"
cp -r "$ROOT/supabase/functions/_shared" "$STAGE/supabase/functions/"
cp -r "$ROOT/docs/asaas-phase641-proposal/." "$STAGE/supabase/functions/"
cd "$STAGE/supabase/functions"
echo "== legacy gateway claim: fail-closed helper and position in the two handlers =="
deno test --allow-read="$STAGE" --no-lock _shared/orderGatewayExclusivity_test.ts
echo "== the two staged handlers executed with simulated database and providers (no network permission) =="
SUPABASE_URL=https://fixture.invalid SUPABASE_ANON_KEY=fixture-anon-key SUPABASE_SERVICE_ROLE_KEY=fixture-service-key \
  deno test --no-check --no-lock --no-remote --allow-read="$STAGE" --allow-write="$STAGE" --allow-env=SUPABASE_URL,SUPABASE_ANON_KEY,SUPABASE_SERVICE_ROLE_KEY _shared/legacyGatewayHandlers_test.ts
echo "== staged generate-boleto differs from the deployed one only by the claim =="
for f in generate-boleto; do
  diff <(grep -v -e 'orderGatewayExclusivity' "$f/index.ts" | python3 -c "
import sys,re
t=sys.stdin.read()
t=re.sub(r'    // Asaas x existing gateways \(migration 0103\).*?\n    }\n\n','',t,flags=re.S)
sys.stdout.write(t)") "$ROOT/supabase/functions/$f/index.ts" && echo "ok $f"
done
