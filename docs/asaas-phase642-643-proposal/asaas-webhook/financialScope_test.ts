// Synthetic only: fake database client that answers the scope question as migration 0104 does, simulated provider,
// no network, no real credential. Phases 6.4.2/6.4.3: Sandbox subaccounts authorized one by one by the Master.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { encryptSubaccountApiKey, hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import { reconcileAsaasCharge, routeAsaasWebhook } from "./financialWebhook.ts";
import {
  createFinancialWebhookDeps, FINANCIAL_HOMOLOGATION_ACCOUNT, FINANCIAL_HOMOLOGATION_STORE, FINANCIAL_RECOVERY_HEADER, FINANCIAL_RECOVERY_JOB,
  handleFinancialRecoveryJob, handleManualFinancialRecovery,
} from "./financialWiring.ts";
import type { AsaasWebhookDeps } from "./webhook.ts";

const HOMOLOG = FINANCIAL_HOMOLOGATION_STORE;
const SHOP = "44444444-4444-4444-8444-444444444444";      // commercial store, authorized by the Master
const CLOSED = "55555555-5555-4555-8555-555555555555";    // commercial store with a subaccount, not authorized
const PROD = "66666666-6666-4666-8666-666666666666";      // store whose only subaccount is Production
const ADMIN = "11111111-1111-4111-8111-111111111111";
const MASTER = "synthetic-master-secret-with-more-than-32-chars";
const ROW = "99999999-9999-4999-8999-999999999999";
const PAY = "pay_synthetic0001";
const TOKENS: Record<string, string> = {
  [HOMOLOG]: "synthetic-webhook-token-homologation-000000000", [SHOP]: "synthetic-webhook-token-of-the-shop-00000000",
  [CLOSED]: "synthetic-webhook-token-closed-store-0000000000", [PROD]: "synthetic-webhook-token-production-store-00000",
};
const KEYS: Record<string, string> = { [HOMOLOG]: "$aact_synthetic_homologation", [SHOP]: "$aact_synthetic_shop", [CLOSED]: "$aact_synthetic_closed", [PROD]: "$aact_synthetic_prod" };
const SANDBOX = (name: string) => ({ ASAAS_ENVIRONMENT: "sandbox", ASAAS_SUBACCOUNT_ENCRYPTION_KEY: MASTER } as Record<string, string>)[name];
const GATES = { enabled: true, officialReads: true };

const payment = (extra: Record<string, unknown> = {}) => ({
  object: "payment", id: PAY, customer: "cus_synthetic01", billingType: "BOLETO", status: "PENDING", value: 150.5, netValue: 148.51,
  originalValue: null, dueDate: "2027-01-10", originalDueDate: "2027-01-10", deleted: false, ...extra,
});
const paymentEvent = (extra: Record<string, unknown> = {}) => ({
  id: "evt_synthetic&1", event: "PAYMENT_CONFIRMED", dateCreated: "2027-01-05 10:00:00", account: { id: "acc-synthetic", ownerId: null }, payment: payment(), ...extra,
});
const request = (content: unknown, token: string) =>
  new Request("https://backend.example.test", { method: "POST", headers: { "asaas-access-token": token }, body: JSON.stringify(content) });

interface Row { id: string; store_id: string; environment: string; asaas_account_id: string | null; webhook_token_hash: string; encrypted_api_key: string; creation_attempt_token: string | null }

