// Synthetic only: simulated provider, no network, no real credential, identifier or token.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { encryptSubaccountApiKey } from "../_shared/asaasCrypto.ts";
import { ASAAS_ACCOUNT_STATUS_EVENTS } from "../_shared/asaasSubaccount.ts";
import { handleAsaasManageSubaccount, runAsaasOnboardingInspection, runAsaasWebhookEventsUpdate, type AsaasProvisioningDeps } from "./provisioning.ts";
import { ASAAS_FINANCIAL_WEBHOOK_EVENTS, describeAsaasWebhookConfiguration } from "./webhookEvents.ts";

const ACTOR = "11111111-1111-4111-8111-111111111111";
const STORE = "323c7e89-7d28-492f-b3bc-be9f7f014bf0";
const ACCOUNT = "111ce0e7-8dd0-4348-97bd-4b25add64fb0";
const WEBHOOK_ID = "05d63ef9-8285-4761-afbd-6955d19e1661";
const KEY = "$aact_synthetic_subaccount_never_real";
const MASTER = "synthetic-master-key-with-at-least-32-characters";
const URL_ = "https://backend.example.test/functions/v1/asaas-webhook";
const TOKEN = "synthetic-webhook-token-that-must-never-leak";
const ALL = [...ASAAS_ACCOUNT_STATUS_EVENTS, ...ASAAS_FINANCIAL_WEBHOOK_EVENTS];

const hook = (overrides: Record<string, unknown> = {}) => ({
  id: WEBHOOK_ID, name: "ShopDrive — situação cadastral", url: URL_, email: "ops@example.test", enabled: true, interrupted: false,
  apiVersion: 3, sendType: "SEQUENTIALLY", authToken: TOKEN, events: [...ASAAS_ACCOUNT_STATUS_EVENTS], ...overrides,
});

async function fixture(options: {
  hooks?: Record<string, unknown>[]; admin?: boolean; environment?: string; putStatus?: number; putIgnored?: boolean;
} = {}) {
  const encryptedApiKey = await encryptSubaccountApiKey(KEY, MASTER);
  const hooks = options.hooks ?? [hook()];
  const calls: { method: string; path: string; body: Record<string, unknown> | null; key: string | null }[] = [];
  let accountReads = 0;
  const fetchImpl: typeof fetch = async (input, init) => {
    const url = new URL(String(input));
    const method = String(init?.method);
    const body = typeof init?.body === "string" ? JSON.parse(init.body) : null;
    calls.push({ method, path: url.pathname, body, key: new Headers(init?.headers).get("access_token") });
    if (url.origin !== "https://api-sandbox.asaas.com") throw new Error("unexpected host");
    if (method === "GET" && url.pathname === "/v3/webhooks") return new Response(JSON.stringify({ data: hooks }), { status: 200 });
    if (method === "GET" && url.pathname === "/v3/myAccount/documents") return new Response(JSON.stringify({ data: [] }), { status: 200 });
    if (method === "GET" && url.pathname === "/v3/myAccount/status") {
      return new Response(JSON.stringify({ commercialInfo: "APPROVED", bankAccountInfo: "APPROVED", documentation: "APPROVED", general: "APPROVED" }), { status: 200 });
    }
    if (method === "PUT" && url.pathname.startsWith("/v3/webhooks/")) {
      if (options.putStatus) return new Response(JSON.stringify({ errors: [{ description: TOKEN }] }), { status: options.putStatus });
      const target = hooks.find((item) => item.id === url.pathname.split("/").pop());
      if (!target) return new Response("{}", { status: 404 });
      // Like the provider: only the fields sent change.
      if (!options.putIgnored) Object.assign(target, body);
      return new Response(JSON.stringify(target), { status: 200 });
    }
    return new Response("{}", { status: 404 });
  };
  const deps: AsaasProvisioningDeps = {
    getUserId: async (bearer) => bearer === "valid-jwt" ? ACTOR : null,
    canManageStore: async () => false,
    getInstitutionalEmail: async () => null,
    begin: async () => null,
    isAdmin: async () => options.admin ?? true,
    getOnboardingAccount: async () => { accountReads += 1; return { accountId: ACCOUNT, encryptedApiKey, createdAt: "2026-11-27T20:00:00.000Z" }; },
    getMerchantAccount: async () => null,
    reconcileEvents: async () => ({ state: "deferred" }),
    capture: async () => false,
    complete: async () => false,
    fail: async () => false,
    env: (name) => ({ ASAAS_ENVIRONMENT: options.environment ?? "sandbox", ASAAS_SUBACCOUNT_ENCRYPTION_KEY: MASTER, SUPABASE_URL: "https://backend.example.test" } as Record<string, string>)[name],
    fetchImpl,
  };
  return { deps, calls, hooks, accountReads: () => accountReads };
}
const enable = (extra: Record<string, unknown> = {}) => ({ action: "update_webhook_events", storeId: STORE, environment: "sandbox", mode: "enable_financial", confirmProcessingActive: true, ...extra });
const disable = () => ({ action: "update_webhook_events", storeId: STORE, environment: "sandbox", mode: "disable_financial" });
const writes = (calls: { method: string }[]) => calls.filter((call) => call.method !== "GET");
const describe = (events: string[]) => describeAsaasWebhookConfiguration({ data: [hook({ events })] }, URL_)!;

