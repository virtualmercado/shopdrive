// Synthetic only: fake database client, simulated provider answers, no network, no credential.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { encryptSubaccountApiKey, hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import { reconcileAsaasCharge, routeAsaasWebhook } from "./financialWebhook.ts";
import {
  createFinancialWebhookDeps, FINANCIAL_HOMOLOGATION_ACCOUNT, FINANCIAL_HOMOLOGATION_STORE, FINANCIAL_OFFICIAL_READS_ENABLED,
  FINANCIAL_RECOVERY_JOB, FINANCIAL_WEBHOOK_EXECUTION_ENABLED, handleFinancialRecoveryJob,
} from "./financialWiring.ts";
import type { AsaasWebhookDeps } from "./webhook.ts";

const TOKEN = "synthetic-webhook-token-0000000000000000000000";
const OTHER_TOKEN = "synthetic-webhook-token-of-another-store-00000";
const OTHER_STORE = "11111111-1111-4111-8111-111111111111";
const OTHER_ACCOUNT = "22222222-2222-4222-8222-222222222222";
const MASTER = "synthetic-master-secret-with-more-than-32-chars";
const API_KEY = "$aact_synthetic_subaccount_key";
const ROW = "99999999-9999-4999-8999-999999999999";
const PAY = "pay_synthetic0001";
const SANDBOX = (name: string) => ({ ASAAS_ENVIRONMENT: "sandbox", ASAAS_SUBACCOUNT_ENCRYPTION_KEY: MASTER } as Record<string, string>)[name];

const payment = (extra: Record<string, unknown> = {}) => ({
  object: "payment", id: PAY, customer: "cus_synthetic01", billingType: "BOLETO", status: "PENDING", value: 150.5, netValue: 148.51,
  originalValue: null, dueDate: "2027-01-10", originalDueDate: "2027-01-10", deleted: false, ...extra,
});
const paymentEvent = (event = "PAYMENT_CONFIRMED", id = "evt_synthetic&1") => ({
  id, event, dateCreated: "2027-01-05 10:00:00", account: { id: "acc-synthetic", ownerId: null }, payment: payment(),
});
const accountEvent = (id = "evt_account&1") => ({
  id, event: "ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED", account: { id: "acc-synthetic" },
  accountStatus: { commercialInfo: "APPROVED", bankAccountInfo: "APPROVED", documentation: "APPROVED", general: "APPROVED" },
});
const request = (content: unknown, token = TOKEN, method = "POST") =>
  new Request("https://backend.example.test", { method, headers: { "asaas-access-token": token }, body: method === "POST" ? JSON.stringify(content) : undefined });

/** Fake database: two subaccounts (homologation and another store) and scripted RPC answers. */
async function world(rpcAnswers: Record<string, unknown> = {}) {
  const hash = await hashWebhookAuthToken(TOKEN);
  const otherHash = await hashWebhookAuthToken(OTHER_TOKEN);
  const encrypted = await encryptSubaccountApiKey(API_KEY, MASTER);
  const accounts = [
    { id: "33333333-3333-4333-8333-333333333333", store_id: FINANCIAL_HOMOLOGATION_STORE, environment: "sandbox", webhook_token_hash: hash,
      asaas_account_id: FINANCIAL_HOMOLOGATION_ACCOUNT, encrypted_api_key: encrypted, creation_attempt_token: null },
    { id: OTHER_ACCOUNT, store_id: OTHER_STORE, environment: "sandbox", webhook_token_hash: otherHash,
      asaas_account_id: "acc-other", encrypted_api_key: encrypted, creation_attempt_token: null },
  ];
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
          if (table !== "store_asaas_accounts") return Promise.resolve({ data: null, error: { message: "unexpected table" } });
          const found = accounts.filter((row) => filters.every(([c, v]) => (row as Record<string, unknown>)[c] === v));
          return Promise.resolve({ data: found[0] ?? null, error: null });
        },
      };
      return builder;
    },
    rpc: (name: string, args: Record<string, unknown>) => {
      rpc.push({ name, args });
      const answer = name in rpcAnswers ? rpcAnswers[name] : null;
      return Promise.resolve(answer instanceof Error ? { data: null, error: { message: "failed" } } : { data: answer, error: null });
    },
  };
  const fetched: { url: string; method: string; token: string | null }[] = [];
  const provider = (answers: (url: URL) => unknown): typeof fetch => (input, init) => {
    const url = new URL(String(input));
    fetched.push({ url: url.toString(), method: String(init?.method), token: new Headers(init?.headers).get("access_token") });
    return Promise.resolve(new Response(JSON.stringify(answers(url)), { status: 200, headers: { "Content-Type": "application/json" } }));
  };
  const noNetwork: typeof fetch = (input) => { fetched.push({ url: String(input), method: "?", token: null }); return Promise.reject(new Error("network forbidden")); };
  const applied: string[] = [];
  const account: AsaasWebhookDeps = {
    findAccountByTokenHash: (h) => Promise.resolve(h === hash ? { storeId: FINANCIAL_HOMOLOGATION_STORE, webhookTokenHash: hash } : null),
    apply: (input) => { applied.push(input.eventType); return Promise.resolve({ state: "processed" }); },
    reconcileEvents: () => Promise.resolve({ state: "processed" }),
  };
  return { client, rpc, reads, fetched, provider, noNetwork, applied, account, hash };
}

