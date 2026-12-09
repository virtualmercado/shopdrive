// Phase 6.2: the real financial handler and router -> proposed RPCs on the disposable localhost replica.
// Runs without network permission: any provider call would fail. The official state is a mock.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { hashWebhookAuthToken } from "../supabase/functions/_shared/asaasCrypto.ts";
import { type FinancialWebhookDeps, handleAsaasFinancialWebhook, recoverAsaasFinancialEvents, routeAsaasWebhook } from "../supabase/functions/asaas-webhook/financialWebhook.ts";
import type { AsaasWebhookDeps } from "../supabase/functions/asaas-webhook/webhook.ts";

const [dsn, TOKEN1, TOKEN2, STORE, ACCOUNT, CUSTOMER, PAY_A, CHARGE_A, PAY_B, CHARGE_B, PAY_C, CHARGE_C] = Deno.args;
if (!dsn?.startsWith("postgresql://authenticator@127.0.0.1:55480/")) throw new Error("Disposable localhost only");
const T = "public.asaas_financial_webhook_events";
const q = (v: unknown) => v === null || v === undefined ? "NULL" : `'${String(v).replaceAll("'", "''")}'`;
async function sqlAt(target: string, query: string) {
  const output = await new Deno.Command("psql", { args: [target, "-X", "-q", "-v", "ON_ERROR_STOP=1", "-At", "-c", "SET ROLE service_role; " + query],
    stdout: "piped", stderr: "piped", clearEnv: true, env: { PATH: Deno.env.get("PATH") ?? "" } }).output();
  if (!output.success) throw new Error("synthetic database error");
  return new TextDecoder().decode(output.stdout).trim().split("\n").at(-1) ?? "";
}
const sql = (query: string) => sqlAt(dsn, query);
const rpc = async (query: string) => JSON.parse(await sql(query)) as Record<string, unknown>;
let officialReads = 0;
let refundReads: number[] = [];
let official: (id: string) => unknown = (id) => payment(id, CHARGE_B, { status: "RECEIVED", description: "Maria Teste" });
let refundPages: (offset: number) => unknown = () => ({ object: "list", hasMore: false, totalCount: 0, limit: 100, offset: 0, data: [] });
function deps(target = dsn): FinancialWebhookDeps {
  return {
    findAccountByTokenHash: async (hash) => {
      const row = await sql(`SELECT json_build_object('storeId', store_id, 'webhookTokenHash', webhook_token_hash) FROM public.store_asaas_accounts WHERE environment='sandbox' AND webhook_token_hash=${q(hash)};`);
      return row ? JSON.parse(row) : null;
    },
    record: async ({ storeId, webhookTokenHash, event }) => JSON.parse(await sqlAt(target, `SELECT public.record_asaas_financial_webhook_event(${q(storeId)},${q(webhookTokenHash)},${q(event.eventId)},${q(event.eventType)},${q(event.accountId)},${q(event.paymentId)},${q(JSON.stringify(event.payload))}::jsonb,${q(event.payloadHash)},${q(event.eventCreatedAt)});`)),
    process: (storeId, row) => rpc(`SELECT public.process_asaas_financial_webhook_event(${q(storeId)},${q(row)});`),
    recover: (storeId, options) => rpc(`SELECT public.recover_asaas_financial_webhook_events(${q(storeId)},${Number(options?.limit ?? 25)},${options?.includeHeld === true},${options?.ignoreSchedule === true});`),
    listRecoveryStores: (limit) => rpc(`SELECT public.list_asaas_financial_recovery_stores(${Number(limit)});`),
    beginReconciliation: (storeId, id) => rpc(`SELECT public.begin_asaas_charge_reconciliation(${q(storeId)},${q(id)});`),
    fetchOfficialPayment: async (_store, id) => { officialReads += 1; return official(id); },
    fetchOfficialRefunds: async (_store, _id, offset) => { refundReads.push(offset); return refundPages(offset); },
    applySnapshot: (storeId, id, snapshot, revision) => rpc(`SELECT public.apply_asaas_charge_provider_snapshot(${q(storeId)},${q(id)},${q(JSON.stringify(snapshot))}::jsonb,${Number(revision)});`),
  };
}
const payment = (id: string, charge: string, extra: Record<string, unknown> = {}) => ({
  object: "payment", id, customer: CUSTOMER, externalReference: `sd_charge_${charge}`, billingType: "BOLETO", status: "PENDING",
  value: 150.5, netValue: 148.51, originalValue: null, dueDate: "2027-01-10", originalDueDate: "2027-01-10", deleted: false,
  description: "Pedido de Maria Teste", invoiceUrl: "https://example.test/i/1", ...extra,
});
let seq = 0;
const event = (type: string, pay: unknown, id = `evt_handler&${++seq}`) => ({ id, event: type, dateCreated: "2027-03-01 10:00:00", account: { id: ACCOUNT }, payment: pay });
const request = (content: unknown, token = TOKEN1) => new Request("https://backend.example.test", { method: "POST", headers: { "asaas-access-token": token }, body: JSON.stringify(content) });
const count = async (where = "true") => Number(await sql(`SELECT count(*) FROM ${T} WHERE ${where};`));
const status = (charge: string) => sql(`SELECT status FROM public.store_charges WHERE id=${q(charge)};`);

