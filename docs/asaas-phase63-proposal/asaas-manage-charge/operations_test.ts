// Phase 6.3 proposal: issue orchestration with a simulated database and a simulated provider. No network.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { CHARGE_PAYER, CHARGE_STORE, serializeChargePayload } from "./charge.ts";
import { CHARGE_CONTROLLED_MASTER, CHARGE_EXTERNAL_EXECUTION_ENABLED, CHARGE_MAX_SENT, createChargeOperations, type ChargeRow } from "./operations.ts";

const MASTER = CHARGE_CONTROLLED_MASTER;
const ACCOUNT = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01";
const CHARGE = "cccc0000-0000-4000-8000-000000000001";
const AUTH = "eeee0000-0000-4000-8000-000000000001";
const TOKEN = "ffff0000-0000-4000-8000-000000000001";
const REF = `sd_charge_${CHARGE}`;
const NOW = Date.parse("2027-01-05T12:00:00Z");
const LIST = `/payments?externalReference=${REF}&limit=100&offset=0`;
const created = (over: Record<string, unknown> = {}) => ({ id: "pay_abc123456", customer: "cus_000001", externalReference: REF, billingType: "BOLETO",
  status: "PENDING", deleted: false, value: 10, dueDate: "2027-01-10", invoiceUrl: "https://sandbox.asaas.com/i/abc", bankSlipUrl: "https://sandbox.asaas.com/b/pdf/abc", ...over });
const page = (data: unknown[]) => ({ data, hasMore: false, totalCount: data.length, offset: 0 });
const fail = (code: string, httpStatus: number | null) => Object.assign(new Error(code), { code, httpStatus });

function world(over: { row?: Partial<ChargeRow>; sent?: number; authorized?: boolean; enabled?: boolean;
  rpc?: Record<string, (args: Record<string, unknown>) => Record<string, unknown>>; http?: (method: string, path: string, body?: string) => Record<string, unknown> } = {}) {
  const row: ChargeRow = { id: CHARGE, accountId: ACCOUNT, orderId: "00000000-0000-4000-8000-000000000001", reference: REF, token: TOKEN, state: "reserved",
    status: "creating", providerStatus: null, sent: false, leaseExpiresAt: new Date(NOW + 600_000).toISOString(), value: "10.00", dueDate: "2027-01-10",
    billingType: "BOLETO", paymentId: null, payerProviderId: "cus_000001", invoiceUrl: null, bankSlipUrl: null, identificationField: null, barCode: null,
    lastErrorCode: null, ...over.row };
  const log: string[] = [];
  const rpcs: { name: string; args: Record<string, unknown>; asUser: boolean }[] = [];
  const posts: string[] = [];
  const defaults: Record<string, (args: Record<string, unknown>) => Record<string, unknown>> = {
    prepare_asaas_homologation_order: () => ({ state: "prepared", orderId: row.orderId, value: "10.00" }),
    reserve_asaas_charge: () => ({ state: "reserved", chargeId: CHARGE, attemptToken: TOKEN, value: "10.00", dueDate: "2027-01-10" }),
    admin_authorize_asaas_charge_send: (a) => ({ authorizationId: AUTH, value: "10.00", dueDate: "2027-01-10", expiresAt: a.p_expires_at }),
    recover_asaas_charge_reservation: () => ({ state: "recovered", attemptToken: "new" }),
    claim_asaas_charge_send: () => ({ state: "claimed", chargeId: CHARGE, attemptToken: TOKEN, externalReference: REF, asaasCustomerId: "cus_000001", value: "10.00", dueDate: "2027-01-10" }),
    record_asaas_charge_unknown: () => ({ state: "reconciliation_required" }),
    record_asaas_charge_rejected: () => ({ state: "provider_rejected" }),
    complete_asaas_charge_send: (a) => a.p_match_count === 1 ? { state: "linked", paymentId: (a.p_payment as { id: string }).id, reconcile: false, pendingEvents: 0 } : { state: "reconciliation_required" },
    record_asaas_charge_bank_slip: (a) => ({ state: "stored", hasIdentificationField: a.p_identification_field !== null }),
    recover_asaas_financial_webhook_events: () => ({ state: "recovered", examined: 1, reconcile: [] }),
  };
  const run = createChargeOperations({
    enabled: () => over.enabled ?? true,
    scope: () => Promise.resolve(ACCOUNT),
    row: (id) => Promise.resolve(id === CHARGE ? row : null),
    sentCount: () => Promise.resolve(over.sent ?? 0),
    preflightAuthorized: (_a, _r, id) => Promise.resolve((over.authorized ?? true) && id === AUTH),
    rpc: (name, args, asUser) => {
      log.push(`rpc:${name}`); rpcs.push({ name, args, asUser: asUser === true });
      const handler = over.rpc?.[name] ?? defaults[name];
      try { return Promise.resolve(handler(args)); } catch (caught) { return Promise.reject(caught); }
    },
    transport: (method, path, body) => {
      log.push(`${method}:${path}`);
      if (method === "POST") posts.push(body ?? "");
      try {
        if (over.http) return Promise.resolve(over.http(method, path, body));
        if (method === "POST") return Promise.resolve(created());
        if (path.endsWith("/identificationField")) return Promise.resolve({ identificationField: "1".repeat(47), barCode: "2".repeat(44) });
        return Promise.resolve(page([]));
      } catch (caught) { return Promise.reject(caught); }
    },
    now: () => NOW,
  });
  const act = (action: string, extra: Record<string, unknown> = {}, actor = MASTER) => run(actor, { action, storeId: CHARGE_STORE, environment: "sandbox", ...extra });
  return { act, log, rpcs, posts, row };
}
const create = { chargeId: CHARGE, authorizationId: AUTH };

