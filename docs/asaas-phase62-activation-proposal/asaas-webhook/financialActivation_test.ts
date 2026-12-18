// The activation entrypoint loaded as it would be deployed. Deno.serve is captured; the backend is a local
// simulation and any other host (the provider included) fails the test. No real credential or token.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import {
  createFinancialWebhookDeps, FINANCIAL_HOMOLOGATION_ACCOUNT, FINANCIAL_HOMOLOGATION_STORE, FINANCIAL_OFFICIAL_READS_ENABLED,
  FINANCIAL_RECOVERY_HEADER, FINANCIAL_WEBHOOK_EXECUTION_ENABLED, handleManualFinancialRecovery,
} from "./financialWiring.ts";

const TOKEN = "synthetic-webhook-token-0000000000000000000000";
const BACKEND = "http://backend.simulated.test";
const STORE = FINANCIAL_HOMOLOGATION_STORE;
const ADMIN = "11111111-1111-4111-8111-111111111111";
const ROW = "99999999-9999-4999-8999-999999999999";
const hash = await hashWebhookAuthToken(TOKEN);
const requests: string[] = [];
const rpc: { name: string; body: Record<string, unknown> }[] = [];

Deno.env.set("SUPABASE_URL", BACKEND);
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "synthetic-service-key");
Deno.env.set("SUPABASE_ANON_KEY", "synthetic-anon-key");
Deno.env.set("ASAAS_ENVIRONMENT", "sandbox");

globalThis.fetch = async (input: Request | URL | string, init?: RequestInit) => {
  const req = input instanceof Request ? input : new Request(String(input), init);
  const url = new URL(req.url);
  requests.push(`${req.method} ${url.origin}${url.pathname}`);
  if (url.origin !== BACKEND) throw new Error("external request forbidden in this test");
  const json = (value: unknown) => new Response(JSON.stringify(value), { status: 200, headers: { "Content-Type": "application/json" } });
  if (url.pathname === "/rest/v1/store_asaas_accounts") {
    const row = url.searchParams.get("webhook_token_hash") === `eq.${hash}`
      ? [{ id: "33333333-3333-4333-8333-333333333333", store_id: STORE, asaas_account_id: FINANCIAL_HOMOLOGATION_ACCOUNT, webhook_token_hash: hash }] : [];
    return json((req.headers.get("accept") ?? "").includes("vnd.pgrst.object") ? (row[0] ?? null) : row);
  }
  if (url.pathname.startsWith("/rest/v1/rpc/")) {
    const name = url.pathname.split("/").pop()!;
    rpc.push({ name, body: await req.json() });
    if (name === "apply_asaas_account_webhook") return json({ state: "processed" });
    if (name === "record_asaas_financial_webhook_event") return json({ state: "recorded", eventRowId: ROW });
    if (name === "process_asaas_financial_webhook_event") return json({ state: "processed", changed: false });
  }
  return new Response("{}", { status: 404 });
};

let handler: ((req: Request) => Response | Promise<Response>) | null = null;
// deno-lint-ignore no-explicit-any
(Deno as any).serve = (h: (req: Request) => Response | Promise<Response>) => { handler = h; return {}; };
await import("./index.ts");

const ENDPOINT = "https://backend.example.test/functions/v1/asaas-webhook";
const post = (content: unknown, token = TOKEN) => handler!(new Request(ENDPOINT, {
  method: "POST", headers: { "asaas-access-token": token, "Content-Type": "application/json" }, body: JSON.stringify(content),
}));
const accountEvent = { id: "evt_account&1", event: "ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED", dateCreated: "2027-01-05 10:00:00", account: { id: "acc-synthetic" },
  accountStatus: { commercialInfo: "APPROVED", bankAccountInfo: "APPROVED", documentation: "APPROVED", general: "APPROVED" } };
const paymentEvent = { id: "evt_pay&1", event: "PAYMENT_CONFIRMED", dateCreated: "2027-01-05 10:00:00", account: { id: "acc-synthetic" },
  payment: { object: "payment", id: "pay_synthetic0001", customer: "cus_synthetic01", status: "CONFIRMED", value: 10, netValue: 9, billingType: "BOLETO",
    dueDate: "2027-01-10", originalDueDate: "2027-01-10", deleted: false } };