const start = await count();
// Authentication.
assertEquals((await handleAsaasFinancialWebhook(request(event("PAYMENT_CONFIRMED", payment(PAY_A, CHARGE_A)), "x".repeat(43)), deps())).status, 401);
assertEquals(await count(), start);
// Another store's valid token: the event is stored under that store only and cannot reach this store's charge.
const foreign = await handleAsaasFinancialWebhook(request(event("PAYMENT_RECEIVED", payment(PAY_A, CHARGE_A, { status: "RECEIVED" })), TOKEN2), deps());
assertEquals(foreign.body, { received: true, held: true });
assertEquals(await status(CHARGE_A), "pending");
assertEquals(await sql(`SELECT concat_ws('|', (store_id <> ${q(STORE)}), outcome_code) FROM ${T} WHERE event_id='evt_handler&2';`), "t|ACCOUNT_MISMATCH");
// Stored, then processed; the stored payload carries no personal data or link.
const confirmed = event("PAYMENT_CONFIRMED", payment(PAY_A, CHARGE_A, { status: "CONFIRMED", store_id: "forged" }));
assertEquals(await handleAsaasFinancialWebhook(request(confirmed), deps()), { status: 200, body: { received: true, processed: true } });
assertEquals(await status(CHARGE_A), "confirmed");
const stored = await sql(`SELECT payload_sanitized::text FROM ${T} WHERE event_id=${q(confirmed.id)};`);
assert(stored.includes(PAY_A) && !/Maria|example\.test|forged|description/.test(stored));
assertEquals(await sql(`SELECT store_id FROM ${T} WHERE event_id=${q(confirmed.id)};`), STORE);
// Duplicate delivery.
assertEquals((await handleAsaasFinancialWebhook(request(confirmed), deps())).body, { received: true, duplicate: true });
assertEquals(await count(`event_id=${q(confirmed.id)}`), 1);
// Storage unavailable: no success, nothing stored.
const before = await count();
const received = event("PAYMENT_RECEIVED", payment(PAY_A, CHARGE_A, { status: "RECEIVED" }));
assertEquals((await handleAsaasFinancialWebhook(request(received), deps("postgresql://authenticator@127.0.0.1:1/unavailable"))).status, 503);
assertEquals(await count(), before);
// Processing unavailable after storage: success, event kept; the provider's retry finishes it.
const broken = { ...deps(), process: async () => { throw new Error("synthetic"); } };
assertEquals((await handleAsaasFinancialWebhook(request(received), broken)).body, { received: true, deferred: true });
assertEquals(await sql(`SELECT processing_status FROM ${T} WHERE event_id=${q(received.id)};`), "received");
assertEquals(await status(CHARGE_A), "confirmed");
assertEquals((await handleAsaasFinancialWebhook(request(received), deps())).body, { received: true, processed: true });
assertEquals(await status(CHARGE_A), "settled");
// Contradictory event: only the simulated official state is consulted, once, and nothing regresses.
const deleted = event("PAYMENT_DELETED", payment(PAY_B, CHARGE_B, { deleted: true }));
assertEquals((await handleAsaasFinancialWebhook(request(deleted), deps())).body, { received: true, reconciled: true });
assertEquals(officialReads, 1);
assertEquals(await status(CHARGE_B), "settled");
assertEquals(await sql(`SELECT concat_ws('|', processing_status, outcome_code) FROM ${T} WHERE event_id=${q(deleted.id)};`), "ignored|SUPERSEDED_BY_PROVIDER_STATE");
// Router with the existing account handler and the existing account RPC.
const hash = await hashWebhookAuthToken(TOKEN1);
let accountReconciliations = 0;
const account: AsaasWebhookDeps = {
  findAccountByTokenHash: async (h) => deps().findAccountByTokenHash(h),
  apply: (input) => rpc(`SELECT public.apply_asaas_account_webhook(${q(input.storeId)},${q(input.webhookTokenHash)},${q(input.eventId)},${q(input.eventType)},${q(input.accountId)},${q(JSON.stringify(input.payload))}::jsonb,${q(input.statuses?.commercialInfo)},${q(input.statuses?.bankAccountInfo)},${q(input.statuses?.documentation)},${q(input.statuses?.general)});`),
  reconcileEvents: async () => { accountReconciliations += 1; return { state: "deferred" }; },
};
const financialBefore = await count();
const accountEvent = { id: "evt_router_account&1", event: "ACCOUNT_STATUS_DOCUMENT_APPROVED", account: { id: ACCOUNT },
  accountStatus: { commercialInfo: "APPROVED", bankAccountInfo: "APPROVED", documentation: "APPROVED", general: "APPROVED" } };
