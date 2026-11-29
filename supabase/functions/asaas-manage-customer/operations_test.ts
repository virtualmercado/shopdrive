import { assert, assertEquals } from "jsr:@std/assert@1";
import { CUSTOMER_ACCOUNT, CUSTOMER_STORE, handleAsaasManageCustomer, type CustomerDeps } from "./customer.ts";
import { CUSTOMER_EXTERNAL_EXECUTION_ENABLED, CUSTOMER_CONTROLLED_MASTER, CUSTOMER_CONTROLLED_DEADLINE, assertControlledCustomerWindow, createCustomerOperations, serializeCustomerPayload, type OperationDeps, type OperationRow } from "./operations.ts";
import { asaasRequest } from "../_shared/asaasClient.ts";
const ACTOR = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const ID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
const TOKEN = "cccccccc-cccc-4ccc-8ccc-cccccccccccc";
const AUTH = "dddddddd-dddd-4ddd-8ddd-dddddddddddd";
const DATA = { name: "Cliente Homologação Asaas SD 01", cpfCnpj: "52998224725" };
Deno.test("5.2 controlled window: exact master and unique synthetic identity only", () => {
  const input = { action: "reserve", environment: "sandbox", storeId: CUSTOMER_STORE, customerProfileId: null, data: DATA };
  const now = CUSTOMER_CONTROLLED_DEADLINE - 900_000;
  assertControlledCustomerWindow(CUSTOMER_CONTROLLED_MASTER, input, now);
  for (const [actor, candidate] of [
    [ACTOR, input], [CUSTOMER_CONTROLLED_MASTER, { ...input, storeId: ACTOR }],
    [CUSTOMER_CONTROLLED_MASTER, { ...input, environment: "production" }],
    [CUSTOMER_CONTROLLED_MASTER, { ...input, customerProfileId: ID }],
    [CUSTOMER_CONTROLLED_MASTER, { ...input, data: { ...DATA, name: "Cliente Homologação Asaas SD 02" } }],
    [CUSTOMER_CONTROLLED_MASTER, { ...input, data: { ...DATA, cpfCnpj: "11144477735" } }],
    [CUSTOMER_CONTROLLED_MASTER, { ...input, data: { ...DATA, email: "fixture@example.test" } }],
  ] as [string, Record<string, unknown>][]) {
    let rejected = false;
    try { assertControlledCustomerWindow(actor, candidate, now); } catch { rejected = true; }
    assert(rejected);
  }
});
Deno.test("5.2 controlled window: expires fail closed and grant never exceeds ten minutes", () => {
  const now = CUSTOMER_CONTROLLED_DEADLINE - 900_000;
  const input = { action: "authorize", environment: "sandbox", storeId: CUSTOMER_STORE, data: DATA,
    expiresAt: new Date(now + 600_000).toISOString() };
  assertControlledCustomerWindow(CUSTOMER_CONTROLLED_MASTER, input, now);
  for (const [candidate, time] of [
    [{ ...input, expiresAt: new Date(now + 600_001).toISOString() }, now],
    [{ ...input, expiresAt: new Date(now).toISOString() }, now],
    [input, CUSTOMER_CONTROLLED_DEADLINE],
  ] as [Record<string, unknown>, number][]) {
    let rejected = false;
    try { assertControlledCustomerWindow(CUSTOMER_CONTROLLED_MASTER, candidate, time); } catch { rejected = true; }
    assert(rejected);
  }
});
function fixture(options: { enabled?: boolean; claim?: string; failClaim?: boolean; timeout?: boolean; list?: Record<string, unknown>; mismatch?: boolean; sent?: boolean } = {}) {
  const row: OperationRow = { id: ID, accountId: CUSTOMER_ACCOUNT, document: DATA.cpfCnpj, reference: `sd_customer_${ID}`,
    token: TOKEN, state: options.sent ? "unknown" : "reserved", sent: options.sent ?? false, profileId: null,
    leaseExpiresAt: new Date(Date.now() + 600_000).toISOString() };
  const events: string[] = []; let bytes = ""; let hash = "";
  const deps: OperationDeps = {
    enabled: () => options.enabled !== false,
    scope: async () => { events.push("scope"); return CUSTOMER_ACCOUNT; },
    row: async () => row,
    preflightAuthorized: async () => true,
    rpc: async (name, args) => {
      events.push(name);
      if (name === "claim_asaas_customer_send") {
        hash = String(args.p_payload_hash);
        if (options.failClaim) throw new Error("transaction rolled back");
        return { state: options.claim ?? "claimed", customerId: ID, attemptToken: TOKEN, externalReference: row.reference, sendStartedAt: "2026-11-29T02:46:00Z" };
      }
      if (name === "complete_asaas_customer_reservation") { row.state = args.p_match_count === 1 ? "linked" : "unknown"; row.sent = true; return { state: args.p_match_count === 1 ? "linked" : "reconciliation_required" }; }
      return {};
    },
    transport: async (method, _path, serializedBody) => {
      events.push(method);
      if (method === "GET") return options.list ?? { data: [], hasMore: false, totalCount: 0, offset: 0 };
      bytes = serializedBody ?? "";
      if (options.timeout) { row.sent = true; row.state = "unknown"; throw new Error("timeout"); }
      return { id: "cus_fixture", externalReference: row.reference, cpfCnpj: options.mismatch ? "11144477735" : DATA.cpfCnpj };
    },
  };
  const run = createCustomerOperations(deps);
  const handler: CustomerDeps = { getUserId: async () => ACTOR, isAdmin: async () => true, accountId: async () => CUSTOMER_ACCOUNT,
    assertScope: async () => {}, hasCommercialLink: async () => true, findLocal: async () => [], operations: { enabled: options.enabled !== false, run } };
  const input = { action: "create", storeId: CUSTOMER_STORE, environment: "sandbox", customerId: ID, authorizationId: AUTH, data: DATA };
  const request = (extra = {}) => new Request("https://example.test", { method: "POST", headers: { Authorization: "Bearer synthetic" }, body: JSON.stringify({ ...input, ...extra }) });
  return { run, handler, input, request, deps, row, events, bytes: () => bytes, hash: () => hash };
}
Deno.test("5.2: deployed gate is closed and handler blocks before scope/RPC/transport", async () => {
  assertEquals(CUSTOMER_EXTERNAL_EXECUTION_ENABLED, false);
  const f = fixture({ enabled: false });
  for (const action of ["reserve", "authorize", "recover", "lookup_external", "reconcile", "create"])
    assertEquals((await handleAsaasManageCustomer(f.request({ action }), f.handler)).body.error, "ASAAS_PHASE_52_NOT_AUTHORIZED");
  assertEquals(f.events.length, 0);
});
Deno.test("5.2: handler ignores no frontend hash; it rejects before any work", async () => {
  const f = fixture();
  assertEquals((await handleAsaasManageCustomer(f.request({ payloadHash: "a".repeat(64) }), f.handler)).body.error, "ASAAS_CUSTOMER_CLIENT_HASH_BLOCKED");
  assertEquals(f.events.length, 0);
});
Deno.test("5.2: deterministic normalized bytes, same hash regardless of input order", async () => {
  const a = await serializeCustomerPayload(DATA, `sd_customer_${ID}`);
  const b = await serializeCustomerPayload({ cpfCnpj: "529.982.247-25", name: DATA.name }, `sd_customer_${ID}`);
  assertEquals(a, b);
  assert(a.hash !== (await serializeCustomerPayload({ ...DATA, name: "Cliente Homologação Asaas SD 02" }, `sd_customer_${ID}`)).hash);
});
Deno.test("5.2: real handler commits claim before simulated POST and completes", async () => {
  const f = fixture();
  const result = await handleAsaasManageCustomer(f.request(), f.handler);
  assertEquals(result.body.state, "linked");
  assert(f.events.indexOf("GET") < f.events.indexOf("claim_asaas_customer_send"));
  assert(f.events.indexOf("claim_asaas_customer_send") < f.events.indexOf("POST"));
  assertEquals(f.bytes(), (await serializeCustomerPayload(DATA, f.row.reference)).serialized);
  assertEquals(f.hash(), (await serializeCustomerPayload(DATA, f.row.reference)).hash);
  assertEquals((await handleAsaasManageCustomer(f.request(), f.handler)).body.state, "existing");
  assertEquals(f.events.filter(e => e === "POST").length, 1);
});
Deno.test("5.2: non-claimed results and failed commit never POST", async () => {
  for (const claim of ["send_not_authorized", "recovery_required", "stale_attempt", "reconciliation_required", "existing"]) {
    const f = fixture({ claim }); await handleAsaasManageCustomer(f.request(), f.handler); assert(!f.events.includes("POST"));
  }
  const f = fixture({ failClaim: true });
  assertEquals((await handleAsaasManageCustomer(f.request(), f.handler)).status, 503);
  assert(!f.events.includes("POST"));
});
Deno.test("5.2: timeout goes unknown; empty reconciliation never repeats POST", async () => {
  const f = fixture({ timeout: true });
  assertEquals((await handleAsaasManageCustomer(f.request(), f.handler)).body.state, "reconciliation_required");
  assert(f.events.includes("record_asaas_customer_unknown"));
  assertEquals((await handleAsaasManageCustomer(f.request({ action: "reconcile" }), f.handler)).body.state, "reconciliation_required");
  assertEquals(f.events.filter(e => e === "POST").length, 1);
});
Deno.test("5.2: incomplete/duplicate/preexisting evidence blocks initial POST", async () => {
  for (const list of [{ data: [], hasMore: true, totalCount: 0, offset: 0 },
    { data: [], hasMore: false, totalCount: 0 },
    { data: [{ id: "cus_fixture", cpfCnpj: DATA.cpfCnpj, externalReference: `sd_customer_${ID}` }], hasMore: false, totalCount: 1, offset: 0 }]) {
    const f = fixture({ list }); await handleAsaasManageCustomer(f.request(), f.handler); assert(!f.events.includes("POST"));
  }
});
Deno.test("5.2: exact sent evidence links by reconciliation with zero POST", async () => {
  const f = fixture({ sent: true, list: { data: [{ id: "cus_fixture", cpfCnpj: DATA.cpfCnpj, externalReference: `sd_customer_${ID}` }], hasMore: false, totalCount: 1, offset: 0 } });
  assertEquals((await handleAsaasManageCustomer(f.request({ action: "reconcile" }), f.handler)).body.state, "linked");
  assert(!f.events.includes("POST"));
});
Deno.test("5.2: provider identity mismatch records unknown without linking", async () => {
  const f = fixture({ mismatch: true });
  assertEquals((await handleAsaasManageCustomer(f.request(), f.handler)).body.state, "reconciliation_required");
  assert(!f.events.includes("complete_asaas_customer_reservation"));
});
Deno.test("5.2: shared asaasRequest transmits the hash input byte-for-byte", async () => {
  const body = await serializeCustomerPayload(DATA, `sd_customer_${ID}`); let actual = "";
  await asaasRequest({ environment: "sandbox", apiKey: "synthetic-only", path: "/customers", method: "POST", serializedBody: body.serialized,
    fetchImpl: async (_url, init) => { actual = String(init?.body); return new Response(JSON.stringify({ id: "cus_fixture" })); } });
  assertEquals(actual, body.serialized);
});
Deno.test("5.2: transport rejects conflicting body inputs before fetch", async () => {
  let calls = 0, rejected = false;
  try {
    await asaasRequest({ environment: "sandbox", apiKey: "synthetic-only", method: "POST", path: "/customers",
      body: DATA, serializedBody: JSON.stringify(DATA), fetchImpl: async () => { calls++; return new Response("{}"); } });
  } catch { rejected = true; }
  assert(rejected); assertEquals(calls, 0);
});
Deno.test("5.2: Production serialized transport is blocked before fetch", async () => {
  let calls = 0, rejected = false;
  try {
    await asaasRequest({ environment: "production", apiKey: "synthetic-only", method: "POST", path: "/customers",
      serializedBody: JSON.stringify(DATA), fetchImpl: async () => { calls++; return new Response("{}"); } });
  } catch { rejected = true; }
  assert(rejected); assertEquals(calls, 0);
});
Deno.test("5.2: revocation immediately after commit blocks transport without resetting sending", async () => {
  const f = fixture(); let enabled = true;
  const original = f.deps.rpc;
  const run = createCustomerOperations({ ...f.deps, enabled: () => enabled, rpc: async (name, args, actor) => {
    const result = await original(name, args, actor);
    if (name === "claim_asaas_customer_send") enabled = false;
    return result;
  } });
  let rejected = false;
  try { await run(ACTOR, f.input); } catch { rejected = true; }
  assert(rejected); assert(!f.events.includes("POST"));
  assert(!f.events.includes("reserve_asaas_customer"));
});
Deno.test("5.2: malformed claimed acknowledgement records unknown and never POSTs", async () => {
  const f = fixture(); const original = f.deps.rpc;
  const run = createCustomerOperations({ ...f.deps, rpc: async (name, args, actor) => {
    const result = await original(name, args, actor);
    return name === "claim_asaas_customer_send" ? { ...result, attemptToken: ACTOR } : result;
  } });
  assertEquals((await run(ACTOR, f.input)).state, "reconciliation_required");
  assert(f.events.includes("record_asaas_customer_unknown")); assert(!f.events.includes("POST"));
});
Deno.test("5.2: missing/invalid grant blocks even the preflight GET", async () => {
  const f = fixture();
  const run = createCustomerOperations({ ...f.deps, preflightAuthorized: async () => false });
  assertEquals((await run(ACTOR, f.input)).state, "send_not_authorized");
  assert(!f.events.includes("GET")); assert(!f.events.includes("POST"));
  assertEquals((await f.run(ACTOR, { ...f.input, authorizationId: undefined })).state, "send_not_authorized");
  assert(!f.events.includes("GET"));
});