Deno.test("event sets: exactly 14 financial events, all PAYMENT_*, none shared with the 16 account events", () => {
  assertEquals(ASAAS_ACCOUNT_STATUS_EVENTS.length, 16);
  assertEquals(ASAAS_FINANCIAL_WEBHOOK_EVENTS.length, 14);
  assertEquals(new Set(ALL).size, 30);
  assert(ASAAS_FINANCIAL_WEBHOOK_EVENTS.every((event) => event.startsWith("PAYMENT_")));
});

Deno.test("description: only the two exact sets are valid; partial, unknown, duplicated or incomplete sets are not", () => {
  const account = describe([...ASAAS_ACCOUNT_STATUS_EVENTS]);
  assertEquals([account.profile, account.configurationValid, account.eventCount, account.expectedEventCount, account.financialEventCount], ["account", true, 16, 16, 0]);
  const both = describe(ALL);
  assertEquals([both.profile, both.configurationValid, both.eventCount, both.expectedEventCount, both.financialEventCount], ["account_and_financial", true, 30, 30, 14]);
  assertEquals([both.missingEvents, both.unexpectedEvents, both.missingFinancialEvents], [[], [], []]);
  const partial = describe([...ASAAS_ACCOUNT_STATUS_EVENTS, "PAYMENT_CONFIRMED"]);
  assertEquals([partial.profile, partial.configurationValid, (partial.missingFinancialEvents as string[]).length], ["unexpected", false, 13]);
  const unknown = describe([...ALL, "PAYMENT_AUTHORIZED"]);
  assertEquals([unknown.profile, unknown.configurationValid, unknown.unexpectedEvents], ["unexpected", false, ["PAYMENT_AUTHORIZED"]]);
  const duplicated = describe([...ALL, "PAYMENT_CREATED"]);
  assertEquals([duplicated.profile, duplicated.configurationValid], ["unexpected", false]);
  const incomplete = describe(ALL.slice(1));
  assertEquals([incomplete.profile, incomplete.configurationValid, (incomplete.missingEvents as string[]).length], ["unexpected", false, 1]);
  for (const flag of [{ enabled: false }, { interrupted: true }, { sendType: "NON_SEQUENTIALLY" }, { apiVersion: 2 }]) {
    assertEquals(describeAsaasWebhookConfiguration({ data: [hook({ events: ALL, ...flag })] }, URL_)!.configurationValid, false);
  }
});

