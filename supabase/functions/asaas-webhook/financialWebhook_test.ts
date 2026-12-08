// Synthetic only: no network, no database, no credential. Mocks stand in for the database functions and Asaas.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import { buildOfficialSnapshot, moneyText, parseFinancialWebhook, sanitizePayment, sanitizeRefundPages, summarizeRefunds } from "./financialEvents.ts";
import { type FinancialWebhookDeps, handleAsaasFinancialWebhook, reconcileAsaasCharge, recoverAsaasFinancialEvents, routeAsaasWebhook } from "./financialWebhook.ts";
import type { AsaasWebhookDeps } from "./webhook.ts";

const TOKEN = "synthetic-webhook-token-0000000000000000000000";
const STORE = "323c7e89-7d28-492f-b3bc-be9f7f014bf0";
const ROW = "99999999-9999-4999-8999-999999999999";
const payment = (extra: Record<string, unknown> = {}) => ({
  object: "payment", id: "pay_synthetic0001", customer: "cus_synthetic01", externalReference: "sd_charge_x", billingType: "BOLETO",
  status: "PENDING", value: 150.5, netValue: 148.51, originalValue: null, dueDate: "2027-01-10", originalDueDate: "2027-01-10",
  deleted: false, description: "Pedido de Maria Teste", creditCard: { creditCardNumber: "8829", creditCardToken: "secret" },
  invoiceUrl: "https://example.test/i/1", ...extra,
});
const body = (event = "PAYMENT_CONFIRMED", extra: Record<string, unknown> = {}, pay: unknown = payment()) => ({
  id: "evt_synthetic&1", event, dateCreated: "2027-01-05 10:00:00", account: { id: "acc-synthetic", ownerId: null }, payment: pay, ...extra,
});
const request = (content: unknown, token = TOKEN, method = "POST") =>
  new Request("https://backend.example.test", { method, headers: { "asaas-access-token": token }, body: method === "POST" ? JSON.stringify(content) : undefined });

async function harness(overrides: Partial<FinancialWebhookDeps> = {}) {
  const hash = await hashWebhookAuthToken(TOKEN);
  const calls: string[] = [];
  const recorded: unknown[] = [];
  const deps: FinancialWebhookDeps = {
    findAccountByTokenHash: async (h) => h === hash ? { storeId: STORE, webhookTokenHash: hash } : null,
    record: async (input) => { calls.push("record"); recorded.push(input); return { state: "recorded", eventRowId: ROW }; },
    process: async () => { calls.push("process"); return { state: "processed", changed: true }; },
    recover: async () => { calls.push("recover"); return { state: "recovered", examined: 0, finished: 0, remaining: 0, reconcile: [] }; },
    beginReconciliation: async () => { calls.push("begin"); return { state: "ready", revision: 7 }; },
    applySnapshot: async () => { calls.push("snapshot"); return { state: "reconciled" }; },
    ...overrides,
  };
  return { deps, calls, recorded, hash };
}

Deno.test("amounts are exact two-decimal text; excessive precision is rejected", () => {
  assertEquals(moneyText(150.5), "150.50");
  assertEquals(moneyText(94.51), "94.51");
  assertEquals(moneyText(0), "0.00");
  assertEquals(moneyText(10.001), null);
  assertEquals(moneyText("10.00"), null);
  assertEquals(moneyText(-1), null);
  assertEquals(moneyText(Number.NaN), null);
});

