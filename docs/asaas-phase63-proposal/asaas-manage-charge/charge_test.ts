// Phase 6.3 proposal: pure rules and HTTP entry. No network, no database.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { CHARGE_STORE, handleAsaasManageCharge, normalizeProviderPayment, readBankSlip, readPaymentList, serializeChargePayload, toMoney } from "./charge.ts";

const REF = "sd_charge_cccc0000-0000-4000-8000-000000000001";
const ADMIN = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const provider = (over: Record<string, unknown> = {}) => ({ id: "pay_abc123456", customer: "cus_000001", externalReference: REF, billingType: "BOLETO",
  status: "PENDING", deleted: false, value: 10, originalValue: null, dueDate: "2027-01-10", invoiceUrl: "https://sandbox.asaas.com/i/abc",
  bankSlipUrl: "https://sandbox.asaas.com/b/pdf/abc", cpfCnpj: "52998224725", ...over });

Deno.test("payload: exact official fields, stable bytes and hash", async () => {
  const a = await serializeChargePayload({ customer: "cus_000001", value: "10.00", dueDate: "2027-01-10", externalReference: REF });
  const b = await serializeChargePayload({ externalReference: REF, dueDate: "2027-01-10", value: "10.00", customer: "cus_000001" });
  assertEquals(a.serialized, b.serialized);
  assertEquals(a.hash, b.hash);
  assertEquals(JSON.parse(a.serialized), { billingType: "BOLETO", customer: "cus_000001", description: "ShopDrive - cobranca de homologacao (Sandbox)",
    dueDate: "2027-01-10", externalReference: REF, value: 10 });
  assert(/^[a-f0-9]{64}$/.test(a.hash));
  const other = await serializeChargePayload({ customer: "cus_000001", value: "10.01", dueDate: "2027-01-10", externalReference: REF });
  assert(other.hash !== a.hash);
});
Deno.test("payload: invalid terms never serialize", async () => {
  for (const bad of [{ value: "4.99" }, { value: "10" }, { value: "10.001" }, { dueDate: "10/01/2027" }, { customer: "52998224725" }, { externalReference: "order-1" }]) {
    await assertRejects(() => serializeChargePayload({ customer: "cus_000001", value: "10.00", dueDate: "2027-01-10", externalReference: REF, ...bad }));
  }
});
Deno.test("money: exact two decimals, never rounded", () => {
  assertEquals([toMoney(10), toMoney(10.5), toMoney("10.50"), toMoney("7"), toMoney(150.5)], ["10.00", "10.50", "10.50", "7.00", "150.50"]);
  assertEquals([toMoney(10.005), toMoney("10.005"), toMoney(-1), toMoney(NaN), toMoney(null), toMoney("abc")], [null, null, null, null, null, null]);
});
Deno.test("provider payment: reduced to link evidence, payer data dropped", () => {
  const p = normalizeProviderPayment(provider());
  assertEquals(p, { id: "pay_abc123456", customer: "cus_000001", externalReference: REF, billingType: "BOLETO", status: "PENDING", deleted: false,
    value: "10.00", originalValue: null, dueDate: "2027-01-10", invoiceUrl: "https://sandbox.asaas.com/i/abc", bankSlipUrl: "https://sandbox.asaas.com/b/pdf/abc" });
  assertEquals(normalizeProviderPayment(provider({ invoiceUrl: "https://evil.example/i/abc" }))?.invoiceUrl, null);
});
Deno.test("provider payment: missing or malformed evidence is null", () => {
  for (const bad of [{ id: "abc" }, { value: 10.005 }, { dueDate: undefined }, { deleted: "false" }, { status: null }, { customer: 1 }, { originalValue: "x" }]) {
    assertEquals(normalizeProviderPayment(provider(bad)), null);
  }
  assertEquals(normalizeProviderPayment(null), null);
  assertEquals(normalizeProviderPayment([provider()]), null);
});
Deno.test("payment list: count only from a provably complete list", () => {
  const page = (data: unknown[], over: Record<string, unknown> = {}) => ({ data, hasMore: false, totalCount: data.length, offset: 0, ...over });
  assertEquals(readPaymentList(page([]), REF), { count: 0, payment: null });
  assertEquals(readPaymentList(page([provider()]), REF).count, 1);
  assertEquals(readPaymentList(page([provider(), provider({ id: "pay_other12345" })]), REF), { count: 2, payment: null });
  assertEquals(readPaymentList(page([provider()], { hasMore: true }), REF).count, null);
  assertEquals(readPaymentList(page([provider()], { totalCount: 5 }), REF).count, null);
  assertEquals(readPaymentList(page([provider()], { offset: 100 }), REF).count, null);
  assertEquals(readPaymentList(page([provider({ externalReference: "another" })]), REF).count, null);
  assertEquals(readPaymentList(page([provider({ value: 10.005 })]), REF).count, null);
  assertEquals(readPaymentList({ data: "x" }, REF).count, null);
});
Deno.test("bank slip: digits only, exact lengths", () => {
  assertEquals(readBankSlip({ identificationField: "1".repeat(47), barCode: "2".repeat(44), nossoNumero: "123" }), { identificationField: "1".repeat(47), barCode: "2".repeat(44) });
  assertEquals(readBankSlip({ identificationField: "12345.67890 ".repeat(1), barCode: "x" }), { identificationField: null, barCode: null });
  assertEquals(readBankSlip(null), { identificationField: null, barCode: null });
});

