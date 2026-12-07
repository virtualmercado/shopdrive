// Asaas charge webhooks: authenticate, persist durably, then process. Not wired to the deployed entrypoint yet.
import { hashWebhookAuthToken, verifyWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import { type FinancialEvent, isFinancialEventType, parseFinancialWebhook, sanitizePayment } from "./financialEvents.ts";
import { type AsaasWebhookDeps, handleAsaasWebhook } from "./webhook.ts";

export interface FinancialWebhookAccount {
  storeId: string;
  webhookTokenHash: string;
}

type Outcome = Record<string, unknown> | null;

export interface FinancialWebhookDeps {
  findAccountByTokenHash: (hash: string) => Promise<FinancialWebhookAccount | null>;
  /** Durable, idempotent storage of the authenticated event. */
  record: (input: { storeId: string; webhookTokenHash: string; event: FinancialEvent }) => Promise<Outcome>;
  process: (storeId: string, eventRowId: string) => Promise<Outcome>;
  recover: (storeId: string) => Promise<Outcome>;
  /** Official payment state read with the subaccount credential. Simulated responses only in Phase 6.2. */
  fetchOfficialPayment?: (storeId: string, paymentId: string) => Promise<unknown>;
  applySnapshot: (storeId: string, paymentId: string, snapshot: Record<string, unknown>) => Promise<Outcome>;
}

type Result = { status: number; body: Record<string, unknown> };
const response = (status: number, body: Record<string, unknown>): Result => ({ status, body });
const unauthorized = () => response(401, { received: false, error: "invalid_token" });
const unavailable = () => response(503, { received: false, error: "processing_unavailable" });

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
    const paymentId = event.paymentId;
    if (!deps.fetchOfficialPayment || !paymentId) return response(200, { received: true, deferred: true });
    const official = sanitizePayment(await deps.fetchOfficialPayment(account.storeId, paymentId).catch(() => null));
    if (!official || official.id !== paymentId) return response(200, { received: true, deferred: true });
    const reconciled = await deps.applySnapshot(account.storeId, paymentId, official).catch(() => null);
    return reconciled?.state === "reconciled"
      ? response(200, { received: true, reconciled: true })
      : response(200, { received: true, deferred: true });
  }
  if (processed.state === "processed" && processed.changed === true) {
    // Earlier events that waited for this one (for example a refund received before the confirmation).
    await deps.recover(account.storeId).catch(() => null);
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
 * Single entry for both kinds of events. Charge events go to the financial handler only when it is provided;
 * everything else, and every event while it is absent, follows the existing account handler unchanged.
 */
export async function routeAsaasWebhook(
  req: Request,
  deps: { account: AsaasWebhookDeps; financial: FinancialWebhookDeps | null },
): Promise<Result> {
  if (!deps.financial || req.method !== "POST") return handleAsaasWebhook(req, deps.account);
  let eventType: unknown = null;
  try {
    const text = await req.clone().text();
    if (text.length <= 65_536) eventType = (JSON.parse(text) as Record<string, unknown> | null)?.event;
  } catch {
    eventType = null;
  }
  return isFinancialEventType(eventType)
    ? handleAsaasFinancialWebhook(req, deps.financial)
    : handleAsaasWebhook(req, deps.account);
}