Deno.test("the stored payload keeps no personal, card or link data; embedded refunds are a summary, never a charge total", async () => {
  const event = await parseFinancialWebhook(body("PAYMENT_PARTIALLY_REFUNDED", {}, payment({
    refunds: [{ status: "DONE", value: 10, dateCreated: "2027-01-06 09:00:00", description: "x" },
      { status: "PENDING", value: 5 }, { status: "CANCELLED", value: 7 }, { status: "DONE", value: 2.5 }],
  })));
  assert(event);
  const text = JSON.stringify(event.payload);
  for (const leak of ["Maria", "8829", "secret", "example.test", "description", "creditCard", "invoiceUrl"]) assert(!text.includes(leak), leak);
  const stored = event.payload.payment as Record<string, unknown>;
  assertEquals(stored.embeddedRefunds, { complete: true, count: 4, doneCount: 2, doneTotal: "12.50" });
  assertEquals("refundedValue" in stored, false);
  assertEquals(stored.invalidFields, []);
  assertEquals(stored.value, "150.50");
  assertEquals(event.paymentId, "pay_synthetic0001");
  assertEquals(event.payloadHash.length, 64);
  assertEquals((await parseFinancialWebhook(body("PAYMENT_PARTIALLY_REFUNDED")))!.payloadHash === event.payloadHash, false);
  assertEquals((sanitizePayment(payment({ refunds: [{ status: "PENDING", value: 5 }] })) as Record<string, unknown>).embeddedRefunds, { complete: true, count: 1, doneCount: 0, doneTotal: null });
  assertEquals((sanitizePayment(payment()) as Record<string, unknown>).embeddedRefunds, null);
});

const refund = (value: unknown = 1, status: unknown = "DONE") => ({ dateCreated: "2027-01-06 09:00:00", status, value, description: "Maria" });
const page = (data: unknown[], offset: number, totalCount: number, hasMore: boolean) => ({ object: "list", hasMore, totalCount, limit: 100, offset, data });

Deno.test("refund totals: every concluded refund counts, more than 50 items included", () => {
  // The reviewed defect: 51 concluded refunds of 1.00 returned 50.00.
  assertEquals(summarizeRefunds(Array.from({ length: 51 }, () => refund())), { complete: true, count: 51, doneCount: 51, doneTotal: "51.00" });
  assertEquals(summarizeRefunds(Array.from({ length: 1000 }, () => refund(0.01))).doneTotal, "10.00");
  // Cumulative and idempotent: the total is always the whole list, never an increment.
  const list = [refund(10), refund(15.5), refund(5, "PENDING"), refund(7, "CANCELLED")];
  assertEquals(summarizeRefunds(list).doneTotal, "25.50");
  assertEquals(summarizeRefunds(list).doneTotal, "25.50");
  assertEquals(summarizeRefunds([refund(4, "PENDING")]), { complete: true, count: 1, doneCount: 0, doneTotal: null });
  assertEquals(summarizeRefunds([]), { complete: true, count: 0, doneCount: 0, doneTotal: null });
});

Deno.test("refund totals: a list that is incomplete, ambiguous or invalid never yields a total", () => {
  // The reviewed defect: concluded refunds without an amount were silently left out of the sum.
  for (const bad of [[refund(10), { status: "DONE" }], [refund(10), refund(null)], [refund(10), refund("5.00")], [refund(10), refund(1.005)],
    [refund(10), refund(0)], [refund(10), refund(-1)], [refund(10), refund(5, "SOMETHING_NEW")], [refund(10), refund(5, null)],
    [refund(10), "not an item"], [refund(10), null], [refund(99_999_999.99), refund(99_999_999.99)]]) {
    const summary = summarizeRefunds(bad);
    assertEquals([summary.complete, summary.doneTotal], [false, null]);
  }
  assertEquals(summarizeRefunds("not a list"), { complete: false, count: 0, doneCount: 0, doneTotal: null });
  assertEquals(summarizeRefunds(undefined).complete, false);
});