const open = { sanitizeOps: false, sanitizeResources: false };

Deno.test("activation proposal: both switches are on in the proposed file", () => {
  assertEquals([FINANCIAL_WEBHOOK_EXECUTION_ENABLED, FINANCIAL_OFFICIAL_READS_ENABLED], [true, true]);
});

Deno.test({ name: "activation entrypoint: account webhooks are processed exactly as before", ...open, fn: async () => {
  const res = await post(accountEvent);
  assertEquals([res.status, await res.json()], [200, { received: true, processed: true }]);
  assertEquals(rpc.map((call) => call.name), ["apply_asaas_account_webhook"]);
  assertEquals([rpc[0].body.p_store_id, rpc[0].body.p_event_type], [STORE, "ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED"]);
  const bad = await post(accountEvent, "x".repeat(40));
  assertEquals([bad.status, await bad.json()], [401, { received: false, error: "invalid_token" }]);
  const get = await handler!(new Request(ENDPOINT, { method: "GET" }));
  assertEquals(get.status, 405);
  await get.body?.cancel();
  assertEquals(rpc.length, 1);
} });

Deno.test({ name: "activation entrypoint: PAYMENT_* with an invalid token is refused with 401 (no longer 503) and stores nothing", ...open, fn: async () => {
  const before = rpc.length;
  for (const token of ["x".repeat(40), ""]) {
    const res = await post(paymentEvent, token);
    assertEquals([res.status, await res.json()], [401, { received: false, error: "invalid_token" }]);
  }
  assertEquals(rpc.length, before);
} });

Deno.test({ name: "activation entrypoint: an authentic PAYMENT_* is stored and processed through the financial functions only", ...open, fn: async () => {
  const before = rpc.length;
  const res = await post(paymentEvent);
  assertEquals([res.status, await res.json()], [200, { received: true, processed: true }]);
  const calls = rpc.slice(before);
  assertEquals(calls.map((call) => call.name), ["record_asaas_financial_webhook_event", "process_asaas_financial_webhook_event"]);
  assertEquals([calls[0].body.p_store_id, calls[0].body.p_event_type, calls[0].body.p_payment_id], [STORE, "PAYMENT_CONFIRMED", "pay_synthetic0001"]);
  assertEquals(calls[1].body, { p_store_id: STORE, p_event_row_id: ROW });
  assert(requests.every((line) => line.includes(BACKEND)));
} });

Deno.test({ name: "activation entrypoint: a recovery request without a valid session is refused and never treated as a webhook", ...open, fn: async () => {
  const before = rpc.length;
  const body = JSON.stringify({ action: "recover_financial_events", storeId: STORE, environment: "sandbox" });
  const anonymous = await handler!(new Request(ENDPOINT, { method: "POST", headers: { [FINANCIAL_RECOVERY_HEADER]: "manual", "asaas-access-token": TOKEN }, body }));
  assertEquals([anonymous.status, await anonymous.json()], [401, { ok: false, error: "not_authenticated" }]);
  const forged = await handler!(new Request(ENDPOINT, { method: "POST", headers: { [FINANCIAL_RECOVERY_HEADER]: "manual", Authorization: "Bearer not-a-session" }, body }));
  assertEquals([forged.status, await forged.json()], [401, { ok: false, error: "not_authenticated" }]);
  // Even a payment event body with a valid webhook token is not processed when the recovery header is present.
  const mixed = await handler!(new Request(ENDPOINT, { method: "POST", headers: { [FINANCIAL_RECOVERY_HEADER]: "x", "asaas-access-token": TOKEN }, body: JSON.stringify(paymentEvent) }));
  assertEquals(mixed.status, 400);
  await mixed.body?.cancel();
  assertEquals(rpc.length, before);
} });

/** Fake database client for the handler-level recovery tests. */
function world(answers: Record<string, unknown> = {}) {
  const calls: { name: string; args: Record<string, unknown> }[] = [];
  const client = {
    from: () => { throw new Error("no table read expected"); },
    rpc: (name: string, args: Record<string, unknown>) => {
      calls.push({ name, args });
      return Promise.resolve({ data: name in answers ? answers[name] : null, error: null });
    },
  };
  const env = (name: string) => ({ ASAAS_ENVIRONMENT: "sandbox" } as Record<string, string>)[name];
  const noNetwork: typeof fetch = () => Promise.reject(new Error("network forbidden"));
  return { calls, financial: createFinancialWebhookDeps(client, env, noNetwork) };
}
const recovery = (content: unknown, headers: Record<string, string> = { Authorization: "Bearer session", [FINANCIAL_RECOVERY_HEADER]: "manual" }, method = "POST") =>
  new Request(ENDPOINT, { method, headers, body: method === "POST" ? JSON.stringify(content) : undefined });
