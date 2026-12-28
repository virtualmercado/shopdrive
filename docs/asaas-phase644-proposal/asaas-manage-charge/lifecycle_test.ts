// Phase 6.4.4 proposal: cancellation, refund request, official follow-up and Master release with a simulated database and a
// simulated provider. No network.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { createLifecycleOperations, handleMasterRelease, handleMerchantLifecycle, MASTER_CHARGE_RELEASE_ENABLED, MERCHANT_CHARGE_CANCEL_EXECUTION_ENABLED,
  MERCHANT_CHARGE_REFUND_EXECUTION_ENABLED, refundProgress } from "./lifecycle.ts";

const STORE = "44444444-4444-4444-8444-444444444444", OTHER = "55555555-5555-4555-8555-555555555555", MASTER = "99999999-9999-4999-8999-999999999999";
const ACCOUNT = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb44", ORDER = "00000000-0000-4000-8000-000000000001", CHARGE = "cccc0000-0000-4000-8000-000000000001";
const OP = "aaaa0000-0000-4000-8000-000000000001", TOKEN = "ffff0000-0000-4000-8000-000000000001", PAY = "pay_0_abc123def456";
const URL_OK = "https://sandbox.asaas.com/refund/request/abc123";
const fail = (code: string, httpStatus: number | null) => Object.assign(new Error(code), { code, httpStatus });
const page = (data: unknown[]) => ({ object: "list", data, hasMore: false, totalCount: data.length, limit: 100, offset: 0 });

interface Over { cancel?: boolean; refund?: boolean; status?: string; state?: string; providerStatus?: string; deleted?: boolean; refunds?: unknown[];
  getFails?: boolean; send?: (method: string, path: string) => Record<string, unknown>; account?: boolean }
