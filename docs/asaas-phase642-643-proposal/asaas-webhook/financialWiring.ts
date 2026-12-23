// Real dependencies of the financial (PAYMENT_*) webhook path, Sandbox only.
// Phases 6.4.2/6.4.3 proposal: besides the homologation store, the Sandbox subaccounts the Master authorized one by one.
// The database decides (resolve_asaas_financial_webhook_scope, migration 0104); this file only asks and binds every
// operation to the store and subaccount it answered. Destination when authorized: supabase/functions/asaas-webhook/financialWiring.ts
import { asaasRequest, assertAsaasPhase2Environment } from "../_shared/asaasClient.ts";
import { decryptSubaccountApiKey } from "../_shared/asaasCrypto.ts";
import { type FinancialWebhookDeps, recoverAsaasFinancialEvents } from "./financialWebhook.ts";

/** Stores, processes and recovers PAYMENT_* events. While false, PAYMENT_* is refused with 503 and nothing is stored. */
export const FINANCIAL_WEBHOOK_EXECUTION_ENABLED = true;
/** Official GETs (payment and refund list) with the subaccount credential. While false, no provider call exists. */
export const FINANCIAL_OFFICIAL_READS_ENABLED = true;
/** ShopDrive — Homologação Asaas: this store is accepted only with its own Sandbox subaccount, and that subaccount only for this store. */
export const FINANCIAL_HOMOLOGATION_STORE = "323c7e89-7d28-492f-b3bc-be9f7f014bf0";
/** Provider id of that subaccount (store_asaas_accounts.asaas_account_id), never the id of its local row. */
export const FINANCIAL_HOMOLOGATION_ACCOUNT = "111ce0e7-8dd0-4348-97bd-4b25add64fb0";
/** A request carrying this header is a manual recovery request and never reaches the webhook handlers. */
export const FINANCIAL_RECOVERY_HEADER = "x-asaas-financial-recovery";
/** Job name for a future internal recovery run. No entrypoint and no schedule use it yet. */
export const FINANCIAL_RECOVERY_JOB = "asaas-financial-recovery";

export interface FinancialGates {
  enabled: boolean;
  officialReads: boolean;
}

export interface FinancialClient {
  // deno-lint-ignore no-explicit-any
  from: (table: string) => any;
  // deno-lint-ignore no-explicit-any
  rpc: (name: string, args: Record<string, unknown>) => PromiseLike<{ data: any; error: any }>;
}

type Outcome = Record<string, unknown> | null;
/** The financial path plus the question the recovery handlers ask before acting for a store. */
export type ScopedFinancialWebhookDeps = FinancialWebhookDeps & { storeAllowed: (storeId: string) => Promise<boolean> };
interface FinancialScope { storeId: string; asaasAccountId: string; webhookTokenHash: string | null }
const STORE_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TOKEN_HASH = /^[0-9a-f]{64}$/;
// Opaque provider id: prefix, then 6 to 64 letters, digits or underscores (same rule as migration 0102). No segment is read.
const PAYMENT_ID = /^pay_[A-Za-z0-9_]{6,64}$/;
const DEFAULT_GATES: FinancialGates = Object.freeze({
  enabled: FINANCIAL_WEBHOOK_EXECUTION_ENABLED,
  officialReads: FINANCIAL_OFFICIAL_READS_ENABLED,
});

/**
 * The financial path, or null while it is closed. Null makes the router refuse PAYMENT_* with 503.
 * Closed when: the execution gate is off, or the configured environment is not exactly Sandbox.
 */
