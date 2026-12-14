// Browser compatibility of the manual recovery header at the activation entrypoint. Deno.serve is captured and
// every network request fails the test: a preflight must touch neither the database nor the provider.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { FINANCIAL_RECOVERY_HEADER } from "./financialWiring.ts";

let requests = 0;
Deno.env.set("SUPABASE_URL", "http://backend.simulated.test");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "synthetic-service-key");
Deno.env.set("SUPABASE_ANON_KEY", "synthetic-anon-key");
Deno.env.set("ASAAS_ENVIRONMENT", "sandbox");
globalThis.fetch = () => { requests += 1; return Promise.resolve(new Response("{}", { status: 401 })); };

let handler: ((req: Request) => Response | Promise<Response>) | null = null;
// deno-lint-ignore no-explicit-any
(Deno as any).serve = (h: (req: Request) => Response | Promise<Response>) => { handler = h; return {}; };
await import("./index.ts");
const ENDPOINT = "https://backend.example.test/functions/v1/asaas-webhook";
const open = { sanitizeOps: false, sanitizeResources: false };

Deno.test({ name: "preflight: the recovery header is allowed and nothing is read or written", ...open, fn: async () => {
  const res = await handler!(new Request(ENDPOINT, { method: "OPTIONS", headers: {
    Origin: "https://shopdrive.com.br", "Access-Control-Request-Method": "POST",
    "Access-Control-Request-Headers": `authorization, content-type, ${FINANCIAL_RECOVERY_HEADER}`,
  } }));
  await res.body?.cancel();
  assertEquals(res.status, 200);
  const allowed = (res.headers.get("Access-Control-Allow-Headers") ?? "").split(",").map((name) => name.trim().toLowerCase());
  for (const name of ["authorization", "content-type", FINANCIAL_RECOVERY_HEADER]) assert(allowed.includes(name), name);
  assert((res.headers.get("Access-Control-Allow-Methods") ?? "").includes("POST"));
  assertEquals(res.headers.get("Access-Control-Allow-Origin"), "*");
  assertEquals(requests, 0);
} });

Deno.test({ name: "preflight grants nothing: the recovery still requires a signed-in administrator", ...open, fn: async () => {
  const body = JSON.stringify({ action: "recover_financial_events", storeId: "323c7e89-7d28-492f-b3bc-be9f7f014bf0", environment: "sandbox" });
  const anonymous = await handler!(new Request(ENDPOINT, { method: "POST", headers: { [FINANCIAL_RECOVERY_HEADER]: "manual" }, body }));
  assertEquals([anonymous.status, await anonymous.json()], [401, { ok: false, error: "not_authenticated" }]);
  const forged = await handler!(new Request(ENDPOINT, { method: "POST", headers: { [FINANCIAL_RECOVERY_HEADER]: "manual", Authorization: "Bearer forged.token.value" }, body }));
  assertEquals([forged.status, await forged.json()], [401, { ok: false, error: "not_authenticated" }]);
} });