Deno.test("default gates: both execution switches are off in the code that would be deployed", () => {
  assertEquals(FINANCIAL_WEBHOOK_EXECUTION_ENABLED, false);
  assertEquals(FINANCIAL_OFFICIAL_READS_ENABLED, false);
});

Deno.test("closed by default: PAYMENT_* is refused with 503, nothing is read, stored or fetched; account events continue", async () => {
  const w = await world();
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork);
  assertEquals(financial, null);
  for (const type of ["PAYMENT_CREATED", "PAYMENT_CONFIRMED", "PAYMENT_RECEIVED", "PAYMENT_REFUNDED", "PAYMENT_UNKNOWN_FUTURE"]) {
    assertEquals(await routeAsaasWebhook(request(paymentEvent(type)), { account: w.account, financial }),
      { status: 503, body: { received: false, error: "financial_processing_unavailable" } });
  }
  assertEquals([w.rpc.length, w.reads.length, w.fetched.length, w.applied.length], [0, 0, 0, 0]);
  assertEquals((await routeAsaasWebhook(request(accountEvent()), { account: w.account, financial })).body, { received: true, processed: true });
  assertEquals(w.applied, ["ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED"]);
  assertEquals([w.rpc.length, w.fetched.length], [0, 0]);
});

Deno.test("enabled but not exactly Sandbox: the financial path stays closed", async () => {
  const w = await world();
  for (const value of ["production", "PRODUCTION", "", undefined, "Sandbox", "sandbox2"]) {
    const env = (name: string) => name === "ASAAS_ENVIRONMENT" ? value : MASTER;
    assertEquals(createFinancialWebhookDeps(w.client, env, w.noNetwork, { enabled: true, officialReads: true }), null);
  }
  assert(createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork, { enabled: true, officialReads: false }) !== null);
});

Deno.test("authentication: only the homologation subaccount token is accepted; another store's valid token is refused", async () => {
  const w = await world({ record_asaas_financial_webhook_event: { state: "recorded", eventRowId: ROW }, process_asaas_financial_webhook_event: { state: "processed", changed: false } });
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork, { enabled: true, officialReads: false });
  for (const token of [OTHER_TOKEN, "x".repeat(40), "short", ""]) {
    assertEquals((await routeAsaasWebhook(request(paymentEvent(), token), { account: w.account, financial })).status, 401);
  }
  assertEquals(w.rpc.length, 0);
  assertEquals((await routeAsaasWebhook(request(paymentEvent()), { account: w.account, financial })).body, { received: true, processed: true });
  assertEquals(w.rpc.map((c) => c.name), ["record_asaas_financial_webhook_event", "process_asaas_financial_webhook_event"]);
  // Store, account and hash come from the authenticated subaccount, never from the body.
  assertEquals(w.rpc[0].args.p_store_id, FINANCIAL_HOMOLOGATION_STORE);
  assertEquals(w.rpc[0].args.p_webhook_token_hash, w.hash);
  assertEquals(w.rpc[0].args.p_payment_id, PAY);
  assertEquals([w.applied.length, w.fetched.length], [0, 0]);
});