Deno.test("proposal constants: single first issue, controlled Master", () => {
  assertEquals([CHARGE_EXTERNAL_EXECUTION_ENABLED, CHARGE_MAX_SENT], [true, 1]);
});
Deno.test("closed phase: nothing is read or called", async () => {
  const w = world({ enabled: false });
  for (const action of ["prepare_order", "reserve", "status", "authorize", "recover", "create", "reconcile"]) {
    await assertRejects(() => w.act(action, create), Error, "ASAAS_CHARGE_PHASE_NOT_AUTHORIZED");
  }
  assertEquals(w.log, []);
});
Deno.test("scope: another Master, store, environment or a client hash are refused before any call", async () => {
  const w = world();
  await assertRejects(() => w.act("create", create, "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"), Error, "ASAAS_CHARGE_CONTROLLED_SCOPE_BLOCKED");
  await assertRejects(() => w.act("create", { ...create, storeId: "22222222-2222-4222-8222-222222222222" }), Error, "ASAAS_CHARGE_SCOPE_BLOCKED");
  await assertRejects(() => w.act("create", { ...create, environment: "production" }), Error, "ASAAS_CHARGE_SCOPE_BLOCKED");
  await assertRejects(() => w.act("create", { ...create, payloadHash: "a".repeat(64) }), Error, "ASAAS_CHARGE_CLIENT_HASH_BLOCKED");
  await assertRejects(() => w.act("status", { chargeId: "cccc0000-0000-4000-8000-000000000099" }), Error, "ASAAS_CHARGE_SCOPE_BLOCKED");
  assertEquals(w.log, []);
});
Deno.test("order and reservation: fixed homologation payer, amount as exact text, token never returned", async () => {
  const w = world();
  assertEquals(await w.act("prepare_order", { value: "10.00" }), { state: "prepared", orderId: w.row.orderId, value: "10.00" });
  assertEquals([w.rpcs[0].args.p_customer_id, w.rpcs[0].args.p_total, w.rpcs[0].args.p_actor, w.rpcs[0].asUser], [CHARGE_PAYER, "10.00", MASTER, false]);
  await assertRejects(() => w.act("prepare_order", { value: 10 }), Error, "ASAAS_CHARGE_INVALID_VALUE");
  const reserved = await w.act("reserve", { orderId: w.row.orderId, dueDate: "2027-01-10" });
  assertEquals(reserved, { state: "reserved", chargeId: CHARGE, value: "10.00", dueDate: "2027-01-10" });
  assertEquals(w.rpcs[1].args.p_customer_id, CHARGE_PAYER);
});
Deno.test("authorization: server-computed hash, Master session, at most 10 minutes", async () => {
  const w = world();
  const expiresAt = new Date(NOW + 300_000).toISOString();
  const result = await w.act("authorize", { chargeId: CHARGE, expiresAt });
  const bytes = await serializeChargePayload({ customer: "cus_000001", value: "10.00", dueDate: "2027-01-10", externalReference: REF });
  assertEquals(result.state, "authorized");
  assertEquals(w.rpcs.length, 1);
  assertEquals([w.rpcs[0].name, w.rpcs[0].asUser, w.rpcs[0].args.p_payload_hash, w.rpcs[0].args.p_attempt_token, w.rpcs[0].args.p_actor_id],
    ["admin_authorize_asaas_charge_send", true, bytes.hash, TOKEN, MASTER]);
  await assertRejects(() => w.act("authorize", { chargeId: CHARGE, expiresAt: new Date(NOW + 601_000).toISOString() }), Error, "ASAAS_CHARGE_INVALID_AUTHORIZATION");
  await assertRejects(() => w.act("authorize", { chargeId: CHARGE, expiresAt: new Date(NOW - 1).toISOString() }), Error, "ASAAS_CHARGE_INVALID_AUTHORIZATION");
  assertEquals(w.log.filter((x) => x.startsWith("GET") || x.startsWith("POST")), []);
});
Deno.test("issue: preflight, claim, one POST of the authorized bytes, link, bank slip, events", async () => {
  const w = world();
  const result = await w.act("create", create);
  const bytes = await serializeChargePayload({ customer: "cus_000001", value: "10.00", dueDate: "2027-01-10", externalReference: REF });
  assertEquals(w.log, [`GET:${LIST}`, "rpc:claim_asaas_charge_send", "POST:/payments", "rpc:complete_asaas_charge_send",
    "GET:/payments/pay_abc123456/identificationField", "rpc:record_asaas_charge_bank_slip", "rpc:recover_asaas_financial_webhook_events"]);
  assertEquals(w.posts, [bytes.serialized]);
  const claim = w.rpcs.find((r) => r.name === "claim_asaas_charge_send")!;
  assertEquals([claim.args.p_payload_hash, claim.args.p_authorization_id, claim.asUser], [bytes.hash, AUTH, false]);
  const done = w.rpcs.find((r) => r.name === "complete_asaas_charge_send")!;
  assertEquals([done.args.p_match_count, (done.args.p_payment as { value: string }).value], [1, "10.00"]);
  assertEquals(result, { state: "linked", chargeId: CHARGE, paymentId: "pay_abc123456", bankSlip: "stored", eventsExamined: 1, reconciliationPending: false });
});
Deno.test("issue: without a matching unused authorization nothing reaches the provider", async () => {
  const w = world({ authorized: false });
  assertEquals((await w.act("create", create)).state, "send_not_authorized");
  assertEquals((await w.act("create", { chargeId: CHARGE })).state, "send_not_authorized");
  assertEquals(w.log, []);
});
Deno.test("issue: first-issue limit stops before any provider call", async () => {
  const w = world({ sent: 1 });
  assertEquals((await w.act("create", create)).state, "first_issue_limit_reached");
  assertEquals(w.log, []);
});
Deno.test("issue: expired reservation asks for recovery; no claim, no POST", async () => {
  const w = world({ row: { leaseExpiresAt: new Date(NOW - 1).toISOString() } });
  assertEquals((await w.act("create", create)).state, "recovery_required");
  assertEquals(w.log, []);
});
Deno.test("issue: preflight unavailable, incomplete or already showing a payment never claims", async () => {
  const cases: [(m: string, p: string) => Record<string, unknown>, string][] = [
    [() => { throw fail("ASAAS_TIMEOUT", null); }, "preflight_unavailable"],
    [() => ({ data: [], hasMore: true, totalCount: 0, offset: 0 }), "preflight_incomplete"],
    [() => page([created()]), "administrative_review_required"],
  ];
  for (const [http, state] of cases) {
    const w = world({ http });
    assertEquals((await w.act("create", create)).state, state);
    assertEquals(w.log, [`GET:${LIST}`]);
  }
});
Deno.test("issue: a claim that is not granted never sends", async () => {
  for (const state of ["send_not_authorized", "payment_conflict", "terms_divergence", "order_not_eligible", "reconciliation_required", "recovery_required"]) {
    const w = world({ rpc: { claim_asaas_charge_send: () => ({ state }) } });
    assertEquals((await w.act("create", create)).state, state);
    assertEquals(w.posts.length, 0);
  }
});
Deno.test("issue: a claim answering other terms than the ones hashed is recorded unknown, without POST", async () => {
  const w = world({ rpc: { claim_asaas_charge_send: () => ({ state: "claimed", chargeId: CHARGE, attemptToken: TOKEN, externalReference: REF, asaasCustomerId: "cus_000001", value: "12.00", dueDate: "2027-01-10" }) } });
  assertEquals((await w.act("create", create)).state, "reconciliation_required");
  assertEquals(w.posts.length, 0);
  assert(w.log.includes("rpc:record_asaas_charge_unknown"));
});
Deno.test("issue: timeout, network, 401, 429 and 5xx are inconclusive: unknown, exactly one POST, no retry", async () => {
  for (const [code, status] of [["ASAAS_TIMEOUT", null], ["ASAAS_NETWORK_ERROR", null], ["ASAAS_AUTH_ERROR", 401], ["ASAAS_RATE_LIMITED", 429], ["ASAAS_SERVER_ERROR", 500], ["ASAAS_VALIDATION_ERROR", 404], ["ASAAS_INVALID_RESPONSE", 200]] as [string, number | null][]) {
    const w = world({ http: (m) => { if (m === "POST") throw fail(code, status); return page([]); } });
    assertEquals(await w.act("create", create), { state: "reconciliation_required", chargeId: CHARGE });
    assertEquals(w.posts.length, 1);
    assertEquals(w.log.slice(-1), ["rpc:record_asaas_charge_unknown"]);
    assert(!w.log.includes("rpc:record_asaas_charge_rejected"));
  }
});
Deno.test("issue: only HTTP 400 is a definitive refusal", async () => {
  const w = world({ http: (m) => { if (m === "POST") throw fail("ASAAS_VALIDATION_ERROR", 400); return page([]); } });
  assertEquals(await w.act("create", create), { state: "provider_rejected", chargeId: CHARGE });
  assertEquals(w.posts.length, 1);
  assert(!w.log.includes("rpc:record_asaas_charge_unknown"));
  const w2 = world({ http: (m) => { if (m === "POST") throw fail("ASAAS_VALIDATION_ERROR", 400); return page([]); },
    rpc: { record_asaas_charge_rejected: () => ({ state: "not_applicable" }) } });
  assertEquals((await w2.act("create", create)).state, "reconciliation_required");
});
Deno.test("issue: an unreadable response or a failed persistence is unknown, never a second POST", async () => {
  const w = world({ http: (m) => m === "POST" ? { id: "x" } : page([]) });
  assertEquals((await w.act("create", create)).state, "reconciliation_required");
  const w2 = world({ rpc: { complete_asaas_charge_send: () => { throw new Error("db"); } } });
  assertEquals((await w2.act("create", create)).state, "reconciliation_required");
  assertEquals([w.posts.length, w2.posts.length], [1, 1]);
});
Deno.test("issue: the database decides on conflicting evidence", async () => {
  const w = world({ http: (m) => m === "POST" ? created({ value: 11 }) : page([]), rpc: { complete_asaas_charge_send: () => ({ state: "administrative_review_required" }) } });
  assertEquals((await w.act("create", create)).state, "administrative_review_required");
  assertEquals((w.rpcs.find((r) => r.name === "complete_asaas_charge_send")!.args.p_payment as { value: string }).value, "11.00");
});
Deno.test("issue: bank-slip or event failures never undo the link", async () => {
  const w = world({ http: (m, p) => { if (p.endsWith("/identificationField")) throw fail("ASAAS_SERVER_ERROR", 500); return m === "POST" ? created() : page([]); },
    rpc: { recover_asaas_financial_webhook_events: () => { throw new Error("db"); } } });
  const result = await w.act("create", create);
  assertEquals([result.state, result.bankSlip, result.reconciliationPending], ["linked", "pending", true]);
  const slip = w.rpcs.find((r) => r.name === "record_asaas_charge_bank_slip")!;
  assertEquals([slip.args.p_identification_field, slip.args.p_invoice_url], [null, "https://sandbox.asaas.com/i/abc"]);
});
Deno.test("a started send is only ever reconciled: create and reconcile never POST again", async () => {
  for (const state of ["sending", "unknown"]) {
    for (const action of ["create", "reconcile"]) {
      const w = world({ row: { state, sent: true }, http: () => page([created()]) });
      const result = await w.act(action, create);
      assertEquals(result.state, "linked");
      assertEquals(w.posts.length, 0);
      assert(!w.log.includes("rpc:claim_asaas_charge_send"));
    }
  }
});
Deno.test("reconciliation evidence: none, several, incomplete, unavailable", async () => {
  const count = async (http: () => Record<string, unknown>) => {
    const w = world({ row: { state: "unknown", sent: true }, http });
    const result = await w.act("reconcile", { chargeId: CHARGE });
    const done = w.rpcs.find((r) => r.name === "complete_asaas_charge_send");
    return [result.state, done?.args.p_match_count, done?.args.p_payment, w.posts.length];
  };
  assertEquals(await count(() => page([])), ["reconciliation_required", 0, null, 0]);
  assertEquals(await count(() => page([created(), created({ id: "pay_other12345" })])), ["reconciliation_required", 2, null, 0]);
  assertEquals(await count(() => ({ data: [created()], hasMore: true, totalCount: 1, offset: 0 })), ["reconciliation_required", null, null, 0]);
  const w = world({ row: { state: "sending", sent: true }, http: () => { throw fail("ASAAS_TIMEOUT", null); } });
  assertEquals((await w.act("reconcile", { chargeId: CHARGE })).state, "reconciliation_unavailable");
  assertEquals(w.log.slice(-1), ["rpc:record_asaas_charge_unknown"]);
});
Deno.test("linked and blocked charges: no send, no claim; bank slip completed on reconcile", async () => {
  const linked = world({ row: { state: "linked", status: "pending", sent: true, paymentId: "pay_abc123456" } });
  assertEquals((await linked.act("create", create)).state, "existing");
  assertEquals(linked.log, []);
  const again = await linked.act("reconcile", { chargeId: CHARGE });
  assertEquals([again.state, again.bankSlip], ["existing", "stored"]);
  assertEquals(linked.log, ["GET:/payments/pay_abc123456/identificationField", "rpc:record_asaas_charge_bank_slip", "rpc:recover_asaas_financial_webhook_events"]);
  const blocked = world({ row: { state: "blocked", sent: true, lastErrorCode: "IDENTITY_CONFLICT" } });
  for (const action of ["create", "reconcile", "authorize"]) {
    assertEquals((await blocked.act(action, { ...create, expiresAt: new Date(NOW + 1000).toISOString() })).state, "administrative_review_required");
  }
  assertEquals(blocked.log, []);
});
Deno.test("reserved charge: reconcile does nothing; recover renews through the database only", async () => {
  const w = world();
  assertEquals((await w.act("reconcile", { chargeId: CHARGE })).state, "send_not_claimed");
  assertEquals((await w.act("recover", { chargeId: CHARGE })).state, "recovered");
  assertEquals(w.log, ["rpc:recover_asaas_charge_reservation"]);
});
Deno.test("status: sanitized view, no token, no provider call", async () => {
  const w = world();
  const result = await w.act("status", { chargeId: CHARGE });
  assertEquals([result.state, result.reservationState, result.value, result.leaseExpired], ["found", "reserved", "10.00", false]);
  assert(!JSON.stringify(result).includes(TOKEN));
  assertEquals(w.log, []);
});