export function createFinancialWebhookDeps(
  client: FinancialClient,
  env: (name: string) => string | undefined,
  fetchImpl: typeof fetch,
  gates: FinancialGates = DEFAULT_GATES,
): ScopedFinancialWebhookDeps | null {
  if (gates.enabled !== true) return null;
  try {
    assertAsaasPhase2Environment(env("ASAAS_ENVIRONMENT")?.trim());
  } catch {
    return null;
  }

  const call = async (name: string, args: Record<string, unknown>): Promise<Outcome> => {
    const { data, error } = await client.rpc(name, args);
    if (error) throw new Error("ASAAS_FINANCIAL_RPC_FAILED");
    return data && typeof data === "object" && !Array.isArray(data) ? data as Record<string, unknown> : null;
  };
  // Scopes the database allowed during this request. Refusals are never remembered.
  const allowed = new Map<string, FinancialScope>();
  /**
   * Asks the database whether a Sandbox subaccount may have charge events handled, by store or by webhook token hash.
   * Anything but a complete "allowed" answer for Sandbox is a refusal. The homologation pair is checked here as well.
   */
  const resolveScope = async (by: { storeId: string } | { hash: string }): Promise<FinancialScope | null> => {
    const storeId = "storeId" in by ? by.storeId : null;
    const hash = "hash" in by ? by.hash : null;
    if ((storeId !== null && !STORE_ID.test(storeId)) || (hash !== null && !TOKEN_HASH.test(hash))) return null;
    const answer = await call("resolve_asaas_financial_webhook_scope", { p_store_id: storeId, p_webhook_token_hash: hash });
    if (answer?.state !== "allowed" || answer.environment !== "sandbox" || typeof answer.storeId !== "string" || !STORE_ID.test(answer.storeId)
      || typeof answer.asaasAccountId !== "string" || answer.asaasAccountId.length === 0) return null;
    if ((answer.storeId === FINANCIAL_HOMOLOGATION_STORE) !== (answer.asaasAccountId === FINANCIAL_HOMOLOGATION_ACCOUNT)) return null;
    const tokenHash = typeof answer.webhookTokenHash === "string" ? answer.webhookTokenHash : null;
    if (storeId !== null && answer.storeId !== storeId) return null;
    if (hash !== null && tokenHash !== hash) return null;
    const scope = { storeId: answer.storeId, asaasAccountId: answer.asaasAccountId, webhookTokenHash: tokenHash };
    allowed.set(scope.storeId, scope);
    return scope;
  };
  /** The scope of a store, or a refusal before any database function or provider call is made for it. */
  const scoped = async (storeId: string): Promise<FinancialScope> => {
    const scope = allowed.get(storeId) ?? await resolveScope({ storeId });
    if (!scope) throw new Error("ASAAS_FINANCIAL_STORE_NOT_ALLOWED");
    return scope;
  };
  /** One official GET with the credential of that store's own subaccount, which never leaves this function. */
  const officialGet = async (storeId: string, path: string): Promise<Record<string, unknown>> => {
    const scope = await scoped(storeId);
    const { data, error } = await client.from("store_asaas_accounts")
      .select("id,store_id,asaas_account_id,encrypted_api_key,creation_attempt_token")
      .eq("store_id", storeId).eq("environment", "sandbox").maybeSingle();
    if (error || !data || data.asaas_account_id !== scope.asaasAccountId || data.store_id !== scope.storeId
      || typeof data.encrypted_api_key !== "string" || data.creation_attempt_token) {
      throw new Error("ASAAS_FINANCIAL_ACCOUNT_UNAVAILABLE");
    }
    let key = "";
    try {
      key = await decryptSubaccountApiKey(data.encrypted_api_key, env("ASAAS_SUBACCOUNT_ENCRYPTION_KEY") ?? "");
      return await asaasRequest({ environment: "sandbox", apiKey: key, path, method: "GET", fetchImpl });
    } finally {
      key = "";
    }
  };

  const deps: ScopedFinancialWebhookDeps = {
    storeAllowed: async (storeId) => (await resolveScope({ storeId })) !== null,
    findAccountByTokenHash: async (hash) => {
      const scope = await resolveScope({ hash });
      if (!scope || scope.webhookTokenHash === null) return null;
      return { storeId: scope.storeId, webhookTokenHash: scope.webhookTokenHash };
    },
    record: async (input) => {
      await scoped(input.storeId);
      return call("record_asaas_financial_webhook_event", {
        p_store_id: input.storeId,
        p_webhook_token_hash: input.webhookTokenHash,
        p_event_id: input.event.eventId,
        p_event_type: input.event.eventType,
        p_account_id: input.event.accountId,
        p_payment_id: input.event.paymentId,
        p_payload: input.event.payload,
        p_payload_hash: input.event.payloadHash,
        p_event_created_at: input.event.eventCreatedAt,
      });
    },
    process: async (storeId, eventRowId) => {
      await scoped(storeId);
      return call("process_asaas_financial_webhook_event", { p_store_id: storeId, p_event_row_id: eventRowId });
    },
    recover: async (storeId, options) => {
      await scoped(storeId);
      return call("recover_asaas_financial_webhook_events", {
        p_store_id: storeId,
        p_limit: options?.limit ?? 25,
        p_include_held: options?.includeHeld === true,
        p_ignore_schedule: options?.ignoreSchedule === true,
      });
    },
    listRecoveryStores: async (limit) => {
      const listed = await call("list_asaas_financial_recovery_stores", { p_limit: limit });
      const listedStores = Array.isArray(listed?.stores) ? listed.stores.filter((id): id is string => typeof id === "string") : [];
      const stores: string[] = [];
      // A store the database no longer allows is left out; its events stay stored.
      for (const id of listedStores) if (await resolveScope({ storeId: id }).catch(() => null)) stores.push(id);
      return { state: "listed", stores };
    },
    beginReconciliation: async (storeId, paymentId) => {
      await scoped(storeId);
      return call("begin_asaas_charge_reconciliation", { p_store_id: storeId, p_payment_id: paymentId });
    },
    applySnapshot: async (storeId, paymentId, snapshot, revision) => {
      await scoped(storeId);
      return call("apply_asaas_charge_provider_snapshot", {
        p_store_id: storeId, p_payment_id: paymentId, p_snapshot: snapshot, p_expected_revision: revision,
      });
    },
  };

  // Without these two, reconciliation answers "unavailable" before asking the database for a revision.
  if (gates.officialReads === true) {
    deps.fetchOfficialPayment = async (storeId, paymentId) => {
      if (!PAYMENT_ID.test(paymentId)) throw new Error("ASAAS_FINANCIAL_INVALID_PAYMENT");
      return officialGet(storeId, `/payments/${paymentId}`);
    };
    deps.fetchOfficialRefunds = async (storeId, paymentId, offset, limit) => {
      if (!PAYMENT_ID.test(paymentId) || !Number.isInteger(offset) || offset < 0 || offset > 100_000
        || !Number.isInteger(limit) || limit < 1 || limit > 100) throw new Error("ASAAS_FINANCIAL_INVALID_PAYMENT");
      return officialGet(storeId, `/payments/${paymentId}/refunds?offset=${offset}&limit=${limit}`);
    };
  }
  return deps;
}

