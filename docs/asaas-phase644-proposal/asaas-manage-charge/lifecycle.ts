// Asaas Phase 6.4.4: cancellation of unpaid boletos, boleto refund requests, official follow-up and the Master release.
// Proposal. Destination when authorized: supabase/functions/asaas-manage-charge/lifecycle.ts
// One external send per request, ever: a started DELETE or refund POST is only followed up by official GETs.
// The charge changes only through the official state (begin revision -> GET -> apply); nothing here presumes an outcome.
import { buildOfficialSnapshot, REFUND_MAX_PAGES, REFUND_PAGE_LIMIT, sanitizePayment, sanitizeRefundPages } from "../_shared/asaasFinancialEvents.ts";
import { isPaymentId, isUuid } from "./charge.ts";

/** Opens the merchant cancellation (DELETE /v3/payments/{id}). While false the action answers 403 and nothing is read, written or called. */
export const MERCHANT_CHARGE_CANCEL_EXECUTION_ENABLED: boolean = false;
/** Opens the merchant boleto refund request (POST /v3/payments/{id}/bankSlip/refund). While false the action answers 403. */
export const MERCHANT_CHARGE_REFUND_EXECUTION_ENABLED: boolean = false;
/** Master release of closed charges. Database only: no provider call exists on this path. */
export const MASTER_CHARGE_RELEASE_ENABLED: boolean = true;

const REFUND_URL = /^https:\/\/([a-z0-9-]+\.)*asaas\.com\/[\x21-\x7e]{1,250}$/;
const OPEN_REFUNDS = new Set(["PENDING", "AWAITING_CRITICAL_ACTION_AUTHORIZATION", "AWAITING_CUSTOMER_EXTERNAL_AUTHORIZATION"]);
const WITH_REFUNDS = new Set(["CONFIRMED", "RECEIVED", "REFUNDED", "REFUND_REQUESTED", "REFUND_IN_PROGRESS"]);

export interface LifecycleCharge { id: string; state: string; status: string; paymentId: string | null }
export interface LifecycleOperation { id: string; kind: string; state: string }
export interface LifecycleDeps {
  cancelEnabled: () => boolean;
  refundEnabled: () => boolean;
  /** Row id of the store's own approved Sandbox subaccount, or null. */
  accountId: (store: string) => Promise<string | null>;
  /** True only when the order belongs to this store. */
  ownsOrder: (store: string, orderId: string) => Promise<boolean>;
  charge: (store: string, orderId: string) => Promise<LifecycleCharge | null>;
  /** The open cancellation or refund request of the charge, or null. */
  openOperation: (store: string, chargeId: string) => Promise<LifecycleOperation | null>;
  rpc: (name: string, args: Record<string, unknown>) => Promise<Record<string, unknown>>;
  /** One request, no retry, with the store's own subaccount key. Throws { code, httpStatus }. */
  transport: (store: string, method: "GET" | "POST" | "DELETE", path: string) => Promise<Record<string, unknown>>;
}

type Out = Record<string, unknown>;
interface OfficialRead { applied: string; status: string; refunds: { complete: boolean; count: number; openCount: number } | null }
const failure = (caught: unknown) => {
  const raw = caught as { code?: unknown; httpStatus?: unknown } | null;
  return { code: typeof raw?.code === "string" ? raw.code : "ASAAS_NETWORK_ERROR", httpStatus: typeof raw?.httpStatus === "number" ? raw.httpStatus : null };
};

/** Follow-up summary of the official refund list: usable only when the whole list was read. Never a money total. */
export function refundProgress(pages: unknown[]): { complete: boolean; count: number; openCount: number } {
  const evidence = sanitizeRefundPages(pages);
  if (!evidence.complete) return { complete: false, count: 0, openCount: 0 };
  let openCount = 0;
  for (const page of pages) for (const item of (page as { data: { status?: unknown }[] }).data) if (OPEN_REFUNDS.has(String(item?.status))) openCount += 1;
  return { complete: true, count: evidence.count, openCount };
}

