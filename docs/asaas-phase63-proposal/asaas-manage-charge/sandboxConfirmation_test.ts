// Temporary Sandbox payment-simulation window: simulated database and provider. No network.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { CHARGE_STORE } from "./charge.ts";
import { CHARGE_CONTROLLED_MASTER, CHARGE_SANDBOX_CONFIRMATION_ONLY, CHARGE_SANDBOX_CONFIRMATION_PATH, CHARGE_SANDBOX_CONFIRMATION_PAYMENT,
  createChargeOperations, type ChargeRow } from "./operations.ts";

const ACCOUNT = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01";
const CHARGE = "cccc0000-0000-4000-8000-000000000001";
const OTHER = "cccc0000-0000-4000-8000-000000000002";
const REF = `sd_charge_${CHARGE}`;
const PAY = CHARGE_SANDBOX_CONFIRMATION_PAYMENT;
const payment = (over: Record<string, unknown> = {}) => ({ id: PAY, customer: "cus_000001", externalReference: REF, billingType: "BOLETO",
  status: "PENDING", deleted: false, value: 10, dueDate: "2027-01-10", invoiceUrl: "https://sandbox.asaas.com/i/abc", bankSlipUrl: "https://sandbox.asaas.com/b/pdf/abc", ...over });

function world(over: { row?: Partial<ChargeRow>; confirm?: string | null; only?: string | null; official?: unknown; post?: () => Promise<Record<string, unknown>> } = {}) {
  const row: ChargeRow = { id: CHARGE, accountId: ACCOUNT, orderId: "00000000-0000-4000-8000-000000000001", reference: REF, token: null,
    state: "linked", status: "pending", providerStatus: "PENDING", sent: true, leaseExpiresAt: null, value: "10.00", dueDate: "2027-01-10", billingType: "BOLETO",
    paymentId: PAY, payerProviderId: "cus_000001", invoiceUrl: null, bankSlipUrl: null, identificationField: "1".repeat(47), barCode: "2".repeat(44), lastErrorCode: null, ...over.row };
  const log: string[] = [];
  const run = createChargeOperations({
    enabled: () => true,
    reconcileOnly: () => (over.only === undefined ? null : over.only),
    confirmOnly: () => (over.confirm === undefined ? CHARGE : over.confirm),
    scope: () => Promise.resolve(ACCOUNT),
    row: (id) => Promise.resolve(id === CHARGE ? row : id === OTHER ? { ...row, id: OTHER } : null),
    sentCount: () => Promise.resolve(1),
    preflightAuthorized: () => Promise.resolve(true),
    rpc: (name) => { log.push(`rpc:${name}`); return Promise.resolve({ state: "prepared" }); },
    transport: (method, path, body) => {
      log.push(`${method}:${path.split("?")[0]}${body === undefined ? "" : `:${body}`}`);
      if (method === "POST") return over.post ? over.post() : Promise.resolve(payment({ status: "RECEIVED" }));
      return Promise.resolve((over.official ?? payment()) as Record<string, unknown>);
    },
  });
  const act = (action: string, extra: Record<string, unknown> = { chargeId: CHARGE }, actor = CHARGE_CONTROLLED_MASTER) =>
    run(actor, { action, storeId: CHARGE_STORE, environment: "sandbox", ...extra });
  return { act, log };
}

Deno.test("simulation window ships closed", () => assertEquals(CHARGE_SANDBOX_CONFIRMATION_ONLY, null));

Deno.test("simulation window: one official read, then one POST to the fixed Sandbox path, and no database write", async () => {
  const w = world();
  const result = await w.act("simulate_confirm");
  assertEquals([result.state, result.paymentId, result.providerStatus, result.value], ["confirmation_sent", PAY, "RECEIVED", "10.00"]);
  assertEquals(w.log, [`GET:/payments/${PAY}`, `POST:${CHARGE_SANDBOX_CONFIRMATION_PATH}:{}`]);
});

Deno.test("simulation window: issuing, reconciling, another charge and another Master are refused before anything is called", async () => {
  const w = world();
  const attempts: [string, Record<string, unknown>][] = [["prepare_order", { value: "10.00" }], ["reserve", { orderId: OTHER, dueDate: "2027-01-10" }],
    ["authorize", { chargeId: CHARGE, expiresAt: "2027-01-05T12:05:00Z" }], ["recover", { chargeId: CHARGE }], ["reconcile", { chargeId: CHARGE }],
    ["create", { chargeId: CHARGE, authorizationId: OTHER }], ["simulate_confirm", { chargeId: OTHER }], ["status", { chargeId: OTHER }]];
  for (const [action, extra] of attempts) await assertRejects(() => w.act(action, extra), Error, "ASAAS_CHARGE_PHASE_NOT_AUTHORIZED");
  await assertRejects(() => w.act("simulate_confirm", { chargeId: CHARGE }, "dddddddd-dddd-4ddd-8ddd-dddddddddddd"), Error, "ASAAS_CHARGE_CONTROLLED_SCOPE_BLOCKED");
  assertEquals(w.log, []);
});

Deno.test("simulation is refused outside its window, including with issuing or reconciliation open", async () => {
  for (const w of [world({ confirm: null }), world({ confirm: null, only: CHARGE })]) {
    await assertRejects(() => w.act("simulate_confirm"), Error, "ASAAS_CHARGE_PHASE_NOT_AUTHORIZED");
    assertEquals(w.log, []);
  }
});

Deno.test("no POST unless the charge is locally pending and the provider still shows the same pending payment", async () => {
  const cases = [world({ row: { status: "confirmed" } }), world({ row: { providerStatus: "RECEIVED" } }), world({ row: { paymentId: "pay_another123" } }),
    world({ row: { state: "unknown" } }), world({ official: payment({ status: "RECEIVED" }) }), world({ official: payment({ deleted: true }) }),
    world({ official: payment({ value: 11 }) }), world({ official: payment({ externalReference: `sd_charge_${OTHER}` }) }), world({ official: { id: 1 } })];
  for (const w of cases) {
    assertEquals((await w.act("simulate_confirm")).state, "confirmation_not_applicable");
    assert(w.log.every((entry) => !entry.startsWith("POST") && !entry.startsWith("rpc")));
  }
});

Deno.test("inconclusive answer is reported as unknown and nothing is sent again; a 400 is a refusal", async () => {
  const lost = world({ post: () => Promise.reject({ code: "ASAAS_TIMEOUT", httpStatus: null }) });
  assertEquals((await lost.act("simulate_confirm")).state, "confirmation_unknown");
  assertEquals(lost.log.filter((entry) => entry.startsWith("POST")).length, 1);
  const refused = world({ post: () => Promise.reject({ code: "ASAAS_VALIDATION_ERROR", httpStatus: 400 }) });
  assertEquals((await refused.act("simulate_confirm")).state, "provider_rejected");
  const odd = world({ post: () => Promise.resolve({ unexpected: true }) });
  const result = await odd.act("simulate_confirm");
  assertEquals([result.state, result.answerRecognized, result.providerStatus], ["confirmation_sent", false, null]);
});

Deno.test("simulation window: status and diagnosis stay read-only", async () => {
  const w = world();
  assertEquals((await w.act("status")).state, "found");
  await w.act("diagnose");
  assert(w.log.length > 0 && w.log.every((entry) => entry.startsWith("GET")));
});