/**
 * Body of a future internal recovery job (x-internal-job-token, like the other internal jobs).
 * Prepared only: no Edge Function entrypoint serves it and nothing schedules it.
 */
export async function handleFinancialRecoveryJob(
  req: Request,
  deps: { verifyJobToken: (job: string, token: string) => Promise<boolean>; financial: ScopedFinancialWebhookDeps | null },
): Promise<{ status: number; body: Record<string, unknown> }> {
  if (req.method !== "POST") return { status: 405, body: { error: "method_not_allowed" } };
  const token = req.headers.get("x-internal-job-token") ?? "";
  const allowed = token.length > 0 && await deps.verifyJobToken(FINANCIAL_RECOVERY_JOB, token).catch(() => false);
  if (allowed !== true) return { status: 401, body: { error: "not_authenticated" } };
  if (!deps.financial) return { status: 503, body: { error: "financial_processing_unavailable" } };
  // Every store with due events that the database still allows (bounded by the recovery itself).
  const summary = await recoverAsaasFinancialEvents(deps.financial);
  return { status: 200, body: { ...summary } };
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const RECOVERY_FIELDS = new Set(["action", "storeId", "environment", "ignoreSchedule"]);

/**
 * Manual recovery of stored financial events: one run, asked for by a signed-in platform administrator,
 * for one store the database allows, in Sandbox only. Returns counters, never event contents. Nothing schedules it.
 */
export async function handleManualFinancialRecovery(
  req: Request,
  deps: {
    getUserId: (bearer: string) => Promise<string | null>;
    isAdmin: (actor: string) => Promise<boolean>;
    financial: ScopedFinancialWebhookDeps | null;
  },
): Promise<{ status: number; body: Record<string, unknown> }> {
  const refuse = (status: number, code: string) => ({ status, body: { ok: false, error: code } });
  if (req.method !== "POST") return refuse(405, "method_not_allowed");
  if (req.headers.get(FINANCIAL_RECOVERY_HEADER) !== "manual") return refuse(400, "invalid_request");
  const authorization = req.headers.get("Authorization") ?? "";
  const bearer = /^Bearer\s+\S+$/i.test(authorization) ? authorization.replace(/^Bearer\s+/i, "") : null;
  if (!bearer) return refuse(401, "not_authenticated");
  const actor = await deps.getUserId(bearer).catch(() => null);
  if (typeof actor !== "string" || !UUID.test(actor)) return refuse(401, "not_authenticated");
  if (!(await deps.isAdmin(actor).catch(() => false))) return refuse(403, "forbidden");

  const text = await req.text();
  if (text.length > 2_048) return refuse(400, "invalid_input");
  let input: unknown;
  try {
    input = JSON.parse(text);
  } catch {
    return refuse(400, "invalid_json");
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) return refuse(400, "invalid_input");
  const parsed = input as Record<string, unknown>;
  if (Object.keys(parsed).some((field) => !RECOVERY_FIELDS.has(field))) return refuse(400, "invalid_input");
  if (parsed.action !== "recover_financial_events") return refuse(400, "invalid_action");
  if (parsed.environment !== "sandbox") {
    return refuse(parsed.environment === "production" ? 403 : 400, parsed.environment === "production" ? "ASAAS_PRODUCTION_BLOCKED" : "ASAAS_INVALID_ENVIRONMENT");
  }
  const storeId = parsed.storeId;
  if (typeof storeId !== "string" || !UUID.test(storeId)) return refuse(403, "forbidden");
  if (parsed.ignoreSchedule !== undefined && typeof parsed.ignoreSchedule !== "boolean") return refuse(400, "invalid_input");
  if (!deps.financial) return refuse(storeId === FINANCIAL_HOMOLOGATION_STORE ? 503 : 403, storeId === FINANCIAL_HOMOLOGATION_STORE ? "financial_processing_unavailable" : "forbidden");
  try {
    if (!(await deps.financial.storeAllowed(storeId))) return refuse(403, "forbidden");
    const summary = await recoverAsaasFinancialEvents(deps.financial, { storeId, ignoreSchedule: parsed.ignoreSchedule === true });
    return { status: 200, body: { ok: true, state: "recovered", environment: "sandbox", storeId, ...summary } };
  } catch {
    return refuse(503, "processing_unavailable");
  }
}