/** Fake database. The scope answer follows the rule of migration 0104 over the rows and the authorization set. */
async function world(rpcAnswers: Record<string, unknown> = {}, options: { authorized?: string[]; sent?: string[]; scopeFails?: boolean } = {}) {
  const authorized = new Set(options.authorized ?? [SHOP]);
  const sent = new Set(options.sent ?? []);
  const hashes: Record<string, string> = {};
  for (const store of Object.keys(TOKENS)) hashes[store] = await hashWebhookAuthToken(TOKENS[store]);
  const row = async (store: string, environment: string, account: string | null): Promise<Row> => ({
    id: `aaaaaaaa-aaaa-4aaa-8aaa-${store.slice(24)}`, store_id: store, environment, asaas_account_id: account, webhook_token_hash: hashes[store],
    encrypted_api_key: await encryptSubaccountApiKey(KEYS[store], MASTER), creation_attempt_token: null,
  });
  const accounts: Row[] = [
    await row(HOMOLOG, "sandbox", FINANCIAL_HOMOLOGATION_ACCOUNT), await row(SHOP, "sandbox", "acc-shop"),
    await row(CLOSED, "sandbox", "acc-closed"), await row(PROD, "production", "acc-prod"),
  ];
  const scopeAnswer = (args: Record<string, unknown>) => {
    const store = args.p_store_id as string | null, hash = args.p_webhook_token_hash as string | null;
    if ((store === null) === (hash === null)) return { state: "forbidden" };
    const a = accounts.find((r) => r.environment === "sandbox" && (store !== null ? r.store_id === store : r.webhook_token_hash === hash));
    if (!a || !a.asaas_account_id) return { state: "forbidden" };
    const ok = a.store_id === HOMOLOG ? a.asaas_account_id === FINANCIAL_HOMOLOGATION_ACCOUNT
      : a.asaas_account_id !== FINANCIAL_HOMOLOGATION_ACCOUNT && (authorized.has(a.store_id) || sent.has(a.store_id));
    return ok ? { state: "allowed", storeId: a.store_id, environment: "sandbox", asaasAccountId: a.asaas_account_id, webhookTokenHash: a.webhook_token_hash } : { state: "forbidden" };
  };
  const rpc: { name: string; args: Record<string, unknown> }[] = [];
  const reads: string[] = [];
  const client = {
    from: (table: string) => {
      const filters: [string, unknown][] = [];
      const builder = {
        select: () => builder,
        eq: (column: string, value: unknown) => { filters.push([column, value]); return builder; },
        maybeSingle: () => {
          reads.push(table);
          const found = table === "store_asaas_accounts" ? accounts.filter((r) => filters.every(([c, v]) => (r as unknown as Record<string, unknown>)[c] === v)) : [];
          return Promise.resolve({ data: found[0] ?? null, error: null });
        },
      };
      return builder;
    },
    rpc: (name: string, args: Record<string, unknown>) => {
      rpc.push({ name, args });
      if (name === "resolve_asaas_financial_webhook_scope") {
        return Promise.resolve(options.scopeFails ? { data: null, error: { message: "failed" } } : { data: scopeAnswer(args), error: null });
      }
      return Promise.resolve({ data: name in rpcAnswers ? rpcAnswers[name] : null, error: null });
    },
  };
  const fetched: { url: string; method: string; token: string | null }[] = [];
  const provider: typeof fetch = (input, init) => {
    const url = new URL(String(input));
    fetched.push({ url: url.toString(), method: String(init?.method), token: new Headers(init?.headers).get("access_token") });
    const body = url.pathname.endsWith("/refunds") ? { object: "list", hasMore: false, totalCount: 0, limit: 100, offset: 0, data: [] } : payment({ status: "RECEIVED" });
    return Promise.resolve(new Response(JSON.stringify(body), { status: 200, headers: { "Content-Type": "application/json" } }));
  };
  const applied: string[] = [];
  const account: AsaasWebhookDeps = {
    findAccountByTokenHash: () => Promise.resolve(null),
    apply: (input) => { applied.push(input.eventType); return Promise.resolve({ state: "processed" }); },
    reconcileEvents: () => Promise.resolve({ state: "processed" }),
  };
  const work = () => rpc.filter((c) => c.name !== "resolve_asaas_financial_webhook_scope");
  return { client, rpc, work, reads, fetched, provider, applied, account, accounts, hashes, authorized, sent };
}
const RECORDED = { record_asaas_financial_webhook_event: { state: "recorded", eventRowId: ROW }, process_asaas_financial_webhook_event: { state: "processed", changed: false } };

Deno.test("homologation preserved: its token is accepted and the event is stored for the homologation store", async () => {
  const w = await world(RECORDED, { authorized: [] });
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES);
  assertEquals((await routeAsaasWebhook(request(paymentEvent(), TOKENS[HOMOLOG]), { account: w.account, financial })).body, { received: true, processed: true });
  assertEquals(w.work().map((c) => [c.name, c.args.p_store_id]), [["record_asaas_financial_webhook_event", HOMOLOG], ["process_asaas_financial_webhook_event", HOMOLOG]]);
  assertEquals(w.work()[0].args.p_webhook_token_hash, w.hashes[HOMOLOG]);
  assertEquals([w.reads.length, w.fetched.length, w.applied.length], [0, 0, 0]);
});