Deno.test("inspection: the widened configuration is valid with the same three GETs and no write", async () => {
  const f = await fixture({ hooks: [hook({ events: ALL })] });
  const result = await runAsaasOnboardingInspection(ACTOR, { action: "inspect_onboarding", storeId: STORE, environment: "sandbox" }, f.deps);
  const webhook = result.body.webhook as Record<string, unknown>;
  assertEquals([result.status, webhook.configurationValid, webhook.profile, webhook.eventCount], [200, true, "account_and_financial", 30]);
  assertEquals(f.calls.map((call) => `${call.method} ${call.path}`), ["GET /v3/myAccount/documents", "GET /v3/myAccount/status", "GET /v3/webhooks"]);
  assert(!JSON.stringify(result).includes(TOKEN));
});

Deno.test("enable: one read, one PUT with only `events` on the existing identifier, one confirming read; nothing else changes", async () => {
  const f = await fixture();
  const result = await runAsaasWebhookEventsUpdate(ACTOR, enable(), f.deps);
  assertEquals([result.status, result.body.state, result.body.target], [200, "updated", "account_and_financial"]);
  assertEquals(f.calls.map((call) => `${call.method} ${call.path}`), ["GET /v3/webhooks", `PUT /v3/webhooks/${WEBHOOK_ID}`, "GET /v3/webhooks"]);
  const put = f.calls[1];
  assertEquals(Object.keys(put.body!), ["events"]);
  assertEquals(put.body!.events, ALL);
  assertEquals((put.body!.events as string[]).slice(0, 16), [...ASAAS_ACCOUNT_STATUS_EVENTS]);
  assert(f.calls.every((call) => call.key === KEY));
  // The single webhook keeps its identifier, address, token, sequential delivery, version and state.
  assertEquals(f.hooks.length, 1);
  const { events: _events, ...kept } = f.hooks[0];
  const { events: _original, ...original } = hook();
  assertEquals(kept, original);
  const webhook = result.body.webhook as Record<string, unknown>;
  assertEquals([webhook.id, webhook.eventCount, webhook.configurationValid], [WEBHOOK_ID, 30, true]);
  assert(!JSON.stringify(result).includes(TOKEN) && !JSON.stringify(result).includes(KEY));
});

Deno.test("idempotent: repeating the request reads once and writes nothing", async () => {
  const f = await fixture({ hooks: [hook({ events: ALL })] });
  const result = await runAsaasWebhookEventsUpdate(ACTOR, enable(), f.deps);
  assertEquals([result.status, result.body.state], [200, "unchanged"]);
  assertEquals(f.calls.map((call) => call.method), ["GET"]);
  const g = await fixture();
  assertEquals((await runAsaasWebhookEventsUpdate(ACTOR, disable(), g.deps)).body.state, "unchanged");
  assertEquals(writes(g.calls).length, 0);
});

Deno.test("rollback: disabling removes only the financial events and restores exactly the 16 account events", async () => {
  const f = await fixture({ hooks: [hook({ events: ALL })] });
  const result = await runAsaasWebhookEventsUpdate(ACTOR, disable(), f.deps);
  assertEquals([result.status, result.body.state, result.body.target], [200, "updated", "account"]);
  assertEquals(f.calls[1].body, { events: [...ASAAS_ACCOUNT_STATUS_EVENTS] });
  assertEquals(f.hooks[0].events, [...ASAAS_ACCOUNT_STATUS_EVENTS]);
});

Deno.test("order rule: enabling without the processing confirmation is refused before any read", async () => {
  for (const value of [undefined, false, "true", 1]) {
    const f = await fixture();
    const result = await runAsaasWebhookEventsUpdate(ACTOR, enable({ confirmProcessingActive: value }), f.deps);
    assertEquals([result.status, result.body.error], [400, "processing_confirmation_required"]);
    assertEquals([f.calls.length, f.accountReads()], [0, 0]);
  }
});