function world(over: Over = {}) {
  const db = { status: over.status ?? "pending", state: over.state ?? "linked", fresh: false, late: false,
    op: null as null | { kind: string; state: string; outcome: string | null; url: string | null } };
  const provider = { status: over.providerStatus ?? "PENDING", deleted: over.deleted ?? false, refunds: over.refunds ?? [] as unknown[], getFails: over.getFails ?? false };
  const http: string[] = [], rpcs: string[] = [];
  const paid = ["confirmed", "settled", "refunded"];
  const final = ["done", "refused", "not_applied", "denied"];
  const rpc: Record<string, (a: Record<string, unknown>) => Record<string, unknown>> = {
    begin_asaas_charge_reconciliation: (a) => { assertEquals(a.p_payment_id, PAY); return { state: "ready", revision: 7 }; },
    apply_asaas_charge_provider_snapshot: (a) => {
      const snap = a.p_snapshot as Record<string, unknown>; assertEquals(a.p_expected_revision, 7); assertEquals(snap.id, PAY);
      const refs = snap.officialRefunds as { complete?: boolean; doneTotal?: string | null } | null;
      const next = snap.deleted === true ? "cancelled" : ({ PENDING: "pending", OVERDUE: "overdue", CONFIRMED: "confirmed", RECEIVED: "settled", REFUNDED: "refunded" } as Record<string, string>)[String(snap.status)];
      if (!next) return { state: "unsupported_provider_status" };
      if (next === "refunded" && !(refs?.complete && refs.doneTotal === "25.00")) return { state: "refund_evidence_required" };
      db.status = next; db.fresh = true;
      if (db.op && !final.includes(db.op.state)) {
        if (db.op.kind === "cancel" && next === "cancelled") { db.op.state = "done"; db.op.outcome = "OFFICIAL_CANCELLED"; }
        if (db.op.kind === "cancel" && paid.includes(next)) { db.op.state = "refused"; db.op.outcome = "CHARGE_PAID"; }
        if (db.op.kind === "refund" && next === "refunded") { db.op.state = "done"; db.op.outcome = "OFFICIAL_REFUNDED"; }
      }
      return { state: "reconciled" };
    },
    begin_asaas_charge_operation: (a) => {
      assertEquals(a.p_order_id, ORDER);
      if (db.op && !final.includes(db.op.state)) return { state: "operation_in_progress", operationId: OP, kind: db.op.kind, operationState: db.op.state, paymentId: PAY };
      if (a.p_kind === "cancel" && paid.includes(db.status)) return { state: "charge_paid" };
      if (a.p_kind === "cancel" && !["pending", "viewed", "overdue"].includes(db.status)) return { state: "not_cancellable" };
      if (a.p_kind === "refund" && db.status !== "settled") return { state: "not_refundable" };
      if (!db.fresh) return { state: "official_check_required", paymentId: PAY };
      db.op = { kind: a.p_kind as string, state: "claimed", outcome: null, url: null }; db.fresh = false;
      return { state: "claimed", operationId: OP, attemptToken: TOKEN, kind: a.p_kind, paymentId: PAY, value: a.p_kind === "refund" ? "25.00" : null };
    },
    record_asaas_charge_operation_result: (a) => {
      assertEquals(a.p_operation_id, OP); assertEquals(a.p_attempt_token, TOKEN);
      const op = db.op!;
      if (final.includes(op.state)) return { state: op.state, final: true };
      if (a.p_result === "unknown") { if (op.state === "claimed") { op.state = "unknown"; op.outcome = "RESULT_UNKNOWN"; } return { state: "verification_required" }; }
      if (a.p_result === "refused") { if (a.p_http_status !== 400 || op.state !== "claimed") return { state: "not_applicable" }; op.state = "refused"; op.outcome = "PROVIDER_REFUSED"; return { state: "refused" }; }
      if (op.kind === "cancel") return { state: "awaiting_official_state" };
      op.state = "requested"; op.url = a.p_payer_action_url as string | null; return { state: "requested" };
    },
    settle_asaas_charge_operation: (a) => {
      const op = db.op!; const off = a.p_official as { status?: string; refunds?: { complete: boolean; count: number; openCount: number } | null } | null;
      if (!final.includes(op.state)) {
        if (op.kind === "cancel" && db.late && ["pending", "overdue"].includes(db.status)) { op.state = "not_applied"; op.outcome = "OFFICIAL_NOT_CANCELLED"; }
        if (op.kind === "refund" && off?.status === "REFUND_IN_PROGRESS") op.state = "processing";
        else if (op.kind === "refund" && off?.status === "REFUND_REQUESTED" && ["claimed", "unknown"].includes(op.state)) op.state = "requested";
        else if (op.kind === "refund" && off?.status === "RECEIVED" && off.refunds?.complete && db.late) {
          if (["requested", "processing"].includes(op.state) && off.refunds.openCount === 0) { op.state = "denied"; op.outcome = "REFUND_DENIED"; }
          else if (off.refunds.count === 0) { op.state = "not_applied"; op.outcome = "OFFICIAL_NO_REFUND"; }
        }
      }
      return { state: op.state, kind: op.kind, outcome: op.outcome, final: final.includes(op.state) };
    },
  };
  const run = createLifecycleOperations({
    cancelEnabled: () => over.cancel !== false, refundEnabled: () => over.refund !== false,
    accountId: (store) => Promise.resolve(store === STORE && over.account !== false ? ACCOUNT : null),
    ownsOrder: (store, id) => Promise.resolve(store === STORE && id === ORDER),
    charge: (store) => Promise.resolve(store === STORE ? { id: CHARGE, state: db.state, status: db.status, paymentId: db.state === "linked" ? PAY : null } : null),
    openOperation: () => Promise.resolve(db.op && !final.includes(db.op.state) ? { id: OP, kind: db.op.kind, state: db.op.state } : null),
    rpc: (name, args) => { rpcs.push(name);
      if (name.includes("operation")) { assertEquals(args.p_actor, STORE); assertEquals(args.p_environment, "sandbox"); assertEquals(args.p_account_id, ACCOUNT); }
      assertEquals(args.p_store_id, STORE); return Promise.resolve(rpc[name](args)); },
    transport: (store, method, path) => {
      assertEquals(store, STORE); http.push(`${method} ${path.split("?")[0]}`);
      if (method !== "GET") return Promise.resolve().then(() => over.send ? over.send(method, path) : method === "DELETE" ? (provider.deleted = true, { deleted: true, id: PAY }) : (provider.status = "REFUND_REQUESTED", { requestUrl: URL_OK }));
      if (provider.getFails) return Promise.reject(fail("ASAAS_TIMEOUT", null));
      if (path.includes("/refunds")) return Promise.resolve(page(provider.refunds));
      return Promise.resolve({ id: PAY, customer: "cus_000001", externalReference: `sd_charge_${CHARGE}`, billingType: "BOLETO", status: provider.status, value: 25, netValue: 24.01,
        dueDate: "2027-01-12", originalDueDate: "2027-01-12", deleted: provider.deleted });
    },
  });
  const sends = () => http.filter((line) => !line.startsWith("GET"));
  return { db, provider, http, rpcs, sends, run: (action: string, store = STORE) => run(store, { scope: "merchant", action, orderId: ORDER }) };
}