Deno.test("official refund pages: complete only when contiguous, finished and consistent with totalCount", () => {
  const sixty = Array.from({ length: 60 }, () => refund());
  assertEquals(sanitizeRefundPages([page(sixty.slice(0, 50), 0, 60, true), page(sixty.slice(50), 50, 60, false)]),
    { complete: true, count: 60, doneCount: 60, doneTotal: "60.00" });
  assertEquals(sanitizeRefundPages([page([], 0, 0, false)]), { complete: true, count: 0, doneCount: 0, doneTotal: null });
  const incomplete = [
    [page(sixty.slice(0, 50), 0, 60, true)],                                               // truncated: more pages announced
    [page(sixty.slice(0, 50), 0, 60, false)],                                              // fewer items than totalCount
    [page(sixty.slice(0, 50), 0, 60, true), page(sixty.slice(50), 40, 60, false)],         // overlapping offset
    [page(sixty.slice(0, 50), 0, 60, true), page(sixty.slice(50), 50, 61, false)],         // totalCount changed between pages
    [page(sixty.slice(0, 50), 0, 60, true), page([], 50, 60, true), page(sixty.slice(50), 50, 60, false)],
    [page(sixty.slice(50), 50, 60, false)],                                                // does not start at offset 0
    [{ object: "list", data: sixty }],                                                     // no pagination information
    [{ ...page(sixty, 0, 60, false), hasMore: "false" }],
    [page([refund(10), { status: "DONE" }], 0, 2, false)],                                  // concluded refund without amount
    [], "not pages", Array.from({ length: 21 }, (_, i) => page([refund()], i, 21, i < 20)), // above the page bound
  ];
  for (const pages of incomplete) {
    const summary = sanitizeRefundPages(pages);
    assertEquals([summary.complete, summary.doneTotal], [false, null]);
  }
  assert(!JSON.stringify(buildOfficialSnapshot({ id: "pay_x" }, sanitizeRefundPages([page([refund(3)], 0, 1, false)]))).includes("Maria"));
});

Deno.test("an absent optional amount is null; a present but invalid amount is reported, never dropped", () => {
  const absent = sanitizePayment(payment({ netValue: undefined, originalValue: null, interestValue: undefined })) as Record<string, unknown>;
  assertEquals([absent.netValue, absent.originalValue, absent.interestValue, absent.invalidFields], [null, null, null, []]);
  const invalid = sanitizePayment(payment({ netValue: "148.51", originalValue: 150.505, interestValue: -1, value: Number.NaN })) as Record<string, unknown>;
  assertEquals(invalid.invalidFields, ["value", "netValue", "originalValue", "interestValue"]);
  assertEquals([invalid.value, invalid.netValue], [null, null]);
  // The deletion indicator is required: absent or not a boolean is null, and the database holds the event.
  assertEquals((sanitizePayment(payment({ deleted: undefined })) as Record<string, unknown>).deleted, null);
  assertEquals((sanitizePayment(payment({ deleted: "true" })) as Record<string, unknown>).deleted, null);
  assertEquals((sanitizePayment(payment({ deleted: true })) as Record<string, unknown>).deleted, true);
});

Deno.test("an event without a usable payment stays identifiable; one without identity is refused", async () => {
  const noPayment = await parseFinancialWebhook(body("PAYMENT_CONFIRMED", {}, { id: "not-a-payment" }));
  assert(noPayment);
  assertEquals(noPayment.paymentId, null);
  assertEquals(await parseFinancialWebhook({ event: "PAYMENT_CONFIRMED", account: { id: "a" } }), null);
  assertEquals(await parseFinancialWebhook(body("ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED")), null);
  assertEquals(await parseFinancialWebhook(body("PAYMENT_CONFIRMED", { account: null })), null);
});

Deno.test("wrong, short or missing token is refused before anything is read or stored", async () => {
  const { deps, calls } = await harness();
  for (const token of ["", "short", "x".repeat(40), TOKEN + "x"]) {
    assertEquals((await handleAsaasFinancialWebhook(request(body(), token), deps)).status, 401);
  }
  assertEquals((await handleAsaasFinancialWebhook(request(body(), TOKEN, "GET"), deps)).status, 405);
  assertEquals(calls, []);
});

Deno.test("a lookup returning another account's hash does not authenticate", async () => {
  const { deps, calls } = await harness({ findAccountByTokenHash: async () => ({ storeId: STORE, webhookTokenHash: "b".repeat(64) }) });
  assertEquals((await handleAsaasFinancialWebhook(request(body()), deps)).status, 401);
  assertEquals(calls, []);
});

Deno.test("store comes from the authenticated account; the body cannot choose it", async () => {
  const { deps, recorded, hash } = await harness();
  const result = await handleAsaasFinancialWebhook(request(body("PAYMENT_CONFIRMED", { store_id: "other", storeId: "other", environment: "production" })), deps);
  assertEquals(result.status, 200);
  const input = recorded[0] as { storeId: string; webhookTokenHash: string; event: { payload: unknown } };
  assertEquals(input.storeId, STORE);
  assertEquals(input.webhookTokenHash, hash);
  assert(!JSON.stringify(input.event.payload).includes("production"));
});

