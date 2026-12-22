// Phases 6.4.2/6.4.3 proposal: merchant issue orchestration with a simulated database and a simulated provider. No network.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { createMerchantOperations, handleMerchantCharge, MERCHANT_CHARGE_EXECUTION_ENABLED, serializeMerchantChargePayload, serializePayerPayload,
  type MerchantCharge, type MerchantOrder, type MerchantPayer } from "./merchant.ts";
import { serializeCustomerPayload } from "../asaas-manage-customer/operations.ts";

const STORE = "44444444-4444-4444-8444-444444444444", OTHER = "55555555-5555-4555-8555-555555555555";
const ACCOUNT = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb44", ORDER = "00000000-0000-4000-8000-000000000001", PROFILE = "66666666-6666-4666-8666-666666666666";
const PAYER = "dddd0000-0000-4000-8000-000000000001", CHARGE = "cccc0000-0000-4000-8000-000000000001";
const PREF = `sd_customer_${PAYER}`, CREF = `sd_charge_${CHARGE}`, TOKEN = "ffff0000-0000-4000-8000-000000000001", AUTH = "eeee0000-0000-4000-8000-000000000001";
const NOW = Date.parse("2027-01-05T12:00:00Z"), CPF = "11144477735";
const page = (data: unknown[]) => ({ data, hasMore: false, totalCount: data.length, offset: 0 });
const fail = (code: string, httpStatus: number | null) => Object.assign(new Error(code), { code, httpStatus });
const lease = () => new Date(NOW + 600_000).toISOString();