Deno.test("the three switches ship as: cancellation off, refund off, Master release on", () => {
  assertEquals([MERCHANT_CHARGE_CANCEL_EXECUTION_ENABLED, MERCHANT_CHARGE_REFUND_EXECUTION_ENABLED, MASTER_CHARGE_RELEASE_ENABLED], [false, false, true]);
});

Deno.test("closed switch: nothing is read, written or sent", async () => {
  const w = world({ cancel: false, refund: false });
  for (const action of ["cancel", "refund", "check"]) {
    let message = ""; try { await w.run(action); } catch (caught) { message = (caught as Error).message; }
    assertEquals(message, "ASAAS_MERCHANT_LIFECYCLE_NOT_ENABLED");
  }
  assertEquals([w.http, w.rpcs], [[], []]);
  assertEquals((await handleMerchantLifecycle({ scope: "merchant", action: "cancel", orderId: ORDER }, STORE, null)).status, 403);
  const onlyCancel = world({ refund: false });
  let message = ""; try { await onlyCancel.run("refund"); } catch (caught) { message = (caught as Error).message; }
  assertEquals([message, onlyCancel.http.length], ["ASAAS_MERCHANT_LIFECYCLE_NOT_ENABLED", 0]);
});

Deno.test("cancellation: official read, one DELETE, official read again, cancelled only by the official state", async () => {
  const w = world();
  assertEquals(await w.run("cancel"), { state: "cancelled" });
  assertEquals(w.http, [`GET /payments/${PAY}`, `DELETE /payments/${PAY}`, `GET /payments/${PAY}`]);
  assertEquals([w.db.status, w.db.op?.state, w.db.op?.outcome], ["cancelled", "done", "OFFICIAL_CANCELLED"]);
  assertEquals(w.rpcs.filter((name) => name === "begin_asaas_charge_operation").length, 1);
});

Deno.test("cancellation of a boleto the provider already shows as paid: refused, no DELETE", async () => {
  for (const providerStatus of ["CONFIRMED", "RECEIVED"]) {
    const w = world({ providerStatus });
    assertEquals(await w.run("cancel"), { state: "charge_paid" });
    assertEquals([w.sends(), w.db.op], [[], null]);
    assert(["confirmed", "settled"].includes(w.db.status));
  }
});

Deno.test("official state unavailable before the send: nothing is sent and no request is recorded", async () => {
  const w = world({ getFails: true });
  assertEquals(await w.run("cancel"), { state: "verification_unavailable" });
  assertEquals([w.sends(), w.db.op, w.rpcs.includes("begin_asaas_charge_operation")], [[], null, false]);
});

Deno.test("inconclusive DELETE (timeout): never a second DELETE; later clicks only read; the official state concludes", async () => {
  const w = world({ send: () => { throw fail("ASAAS_TIMEOUT", null); } });
  assertEquals(await w.run("cancel"), { state: "cancel_verification_required" });
  assertEquals([w.db.op?.state, w.db.status], ["unknown", "pending"]);
  assertEquals(await w.run("cancel"), { state: "cancel_verification_required" });
  assertEquals(await w.run("check"), { state: "cancel_verification_required" });
  assertEquals(w.sends().length, 1);
  w.provider.deleted = true;                       // the DELETE had reached the provider
  assertEquals(await w.run("check"), { state: "cancelled" });
  assertEquals([w.sends().length, w.db.status], [1, "cancelled"]);
});

Deno.test("inconclusive DELETE that the later official read shows never happened: concluded as not applied, charge still active", async () => {
  const w = world({ send: () => { throw fail("ASAAS_NETWORK_ERROR", null); } });
  await w.run("cancel"); w.db.late = true;
  assertEquals(await w.run("check"), { state: "cancel_not_applied" });
  assertEquals([w.db.status, w.sends().length], ["pending", 1]);
});

Deno.test("DELETE refused by validation (HTTP 400): refused, no retry; any other answer is inconclusive", async () => {
  const refused = world({ send: () => { throw fail("ASAAS_VALIDATION_ERROR", 400); } });
  assertEquals(await refused.run("cancel"), { state: "cancel_refused" });
  assertEquals([refused.sends().length, refused.db.op?.outcome, refused.db.status], [1, "PROVIDER_REFUSED", "pending"]);
  for (const send of [() => { throw fail("ASAAS_PROVIDER_ERROR", 500); }, () => ({ deleted: false, id: PAY }), () => ({ deleted: true, id: "pay_0_other000000" }), () => ({})]) {
    const w = world({ send });
    assertEquals(await w.run("cancel"), { state: "cancel_verification_required" });
    assertEquals([w.db.op?.state, w.sends().length], ["unknown", 1]);
  }
});