export function createLifecycleOperations(deps: LifecycleDeps) {
  return async (store: string, input: Out): Promise<Out> => {
    const action = input.action;
    const open = () => action === "cancel" ? deps.cancelEnabled() : action === "refund" ? deps.refundEnabled() : deps.cancelEnabled() || deps.refundEnabled();
    const gate = () => { if (!open()) throw new Error("ASAAS_MERCHANT_LIFECYCLE_NOT_ENABLED"); };
    gate();
    if (!isUuid(store) || !isUuid(input.orderId) || !["cancel", "refund", "check"].includes(String(action))) throw new Error("ASAAS_MERCHANT_INVALID_INPUT");
    const account = await deps.accountId(store);
    // Unknown order, another store's order and a store without approved subaccount answer the same.
    if (!account || !(await deps.ownsOrder(store, input.orderId))) return { state: "not_available" };
    const charge = await deps.charge(store, input.orderId);
    if (!charge) return { state: "no_charge" };
    if (charge.state !== "linked" || !isPaymentId(charge.paymentId)) return { state: "charge_not_issued" };
    const paymentId = charge.paymentId;
    const base = { p_actor: store, p_store_id: store, p_environment: "sandbox", p_account_id: account };
    const call = async (name: string, args: Out) => { gate(); return await deps.rpc(name, args); };
    const http = async (method: "GET" | "POST" | "DELETE", path: string) => { gate(); return await deps.transport(store, method, path); };

    /** The whole official refund list, or null when it could not be read to the end. A partial list is never used. */
    const refundPages = async (): Promise<unknown[] | null> => {
      const pages: unknown[] = [];
      for (let index = 0; index < REFUND_MAX_PAGES; index += 1) {
        const offset = pages.reduce<number>((sum, page) => sum + ((page as { data?: unknown[] })?.data?.length ?? 0), 0);
        const page = await http("GET", `/payments/${paymentId}/refunds?offset=${offset}&limit=${REFUND_PAGE_LIMIT}`).catch(() => null);
        if (!page || typeof page !== "object") return null;
        pages.push(page);
        if ((page as { hasMore?: unknown }).hasMore !== true) return pages;
      }
      return null;   // more pages than the bound: incomplete, never truncated
    };
    /** Official state: revision, GET of the payment, the whole refund list when money moved, apply under that revision. Never sends. */
    const officialRead = async (): Promise<OfficialRead | null> => {
      const ticket = await call("begin_asaas_charge_reconciliation", { p_store_id: store, p_payment_id: paymentId }).catch(() => null);
      if (ticket?.state !== "ready" || typeof ticket.revision !== "number") return null;
      const official = sanitizePayment(await http("GET", `/payments/${paymentId}`).catch(() => null));
      if (!official || typeof official.status !== "string") return null;
      const pages = WITH_REFUNDS.has(official.status) ? await refundPages() : null;
      const applied = await call("apply_asaas_charge_provider_snapshot", { p_store_id: store, p_payment_id: paymentId,
        p_snapshot: buildOfficialSnapshot(official, pages ? sanitizeRefundPages(pages) : null), p_expected_revision: ticket.revision }).catch(() => null);
      return { applied: String(applied?.state ?? "unavailable"), status: official.status, refunds: pages ? refundProgress(pages) : null };
    };
    /** Conclusion of an open request from the official state just read. */
    const settle = async (operationId: string, read: OfficialRead | null): Promise<Out> => {
      const result = await call("settle_asaas_charge_operation", { ...base, p_operation_id: operationId,
        p_official: read ? { status: read.status, refunds: read.refunds } : null });
      const kind = result.kind === "refund" ? "refund" : "cancel";
      const state = String(result.state);
      if (kind === "cancel") {
        if (state === "done") return { state: "cancelled" };
        if (state === "refused") return { state: result.outcome === "CHARGE_PAID" ? "charge_paid" : "cancel_refused" };
        if (state === "not_applied") return { state: "cancel_not_applied" };
        return { state: "cancel_verification_required" };
      }
      if (state === "done") return { state: "refunded" };
      if (state === "denied") return { state: "refund_denied" };
      if (state === "refused") return { state: "refund_refused" };
      if (state === "not_applied") return { state: "refund_not_applied" };
      if (state === "processing") return { state: "refund_processing" };
      if (state === "requested") return { state: "refund_requested" };
      return { state: "refund_verification_required" };
    };
    /** The request is looked up before the read: the official state may conclude it, and its conclusion is still the answer. */
    const followUp = async (pending: LifecycleOperation | null): Promise<Out> => {
      const read = await officialRead();
      if (!pending) return { state: read ? "checked" : "verification_unavailable" };
      if (!read) return { state: pending.kind === "refund" ? "refund_verification_required" : "cancel_verification_required" };
      return await settle(pending.id, read);
    };

    // A request already open is never sent again: every later click only reads.
    const pending = await deps.openOperation(store, charge.id);
    if (action === "check" || pending) return await followUp(pending);
    // Before any send: the official situation, read now. Without it nothing is sent.
    const before = await officialRead();
    if (!before || before.applied !== "reconciled") return { state: "verification_unavailable" };
    const begun = await call("begin_asaas_charge_operation", { ...base, p_order_id: input.orderId, p_kind: action });
    if (begun.state === "operation_in_progress") return await followUp(await deps.openOperation(store, charge.id));
    if (begun.state !== "claimed" || !isUuid(begun.operationId) || !isUuid(begun.attemptToken) || begun.paymentId !== paymentId) {
      const map: Record<string, string> = { charge_paid: "charge_paid", not_cancellable: "not_cancellable", not_refundable: "not_refundable",
        charge_released: "not_cancellable", charge_not_linked: "charge_not_issued", pending_events: "verification_unavailable", official_check_required: "verification_unavailable" };
      return { state: map[String(begun.state)] ?? "operation_not_available" };
    }
    const report = (result: string, status: number | null, url: string | null) => call("record_asaas_charge_operation_result",
      { ...base, p_operation_id: begun.operationId, p_attempt_token: begun.attemptToken, p_result: result, p_http_status: status, p_payer_action_url: url });
    const lost = async () => {
      await report("unknown", null, null);
      return { state: action === "refund" ? "refund_verification_required" : "cancel_verification_required" };
    };
    let response: Out;
    try { response = await http(action === "cancel" ? "DELETE" : "POST", action === "cancel" ? `/payments/${paymentId}` : `/payments/${paymentId}/bankSlip/refund`); }
    catch (caught) {
      const failed = failure(caught);
      // Only a validation refusal (HTTP 400) proves that nothing was done. Everything else is inconclusive.
      if (failed.code === "ASAAS_VALIDATION_ERROR" && failed.httpStatus === 400) {
        try {
          const refused = await report("refused", 400, null);
          if (refused.state === "refused") { await officialRead(); return await settle(begun.operationId, null); }
        } catch { /* falls through to unknown */ }
      }
      return await lost();
    }
    try {
      if (action === "cancel") {
        if (response.deleted !== true || response.id !== paymentId) return await lost();
        await report("accepted", null, null);
        return await settle(begun.operationId, await officialRead());
      }
      const url = typeof response.requestUrl === "string" && REFUND_URL.test(response.requestUrl) ? response.requestUrl : null;
      // Without the address the payer needs, the request cannot be considered made.
      if (!url) return await lost();
      const stored = await report("accepted", null, url);
      return stored.state === "requested" ? { state: "refund_requested" } : await lost();
    } catch { return await lost(); }
  };
}