Deno.test("authorized commercial subaccount: its own token is accepted and the event is stored for its own store only", async () => {
  const w = await world(RECORDED);
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES);
  // The body claims another store, another environment and another account: ignored.
  const forged = paymentEvent({ store_id: HOMOLOG, storeId: HOMOLOG, environment: "production", account: { id: FINANCIAL_HOMOLOGATION_ACCOUNT, ownerId: null } });
  assertEquals((await routeAsaasWebhook(request(forged, TOKENS[SHOP]), { account: w.account, financial })).body, { received: true, processed: true });
  assertEquals(w.work().map((c) => [c.name, c.args.p_store_id]), [["record_asaas_financial_webhook_event", SHOP], ["process_asaas_financial_webhook_event", SHOP]]);
  assertEquals(w.work()[0].args.p_webhook_token_hash, w.hashes[SHOP]);
  assert(!JSON.stringify(w.work()[0].args.p_payload).includes("production"));
  assertEquals(w.fetched.length, 0);
});

Deno.test("not authorized, Production-only, unknown and malformed tokens: 401, nothing stored, read or fetched", async () => {
  const w = await world(RECORDED);
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES);
  for (const token of [TOKENS[CLOSED], TOKENS[PROD], "x".repeat(40), "short", ""]) {
    assertEquals(await routeAsaasWebhook(request(paymentEvent(), token), { account: w.account, financial }), { status: 401, body: { received: false, error: "invalid_token" } });
  }
  assertEquals([w.work().length, w.reads.length, w.fetched.length, w.applied.length], [0, 0, 0, 0]);
});

Deno.test("scope question fails or answers incompletely: refused (fail-closed), homologation included", async () => {
  const failing = await world(RECORDED, { scopeFails: true });
  const closed = createFinancialWebhookDeps(failing.client, SANDBOX, failing.provider, GATES);
  for (const store of [HOMOLOG, SHOP]) assertEquals((await routeAsaasWebhook(request(paymentEvent(), TOKENS[store]), { account: failing.account, financial: closed })).status, 401);
  assertEquals(failing.work().length, 0);
  const answers: unknown[] = [null, {}, { state: "allowed" }, { state: "allowed", storeId: SHOP, environment: "production", asaasAccountId: "acc-shop" },
    { state: "allowed", storeId: SHOP, environment: "sandbox", asaasAccountId: "" }, { state: "allowed", storeId: "not-a-uuid", environment: "sandbox", asaasAccountId: "acc-shop" },
    // The homologation pair is also enforced in code: neither half is accepted with another partner.
    { state: "allowed", storeId: HOMOLOG, environment: "sandbox", asaasAccountId: "acc-other" },
    { state: "allowed", storeId: SHOP, environment: "sandbox", asaasAccountId: FINANCIAL_HOMOLOGATION_ACCOUNT },
    // An answer for another store or another token than the one asked.
    { state: "allowed", storeId: CLOSED, environment: "sandbox", asaasAccountId: "acc-closed", webhookTokenHash: "0".repeat(64) }];
  for (const answer of answers) {
    const calls: string[] = [];
    const client = { from: () => { throw new Error("no table read expected"); }, rpc: (name: string) => { calls.push(name); return Promise.resolve({ data: name.startsWith("resolve_") ? answer : { state: "recorded" }, error: null }); } };
    const d = createFinancialWebhookDeps(client, SANDBOX, failing.provider, GATES)!;
    assertEquals(await d.findAccountByTokenHash(failing.hashes[SHOP]), null);
    assertEquals(await d.storeAllowed(SHOP), false);
    let refused = false;
    try { await d.process(SHOP, ROW); } catch { refused = true; }
    assert(refused);
    assert(calls.every((name) => name === "resolve_asaas_financial_webhook_scope"));
  }
});

Deno.test("store scope: no database function and no provider call for a store the database does not allow", async () => {
  const w = await world({ list_asaas_financial_recovery_stores: { state: "listed", stores: [CLOSED, SHOP, PROD, HOMOLOG, 7, "x"] } });
  const d = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES)!;
  for (const store of [CLOSED, PROD, "00000000-0000-4000-8000-000000000000", "not-a-uuid"]) {
    const attempts = [
      () => d.record({ storeId: store, webhookTokenHash: "0".repeat(64), event: { eventId: "e", eventType: "PAYMENT_CONFIRMED", accountId: "a", paymentId: PAY, eventCreatedAt: null, payload: {}, payloadHash: "0".repeat(64) } }),
      () => d.process(store, ROW), () => d.recover(store), () => d.beginReconciliation(store, PAY), () => d.applySnapshot(store, PAY, {}, 1),
      () => d.fetchOfficialPayment!(store, PAY), () => d.fetchOfficialRefunds!(store, PAY, 0, 100),
    ];
    for (const attempt of attempts) {
      let refused = "";
      try { await attempt(); } catch (caught) { refused = (caught as Error).message; }
      assertEquals(refused, "ASAAS_FINANCIAL_STORE_NOT_ALLOWED");
    }
  }
  assertEquals([w.work().length, w.reads.length, w.fetched.length], [0, 0, 0]);
  assertEquals(await d.listRecoveryStores!(20), { state: "listed", stores: [SHOP, HOMOLOG] });
});