Deno.test("payment arriving after an inconclusive cancellation: the request ends refused and the charge shows the payment", async () => {
  const w = world({ send: () => { throw fail("ASAAS_TIMEOUT", null); } });
  await w.run("cancel"); w.provider.status = "RECEIVED";
  assertEquals(await w.run("check"), { state: "charge_paid" });
  assertEquals([w.db.status, w.db.op?.outcome], ["settled", "CHARGE_PAID"]);
});

Deno.test("refund request of a settled boleto: one POST to the boleto refund endpoint; requested is not refunded", async () => {
  const w = world({ status: "settled", providerStatus: "RECEIVED" });
  assertEquals(await w.run("refund"), { state: "refund_requested" });
  assertEquals(w.sends(), [`POST /payments/${PAY}/bankSlip/refund`]);
  assertEquals([w.db.status, w.db.op?.state, w.db.op?.url], ["settled", "requested", URL_OK]);
  assertEquals(await w.run("refund"), { state: "refund_requested" });          // second click: follow-up only
  assertEquals(w.sends().length, 1);
});

Deno.test("refund follow-up by official reads: processing, then refunded only with the complete official list", async () => {
  const w = world({ status: "settled", providerStatus: "RECEIVED" });
  await w.run("refund");
  w.provider.status = "REFUND_IN_PROGRESS"; w.provider.refunds = [{ status: "PENDING", value: 25 }];
  assertEquals(await w.run("check"), { state: "refund_processing" });
  assertEquals(w.db.status, "settled");
  w.provider.status = "REFUNDED"; w.provider.refunds = [{ status: "DONE", value: 20 }];
  assertEquals(await w.run("check"), { state: "refund_processing" });           // returned amount below the paid amount: not concluded
  assertEquals(w.db.status, "settled");
  w.provider.refunds = [{ status: "DONE", value: 25 }];
  assertEquals(await w.run("check"), { state: "refunded" });
  assertEquals([w.db.status, w.db.op?.state, w.sends().length], ["refunded", "done", 1]);
});

Deno.test("refund denied: only with the complete official list showing no refund in progress", async () => {
  const w = world({ status: "settled", providerStatus: "RECEIVED" });
  await w.run("refund"); w.db.late = true;
  w.provider.status = "RECEIVED"; w.provider.refunds = [{ status: "CANCELLED", value: 25 }];
  assertEquals(await w.run("check"), { state: "refund_denied" });
  assertEquals([w.db.status, w.db.op?.outcome], ["settled", "REFUND_DENIED"]);
});

Deno.test("refund answers that are not a proven request stay inconclusive; a validation refusal ends refused", async () => {
  for (const send of [() => ({}), () => ({ requestUrl: "http://sandbox.asaas.com/x" }), () => ({ requestUrl: "https://evil.example/asaas.com/x" }), () => { throw fail("ASAAS_TIMEOUT", null); }]) {
    const w = world({ status: "settled", providerStatus: "RECEIVED", send });
    assertEquals(await w.run("refund"), { state: "refund_verification_required" });
    assertEquals([w.db.op?.state, w.db.op?.url, w.sends().length], ["unknown", null, 1]);
  }
  const refused = world({ status: "settled", providerStatus: "RECEIVED", send: () => { throw fail("ASAAS_VALIDATION_ERROR", 400); } });
  assertEquals(await refused.run("refund"), { state: "refund_refused" });
  assertEquals(refused.db.status, "settled");
});

Deno.test("refund is not requested for an unpaid or merely confirmed boleto", async () => {
  for (const providerStatus of ["PENDING", "OVERDUE", "CONFIRMED"]) {
    const w = world({ providerStatus });
    assertEquals(await w.run("refund"), { state: "not_refundable" });
    assertEquals(w.sends(), []);
  }
});

Deno.test("another store, a store without subaccount and a charge that was never issued get nothing", async () => {
  const w = world();
  assertEquals(await w.run("cancel", OTHER), { state: "not_available" });
  assertEquals(await world({ account: false }).run("cancel"), { state: "not_available" });
  assertEquals((await handleMerchantLifecycle({ scope: "merchant", action: "cancel", orderId: ORDER }, OTHER, (store, input) => w.run(String(input.action), store))).status, 403);
  const reserved = world({ state: "reserved" });
  assertEquals(await reserved.run("cancel"), { state: "charge_not_issued" });
  assertEquals([w.http, reserved.http], [[], []]);
});