Deno.test("the event is stored before it is processed, then waiting events are recovered", async () => {
  const { deps, calls } = await harness();
  const result = await handleAsaasFinancialWebhook(request(body()), deps);
  assertEquals(result, { status: 200, body: { received: true, processed: true } });
  assertEquals(calls, ["record", "process", "recover"]);
});

Deno.test("storage failure never answers success", async () => {
  for (const record of [async () => { throw new Error("down"); }, async () => null, async () => ({ state: "something_else" }), async () => ({ state: "recorded" })]) {
    const { deps, calls } = await harness({ record: record as FinancialWebhookDeps["record"] });
    const result = await handleAsaasFinancialWebhook(request(body()), deps);
    assertEquals(result.status, 503);
    assertEquals(result.body.received, false);
    assert(!calls.includes("process"));
  }
});

Deno.test("processing failure after storage answers success and leaves the event recoverable", async () => {
  const { deps, calls } = await harness({ process: async () => { throw new Error("down"); } });
  assertEquals(await handleAsaasFinancialWebhook(request(body()), deps), { status: 200, body: { received: true, deferred: true } });
  assertEquals(calls, ["record"]);
  const failed = await harness({ process: async () => ({ state: "error" }) });
  assertEquals((await handleAsaasFinancialWebhook(request(body()), failed.deps)).body, { received: true, deferred: true });
});

Deno.test("duplicates: finished ones are not processed again, pending ones are retried", async () => {
  const done = await harness({ record: async () => ({ state: "duplicate", eventRowId: ROW, status: "processed" }) });
  assertEquals((await handleAsaasFinancialWebhook(request(body()), done.deps)).body, { received: true, duplicate: true });
  assertEquals(done.calls, []);
  const pending = await harness({ record: async () => ({ state: "duplicate", eventRowId: ROW, status: "received" }), process: async () => ({ state: "deferred" }) });
  let calls = 0;
  pending.deps.process = async () => { calls += 1; return { state: "deferred" }; };
  assertEquals((await handleAsaasFinancialWebhook(request(body()), pending.deps)).body, { received: true, deferred: true });
  assertEquals(calls, 1);
  const conflict = await harness({ record: async () => ({ state: "identity_conflict", eventRowId: ROW }) });
  assertEquals((await handleAsaasFinancialWebhook(request(body()), conflict.deps)).body, { received: true, conflict: true });
  assertEquals(conflict.calls, []);
});

Deno.test("database verdicts map to answers; refusals inside the database are not success", async () => {
  const cases: Array<[Record<string, unknown>, number, Record<string, unknown>]> = [
    [{ state: "unauthorized" }, 401, { received: false, error: "invalid_token" }],
    [{ state: "invalid_event" }, 400, { received: false, error: "invalid_event" }],
    [{ state: "held", eventRowId: ROW }, 200, { received: true, held: true }],
  ];
  for (const [state, status, expected] of cases) {
    const { deps, calls } = await harness({ record: async () => state });
    assertEquals(await handleAsaasFinancialWebhook(request(body()), deps), { status, body: expected });
    assertEquals(calls, []);
  }
  for (const [state, expected] of [["ignored", { received: true, ignored: true }], ["held", { received: true, held: true }],
    ["deferred", { received: true, deferred: true }], ["final", { received: true, duplicate: true }]] as const) {
    const { deps, calls } = await harness({ process: async () => ({ state, changed: false }) });
    assertEquals((await handleAsaasFinancialWebhook(request(body()), deps)).body, expected);
    assert(!calls.includes("recover"));
  }
});