type Result = { status: number; body: Record<string, unknown> };
const OK = new Set(["cancelled", "refund_requested", "refund_processing", "refunded", "checked"]);
/** HTTP entry of the merchant lifecycle actions. The actor is the signed-in user and the store is the actor: no store id is accepted. */
export async function handleMerchantLifecycle(input: Record<string, unknown>, actor: string,
  run: ((store: string, input: Record<string, unknown>) => Promise<Record<string, unknown>>) | null): Promise<Result> {
  const refuse = (status: number, error: string): Result => ({ status, body: { ok: false, error } });
  if (!["cancel", "refund", "check"].includes(String(input.action))) return refuse(400, "invalid_action");
  if (Object.keys(input).some((field) => !["scope", "action", "orderId"].includes(field)) || !isUuid(input.orderId)) return refuse(400, "invalid_input");
  if (!run) return refuse(403, "ASAAS_MERCHANT_LIFECYCLE_NOT_ENABLED");
  try {
    const result = await run(actor, input);
    if (result.state === "not_available") return refuse(403, "ASAAS_MERCHANT_ORDER_NOT_AVAILABLE");
    return { status: OK.has(String(result.state)) ? 200 : 409, body: { ok: OK.has(String(result.state)), ...result } };
  } catch (caught) {
    const code = caught instanceof Error && /^ASAAS_MERCHANT_[A-Z_]+$/.test(caught.message) ? caught.message : "ASAAS_MERCHANT_OPERATION_FAILED";
    return refuse(code === "ASAAS_MERCHANT_LIFECYCLE_NOT_ENABLED" ? 403 : code === "ASAAS_MERCHANT_OPERATION_FAILED" ? 503 : 400, code);
  }
}