assertEquals((await routeAsaasWebhook(request(accountEvent), { account, financial: deps() })).body, { received: true, processed: false, deferred: true });
assertEquals(accountReconciliations, 1);
assertEquals(await sql(`SELECT processing_status FROM public.asaas_webhook_events WHERE event_id='evt_router_account&1';`), "received");
assertEquals(await count(), financialBefore);
assert(hash.length === 64);
// Enabled routing sends a charge event to the financial path and never to the account table.
const viewed = event("PAYMENT_BANK_SLIP_VIEWED", payment(PAY_A, CHARGE_A, { status: "RECEIVED" }));
assertEquals((await routeAsaasWebhook(request(viewed), { account, financial: deps() })).body, { received: true, ignored: true });
assertEquals(await sql(`SELECT count(*) FROM public.asaas_webhook_events WHERE event_id=${q(viewed.id)};`), "0");
assertEquals(await status(CHARGE_A), "settled");
// Financial path unavailable: fail safe. The charge event is refused (the provider keeps it) and never becomes an account event.
const legacy = event("PAYMENT_OVERDUE", payment(PAY_A, CHARGE_A, { status: "OVERDUE" }));
assertEquals(await routeAsaasWebhook(request(legacy), { account, financial: null }), { status: 503, body: { received: false, error: "financial_processing_unavailable" } });
assertEquals(await sql(`SELECT count(*) FROM public.asaas_webhook_events WHERE event_id=${q(legacy.id)};`), "0");
assertEquals(await count(`event_id=${q(legacy.id)}`), 0);
assertEquals(await status(CHARGE_A), "settled");
// Partial refunds through the real handler: 60 simulated concluded refunds of 1.00 in two official pages.
const sixty = Array.from({ length: 60 }, () => ({ status: "DONE", value: 1, dateCreated: "2027-03-02 10:00:00", description: "Maria Teste" }));
official = (id) => payment(id, CHARGE_C, { status: "RECEIVED" });
refundPages = (offset) => offset === 0 ? { object: "list", hasMore: true, totalCount: 60, limit: 100, offset: 0, data: sixty.slice(0, 50) }
  : { object: "list", hasMore: false, totalCount: 60, limit: 100, offset: 50, data: sixty.slice(50) };