Deno.test("store scope: no database function is called for a store other than homologation", async () => {
  const w = await world({ list_asaas_financial_recovery_stores: { state: "listed", stores: [OTHER_STORE, FINANCIAL_HOMOLOGATION_STORE, 7] } });
  const d = createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork, { enabled: true, officialReads: true })!;
  const attempts = [
    () => d.process(OTHER_STORE, ROW), () => d.recover(OTHER_STORE), () => d.beginReconciliation(OTHER_STORE, PAY),
    () => d.applySnapshot(OTHER_STORE, PAY, {}, 1), () => d.fetchOfficialPayment!(OTHER_STORE, PAY), () => d.fetchOfficialRefunds!(OTHER_STORE, PAY, 0, 100),
  ];
  for (const attempt of attempts) {
    let refused = false;
    try { await attempt(); } catch { refused = true; }
    assert(refused);
  }
  assertEquals([w.rpc.length, w.fetched.length], [0, 0]);
  assertEquals(await d.listRecoveryStores!(20), { state: "listed", stores: [FINANCIAL_HOMOLOGATION_STORE] });
});

Deno.test("database contract: every call uses exactly the parameter names of the applied migration 0100", async () => {
  const sql = await Deno.readTextFile(new URL("../../../docs/asaas-phase62-migration-0100-proposal.sql", import.meta.url));
  const signature = (name: string) => {
    const match = sql.match(new RegExp(`CREATE FUNCTION public\\.${name}\\(([^)]*)\\)`));
    assert(match, name);
    return match[1].split(",").map((part) => part.trim().split(/\s+/)[0]).sort();
  };
  const w = await world();
  const d = createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork, { enabled: true, officialReads: false })!;
  await d.record({ storeId: FINANCIAL_HOMOLOGATION_STORE, webhookTokenHash: w.hash,
    event: { eventId: "e", eventType: "PAYMENT_CONFIRMED", accountId: "a", paymentId: PAY, eventCreatedAt: null, payload: {}, payloadHash: "0".repeat(64) } });
  await d.process(FINANCIAL_HOMOLOGATION_STORE, ROW);
  await d.recover(FINANCIAL_HOMOLOGATION_STORE, { limit: 10 });
  await d.listRecoveryStores!(20);
  await d.beginReconciliation(FINANCIAL_HOMOLOGATION_STORE, PAY);
  await d.applySnapshot(FINANCIAL_HOMOLOGATION_STORE, PAY, {}, 3);
  assertEquals(w.rpc.length, 6);
  for (const callMade of w.rpc) assertEquals(Object.keys(callMade.args).sort(), signature(callMade.name), callMade.name);
});

Deno.test("official reads off: a reconciliation request is deferred without a revision ticket and without any provider call", async () => {
  const w = await world({ record_asaas_financial_webhook_event: { state: "recorded", eventRowId: ROW }, process_asaas_financial_webhook_event: { state: "reconciliation_required" } });
  const financial = createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork, { enabled: true, officialReads: false })!;
  assertEquals(financial.fetchOfficialPayment, undefined);
  assertEquals(financial.fetchOfficialRefunds, undefined);
  assertEquals((await routeAsaasWebhook(request(paymentEvent()), { account: w.account, financial })).body, { received: true, deferred: true });
  assertEquals(w.rpc.map((c) => c.name), ["record_asaas_financial_webhook_event", "process_asaas_financial_webhook_event"]);
  assertEquals(w.fetched.length, 0);
});