export interface MasterReleaseDeps {
  enabled: () => boolean;
  isAdmin: (actor: string) => Promise<boolean>;
  rpc: (name: string, args: Record<string, unknown>) => Promise<Record<string, unknown>>;
}
/** HTTP entry of the Master release. Only a verified platform administrator; the database decides eligibility and records the release. */
export async function handleMasterRelease(input: Record<string, unknown>, actor: string, deps: MasterReleaseDeps): Promise<Result> {
  const refuse = (status: number, error: string, extra: Record<string, unknown> = {}): Result => ({ status, body: { ok: false, error, ...extra } });
  if (!(await deps.isAdmin(actor).catch(() => false))) return refuse(403, "forbidden");
  if (input.action !== "release") return refuse(400, "invalid_action");
  if (Object.keys(input).some((field) => !["scope", "action", "environment", "chargeId", "reason"].includes(field))) return refuse(400, "invalid_input");
  if (input.environment !== "sandbox") {
    return refuse(input.environment === "production" ? 403 : 400, input.environment === "production" ? "ASAAS_PRODUCTION_BLOCKED" : "ASAAS_INVALID_ENVIRONMENT");
  }
  const reason = typeof input.reason === "string" ? input.reason.trim() : "";
  // deno-lint-ignore no-control-regex
  if (!isUuid(input.chargeId) || reason.length < 10 || reason.length > 500 || /[\u0000-\u001f\u007f]/.test(reason)) return refuse(400, "invalid_input");
  if (!deps.enabled()) return refuse(403, "ASAAS_CHARGE_RELEASE_NOT_ENABLED");
  try {
    const result = await deps.rpc("admin_release_asaas_order_charge", { p_actor: actor, p_charge_id: input.chargeId, p_reason: reason });
    const state = String(result.state);
    if (state === "released" || state === "already_released") return { status: 200, body: { ok: true, environment: "sandbox", state, code: result.code ?? null } };
    if (state === "not_eligible") return refuse(409, "ASAAS_CHARGE_NOT_RELEASABLE", { state, code: result.code ?? null });
    return refuse(state === "not_found" ? 404 : 400, state === "not_found" ? "not_found" : "invalid_input");
  } catch { return refuse(503, "ASAAS_CHARGE_OPERATION_FAILED"); }
}
