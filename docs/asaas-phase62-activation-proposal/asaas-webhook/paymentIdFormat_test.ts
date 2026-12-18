// Payment id format (migration 0102) on the webhook path: parsing, storage arguments and official reads. No network.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { encryptSubaccountApiKey, hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import { parseFinancialWebhook, sanitizePayment } from "./financialEvents.ts";
import { handleAsaasFinancialWebhook } from "./financialWebhook.ts";
import { createFinancialWebhookDeps, FINANCIAL_HOMOLOGATION_ACCOUNT, FINANCIAL_HOMOLOGATION_STORE } from "./financialWiring.ts";

const TOKEN = "synthetic-webhook-token-0000000000000000000000";
const MASTER = "synthetic-master-secret-with-more-than-32-chars";
const NEW_ID = "pay_5_k42m913abcdef6";
const ENV = (name: string) => ({ ASAAS_ENVIRONMENT: "sandbox", ASAAS_SUBACCOUNT_ENCRYPTION_KEY: MASTER } as Record<string, string>)[name];
const payment = (id: unknown, extra: Record<string, unknown> = {}) => ({ object: "payment", id, customer: "cus_synthetic01", billingType: "BOLETO", status: "PENDING",
  value: 10, netValue: 9.01, originalValue: null, dueDate: "2027-01-10", originalDueDate: "2027-01-10", deleted: false, ...extra });
const event = (id: unknown, type = "PAYMENT_CREATED") => ({ id: "evt_synthetic&1", event: type, dateCreated: "2027-01-05 10:00:00",
  account: { id: FINANCIAL_HOMOLOGATION_ACCOUNT, ownerId: null }, payment: payment(id) });

async function world() {
  const hash = await hashWebhookAuthToken(TOKEN);
  const account = { id: "33333333-3333-4333-8333-333333333333", store_id: FINANCIAL_HOMOLOGATION_STORE, environment: "sandbox", webhook_token_hash: hash,
    asaas_account_id: FINANCIAL_HOMOLOGATION_ACCOUNT, encrypted_api_key: await encryptSubaccountApiKey("$aact_synthetic_subaccount_key", MASTER), creation_attempt_token: null } as Record<string, unknown>;
  const rpc: { name: string; args: Record<string, unknown> }[] = [];
  const requests: string[] = [];
  const client = {
    from: () => {
      const filters: [string, unknown][] = [];
      const builder = { select: () => builder, eq: (c: string, v: unknown) => { filters.push([c, v]); return builder; },
        maybeSingle: () => Promise.resolve({ data: filters.every(([c, v]) => account[c] === v) ? account : null, error: null }) };
      return builder;
    },
    rpc: (name: string, args: Record<string, unknown>) => {
      rpc.push({ name, args });
      if (name === "record_asaas_financial_webhook_event") return Promise.resolve({ data: { state: "recorded", eventRowId: "99999999-9999-4999-8999-999999999999" }, error: null });
      if (name === "process_asaas_financial_webhook_event") return Promise.resolve({ data: { state: "reconciliation_required", paymentId: args.p_payment_id ?? NEW_ID }, error: null });
      if (name === "begin_asaas_charge_reconciliation") return Promise.resolve({ data: { state: "ready", revision: 4 }, error: null });
      if (name === "apply_asaas_charge_provider_snapshot") return Promise.resolve({ data: { state: "reconciled" }, error: null });
      return Promise.resolve({ data: { state: "recovered", examined: 0, reconcile: [] }, error: null });
    },
  };
  const fetchImpl = ((input: Request | URL | string, init?: RequestInit) => {
    const url = new URL(String(input));
    requests.push(`${init?.method ?? "GET"} ${url.host}${url.pathname}`);
    const body = url.pathname.endsWith("/refunds") ? { object: "list", hasMore: false, totalCount: 0, limit: 100, offset: 0, data: [] } : payment(NEW_ID);
    return Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
  }) as typeof fetch;
  return { rpc, requests, deps: createFinancialWebhookDeps(client, ENV, fetchImpl, { enabled: true, officialReads: true })! };
}

Deno.test("payment id: the sanitized payment keeps earlier and new formats and drops invalid ids", async () => {
  for (const id of ["pay_abc123456", NEW_ID, `pay_${"a".repeat(64)}`]) assertEquals(sanitizePayment(payment(id))?.id, id);
  for (const id of ["pay_abc12", `pay_${"a".repeat(65)}`, "PAY_abc123456", "pay_abc-123456", "pay_abc 123456", "pay_abc.123456", "", null]) assertEquals(sanitizePayment(payment(id)), null);
  const parsed = await parseFinancialWebhook(event(NEW_ID));
  assertEquals([parsed?.paymentId, (parsed?.payload.payment as { id: string }).id], [NEW_ID, NEW_ID]);
});

Deno.test("payment id: a new-format notification is stored with its payment id and reconciled by official GET only", async () => {
  const w = await world();
  const req = new Request("https://backend.example.test", { method: "POST", headers: { "asaas-access-token": TOKEN }, body: JSON.stringify(event(NEW_ID, "PAYMENT_CONFIRMED")) });
  const result = await handleAsaasFinancialWebhook(req, w.deps);
  assertEquals([result.status, result.body], [200, { received: true, reconciled: true }]);
  assertEquals(w.rpc[0].args.p_payment_id, NEW_ID);
  assertEquals(w.rpc.find((call) => call.name === "begin_asaas_charge_reconciliation")?.args, { p_store_id: FINANCIAL_HOMOLOGATION_STORE, p_payment_id: NEW_ID });
  assertEquals(w.requests, [`GET api-sandbox.asaas.com/v3/payments/${NEW_ID}`]);
});

Deno.test("payment id: official reads refuse an invalid id before any request", async () => {
  const w = await world();
  for (const id of ["pay_abc-123456", "pay_abc/../x", "pay_abc 123456", "pay_abc?x=1"]) {
    let refused = "";
    try { await w.deps.fetchOfficialPayment!(FINANCIAL_HOMOLOGATION_STORE, id); } catch (caught) { refused = (caught as Error).message; }
    assertEquals(refused, "ASAAS_FINANCIAL_INVALID_PAYMENT");
  }
  assert(w.requests.length === 0);
});