function world(over: { enabled?: boolean; order?: Partial<MerchantOrder> | null; payer?: Partial<MerchantPayer> | null; charge?: Partial<MerchantCharge> | null;
  post?: (path: string, body: string) => Record<string, unknown>; get?: (path: string) => Record<string, unknown> | undefined; rpc?: Record<string, (a: Record<string, unknown>) => Record<string, unknown>> } = {}) {
  const db = {
    order: over.order === null ? null : { id: ORDER, number: "#1042", customerId: PROFILE, customerName: "Maria Compradora", profileDocument: CPF, ...over.order } as MerchantOrder,
    payer: over.payer === null || over.payer === undefined ? null : { id: PAYER, document: CPF, reference: PREF, token: null, state: "linked", sent: true, leaseExpiresAt: null,
      providerId: "cus_000001", profileId: PROFILE, ...over.payer } as MerchantPayer,
    charge: over.charge === null || over.charge === undefined ? null : { id: CHARGE, payerId: PAYER, reference: CREF, token: TOKEN, state: "reserved", status: "creating", sent: false,
      leaseExpiresAt: lease(), value: "25.00", dueDate: "2027-01-12", paymentId: null, identificationField: null, lastErrorCode: null, ...over.charge } as MerchantCharge,
    association: false, provider: { customers: [] as Record<string, unknown>[], payments: [] as Record<string, unknown>[] },
  };
  const rpcs: string[] = [], http: string[] = [], posts: { path: string; body: string }[] = [];
  const defaults: Record<string, (a: Record<string, unknown>) => Record<string, unknown>> = {
    reserve_asaas_customer: (a) => { db.payer = { id: PAYER, document: a.p_document as string, reference: PREF, token: TOKEN, state: "reserved", sent: false, leaseExpiresAt: lease(),
      providerId: null, profileId: (a.p_customer_profile_id as string | null) ?? null }; return { state: "reserved", customerId: PAYER }; },
    merchant_authorize_asaas_customer_send: () => ({ authorizationId: AUTH }),
    claim_asaas_customer_send: () => { db.payer!.state = "sending"; db.payer!.sent = true; return { state: "claimed" }; },
    record_asaas_customer_unknown: () => { db.payer!.state = "unknown"; return { state: "ok" }; },
    complete_asaas_customer_reservation: (a) => { if (a.p_match_count === 1) { db.payer!.state = "linked"; db.payer!.providerId = a.p_provider_id as string; return { state: "linked" }; } return { state: "reconciliation_required" }; },
    merchant_associate_asaas_order_payer: () => { const was = db.association; db.association = true; return { state: was ? "existing" : "associated" }; },
    reserve_asaas_charge: (a) => { if (db.charge) return { state: "reservation_exists" };
      db.charge = { id: CHARGE, payerId: a.p_customer_id as string, reference: CREF, token: TOKEN, state: "reserved", status: "creating", sent: false, leaseExpiresAt: lease(),
        value: "25.00", dueDate: a.p_due_date as string, paymentId: null, identificationField: null, lastErrorCode: null }; return { state: "reserved", chargeId: CHARGE }; },
    recover_asaas_charge_reservation: () => { db.charge!.leaseExpiresAt = lease(); return { state: "recovered" }; },
    merchant_authorize_asaas_charge_send: () => ({ authorizationId: AUTH }),
    claim_asaas_charge_send: () => { if (db.charge!.sent) return { state: "reconciliation_required" }; db.charge!.state = "sending"; db.charge!.sent = true;
      return { state: "claimed", chargeId: CHARGE, attemptToken: TOKEN, externalReference: CREF, asaasCustomerId: db.payer!.providerId, value: db.charge!.value, dueDate: db.charge!.dueDate }; },
    record_asaas_charge_unknown: () => { db.charge!.state = "unknown"; return { state: "reconciliation_required" }; },
    record_asaas_charge_rejected: () => { db.charge!.state = "blocked"; db.charge!.lastErrorCode = "PROVIDER_REJECTED"; return { state: "provider_rejected" }; },
    complete_asaas_charge_send: (a) => { if (a.p_match_count === 1) { db.charge!.state = "linked"; db.charge!.status = "pending"; db.charge!.paymentId = (a.p_payment as { id: string }).id;
      return { state: "linked", paymentId: db.charge!.paymentId }; } db.charge!.state = "unknown"; return { state: "reconciliation_required" }; },
    record_asaas_charge_bank_slip: (a) => { db.charge!.identificationField = a.p_identification_field as string | null; return { state: "stored" }; },
  };
  const run = createMerchantOperations({
    enabled: () => over.enabled !== false, now: () => NOW,
    accountId: (store) => Promise.resolve(store === STORE ? ACCOUNT : null),
    order: (store, id) => Promise.resolve(store === STORE && db.order && id === db.order.id ? db.order : null),
    charge: (store) => Promise.resolve(store === STORE && db.charge ? { ...db.charge } : null),
    payer: (store, by) => Promise.resolve(store !== STORE || !db.payer ? null : by.id ? (by.id === db.payer.id ? { ...db.payer } : null)
      : by.profileId ? (db.payer.profileId === by.profileId ? { ...db.payer } : null) : by.orderId ? (db.association ? { ...db.payer } : null) : null),
    rpc: (name, args) => { rpcs.push(name); assertEquals(args.p_actor, STORE); assertEquals(args.p_store_id, STORE); assertEquals(args.p_environment, "sandbox");
      return Promise.resolve((over.rpc?.[name] ?? defaults[name])(args)); },
    transport: (store, method, path, body) => {
      assertEquals(store, STORE); http.push(`${method} ${path.split("?")[0]}`);
      if (method === "POST") {
        posts.push({ path, body: body! });
        const made = over.post ? over.post(path, body!) : path === "/customers" ? { ...JSON.parse(body!), id: "cus_new0001" }
          : { ...JSON.parse(body!), id: "pay_new_0001", status: "PENDING", deleted: false, invoiceUrl: "https://sandbox.asaas.com/i/new", bankSlipUrl: "https://sandbox.asaas.com/b/pdf/new" };
        (path === "/customers" ? db.provider.customers : db.provider.payments).push(made);
        return Promise.resolve(made);
      }
      const custom = over.get?.(path); if (custom) return Promise.resolve(custom);
      if (path.includes("/identificationField")) return Promise.resolve({ identificationField: "1".repeat(47), barCode: "2".repeat(44) });
      return Promise.resolve(page(path.startsWith("/customers") ? db.provider.customers : db.provider.payments));
    },
  });
  return { run, db, rpcs, http, posts };
}
const issue = { action: "issue", orderId: ORDER, dueDate: "2027-01-12" };

Deno.test("the merchant path is closed as delivered: nothing is read, written or called", async () => {
  assertEquals(MERCHANT_CHARGE_EXECUTION_ENABLED, false);
  const closed = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, null);
  assertEquals([closed.status, closed.body.error], [403, "ASAAS_MERCHANT_ISSUE_NOT_ENABLED"]);
  const w = world({ enabled: false });
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([out.status, out.body.error, w.rpcs.length, w.http.length], [403, "ASAAS_MERCHANT_ISSUE_NOT_ENABLED", 0, 0]);
});

Deno.test("request validation: amount, store, payer, reference and hash are never accepted from the browser", async () => {
  const w = world();
  for (const extra of [{ value: "1.00" }, { storeId: OTHER }, { chargeId: CHARGE }, { payloadHash: "a" }, { customerId: PAYER }, { environment: "production" }]) {
    const out = await handleMerchantCharge({ scope: "merchant", ...issue, ...extra }, STORE, w.run);
    assertEquals([out.status, out.body.error], [400, "invalid_input"]);
  }
  for (const bad of [{ ...issue, dueDate: "12/01/2027" }, { ...issue, orderId: "x" }, { ...issue, buyer: { cpfCnpj: CPF, email: "a@b.c" } }, { action: "create", orderId: ORDER }]) {
    const out = await handleMerchantCharge({ scope: "merchant", ...bad }, STORE, w.run);
    assertEquals(out.status, 400);
  }
  assertEquals([w.rpcs.length, w.http.length], [0, 0]);
});