const ask = { action: "recover_financial_events", storeId: STORE, environment: "sandbox" };
const session = { getUserId: (bearer: string) => Promise.resolve(bearer === "session" ? ADMIN : null), isAdmin: () => Promise.resolve(true) };

Deno.test("manual recovery: a Master session runs one bounded recovery for the homologation store; an empty queue returns zeros", async () => {
  const w = world({ recover_asaas_financial_webhook_events: { state: "recovered", examined: 0, finished: 0, remaining: 0, reconcile: [] } });
  const res = await handleManualFinancialRecovery(recovery(ask), { ...session, financial: w.financial });
  assertEquals(res, { status: 200, body: { ok: true, state: "recovered", environment: "sandbox", storeId: STORE, stores: 1, batches: 1, examined: 0, finished: 0, reconciled: 0, remaining: 0 } });
  assertEquals(w.calls, [{ name: "recover_asaas_financial_webhook_events", args: { p_store_id: STORE, p_limit: 25, p_include_held: false, p_ignore_schedule: false } }]);
  const again = world({ recover_asaas_financial_webhook_events: { state: "recovered", examined: 0, finished: 0, remaining: 0, reconcile: [] } });
  await handleManualFinancialRecovery(recovery({ ...ask, ignoreSchedule: true }), { ...session, financial: again.financial });
  assertEquals(again.calls[0].args.p_ignore_schedule, true);
});

Deno.test("manual recovery: every refusal happens before any database function is called", async () => {
  const cases: [Request, Partial<typeof session>, number, string][] = [
    [recovery(ask, undefined, "GET"), {}, 405, "method_not_allowed"],
    [recovery(ask, { Authorization: "Bearer session" }), {}, 400, "invalid_request"],
    [recovery(ask, { [FINANCIAL_RECOVERY_HEADER]: "manual" }), {}, 401, "not_authenticated"],
    [recovery(ask, { Authorization: "Bearer other", [FINANCIAL_RECOVERY_HEADER]: "manual" }), {}, 401, "not_authenticated"],
    [recovery(ask), { isAdmin: () => Promise.resolve(false) }, 403, "forbidden"],
    [recovery(ask), { isAdmin: () => Promise.reject(new Error("down")) }, 403, "forbidden"],
    [recovery({ ...ask, storeId: "22222222-2222-4222-8222-222222222222" }), {}, 403, "forbidden"],
    [recovery({ ...ask, environment: "production" }), {}, 403, "ASAAS_PRODUCTION_BLOCKED"],
    [recovery({ ...ask, environment: undefined }), {}, 400, "ASAAS_INVALID_ENVIRONMENT"],
    [recovery({ ...ask, action: "recover_everything" }), {}, 400, "invalid_action"],
    [recovery({ ...ask, includeHeld: true }), {}, 400, "invalid_input"],
    [recovery({ ...ask, ignoreSchedule: "yes" }), {}, 400, "invalid_input"],
    [recovery([ask]), {}, 400, "invalid_input"],
  ];
  for (const [req, override, status, code] of cases) {
    const w = world();
    const res = await handleManualFinancialRecovery(req, { ...session, ...override, financial: w.financial });
    assertEquals([res.status, res.body], [status, { ok: false, error: code }]);
    assertEquals(w.calls.length, 0);
  }
});

Deno.test("manual recovery: with the financial path closed it answers 503 and calls nothing", async () => {
  const res = await handleManualFinancialRecovery(recovery(ask), { ...session, financial: null });
  assertEquals([res.status, res.body], [503, { ok: false, error: "financial_processing_unavailable" }]);
  const production = createFinancialWebhookDeps({ from: () => null, rpc: () => Promise.resolve({ data: null, error: null }) }, () => "production", fetch);
  assertEquals(production, null);
});
