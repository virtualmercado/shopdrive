// Asaas charge webhooks: authenticate, persist durably, then process. Not wired to the deployed entrypoint yet.
import { hashWebhookAuthToken, verifyWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import {
  buildOfficialSnapshot, type FinancialEvent, isFinancialEventType, parseFinancialWebhook, REFUND_MAX_PAGES, REFUND_PAGE_LIMIT,
  type RefundEvidence, sanitizePayment, sanitizeRefundPages,
} from "./financialEvents.ts";
import { type AsaasWebhookDeps, handleAsaasWebhook } from "./webhook.ts";

export interface FinancialWebhookAccount {
  storeId: string;
  webhookTokenHash: string;
}

type Outcome = Record<string, unknown> | null;

/** What reconciliation needs. Official reads are simulated responses only in Phase 6.2. */
export interface FinancialReconciliationDeps {
  /** Marks the start of an official read and returns the revision under which its result may be applied. */
  beginReconciliation: (storeId: string, paymentId: string) => Promise<Outcome>;
  /** Official payment state read with the subaccount credential. */
  fetchOfficialPayment?: (storeId: string, paymentId: string) => Promise<unknown>;
  /** One page of the official refund list (GET /v3/payments/{id}/refunds). */
  fetchOfficialRefunds?: (storeId: string, paymentId: string, offset: number, limit: number) => Promise<unknown>;
  applySnapshot: (storeId: string, paymentId: string, snapshot: Record<string, unknown>, revision: number) => Promise<Outcome>;
}

export interface FinancialRecoveryDeps extends FinancialReconciliationDeps {
  recover: (storeId: string, options?: { limit?: number; includeHeld?: boolean; ignoreSchedule?: boolean }) => Promise<Outcome>;
  /** Stores with due pending events, for the internal recovery that does not depend on new webhooks. */
  listRecoveryStores?: (limit: number) => Promise<Outcome>;
}

export interface FinancialWebhookDeps extends FinancialRecoveryDeps {
  findAccountByTokenHash: (hash: string) => Promise<FinancialWebhookAccount | null>;
  /** Durable, idempotent storage of the authenticated event. */
  record: (input: { storeId: string; webhookTokenHash: string; event: FinancialEvent }) => Promise<Outcome>;
  process: (storeId: string, eventRowId: string) => Promise<Outcome>;
}

type Result = { status: number; body: Record<string, unknown> };
const response = (status: number, body: Record<string, unknown>): Result => ({ status, body });
const unauthorized = () => response(401, { received: false, error: "invalid_token" });
const unavailable = () => response(503, { received: false, error: "processing_unavailable" });
const PAID = new Set(["CONFIRMED", "RECEIVED", "REFUNDED"]);
/** Reconciliations started by one webhook or one recovery batch; the rest waits for the next run. */
const MAX_RECONCILIATIONS = 5;

/** Reads the whole official refund list, or reports it incomplete. A partial list is never used as a total. */
async function readOfficialRefunds(deps: FinancialReconciliationDeps, storeId: string, paymentId: string): Promise<RefundEvidence | null> {
  if (!deps.fetchOfficialRefunds) return null;
  const pages: unknown[] = [];
  for (let index = 0; index < REFUND_MAX_PAGES; index += 1) {
    const offset = pages.reduce<number>((sum, page) => sum + ((page as { data?: unknown[] })?.data?.length ?? 0), 0);
    const page = await deps.fetchOfficialRefunds(storeId, paymentId, offset, REFUND_PAGE_LIMIT).catch(() => null);
    if (!page || typeof page !== "object") return null;
    pages.push(page);
    if ((page as { hasMore?: unknown }).hasMore !== true) return sanitizeRefundPages(pages);
  }
  // More pages than the bound: incomplete, never truncated into a total.
  return null;
}

/**
 * Official state for one charge: begin (revision), read the payment, read the refund list when money was paid,
 * apply under the revision. Any failure leaves the charge and its events as they were, recoverable.
 */
export async function reconcileAsaasCharge(deps: FinancialReconciliationDeps, storeId: string, paymentId: string): Promise<string> {
  if (!deps.fetchOfficialPayment) return "unavailable";
  const ticket = await deps.beginReconciliation(storeId, paymentId).catch(() => null);
  if (ticket?.state !== "ready" || typeof ticket.revision !== "number") return typeof ticket?.state === "string" ? ticket.state : "unavailable";
  const official = sanitizePayment(await deps.fetchOfficialPayment(storeId, paymentId).catch(() => null));
  if (!official || official.id !== paymentId) return "unavailable";
  const refunds = PAID.has(String(official.status)) ? await readOfficialRefunds(deps, storeId, paymentId) : null;
  const applied = await deps.applySnapshot(storeId, paymentId, buildOfficialSnapshot(official, refunds), ticket.revision).catch(() => null);
  return typeof applied?.state === "string" ? applied.state : "unavailable";
}

/** One recovery batch for a store, followed by the official reads its events asked for. */
async function recoverStore(deps: FinancialRecoveryDeps, storeId: string, options?: { limit?: number; includeHeld?: boolean; ignoreSchedule?: boolean }) {
  const recovered = await deps.recover(storeId, options).catch(() => null);
  const payments = Array.isArray(recovered?.reconcile) ? recovered.reconcile.filter((id): id is string => typeof id === "string") : [];
  let reconciled = 0;
  for (const paymentId of payments.slice(0, MAX_RECONCILIATIONS)) {
    if (await reconcileAsaasCharge(deps, storeId, paymentId) === "reconciled") reconciled += 1;
  }
  return {
    state: typeof recovered?.state === "string" ? recovered.state : "unavailable",
    examined: typeof recovered?.examined === "number" ? recovered.examined : 0,
    finished: typeof recovered?.finished === "number" ? recovered.finished : 0,
    remaining: typeof recovered?.remaining === "number" ? recovered.remaining : 0,
    reconciled,
  };
}

/**
 * Internal recovery, independent of new webhooks: bounded stores, bounded batches per store, stops for a store
 * as soon as a batch makes no progress. Prepared for an internal job; nothing schedules it in Phase 6.2.
 */
export async function recoverAsaasFinancialEvents(
  deps: FinancialRecoveryDeps,
  options: { storeId?: string; maxStores?: number; maxBatches?: number; limit?: number; includeHeld?: boolean; ignoreSchedule?: boolean } = {},
): Promise<{ stores: number; batches: number; examined: number; finished: number; reconciled: number; remaining: number }> {
  const summary = { stores: 0, batches: 0, examined: 0, finished: 0, reconciled: 0, remaining: 0 };
  let stores: string[] = [];
  if (options.storeId) stores = [options.storeId];
  else if (deps.listRecoveryStores) {
    const listed = await deps.listRecoveryStores(Math.min(Math.max(options.maxStores ?? 20, 1), 100)).catch(() => null);
    stores = Array.isArray(listed?.stores) ? listed.stores.filter((id): id is string => typeof id === "string") : [];
  }
  const maxBatches = Math.min(Math.max(options.maxBatches ?? 4, 1), 20);
  for (const storeId of stores) {
    summary.stores += 1;
    let remaining = 0;
    for (let batch = 0; batch < maxBatches; batch += 1) {
      const result = await recoverStore(deps, storeId, { limit: options.limit, includeHeld: options.includeHeld, ignoreSchedule: options.ignoreSchedule });
      if (result.state !== "recovered") break;
      summary.batches += 1;
      summary.examined += result.examined;
      summary.finished += result.finished;
      summary.reconciled += result.reconciled;
      remaining = result.remaining;
      // No progress, or nothing due any more: the rest waits for its scheduled attempt.
      if (result.examined === 0 || (result.finished === 0 && result.reconciled === 0) || remaining === 0) break;
      // Held events and events examined regardless of schedule are examined once per run.
      if (options.includeHeld || options.ignoreSchedule) break;
    }
    summary.remaining += remaining;
  }
  return summary;
}

export async function handleAsaasFinancialWebhook(req: Request, deps: FinancialWebhookDeps): Promise<Result> {
  if (req.method !== "POST") return response(405, { received: false, error: "method_not_allowed" });
  const token = req.headers.get("asaas-access-token") ?? "";
  if (token.length < 32 || token.length > 255) return unauthorized();
  const tokenHash = await hashWebhookAuthToken(token);
  const account = await deps.findAccountByTokenHash(tokenHash).catch(() => null);
  // Constant-time comparison against the hash persisted for the subaccount.
  if (!account || !(await verifyWebhookAuthToken(token, account.webhookTokenHash))) return unauthorized();

  const text = await req.text();
  if (text.length > 65_536) return response(400, { received: false, error: "invalid_event" });
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    return response(400, { received: false, error: "invalid_event" });
  }
  const event = await parseFinancialWebhook(raw);
  if (!event) return response(400, { received: false, error: "invalid_event" });

  // Store, environment and subaccount come from the authenticated account, never from the event body.
  const recorded = await deps.record({ storeId: account.storeId, webhookTokenHash: tokenHash, event }).catch(() => null);
  // Without durable storage the provider must not be told the event was received.
  if (!recorded) return unavailable();
  const eventRowId = typeof recorded.eventRowId === "string" ? recorded.eventRowId : null;
  switch (recorded.state) {
    case "unauthorized": return unauthorized();
    case "invalid_event": return response(400, { received: false, error: "invalid_event" });
    case "held": return response(200, { received: true, held: true });
    case "identity_conflict": return response(200, { received: true, conflict: true });
    case "duplicate":
      if (recorded.status === "processed" || recorded.status === "ignored") return response(200, { received: true, duplicate: true });
      if (recorded.status === "held") return response(200, { received: true, duplicate: true, held: true });
      break;
    case "recorded": break;
    default: return unavailable();
  }
  if (!eventRowId) return unavailable();

  // From here on the event is stored: processing failures leave it recoverable and still answer success.
  const processed = await deps.process(account.storeId, eventRowId).catch(() => null);
  if (!processed) return response(200, { received: true, deferred: true });
  if (processed.state === "reconciliation_required") {
    if (!event.paymentId) return response(200, { received: true, deferred: true });
    const state = await reconcileAsaasCharge(deps, account.storeId, event.paymentId).catch(() => "unavailable");
    if (state !== "reconciled") return response(200, { received: true, deferred: true });
    // Events received while the official state was being read stay pending: one bounded batch picks them up.
    await recoverStore(deps, account.storeId).catch(() => null);
    return response(200, { received: true, reconciled: true });
  }
  if (processed.state === "processed" && processed.changed === true) {
    // Earlier events that waited for this one (for example a refund received before the payment).
    await recoverStore(deps, account.storeId).catch(() => null);
  }
  switch (processed.state) {
    case "processed": return response(200, { received: true, processed: true });
    case "ignored": return response(200, { received: true, ignored: true });
    case "final": return response(200, { received: true, duplicate: true });
    case "held": return response(200, { received: true, held: true });
    default: return response(200, { received: true, deferred: true });
  }
}

/**
 * Single entry for both kinds of events. A charge event (PAYMENT_*) is never handed to the account handler:
 * while the financial path is unavailable it is refused with 503, so the provider keeps it and delivers it again.
 * Every other request follows the existing account handler unchanged.
 */
export async function routeAsaasWebhook(
  req: Request,
  deps: { account: AsaasWebhookDeps; financial: FinancialWebhookDeps | null },
): Promise<Result> {
  if (req.method !== "POST") return handleAsaasWebhook(req, deps.account);
  let eventType: unknown = null;
  try {
    const text = await req.clone().text();
    if (text.length <= 65_536) eventType = (JSON.parse(text) as Record<string, unknown> | null)?.event;
  } catch {
    eventType = null;
  }
  // Anything that names itself a payment event, even malformed, stays out of the account path.
  if (typeof eventType !== "string" || !eventType.startsWith("PAYMENT_")) return handleAsaasWebhook(req, deps.account);
  if (!deps.financial) return response(503, { received: false, error: "financial_processing_unavailable" });
  if (!isFinancialEventType(eventType)) return response(400, { received: false, error: "invalid_event" });
  return handleAsaasFinancialWebhook(req, deps.financial);
}