Deno.test("another store's order, an unknown order and a store without subaccount answer the same and touch nothing", async () => {
  for (const [actor, w] of [[OTHER, world()], [STORE, world({ order: null })]] as const) {
    const out = await handleMerchantCharge({ scope: "merchant", ...issue }, actor, w.run);
    assertEquals([out.status, out.body.error, w.rpcs.length, w.http.length], [403, "ASAAS_MERCHANT_ORDER_NOT_AVAILABLE", 0, 0]);
  }
});

Deno.test("registered customer already in the payer registry: one boleto, amount from the database, line stored", async () => {
  const w = world({ payer: {} });
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([out.status, out.body.state], [200, "issued"]);
  assertEquals(w.posts.length, 1);
  assertEquals(JSON.parse(w.posts[0].body), { billingType: "BOLETO", customer: "cus_000001", description: "Pedido #1042", dueDate: "2027-01-12", externalReference: CREF, value: 25 });
  assertEquals(w.http, ["GET /payments", "POST /payments", "GET /payments/pay_new_0001/identificationField"]);
  assertEquals(w.rpcs, ["reserve_asaas_charge", "merchant_authorize_asaas_charge_send", "claim_asaas_charge_send", "complete_asaas_charge_send", "record_asaas_charge_bank_slip"]);
  assertEquals([w.db.charge!.state, w.db.charge!.identificationField], ["linked", "1".repeat(47)]);
  const again = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([again.body.state, w.posts.length], ["existing", 1]);
});

Deno.test("customer with document on file but not yet a payer: registered once, then charged", async () => {
  const w = world();
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals(out.body.state, "issued");
  assertEquals(w.posts.map((p) => p.path), ["/customers", "/payments"]);
  assertEquals(JSON.parse(w.posts[0].body), { cpfCnpj: CPF, externalReference: PREF, name: "Maria Compradora", notificationDisabled: true });
  assertEquals(w.rpcs.slice(0, 4), ["reserve_asaas_customer", "merchant_authorize_asaas_customer_send", "claim_asaas_customer_send", "complete_asaas_customer_reservation"]);
  assert(!w.rpcs.includes("merchant_associate_asaas_order_payer"));
});

Deno.test("missing buyer document: only the document is asked, nothing is created; invalid document refused", async () => {
  const w = world({ order: { customerId: null, profileDocument: null } });
  const ask = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  const bad = await handleMerchantCharge({ scope: "merchant", ...issue, buyer: { cpfCnpj: "111.111.111-11" } }, STORE, w.run);
  assertEquals([ask.status, ask.body.state, bad.body.state, w.rpcs.length, w.posts.length], [409, "buyer_document_required", "buyer_document_required", 0, 0]);
  const out = await handleMerchantCharge({ scope: "merchant", ...issue, buyer: { cpfCnpj: "529.982.247-25", name: "João Visitante" } }, STORE, w.run);
  assertEquals(out.body.state, "issued");
  assertEquals(JSON.parse(w.posts[0].body).cpfCnpj, "52998224725");
  assert(w.rpcs.includes("merchant_associate_asaas_order_payer") && w.db.association);
});

Deno.test("a buyer that already exists at the provider outside the registry is never attached or duplicated", async () => {
  const w = world({ get: (path) => path.startsWith("/customers") ? page([{ id: "cus_foreign", cpfCnpj: CPF, externalReference: "other" }]) : undefined });
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([out.body.state, w.posts.length], ["payer_review_required", 0]);
});

Deno.test("inconclusive answer of the charge POST: recorded as unknown; later only reconciliation by GET, never a second POST", async () => {
  let down = true;
  const w = world({ payer: {}, post: (path, body) => { if (down) throw fail("ASAAS_TIMEOUT", null);
    return { ...JSON.parse(body), id: "pay_x", status: "PENDING", deleted: false }; } });
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([out.status, out.body.state, w.db.charge!.state, w.posts.length], [409, "verification_required", "unknown", 1]);
  down = false;
  // The provider did create it: the reconciliation finds exactly one payment with the reference and links it.
  w.db.provider.payments.push({ id: "pay_late_0001", customer: "cus_000001", externalReference: CREF, billingType: "BOLETO", status: "PENDING", deleted: false, value: 25, dueDate: "2027-01-12" });
  for (const action of ["issue", "reconcile"]) {
    const next = await handleMerchantCharge({ scope: "merchant", ...issue, action, ...(action === "reconcile" ? { dueDate: undefined } : {}) } as Record<string, unknown>, STORE, w.run);
    assert(["issued", "existing"].includes(String(next.body.state)) || next.status === 400, JSON.stringify(next.body));
  }
  assertEquals([w.posts.length, w.db.charge!.state, w.db.charge!.paymentId], [1, "linked", "pay_late_0001"]);
});