Deno.test("official reads: each store is read with its own subaccount credential, Sandbox host, GET only", async () => {
  const w = await world({ begin_asaas_charge_reconciliation: { state: "ready", revision: 7 }, apply_asaas_charge_provider_snapshot: { state: "reconciled" } });
  const d = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES)!;
  assertEquals(await reconcileAsaasCharge(d, SHOP, PAY), "reconciled");
  assertEquals(await reconcileAsaasCharge(d, HOMOLOG, PAY), "reconciled");
  assert(w.fetched.every((f) => f.method === "GET" && f.url.startsWith("https://api-sandbox.asaas.com/v3/payments/")));
  assertEquals(w.fetched.map((f) => f.token), [KEYS[SHOP], KEYS[SHOP], KEYS[HOMOLOG], KEYS[HOMOLOG]]);
  assertEquals(w.work().map((c) => [c.name, c.args.p_store_id]), [
    ["begin_asaas_charge_reconciliation", SHOP], ["apply_asaas_charge_provider_snapshot", SHOP],
    ["begin_asaas_charge_reconciliation", HOMOLOG], ["apply_asaas_charge_provider_snapshot", HOMOLOG]]);
  assert(!JSON.stringify(w.rpc).includes("$aact_"));
});

Deno.test("official reads: the subaccount row must be the one the database allowed; a swapped or unfinished row is refused", async () => {
  for (const change of [{ asaas_account_id: "acc-swapped" }, { creation_attempt_token: ROW }, { encrypted_api_key: null }]) {
    const w = await world();
    const d = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES)!;
    assertEquals(await d.storeAllowed(SHOP), true);
    Object.assign(w.accounts.find((r) => r.store_id === SHOP)!, change);   // changes after the scope answer
    let refused = "";
    try { await d.fetchOfficialPayment!(SHOP, PAY); } catch (caught) { refused = (caught as Error).message; }
    assertEquals(refused, "ASAAS_FINANCIAL_ACCOUNT_UNAVAILABLE");
    assertEquals(w.fetched.length, 0);
  }
});

Deno.test("authorization withdrawn: closed for a store that never issued, still received for a store with a boleto already sent", async () => {
  const never = await world(RECORDED, { authorized: [] });
  assertEquals((await routeAsaasWebhook(request(paymentEvent(), TOKENS[SHOP]), { account: never.account, financial: createFinancialWebhookDeps(never.client, SANDBOX, never.provider, GATES) })).status, 401);
  assertEquals(never.work().length, 0);
  const issued = await world(RECORDED, { authorized: [], sent: [SHOP] });
  assertEquals((await routeAsaasWebhook(request(paymentEvent(), TOKENS[SHOP]), { account: issued.account, financial: createFinancialWebhookDeps(issued.client, SANDBOX, issued.provider, GATES) })).body,
    { received: true, processed: true });
  assertEquals(issued.work()[0].args.p_store_id, SHOP);
});

Deno.test("Production stays blocked: any environment but exactly Sandbox closes the whole path (503, nothing asked)", async () => {
  const w = await world(RECORDED);
  for (const value of ["production", "PRODUCTION", "", undefined, "Sandbox", "sandbox2"]) {
    const env = (name: string) => name === "ASAAS_ENVIRONMENT" ? value : MASTER;
    const financial = createFinancialWebhookDeps(w.client, env, w.provider, GATES);
    assertEquals(financial, null);
    assertEquals((await routeAsaasWebhook(request(paymentEvent(), TOKENS[SHOP]), { account: w.account, financial })).status, 503);
  }
  assertEquals(createFinancialWebhookDeps(w.client, SANDBOX, w.provider, { enabled: false, officialReads: true }), null);
  assertEquals([w.rpc.length, w.reads.length, w.fetched.length], [0, 0, 0]);
});

