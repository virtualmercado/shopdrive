// Phase 10: the scheduled recovery entry is prepared and off. Synthetic requests only; no network, database or provider.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { FINANCIAL_RECOVERY_JOB, FINANCIAL_RECOVERY_JOB_HEADER, FINANCIAL_SCHEDULED_RECOVERY_ENABLED, routeScheduledFinancialRecovery } from "./financialRecoveryJob.ts";
import type { ScopedFinancialWebhookDeps } from "./financialWiring.ts";

const run = (headers: Record<string, string>, method = "POST") => new Request("https://functions.example.invalid/asaas-webhook", { method, headers, body: method === "POST" ? "{}" : undefined });
function deps(enabled: boolean, tokenOk = true) {
  const calls: string[] = [];
  const financial = {
    storeAllowed: async () => true,
    recover: async (storeId: string | null) => { calls.push(`recover:${storeId}`); return { state: "recovered", examined: 0, finished: 0, remaining: 0, reconcile: [] }; },
    listRecoveryStores: async () => { calls.push("list"); return { state: "listed", stores: [] }; },
    beginReconciliation: async () => { calls.push("begin"); return null; },
    applySnapshot: async () => { calls.push("apply"); return null; },
    getPayment: async () => { calls.push("provider"); return null; },
  } as unknown as ScopedFinancialWebhookDeps;
  return { calls, deps: { enabled: () => enabled, verifyJobToken: async (job: string, token: string) => { calls.push(`token:${job}`); return tokenOk && token === "synthetic-job-token"; },
    financial: () => { calls.push("wiring"); return financial; } } };
}

Deno.test("the switch ships off", () => { assertEquals(FINANCIAL_SCHEDULED_RECOVERY_ENABLED, false); assertEquals(FINANCIAL_RECOVERY_JOB, "asaas-financial-recovery"); });

Deno.test("a request without the job header is not a scheduled run and falls through to the existing handlers", async () => {
  const t = deps(true);
  assertEquals(await routeScheduledFinancialRecovery(run({ "x-internal-job-token": "synthetic-job-token" }), t.deps), null);
  assertEquals(t.calls, []);
});

Deno.test("switch off: refused before the token, the database and the provider, even with a valid token", async () => {
  const t = deps(false);
  const answer = await routeScheduledFinancialRecovery(run({ [FINANCIAL_RECOVERY_JOB_HEADER]: "1", "x-internal-job-token": "synthetic-job-token" }), t.deps);
  assertEquals(answer, { status: 503, body: { error: "scheduled_recovery_not_enabled" } });
  assertEquals(t.calls, []);
});

Deno.test("switch on (test only): a missing or wrong job token is refused and nothing is recovered", async () => {
  const attempts: Record<string, string>[] = [{ [FINANCIAL_RECOVERY_JOB_HEADER]: "1" }, { [FINANCIAL_RECOVERY_JOB_HEADER]: "1", "x-internal-job-token": "wrong" }];
  for (const headers of attempts) {
    const t = deps(true);
    const answer = await routeScheduledFinancialRecovery(run(headers), t.deps);
    assertEquals(answer?.status, 401);
    assert(!t.calls.some((c) => c.startsWith("recover") || c === "list" || c === "provider"));
  }
});

Deno.test("switch on (test only): the valid job token reaches the existing recovery, unchanged", async () => {
  const t = deps(true);
  const answer = await routeScheduledFinancialRecovery(run({ [FINANCIAL_RECOVERY_JOB_HEADER]: "1", "x-internal-job-token": "synthetic-job-token" }), t.deps);
  assertEquals(answer?.status, 200);
  assert(t.calls.includes("token:asaas-financial-recovery") && t.calls.includes("list") && !t.calls.includes("provider"));
});

Deno.test("only POST is accepted", async () => {
  const t = deps(true);
  assertEquals((await routeScheduledFinancialRecovery(run({ [FINANCIAL_RECOVERY_JOB_HEADER]: "1" }, "GET"), t.deps))?.status, 405);
});