Deno.test("reconciliation: begin, simulated official read, apply under the revision; only when the database asks", async () => {
  const asked: string[] = [];
  const snapshots: Array<{ snapshot: Record<string, unknown>; revision: number }> = [];
  const { deps, calls } = await harness({
    process: async () => ({ state: "reconciliation_required" }),
    fetchOfficialPayment: async (_store, id) => { asked.push(id); return payment({ status: "PENDING", description: "Maria" }); },
    applySnapshot: async (_store, _id, snapshot, revision) => { snapshots.push({ snapshot, revision }); return { state: "reconciled" }; },
  });
  assertEquals((await handleAsaasFinancialWebhook(request(body("PAYMENT_DELETED")), deps)).body, { received: true, reconciled: true });
  assertEquals(asked, ["pay_synthetic0001"]);
  assertEquals(calls, ["record", "begin", "recover"]);
  assertEquals(snapshots[0].revision, 7);
  // An unpaid charge has no refund list to read.
  assertEquals(snapshots[0].snapshot.officialRefunds, null);
  assert(!JSON.stringify(snapshots[0]).includes("Maria"));
  // No reader configured, a failed read, a different payment, no revision or a stale one: nothing is reported as reconciled.
  for (const override of [{ fetchOfficialPayment: undefined }, { fetchOfficialPayment: async () => { throw new Error("down"); } },
    { fetchOfficialPayment: async () => payment({ id: "pay_another00001" }) }, { beginReconciliation: async () => ({ state: "charge_not_linked" }) },
    { beginReconciliation: async () => { throw new Error("down"); } }, { applySnapshot: async () => ({ state: "stale_snapshot" }) },
    { applySnapshot: async () => ({ state: "refund_evidence_required" }) }] as Array<Partial<FinancialWebhookDeps>>) {
    const other = await harness({ process: async () => ({ state: "reconciliation_required" }), fetchOfficialPayment: async () => payment({ status: "PENDING" }), ...override });
    assertEquals((await handleAsaasFinancialWebhook(request(body("PAYMENT_DELETED")), other.deps)).body, { received: true, deferred: true });
    if (!("applySnapshot" in override)) assert(!other.calls.includes("snapshot"));
  }
});

Deno.test("reconciliation of paid charges reads the whole simulated refund list; a partial list is sent as incomplete", async () => {
  const sixty = Array.from({ length: 60 }, () => refund());
  const run = async (pages: (offset: number) => unknown) => {
    const offsets: number[] = [];
    let sent: Record<string, unknown> = {};
    const state = await reconcileAsaasCharge({
      beginReconciliation: async () => ({ state: "ready", revision: 3 }),
      fetchOfficialPayment: async () => payment({ status: "RECEIVED" }),
      fetchOfficialRefunds: async (_store, _id, offset, limit) => { offsets.push(offset); assertEquals(limit, 100); return pages(offset); },
      applySnapshot: async (_store, _id, snapshot) => { sent = snapshot; return { state: "reconciled" }; },
    }, STORE, "pay_synthetic0001");
    return { state, offsets, refunds: sent.officialRefunds };
  };
  const twoPages = await run((offset) => offset === 0 ? page(sixty.slice(0, 50), 0, 60, true) : page(sixty.slice(50), 50, 60, false));
  assertEquals(twoPages, { state: "reconciled", offsets: [0, 50], refunds: { complete: true, count: 60, doneCount: 60, doneTotal: "60.00" } });
  // Second page unavailable, or the provider never says the list ended: no total is sent.
  assertEquals((await run((offset) => { if (offset > 0) throw new Error("down"); return page(sixty.slice(0, 50), 0, 60, true); })).refunds, null);
  assertEquals((await run((offset) => page([refund()], offset, 1000, true))).refunds, null);
  assertEquals((await run(() => page(sixty.slice(0, 50), 0, 60, false))).refunds, { complete: false, count: 50, doneCount: 0, doneTotal: null });
});