Deno.test("database contract: the scope call uses exactly the parameter names of the proposed migration 0104", async () => {
  const sql = await Deno.readTextFile(new URL("../../../docs/asaas-phase642-643-migration-0104-proposal.sql", import.meta.url));
  const match = sql.match(/CREATE FUNCTION public\.resolve_asaas_financial_webhook_scope\(([^)]*)\)/);
  assert(match);
  const w = await world();
  const d = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES)!;
  await d.storeAllowed(SHOP);
  await d.findAccountByTokenHash(w.hashes[SHOP]);
  assertEquals(w.rpc.length, 2);
  for (const made of w.rpc) assertEquals(Object.keys(made.args).sort(), match[1].split(",").map((part) => part.trim().split(/\s+/)[0]).sort());
  assertEquals(w.rpc.map((c) => [c.args.p_store_id, c.args.p_webhook_token_hash]), [[SHOP, null], [null, w.hashes[SHOP]]]);
});

const manual = (body: unknown) => new Request("https://backend.example.test", {
  method: "POST", headers: { [FINANCIAL_RECOVERY_HEADER]: "manual", Authorization: "Bearer synthetic-session" }, body: JSON.stringify(body),
});
const adminDeps = { getUserId: () => Promise.resolve(ADMIN), isAdmin: () => Promise.resolve(true) };

Deno.test("manual recovery: the Master recovers an allowed store; other stores, Production and non-administrators are refused", async () => {
  const w = await world({ recover_asaas_financial_webhook_events: { state: "recovered", examined: 1, finished: 1, remaining: 0, reconcile: [] } });
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES);
  const ask = (storeId: unknown, environment = "sandbox", deps = adminDeps) =>
    handleManualFinancialRecovery(manual({ action: "recover_financial_events", storeId, environment }), { ...deps, financial });
  for (const store of [CLOSED, PROD, "not-a-uuid", null]) assertEquals(await ask(store), { status: 403, body: { ok: false, error: "forbidden" } });
  assertEquals((await ask(SHOP, "production")).body, { ok: false, error: "ASAAS_PRODUCTION_BLOCKED" });
  assertEquals((await ask(SHOP, "sandbox", { getUserId: () => Promise.resolve(ADMIN), isAdmin: () => Promise.resolve(false) })).status, 403);
  assertEquals(w.work().length, 0);
  for (const store of [SHOP, HOMOLOG]) {
    assertEquals(await ask(store), { status: 200, body: { ok: true, state: "recovered", environment: "sandbox", storeId: store, stores: 1, batches: 1, examined: 1, finished: 1, reconciled: 0, remaining: 0 } });
  }
  assertEquals(w.work().map((c) => [c.name, c.args.p_store_id]), [["recover_asaas_financial_webhook_events", SHOP], ["recover_asaas_financial_webhook_events", HOMOLOG]]);
  assertEquals(w.fetched.length, 0);
  // Path closed: homologation keeps its earlier answer, any other store is simply refused.
  assertEquals((await handleManualFinancialRecovery(manual({ action: "recover_financial_events", storeId: HOMOLOG, environment: "sandbox" }), { ...adminDeps, financial: null })).status, 503);
  assertEquals((await handleManualFinancialRecovery(manual({ action: "recover_financial_events", storeId: SHOP, environment: "sandbox" }), { ...adminDeps, financial: null })).status, 403);
});

Deno.test("recovery job body: job token required; only stores the database allows are recovered", async () => {
  const w = await world({
    list_asaas_financial_recovery_stores: { state: "listed", stores: [CLOSED, SHOP, HOMOLOG] },
    recover_asaas_financial_webhook_events: { state: "recovered", examined: 2, finished: 2, remaining: 0, reconcile: [] },
  });
  const seen: string[] = [];
  const verifyJobToken = (job: string, token: string) => { seen.push(job); return Promise.resolve(token === "job-token"); };
  const job = (token: string | null) => new Request("https://backend.example.test", { method: "POST", headers: token === null ? {} : { "x-internal-job-token": token } });
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.provider, GATES);
  assertEquals((await handleFinancialRecoveryJob(job(null), { verifyJobToken, financial })).status, 401);
  assertEquals((await handleFinancialRecoveryJob(job("wrong"), { verifyJobToken, financial })).status, 401);
  assertEquals((await handleFinancialRecoveryJob(job("job-token"), { verifyJobToken, financial: null })).status, 503);
  assertEquals(w.rpc.length, 0);
  assertEquals(await handleFinancialRecoveryJob(job("job-token"), { verifyJobToken, financial }), { status: 200, body: { stores: 2, batches: 2, examined: 4, finished: 4, reconciled: 0, remaining: 0 } });
  assertEquals(w.work().filter((c) => c.name.startsWith("recover_")).map((c) => c.args.p_store_id), [SHOP, HOMOLOG]);
  assert(seen.every((name) => name === FINANCIAL_RECOVERY_JOB));
});