const request = (body: unknown, headers: Record<string, string> = { Authorization: "Bearer token" }, method = "POST") =>
  new Request("https://example.test/asaas-manage-charge", { method, headers, body: method === "POST" ? (typeof body === "string" ? body : JSON.stringify(body)) : undefined });
const http = (over: Record<string, unknown> = {}) => {
  const calls: Record<string, unknown>[] = [];
  return { calls, deps: { getUserId: () => Promise.resolve(ADMIN as string | null), isAdmin: () => Promise.resolve(true),
    run: ((_actor: string, input: Record<string, unknown>) => { calls.push(input); return Promise.resolve({ state: "found" } as Record<string, unknown>); }) as
      ((actor: string, input: Record<string, unknown>) => Promise<Record<string, unknown>>) | null, ...over } };
};
const ok = { action: "status", storeId: CHARGE_STORE, environment: "sandbox", chargeId: "cccc0000-0000-4000-8000-000000000001" };

Deno.test("http: method, session and administrator", async () => {
  assertEquals((await handleAsaasManageCharge(request(null, {}, "GET"), http().deps)).status, 405);
  assertEquals((await handleAsaasManageCharge(request(ok, {}), http().deps)).status, 401);
  assertEquals((await handleAsaasManageCharge(request(ok), http({ getUserId: () => Promise.resolve(null) }).deps)).status, 401);
  assertEquals((await handleAsaasManageCharge(request(ok), http({ getUserId: () => Promise.reject(new Error("x")) }).deps)).status, 401);
  const h = http({ isAdmin: () => Promise.resolve(false) });
  assertEquals((await handleAsaasManageCharge(request(ok), h.deps)).status, 403);
  assertEquals(h.calls.length, 0);
});
Deno.test("http: Production, other stores, unknown actions and unexpected fields never reach the operations", async () => {
  const h = http();
  const cases: [unknown, number, string][] = [
    ["{", 400, "invalid_json"], [[], 400, "invalid_input"],
    [{ ...ok, environment: "production" }, 403, "ASAAS_PRODUCTION_BLOCKED"], [{ ...ok, environment: undefined }, 400, "ASAAS_INVALID_ENVIRONMENT"],
    [{ ...ok, storeId: "22222222-2222-4222-8222-222222222222" }, 403, "ASAAS_CHARGE_SCOPE_BLOCKED"],
    [{ ...ok, action: "delete" }, 400, "invalid_action"], [{ ...ok, action: "refund" }, 400, "invalid_action"],
    [{ ...ok, payloadHash: "a".repeat(64) }, 400, "invalid_input"], [{ ...ok, value: "999.00" }, 400, "invalid_input"],
    [{ ...ok, action: "create", authorizationId: ok.chargeId, customer: "cus_x" }, 400, "invalid_input"],
    [{ ...ok, action: "reserve", orderId: ok.chargeId, dueDate: "2027-01-10", chargeId: undefined, value: "10.00" }, 400, "invalid_input"],
  ];
  for (const [body, status, code] of cases) {
    const r = await handleAsaasManageCharge(request(body), h.deps);
    assertEquals([r.status, r.body.error], [status, code]);
  }
  assertEquals(h.calls.length, 0);
});
Deno.test("http: closed phase answers 403 and calls nothing", async () => {
  const r = await handleAsaasManageCharge(request(ok), http({ run: null }).deps);
  assertEquals([r.status, r.body.error], [403, "ASAAS_PHASE_63_NOT_AUTHORIZED"]);
});
Deno.test("http: states map to 200 or 409; failures never expose details", async () => {
  assertEquals((await handleAsaasManageCharge(request(ok), http().deps)).status, 200);
  const conflict = await handleAsaasManageCharge(request(ok), http({ run: () => Promise.resolve({ state: "reconciliation_required" }) }).deps);
  assertEquals([conflict.status, conflict.body.ok], [409, false]);
  const failed = await handleAsaasManageCharge(request(ok), http({ run: () => Promise.reject(new Error("secret detail $aact_key")) }).deps);
  assertEquals([failed.status, failed.body], [503, { ok: false, error: "ASAAS_CHARGE_OPERATION_FAILED" }]);
  const coded = await handleAsaasManageCharge(request(ok), http({ run: () => Promise.reject(new Error("ASAAS_CHARGE_CONTROLLED_SCOPE_BLOCKED")) }).deps);
  assertEquals([coded.status, coded.body.error], [400, "ASAAS_CHARGE_CONTROLLED_SCOPE_BLOCKED"]);
});