Deno.test("recovery does not depend on a new webhook: bounded stores and batches, official reads only when asked", async () => {
  const batches: Record<string, number> = {};
  const reads: string[] = [];
  const summary = await recoverAsaasFinancialEvents({
    listRecoveryStores: async (limit) => { assertEquals(limit, 2); return { state: "listed", stores: ["store-a", "store-b"] }; },
    recover: async (storeId, options) => {
      assertEquals(options?.limit, 10);
      batches[storeId] = (batches[storeId] ?? 0) + 1;
      if (storeId === "store-b") return { state: "busy" };
      return batches[storeId] === 1
        ? { state: "recovered", examined: 10, finished: 6, remaining: 3, reconcile: ["pay_synthetic0001"] }
        : { state: "recovered", examined: 3, finished: 0, remaining: 3, reconcile: [] };
    },
    beginReconciliation: async () => ({ state: "ready", revision: 1 }),
    fetchOfficialPayment: async (_store, id) => { reads.push(id); return payment({ status: "PENDING" }); },
    applySnapshot: async () => ({ state: "reconciled" }),
  }, { maxStores: 2, maxBatches: 5, limit: 10 });
  // Store A: a second batch makes no progress and the run stops there. Store B is being recovered elsewhere.
  assertEquals(batches, { "store-a": 2, "store-b": 1 });
  assertEquals(reads, ["pay_synthetic0001"]);
  assertEquals(summary, { stores: 2, batches: 2, examined: 13, finished: 6, reconciled: 1, remaining: 3 });
  assertEquals(await recoverAsaasFinancialEvents({ recover: async () => null, beginReconciliation: async () => null, applySnapshot: async () => null }),
    { stores: 0, batches: 0, examined: 0, finished: 0, reconciled: 0, remaining: 0 });
});

Deno.test("malformed bodies are refused after authentication", async () => {
  const { deps, calls } = await harness();
  for (const content of ["not json", [], { event: "PAYMENT_CONFIRMED" }]) {
    const req = new Request("https://backend.example.test", { method: "POST", headers: { "asaas-access-token": TOKEN }, body: typeof content === "string" ? content : JSON.stringify(content) });
    assertEquals((await handleAsaasFinancialWebhook(req, deps)).status, 400);
  }
  const big = new Request("https://backend.example.test", { method: "POST", headers: { "asaas-access-token": TOKEN }, body: JSON.stringify({ ...body(), pad: "x".repeat(70_000) }) });
  assertEquals((await handleAsaasFinancialWebhook(big, deps)).status, 400);
  assertEquals(calls, []);
});

Deno.test("routing: account events keep the existing handler; a charge event never reaches it, even when the financial path is unavailable", async () => {
  const hash = await hashWebhookAuthToken(TOKEN);
  const applied: string[] = [];
  const account: AsaasWebhookDeps = {
    findAccountByTokenHash: async (h) => h === hash ? { storeId: STORE, webhookTokenHash: hash } : null,
    apply: async (input) => { applied.push(input.eventType); return { state: input.eventType.startsWith("ACCOUNT_STATUS_") ? "processed" : "ignored" }; },
    reconcileEvents: async () => ({ state: "processed" }),
  };
  const { deps: financial, calls } = await harness();
  const accountEvent = { id: "evt_account&1", event: "ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED", account: { id: "acc-synthetic" },
    accountStatus: { commercialInfo: "APPROVED", bankAccountInfo: "APPROVED", documentation: "APPROVED", general: "APPROVED" } };
  assertEquals((await routeAsaasWebhook(request(accountEvent), { account, financial })).body, { received: true, processed: true });
  assertEquals(calls, []);
  // Enabled: a charge event never reaches the account handler.
  assertEquals((await routeAsaasWebhook(request(body()), { account, financial })).body, { received: true, processed: true });
  assertEquals(applied, ["ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED"]);
  // Financial path unavailable: fail safe. The charge event is refused so the provider delivers it again; it is
  // never handed to the account handler, stored as an account event or answered as received.
  for (const type of ["PAYMENT_CONFIRMED", "PAYMENT_RECEIVED", "PAYMENT_SOMETHING_NEW", "PAYMENT_", "PAYMENT_lowercase"]) {
    const refused = await routeAsaasWebhook(request(body(type)), { account, financial: null });
    assertEquals(refused, { status: 503, body: { received: false, error: "financial_processing_unavailable" } });
  }
  assertEquals(applied, ["ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED"]);
  // A malformed payment event type with the financial path enabled is refused there, not routed to accounts.
  assertEquals((await routeAsaasWebhook(request(body("PAYMENT_lowercase")), { account, financial })).status, 400);
  assertEquals(applied, ["ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED"]);
  // Account events are unaffected by the financial path being unavailable.
  assertEquals((await routeAsaasWebhook(request({ ...accountEvent, id: "evt_account&2" }), { account, financial: null })).body, { received: true, processed: true });
  assertEquals(applied.length, 2);
  assertEquals((await routeAsaasWebhook(request(body(), "x".repeat(40)), { account, financial })).status, 401);
});