Deno.test("HTTP entry: only the order id is accepted; answers map to 200 or 409", async () => {
  const w = world(); const run = (store: string, input: Record<string, unknown>) => w.run(String(input.action), store);
  for (const body of [{ scope: "merchant", action: "cancel", orderId: ORDER, storeId: OTHER }, { scope: "merchant", action: "cancel", orderId: "x" },
    { scope: "merchant", action: "cancel", orderId: ORDER, paymentId: PAY }, { scope: "merchant", action: "refund", orderId: ORDER, value: 1 }]) {
    assertEquals((await handleMerchantLifecycle(body, STORE, run)).status, 400);
  }
  assertEquals((await handleMerchantLifecycle({ scope: "merchant", action: "delete", orderId: ORDER }, STORE, run)).body.error, "invalid_action");
  assertEquals(w.http, []);
  const done = await handleMerchantLifecycle({ scope: "merchant", action: "cancel", orderId: ORDER }, STORE, run);
  assertEquals([done.status, done.body], [200, { ok: true, state: "cancelled" }]);
  const again = await handleMerchantLifecycle({ scope: "merchant", action: "cancel", orderId: ORDER }, STORE, run);
  assertEquals([again.status, again.body.ok, again.body.state], [409, false, "not_cancellable"]);
  assert(!JSON.stringify([done.body, again.body]).includes("pay_"));
});

Deno.test("refund list summary: complete only when the whole official list was read", () => {
  assertEquals(refundProgress([page([{ status: "PENDING", value: 25 }, { status: "CANCELLED", value: 25 }])]), { complete: true, count: 2, openCount: 1 });
  assertEquals(refundProgress([page([])]), { complete: true, count: 0, openCount: 0 });
  assertEquals(refundProgress([{ ...page([{ status: "DONE", value: 25 }]), hasMore: true }]), { complete: false, count: 0, openCount: 0 });
  assertEquals(refundProgress([page([{ status: "SOMETHING_NEW", value: 25 }])]), { complete: false, count: 0, openCount: 0 });
});

Deno.test("Master release: verified administrator only, Sandbox only, reason required; the database decides", async () => {
  const calls: Record<string, unknown>[] = [];
  const deps = (answer: Record<string, unknown>, enabled = true) => ({ enabled: () => enabled, isAdmin: (actor: string) => Promise.resolve(actor === MASTER),
    rpc: (name: string, args: Record<string, unknown>) => { calls.push({ name, ...args }); return Promise.resolve(answer); } });
  const body = { scope: "master", action: "release", environment: "sandbox", chargeId: CHARGE, reason: "Boleto cancelado, conferido no painel" };
  assertEquals((await handleMasterRelease(body, STORE, deps({ state: "released" }))).status, 403);
  assertEquals((await handleMasterRelease({ ...body, environment: "production" }, MASTER, deps({ state: "released" }))).body.error, "ASAAS_PRODUCTION_BLOCKED");
  for (const bad of [{ ...body, reason: "curto" }, { ...body, reason: "x".repeat(501) }, { ...body, chargeId: "x" }, { ...body, storeId: STORE }, { ...body, reason: "linha\nquebrada aqui" }]) {
    assertEquals((await handleMasterRelease(bad, MASTER, deps({ state: "released" }))).status, 400);
  }
  assertEquals((await handleMasterRelease({ ...body, action: "force" }, MASTER, deps({ state: "released" }))).body.error, "invalid_action");
  assertEquals((await handleMasterRelease(body, MASTER, deps({ state: "released" }, false))).body.error, "ASAAS_CHARGE_RELEASE_NOT_ENABLED");
  assertEquals(calls, []);
  const ok = await handleMasterRelease(body, MASTER, deps({ state: "released", code: "OFFICIAL_CANCELLED", operationId: OP }));
  assertEquals([ok.status, ok.body], [200, { ok: true, environment: "sandbox", state: "released", code: "OFFICIAL_CANCELLED" }]);
  assertEquals(calls, [{ name: "admin_release_asaas_order_charge", p_actor: MASTER, p_charge_id: CHARGE, p_reason: body.reason }]);
  const no = await handleMasterRelease(body, MASTER, deps({ state: "not_eligible", code: "CHARGE_PAID" }));
  assertEquals([no.status, no.body.error, no.body.code], [409, "ASAAS_CHARGE_NOT_RELEASABLE", "CHARGE_PAID"]);
  assertEquals((await handleMasterRelease(body, MASTER, deps({ state: "not_found" }))).status, 404);
  const broken = await handleMasterRelease(body, MASTER, { enabled: () => true, isAdmin: () => Promise.resolve(true), rpc: () => Promise.reject(new Error("x")) });
  assertEquals(broken.status, 503);
});
