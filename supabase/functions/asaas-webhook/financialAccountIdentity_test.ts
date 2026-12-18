// Synthetic only: fake database client, simulated provider answers, no network, no real credential.
// Regression of 18/12/2026: the subaccount is recognised by its provider id, never by the id of its local row.
import { assertEquals } from "jsr:@std/assert@1";
import { encryptSubaccountApiKey, hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import { createFinancialWebhookDeps, FINANCIAL_HOMOLOGATION_ACCOUNT, FINANCIAL_HOMOLOGATION_STORE } from "./financialWiring.ts";

const TOKEN = "synthetic-webhook-token-0000000000000000000000";
const MASTER = "synthetic-master-secret-with-more-than-32-chars";
const LOCAL_ROW = "33333333-3333-4333-8333-333333333333";
const ENV = (name: string) => ({ ASAAS_ENVIRONMENT: "sandbox", ASAAS_SUBACCOUNT_ENCRYPTION_KEY: MASTER } as Record<string, string>)[name];
const GATES = { enabled: true, officialReads: true };

async function world(row: Record<string, unknown>) {
  const hash = await hashWebhookAuthToken(TOKEN);
  const account = {
    store_id: FINANCIAL_HOMOLOGATION_STORE, environment: "sandbox", webhook_token_hash: hash,
    encrypted_api_key: await encryptSubaccountApiKey("$aact_synthetic_subaccount_key", MASTER), creation_attempt_token: null, ...row,
  } as Record<string, unknown>;
  const requests: string[] = [];
  const client = {
    from: () => {
      const filters: [string, unknown][] = [];
      const builder = {
        select: () => builder,
        eq: (column: string, value: unknown) => { filters.push([column, value]); return builder; },
        maybeSingle: () => Promise.resolve({ data: filters.every(([c, v]) => account[c] === v) ? account : null, error: null }),
      };
      return builder;
    },
    rpc: () => Promise.resolve({ data: null, error: null }),
  };
  const fetchImpl = ((input: Request | URL | string, init?: RequestInit) => {
    requests.push(`${init?.method ?? "GET"} ${new URL(String(input)).pathname}`);
    return Promise.resolve(new Response(JSON.stringify({ object: "payment", id: "pay_synthetic0001" }), { status: 200 }));
  }) as typeof fetch;
  return { hash, requests, deps: createFinancialWebhookDeps(client, ENV, fetchImpl, GATES)! };
}

Deno.test("account identity: local row id differs from the provider id and the token is still recognised", async () => {
  const w = await world({ id: LOCAL_ROW, asaas_account_id: FINANCIAL_HOMOLOGATION_ACCOUNT });
  assertEquals(await w.deps.findAccountByTokenHash(w.hash), { storeId: FINANCIAL_HOMOLOGATION_STORE, webhookTokenHash: w.hash });
  await w.deps.fetchOfficialPayment!(FINANCIAL_HOMOLOGATION_STORE, "pay_synthetic0001");
  assertEquals(w.requests, ["GET /v3/payments/pay_synthetic0001"]);
});

Deno.test("account identity: another provider account is refused even when its local row id equals the constant", async () => {
  const w = await world({ id: FINANCIAL_HOMOLOGATION_ACCOUNT, asaas_account_id: "44444444-4444-4444-8444-444444444444" });
  assertEquals(await w.deps.findAccountByTokenHash(w.hash), null);
  let refused = "";
  try { await w.deps.fetchOfficialPayment!(FINANCIAL_HOMOLOGATION_STORE, "pay_synthetic0001"); } catch (caught) { refused = (caught as Error).message; }
  assertEquals(refused, "ASAAS_FINANCIAL_ACCOUNT_UNAVAILABLE");
  assertEquals(w.requests, []);
});

Deno.test("account identity: unknown token, another store and a missing provider id are refused", async () => {
  const w = await world({ id: LOCAL_ROW, asaas_account_id: FINANCIAL_HOMOLOGATION_ACCOUNT });
  assertEquals(await w.deps.findAccountByTokenHash("0".repeat(64)), null);
  const other = await world({ id: LOCAL_ROW, asaas_account_id: FINANCIAL_HOMOLOGATION_ACCOUNT, store_id: "11111111-1111-4111-8111-111111111111" });
  assertEquals(await other.deps.findAccountByTokenHash(other.hash), null);
  const missing = await world({ id: LOCAL_ROW, asaas_account_id: null });
  assertEquals(await missing.deps.findAccountByTokenHash(missing.hash), null);
});
