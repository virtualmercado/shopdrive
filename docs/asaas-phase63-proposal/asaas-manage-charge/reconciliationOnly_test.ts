// Temporary reconciliation-only window: simulated database and provider. No network.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { CHARGE_STORE, describeBankSlip, describePaymentList } from "./charge.ts";
import { CHARGE_CONTROLLED_MASTER, createChargeOperations, type ChargeRow } from "./operations.ts";

const ACCOUNT = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01";
const CHARGE = "cccc0000-0000-4000-8000-000000000001";
const OTHER = "cccc0000-0000-4000-8000-000000000002";
const REF = `sd_charge_${CHARGE}`;
const payment = (over: Record<string, unknown> = {}) => ({ id: "pay_abc123456", customer: "cus_000001", externalReference: REF, billingType: "BOLETO",
  status: "PENDING", deleted: false, value: 10, dueDate: "2027-01-10", invoiceUrl: "https://sandbox.asaas.com/i/abc", bankSlipUrl: "https://sandbox.asaas.com/b/pdf/abc", ...over });
const page = (data: unknown[]) => ({ object: "list", data, hasMore: false, totalCount: data.length, limit: 100, offset: 0 });

function world(over: { row?: Partial<ChargeRow>; only?: string | null; list?: unknown } = {}) {
  const row: ChargeRow = { id: CHARGE, accountId: ACCOUNT, orderId: "00000000-0000-4000-8000-000000000001", reference: REF, token: "ffff0000-0000-4000-8000-000000000001",
    state: "unknown", status: "creating", providerStatus: null, sent: true, leaseExpiresAt: null, value: "10.00", dueDate: "2027-01-10", billingType: "BOLETO",
    paymentId: null, payerProviderId: "cus_000001", invoiceUrl: null, bankSlipUrl: null, identificationField: null, barCode: null, lastErrorCode: "RESULT_UNKNOWN", ...over.row };
  const log: string[] = [];
  const run = createChargeOperations({
    enabled: () => true,
    reconcileOnly: () => (over.only === undefined ? CHARGE : over.only),
    scope: () => Promise.resolve(ACCOUNT),
    row: (id) => Promise.resolve(id === CHARGE ? row : id === OTHER ? { ...row, id: OTHER } : null),
    sentCount: () => Promise.resolve(0),
    preflightAuthorized: () => Promise.resolve(true),
    rpc: (name, args) => {
      log.push(`rpc:${name}`);
      if (name === "complete_asaas_charge_send") return Promise.resolve(args.p_match_count === 1 ? { state: "linked", paymentId: "pay_abc123456", reconcile: false } : { state: "reconciliation_required" });
      if (name === "record_asaas_charge_bank_slip") return Promise.resolve({ state: "stored", hasIdentificationField: args.p_identification_field !== null });
      if (name === "recover_asaas_financial_webhook_events") return Promise.resolve({ state: "recovered", examined: 0, reconcile: [] });
      return Promise.resolve({ state: "reconciliation_required" });
    },
    transport: (method, path) => {
      log.push(`${method}:${path.split("?")[0]}`);
      if (path.endsWith("/identificationField")) return Promise.resolve({ identificationField: "1".repeat(47), barCode: "2".repeat(44) });
      return Promise.resolve((over.list ?? page([payment()])) as Record<string, unknown>);
    },
  });
  const act = (action: string, extra: Record<string, unknown> = { chargeId: CHARGE }, actor = CHARGE_CONTROLLED_MASTER) =>
    run(actor, { action, storeId: CHARGE_STORE, environment: "sandbox", ...extra });
  return { act, log };
}

Deno.test("reconciliation only: every creating action is refused before anything is read or called", async () => {
  const w = world();
  const attempts: [string, Record<string, unknown>][] = [["prepare_order", { value: "10.00" }], ["reserve", { orderId: OTHER, dueDate: "2027-01-10" }],
    ["authorize", { chargeId: CHARGE, expiresAt: "2027-01-05T12:05:00Z" }], ["recover", { chargeId: CHARGE }],
    ["create", { chargeId: CHARGE, authorizationId: OTHER }]];
  for (const [action, extra] of attempts) await assertRejects(() => w.act(action, extra), Error, "ASAAS_CHARGE_PHASE_NOT_AUTHORIZED");
  assertEquals(w.log, []);
});

Deno.test("reconciliation only: another charge and another Master are refused", async () => {
  const w = world();
  for (const action of ["status", "diagnose", "reconcile"]) await assertRejects(() => w.act(action, { chargeId: OTHER }), Error, "ASAAS_CHARGE_PHASE_NOT_AUTHORIZED");
  await assertRejects(() => w.act("reconcile", { chargeId: CHARGE }, "dddddddd-dddd-4ddd-8ddd-dddddddddddd"), Error, "ASAAS_CHARGE_CONTROLLED_SCOPE_BLOCKED");
  assertEquals(w.log, []);
});

Deno.test("reconciliation only: the inconclusive charge is linked with GET requests only", async () => {
  const w = world();
  const result = await w.act("reconcile");
  assertEquals([result.state, result.paymentId, result.bankSlip], ["linked", "pay_abc123456", "stored"]);
  assert(w.log.every((entry) => !entry.startsWith("POST")));
  assertEquals(w.log, ["GET:/payments", "rpc:complete_asaas_charge_send", "GET:/payments/pay_abc123456/identificationField",
    "rpc:record_asaas_charge_bank_slip", "rpc:recover_asaas_financial_webhook_events"]);
});

Deno.test("diagnosis: reads only, writes nothing and names the refused field without payer data", async () => {
  const w = world({ list: page([payment({ value: 10.005, customer: "cus_secret", description: "private text" })]) });
  const result = await w.act("diagnose");
  assertEquals(w.log, ["GET:/payments"]);
  const list = result.list as { evidenceCount: unknown; items: Record<string, unknown>[] };
  assertEquals([result.state, list.evidenceCount, list.items[0].normalized, list.items[0].valueAsMoney, list.items[0].customerMatches], ["diagnosed", null, false, null, false]);
  assert(!JSON.stringify(result).includes("cus_secret") && !JSON.stringify(result).includes("private text"));
});

Deno.test("diagnosis helpers: complete answer is accepted; link path and bank slip digits are never echoed", () => {
  const described = describePaymentList(page([payment()]), REF, "cus_000001") as { evidenceCount: unknown; items: Record<string, unknown>[] };
  assertEquals([described.evidenceCount, described.items[0].normalized, described.items[0].id], [1, true, "pay_abc123456"]);
  assert(!JSON.stringify(described).includes("/i/abc"));
  const slip = describeBankSlip({ identificationField: "1".repeat(47), barCode: "2".repeat(44) });
  assertEquals(slip.accepted, { identificationField: true, barCode: true });
  assert(!JSON.stringify(slip).includes("1111"));
});
