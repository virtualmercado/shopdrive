// Synthetic only: no network, no database, no credential. Mocks stand in for the database functions and Asaas.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import { moneyText, parseFinancialWebhook, sanitizePayment } from "./financialEvents.ts";
import { type FinancialWebhookDeps, handleAsaasFinancialWebhook, routeAsaasWebhook } from "./financialWebhook.ts";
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
    recover: async () => { calls.push("recover"); return { state: "recovered" }; },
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

Deno.test("the stored payload keeps no personal, card or link data and sums only concluded refunds", async () => {
  const event = await parseFinancialWebhook(body("PAYMENT_PARTIALLY_REFUNDED", {}, payment({
    refunds: [{ status: "DONE", value: 10, dateCreated: "2027-01-06 09:00:00", description: "x" },
      { status: "PENDING", value: 5 }, { status: "CANCELLED", value: 7 }, { status: "DONE", value: 2.5 }],
  })));
  assert(event);
  const text = JSON.stringify(event.payload);
  for (const leak of ["Maria", "8829", "secret", "example.test", "description", "creditCard", "invoiceUrl"]) assert(!text.includes(leak), leak);
  const stored = event.payload.payment as Record<string, unknown>;
  assertEquals(stored.refundedValue, "12.50");
  assertEquals(stored.value, "150.50");
  assertEquals(event.paymentId, "pay_synthetic0001");
  assertEquals(event.payloadHash.length, 64);
  assertEquals((await parseFinancialWebhook(body("PAYMENT_PARTIALLY_REFUNDED")))!.payloadHash === event.payloadHash, false);
  assertEquals((sanitizePayment(payment({ refunds: [{ status: "PENDING", value: 5 }] })) as Record<string, unknown>).refundedValue, null);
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

Deno.test("reconciliation uses only the simulated official state and only when the database asks for it", async () => {
  const asked: string[] = [];
  const snapshots: unknown[] = [];
  const { deps } = await harness({
    process: async () => ({ state: "reconciliation_required" }),
    fetchOfficialPayment: async (_store, id) => { asked.push(id); return payment({ status: "RECEIVED", description: "Maria" }); },
    applySnapshot: async (_store, _id, snapshot) => { snapshots.push(snapshot); return { state: "reconciled" }; },
  });
  assertEquals((await handleAsaasFinancialWebhook(request(body("PAYMENT_DELETED")), deps)).body, { received: true, reconciled: true });
  assertEquals(asked, ["pay_synthetic0001"]);
  assert(!JSON.stringify(snapshots[0]).includes("Maria"));
  // No reader configured, a failed read or a different payment: nothing is applied.
  for (const fetchOfficialPayment of [undefined, async () => { throw new Error("down"); }, async () => payment({ id: "pay_another00001" })]) {
    const other = await harness({ process: async () => ({ state: "reconciliation_required" }), fetchOfficialPayment });
    assertEquals((await handleAsaasFinancialWebhook(request(body("PAYMENT_DELETED")), other.deps)).body, { received: true, deferred: true });
    assert(!other.calls.includes("snapshot"));
  }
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

Deno.test("routing: account events and the disabled state keep the existing account handler untouched", async () => {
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
  // Disabled (today's deployed behaviour): the charge event follows the existing handler exactly as before.
  assertEquals((await routeAsaasWebhook(request(body()), { account, financial: null })).body, { received: true, ignored: true });
  assertEquals(applied, ["ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED", "PAYMENT_CONFIRMED"]);
  assertEquals((await routeAsaasWebhook(request(body(), "x".repeat(40)), { account, financial })).status, 401);
});