Deno.test("authority: non-Master, other store, Production and invalid input never reach the credential or the provider", async () => {
  const cases: [Record<string, unknown>, { admin?: boolean; environment?: string }, number, string][] = [
    [enable(), { admin: false }, 403, "forbidden"],
    [enable({ storeId: "22222222-2222-4222-8222-222222222222" }), {}, 403, "forbidden"],
    [enable({ environment: "production" }), {}, 403, "ASAAS_PRODUCTION_BLOCKED"],
    [enable({ environment: undefined }), {}, 400, "ASAAS_INVALID_ENVIRONMENT"],
    [enable({ mode: "replace" }), {}, 400, "invalid_mode"],
    [enable({ storeId: "x" }), {}, 400, "invalid_store_id"],
    [enable(), { environment: "production" }, 403, "ASAAS_PRODUCTION_BLOCKED"],
  ];
  for (const [input, options, status, code] of cases) {
    const f = await fixture(options);
    const result = await runAsaasWebhookEventsUpdate(ACTOR, input, f.deps);
    assertEquals([result.status, result.body.error], [status, code]);
    assertEquals([f.calls.length, f.accountReads()], [0, 0]);
  }
});

Deno.test("unexpected configuration: no write, and never a second webhook", async () => {
  const cases: Record<string, unknown>[][] = [
    [hook({ id: "another-webhook-id" })],
    [hook({ interrupted: true })],
    [hook({ enabled: false })],
    [hook({ sendType: "NON_SEQUENTIALLY" })],
    [hook({ events: [...ASAAS_ACCOUNT_STATUS_EVENTS, "PAYMENT_CONFIRMED"] })],
    [hook({ events: [...ALL, "PAYMENT_AUTHORIZED"] })],
    [hook(), hook({ id: "second" })],
    [hook({ url: "https://elsewhere.example.test/hook" })],
    [],
  ];
  for (const hooks of cases) {
    const before = JSON.stringify(hooks);
    const f = await fixture({ hooks });
    const result = await runAsaasWebhookEventsUpdate(ACTOR, enable(), f.deps);
    assertEquals([result.status, result.body.ok, result.body.error], [409, false, "ASAAS_WEBHOOK_UNEXPECTED_CONFIGURATION"]);
    assertEquals(f.calls.map((call) => call.method), ["GET"]);
    assertEquals(JSON.stringify(f.hooks), before);
    assert(!JSON.stringify(result).includes(TOKEN));
  }
});

Deno.test("provider refusal or unconfirmed update: reported sanitized, never retried, never reported as done", async () => {
  const refused = await fixture({ putStatus: 400 });
  const a = await runAsaasWebhookEventsUpdate(ACTOR, enable(), refused.deps);
  assertEquals([a.status, a.body], [502, { ok: false, error: "ASAAS_VALIDATION_ERROR" }]);
  assertEquals(refused.calls.map((call) => call.method), ["GET", "PUT"]);
  assertEquals(refused.hooks[0].events, [...ASAAS_ACCOUNT_STATUS_EVENTS]);
  const ignored = await fixture({ putIgnored: true });
  const b = await runAsaasWebhookEventsUpdate(ACTOR, enable(), ignored.deps);
  assertEquals([b.status, b.body.ok, b.body.error], [409, false, "ASAAS_WEBHOOK_UPDATE_NOT_CONFIRMED"]);
  assertEquals(writes(ignored.calls).length, 1);
});

Deno.test("HTTP boundary: a Master session reaches the action, an anonymous request does not, and no POST or DELETE is ever sent", async () => {
  const f = await fixture();
  const request = (authorization?: string) => new Request("https://backend.example.test", {
    method: "POST", headers: authorization ? { Authorization: authorization } : {}, body: JSON.stringify(enable()),
  });
  assertEquals((await handleAsaasManageSubaccount(request(), f.deps)).status, 401);
  assertEquals(f.calls.length, 0);
  const result = await handleAsaasManageSubaccount(request("Bearer valid-jwt"), f.deps);
  assertEquals([result.status, result.body.state], [200, "updated"]);
  assert(f.calls.every((call) => call.method === "GET" || call.method === "PUT"));
});