refundReads = [];
const refundC = (extra = {}) => sql(`SELECT concat_ws('|', status, coalesce(refunded_value::text,'none')) FROM public.store_charges WHERE id=${q(CHARGE_C)};`);
const partial = event("PAYMENT_PARTIALLY_REFUNDED", payment(PAY_C, CHARGE_C, { status: "RECEIVED", refunds: sixty.slice(0, 50) }));
assertEquals((await handleAsaasFinancialWebhook(request(partial), deps())).body, { received: true, reconciled: true });
assertEquals(refundReads, [0, 50]);
assertEquals(await refundC(), "settled|60.00");
// The same list read again adds nothing; a truncated official list (first page only) is not used and the event stays pending.
const again = event("PAYMENT_PARTIALLY_REFUNDED", payment(PAY_C, CHARGE_C, { status: "RECEIVED" }));
assertEquals((await handleAsaasFinancialWebhook(request(again), deps())).body, { received: true, reconciled: true });
assertEquals(await refundC(), "settled|60.00");
refundPages = () => ({ object: "list", hasMore: false, totalCount: 70, limit: 100, offset: 0, data: sixty.slice(0, 50) });
// A notification that declares no returned total is not proven by the total of earlier refunds: it stays pending.
assertEquals(await sql(`SELECT concat_ws('|', processing_status, outcome_code) FROM ${T} WHERE event_id=${q(again.id)};`), "received|RECONCILIATION_REQUIRED");
const truncated = event("PAYMENT_PARTIALLY_REFUNDED", payment(PAY_C, CHARGE_C, { status: "RECEIVED", refunds: sixty.slice(0, 50) }));
assertEquals((await handleAsaasFinancialWebhook(request(truncated), deps())).body, { received: true, reconciled: true });
assertEquals(await refundC(), "settled|60.00");
assertEquals(await sql(`SELECT concat_ws('|', processing_status, outcome_code) FROM ${T} WHERE event_id=${q(truncated.id)};`), "received|RECONCILIATION_REQUIRED");
// Internal recovery, with no new webhook: the pending event is found, the complete simulated list is read and it is closed.
refundPages = (offset) => offset === 0 ? { object: "list", hasMore: true, totalCount: 60, limit: 100, offset: 0, data: sixty.slice(0, 50) }
  : { object: "list", hasMore: false, totalCount: 60, limit: 100, offset: 50, data: sixty.slice(50) };
const run = await recoverAsaasFinancialEvents(deps(), { storeId: STORE, ignoreSchedule: true, limit: 50 });
assert(run.examined >= 1 && run.reconciled >= 1);
assertEquals(await sql(`SELECT concat_ws('|', processing_status, outcome_code) FROM ${T} WHERE event_id=${q(truncated.id)};`), "ignored|SUPERSEDED_BY_PROVIDER_STATE");
assertEquals(await sql(`SELECT concat_ws('|', processing_status, outcome_code) FROM ${T} WHERE event_id=${q(again.id)};`), "received|RECONCILIATION_REQUIRED");
assertEquals(await refundC(), "settled|60.00");
// Cash receipt: stored, held, never a settlement.
const cash = event("PAYMENT_RECEIVED", payment(PAY_C, CHARGE_C, { status: "RECEIVED_IN_CASH" }));
assertEquals((await handleAsaasFinancialWebhook(request(cash), deps())).body, { received: true, held: true });
console.log("PASS: real financial handler and router -> proposed RPCs on the localhost replica; no network, simulated official state only.");
