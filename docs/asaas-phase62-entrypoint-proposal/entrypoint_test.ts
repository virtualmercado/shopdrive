// The proposed entrypoint file itself, loaded as it would be deployed. Deno.serve is captured instead of listening;
// the backend is a local simulation and any other host (the provider included) fails the test.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";

const TOKEN = "synthetic-webhook-token-0000000000000000000000";
const BACKEND = "http://backend.simulated.test";
const STORE = "323c7e89-7d28-492f-b3bc-be9f7f014bf0";
const hash = await hashWebhookAuthToken(TOKEN);
const requests: string[] = [];
const rpcBodies: Record<string, unknown>[] = [];

Deno.env.set("SUPABASE_URL", BACKEND);
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "synthetic-service-key");
Deno.env.set("ASAAS_ENVIRONMENT", "sandbox");

globalThis.fetch = async (input: Request | URL | string, init?: RequestInit) => {
  const req = input instanceof Request ? input : new Request(String(input), init);
  const url = new URL(req.url);
  requests.push(`${req.method} ${url.origin}${url.pathname}`);
  if (url.origin !== BACKEND) throw new Error("external request forbidden in this test");
  const json = (value: unknown) => new Response(JSON.stringify(value), { status: 200, headers: { "Content-Type": "application/json" } });
  if (url.pathname === "/rest/v1/store_asaas_accounts") {
    const row = url.searchParams.get("webhook_token_hash") === `eq.${hash}` ? [{ store_id: STORE, webhook_token_hash: hash }] : [];
    return json((req.headers.get("accept") ?? "").includes("vnd.pgrst.object") ? (row[0] ?? null) : row);
  }
  if (url.pathname === "/rest/v1/rpc/apply_asaas_account_webhook") {
    rpcBodies.push(await req.json());
    return json({ state: "processed" });
  }
  return new Response("{}", { status: 404 });
};

let handler: ((req: Request) => Response | Promise<Response>) | null = null;
// deno-lint-ignore no-explicit-any
(Deno as any).serve = (h: (req: Request) => Response | Promise<Response>) => { handler = h; return {}; };
await import("./index.ts");

const post = (content: unknown, token = TOKEN) => handler!(new Request("https://backend.example.test/functions/v1/asaas-webhook", {
  method: "POST", headers: { "asaas-access-token": token, "Content-Type": "application/json" }, body: JSON.stringify(content),
}));
const accountEvent = { id: "evt_account&1", event: "ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED", dateCreated: "2027-01-05 10:00:00", account: { id: "acc-synthetic" },
  accountStatus: { commercialInfo: "APPROVED", bankAccountInfo: "APPROVED", documentation: "APPROVED", general: "APPROVED" } };
const paymentEvent = { id: "evt_pay&1", event: "PAYMENT_CONFIRMED", dateCreated: "2027-01-05 10:00:00", account: { id: "acc-synthetic" },
  payment: { object: "payment", id: "pay_synthetic0001", status: "CONFIRMED", value: 10, billingType: "BOLETO" } };

Deno.test({ name: "proposed entrypoint: account webhooks are processed exactly as before", sanitizeOps: false, sanitizeResources: false, fn: async () => {
  assert(handler);
  const res = await post(accountEvent);
  assertEquals([res.status, await res.json()], [200, { received: true, processed: true }]);
  assertEquals(rpcBodies.length, 1);
  assertEquals(rpcBodies[0].p_event_type, "ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED");
  assertEquals(rpcBodies[0].p_store_id, STORE);
  assertEquals(rpcBodies[0].p_general_approval_status, "APPROVED");
  const bad = await post(accountEvent, "x".repeat(40));
  assertEquals([bad.status, await bad.json()], [401, { received: false, error: "invalid_token" }]);
  const get = await handler!(new Request("https://backend.example.test/functions/v1/asaas-webhook", { method: "GET" }));
  assertEquals(get.status, 405);
  await get.body?.cancel();
  assertEquals(rpcBodies.length, 1);
} });

Deno.test({ name: "proposed entrypoint: PAYMENT_* is refused with 503 by default and touches neither the database nor the provider", sanitizeOps: false, sanitizeResources: false, fn: async () => {
  const before = requests.length;
  for (const event of ["PAYMENT_CREATED", "PAYMENT_CONFIRMED", "PAYMENT_RECEIVED", "PAYMENT_REFUNDED"]) {
    const res = await post({ ...paymentEvent, event });
    assertEquals([res.status, await res.json()], [503, { received: false, error: "financial_processing_unavailable" }]);
  }
  assertEquals(requests.length, before);
  assertEquals(rpcBodies.length, 1);
  assert(requests.every((line) => line.includes(BACKEND)));
} });
