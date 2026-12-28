import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders } from "npm:@supabase/supabase-js@2/cors";
import { type AsaasWebhookDeps } from "./webhook.ts";
import { routeAsaasWebhook } from "./financialWebhook.ts";
import { createFinancialWebhookDeps, FINANCIAL_RECOVERY_HEADER, handleManualFinancialRecovery } from "./financialWiring.ts";
import { createAsaasEventReconciler } from "../_shared/asaasAccountReconciliation.ts";
import { FINANCIAL_SCHEDULED_RECOVERY_ENABLED, routeScheduledFinancialRecovery } from "./financialRecoveryJob.ts";

// Browser preflight of the manual recovery: only declares its header. Authentication stays in the recovery handler.
const preflightHeaders = {
  ...corsHeaders,
  "Access-Control-Allow-Headers": `${corsHeaders["Access-Control-Allow-Headers"]}, ${FINANCIAL_RECOVERY_HEADER}`,
};

const json = (body: unknown, status: number) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: preflightHeaders });
  const url = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceRoleKey) return json({ received: false, error: "webhook_unavailable" }, 503);
  const admin = createClient(url, serviceRoleKey, { auth: { persistSession: false, autoRefreshToken: false } });

  const deps: AsaasWebhookDeps = {
    reconcileEvents: createAsaasEventReconciler(admin, (name) => Deno.env.get(name), fetch),
    findAccountByTokenHash: async (hash) => {
      const { data, error } = await admin.from("store_asaas_accounts")
        .select("store_id,webhook_token_hash")
        .eq("environment", "sandbox").eq("webhook_token_hash", hash).maybeSingle();
      if (error) throw new Error("ASAAS_WEBHOOK_LOOKUP_FAILED");
      if (!data || typeof data.store_id !== "string" || typeof data.webhook_token_hash !== "string") return null;
      return { storeId: data.store_id, webhookTokenHash: data.webhook_token_hash };
    },
    apply: async (input) => {
      const { data, error } = await admin.rpc("apply_asaas_account_webhook", {
        p_store_id: input.storeId,
        p_webhook_token_hash: input.webhookTokenHash,
        p_event_id: input.eventId,
        p_event_type: input.eventType,
        p_account_id: input.accountId,
        p_payload: input.payload,
        p_commercial_status: input.statuses?.commercialInfo ?? null,
        p_bank_account_status: input.statuses?.bankAccountInfo ?? null,
        p_document_status: input.statuses?.documentation ?? null,
        p_general_approval_status: input.statuses?.general ?? null,
      });
      if (error) throw new Error("ASAAS_WEBHOOK_APPLY_FAILED");
      return data && typeof data === "object" && !Array.isArray(data) ? data as Record<string, unknown> : null;
    },
  };

  try {
    // Phase 10: scheduled recovery of pending financial notifications. Prepared and off: refused before any token, database or provider use.
    const scheduled = await routeScheduledFinancialRecovery(req, {
      enabled: () => FINANCIAL_SCHEDULED_RECOVERY_ENABLED === true,
      verifyJobToken: async (job, token) => {
        const { data, error } = await admin.rpc("verify_internal_job_token", { p_job: job, p_token: token });
        return !error && data === true;
      },
      financial: () => createFinancialWebhookDeps(admin, (name) => Deno.env.get(name), fetch),
    });
    if (scheduled) return json(scheduled.body, scheduled.status);
    // PAYMENT_* never reaches the account handler; while the financial path is closed it is refused with 503.
    const financial = createFinancialWebhookDeps(admin, (name) => Deno.env.get(name), fetch);
    // Manual recovery: its own header, a signed-in platform administrator, never a webhook token.
    if (req.headers.has(FINANCIAL_RECOVERY_HEADER)) {
      const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
      if (!anonKey) return json({ ok: false, error: "auth_configuration_unavailable" }, 503);
      const userClient = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
      const recovery = await handleManualFinancialRecovery(req, {
        getUserId: async (bearer) => {
          const { data, error } = await userClient.auth.getClaims(bearer);
          return error ? null : data?.claims?.sub ?? null;
        },
        isAdmin: async (actor) => {
          const { data, error } = await admin.rpc("has_role", { _user_id: actor, _role: "admin" });
          return !error && data === true;
        },
        financial,
      });
      return json(recovery.body, recovery.status);
    }
    const result = await routeAsaasWebhook(req, { account: deps, financial });
    return json(result.body, result.status);
  } catch {
    console.error("[ASAAS_ACCOUNT_WEBHOOK_FAILED]");
    return json({ received: false, error: "processing_unavailable" }, 503);
  }
});