Deno.test("simulated official reads: GET only, Sandbox host only, payment then the whole refund list, applied under the revision", async () => {
  const w = await world({ begin_asaas_charge_reconciliation: { state: "ready", revision: 7 }, apply_asaas_charge_provider_snapshot: { state: "reconciled" } });
  const simulated = w.provider((url) => url.pathname.endsWith("/refunds")
    ? { object: "list", hasMore: false, totalCount: 1, limit: 100, offset: 0, data: [{ status: "DONE", value: 50.5, dateCreated: "2027-01-06 10:00:00" }] }
    : payment({ status: "RECEIVED" }));
  const d = createFinancialWebhookDeps(w.client, SANDBOX, simulated, { enabled: true, officialReads: true })!;
  assertEquals(await reconcileAsaasCharge(d, FINANCIAL_HOMOLOGATION_STORE, PAY), "reconciled");
  assertEquals(w.fetched.map((f) => `${f.method} ${f.url}`), [
    `GET https://api-sandbox.asaas.com/v3/payments/${PAY}`,
    `GET https://api-sandbox.asaas.com/v3/payments/${PAY}/refunds?offset=0&limit=100`,
  ]);
  assert(w.fetched.every((f) => f.token === API_KEY));
  assertEquals(w.rpc.map((c) => c.name), ["begin_asaas_charge_reconciliation", "apply_asaas_charge_provider_snapshot"]);
  assertEquals(w.rpc[1].args.p_expected_revision, 7);
  // The credential and the provider body never appear in what is sent to the database.
  assert(!JSON.stringify(w.rpc).includes(API_KEY));
});

Deno.test("official read failure or malformed payment id: nothing is applied and the event stays recoverable", async () => {
  const w = await world({ begin_asaas_charge_reconciliation: { state: "ready", revision: 2 } });
  const d = createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork, { enabled: true, officialReads: true })!;
  assertEquals(await reconcileAsaasCharge(d, FINANCIAL_HOMOLOGATION_STORE, PAY), "unavailable");
  assertEquals(w.rpc.map((c) => c.name), ["begin_asaas_charge_reconciliation"]);
  let refused = false;
  try { await d.fetchOfficialPayment!(FINANCIAL_HOMOLOGATION_STORE, "pay_x/../../accounts"); } catch { refused = true; }
  assert(refused);
  assertEquals(w.fetched.length, 1);
});

Deno.test("recovery job body: job token required, closed by default, limited to the homologation store", async () => {
  const w = await world({ recover_asaas_financial_webhook_events: { state: "recovered", examined: 2, finished: 2, remaining: 0, reconcile: [] } });
  const seen: string[] = [];
  const verifyJobToken = (job: string, token: string) => { seen.push(job); return Promise.resolve(token === "job-token"); };
  const job = (token: string | null, method = "POST") => new Request("https://backend.example.test", { method, headers: token === null ? {} : { "x-internal-job-token": token } });
  const open = createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork, { enabled: true, officialReads: false });
  assertEquals((await handleFinancialRecoveryJob(job("job-token", "GET"), { verifyJobToken, financial: open })).status, 405);
  assertEquals((await handleFinancialRecoveryJob(job(null), { verifyJobToken, financial: open })).status, 401);
  assertEquals((await handleFinancialRecoveryJob(job("wrong"), { verifyJobToken, financial: open })).status, 401);
  assertEquals((await handleFinancialRecoveryJob(job("job-token"), { verifyJobToken: () => Promise.reject(new Error("db")), financial: open })).status, 401);
  assertEquals(w.rpc.length, 0);
  // Authenticated but closed (the default): nothing runs.
  assertEquals(await handleFinancialRecoveryJob(job("job-token"), { verifyJobToken, financial: createFinancialWebhookDeps(w.client, SANDBOX, w.noNetwork) }),
    { status: 503, body: { error: "financial_processing_unavailable" } });
  assertEquals(w.rpc.length, 0);
  const done = await handleFinancialRecoveryJob(job("job-token"), { verifyJobToken, financial: open });
  assertEquals(done, { status: 200, body: { stores: 1, batches: 1, examined: 2, finished: 2, reconciled: 0, remaining: 0 } });
  assertEquals(w.rpc.map((c) => [c.name, c.args.p_store_id]), [["recover_asaas_financial_webhook_events", FINANCIAL_HOMOLOGATION_STORE]]);
  assert(seen.every((name) => name === FINANCIAL_RECOVERY_JOB));
  assertEquals(w.fetched.length, 0);
});