Deno.test("reconcile of an inconclusive send with the provider unavailable stays inconclusive and sends nothing", async () => {
  const w = world({ payer: {}, charge: { state: "unknown", sent: true }, get: () => { throw fail("ASAAS_SERVER_ERROR", 503); } });
  const out = await handleMerchantCharge({ scope: "merchant", action: "reconcile", orderId: ORDER }, STORE, w.run);
  assertEquals([out.body.state, w.posts.length, w.db.charge!.state], ["verification_unavailable", 0, "unknown"]);
});

Deno.test("provider validation refusal (HTTP 400) is the only proof that nothing was created", async () => {
  const w = world({ payer: {}, post: () => { throw fail("ASAAS_VALIDATION_ERROR", 400); } });
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([out.body.state, w.db.charge!.lastErrorCode], ["rejected", "PROVIDER_REJECTED"]);
  const again = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([again.body.state, w.posts.length], ["rejected", 1]);
});

Deno.test("a payment with the reference already at the provider before the send: no POST, administrative review", async () => {
  const w = world({ payer: {} });
  w.db.provider.payments.push({ id: "pay_ghost_001", customer: "cus_000001", externalReference: CREF, billingType: "BOLETO", status: "PENDING", deleted: false, value: 25, dueDate: "2027-01-12" });
  w.db.charge = { id: CHARGE, payerId: PAYER, reference: CREF, token: TOKEN, state: "reserved", status: "creating", sent: false, leaseExpiresAt: lease(), value: "25.00", dueDate: "2027-01-12",
    paymentId: null, identificationField: null, lastErrorCode: null };
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run);
  assertEquals([out.body.state, w.posts.length], ["review_required", 0]);
});

Deno.test("two clicks at the same time: a single POST", async () => {
  const w = world({ payer: {} });
  const both = await Promise.all([handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run), handleMerchantCharge({ scope: "merchant", ...issue }, STORE, w.run)]);
  assertEquals(w.posts.length, 1);
  assert(both.some((r) => r.body.state === "issued"), JSON.stringify(both.map((r) => r.body)));
});

Deno.test("other payment in progress, order not eligible and expired reservation", async () => {
  const conflict = world({ payer: {}, rpc: { reserve_asaas_charge: () => ({ state: "payment_conflict" }) } });
  assertEquals((await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, conflict.run)).body.state, "other_payment_in_progress");
  const closed = world({ payer: {}, rpc: { reserve_asaas_charge: () => ({ state: "order_not_eligible" }) } });
  assertEquals([(await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, closed.run)).body.state, closed.posts.length], ["order_not_eligible", 0]);
  const expired = world({ payer: {}, charge: { leaseExpiresAt: new Date(NOW - 1000).toISOString() } });
  const out = await handleMerchantCharge({ scope: "merchant", ...issue }, STORE, expired.run);
  assertEquals([out.body.state, expired.rpcs[0], expired.posts.length], ["issued", "recover_asaas_charge_reservation", 1]);
});

Deno.test("payer bytes are identical to the homologated payer serialization; charge bytes carry only database terms", async () => {
  const mine = await serializePayerPayload("Maria Compradora", CPF, PREF);
  const homologated = await serializeCustomerPayload({ name: "Maria Compradora", cpfCnpj: CPF }, PREF);
  assertEquals([mine.serialized, mine.hash], [homologated.serialized, homologated.hash]);
  const charge = await serializeMerchantChargePayload({ customer: "cus_000001", value: "25.00", dueDate: "2027-01-12", externalReference: CREF, orderNumber: "#10\"42<x>" });
  assertEquals(JSON.parse(charge.serialized).description, "Pedido #1042x");
  let refused = 0;
  for (const terms of [{ value: "4.99" }, { customer: "x" }, { externalReference: "sd_charge_x" }, { dueDate: "2027-1-1" }]) {
    try { await serializeMerchantChargePayload({ customer: "cus_000001", value: "25.00", dueDate: "2027-01-12", externalReference: CREF, orderNumber: null, ...terms }); } catch { refused++; }
  }
  assertEquals(refused, 4);
});
