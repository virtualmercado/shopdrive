// Asaas Phase 6.3: orchestration of the first boleto issue. Every dependency is server-owned and injected.
// Proposal. Destination when authorized: supabase/functions/asaas-manage-charge/operations.ts
// One POST per charge, ever: after the send claim nothing in this file can reach POST again for that charge.
import { CHARGE_PAYER, CHARGE_STORE, describeBankSlip, describePaymentList, isDate, isMoney, isPaymentId, isUuid, readBankSlip, readPaymentList, normalizeProviderPayment,
  serializeChargePayload, type ProviderPayment } from "./charge.ts";

/** Opens the issue path. While false every action answers ASAAS_PHASE_63_NOT_AUTHORIZED and nothing is called. */
export const CHARGE_EXTERNAL_EXECUTION_ENABLED: boolean = false;
/**
 * Reconciliation-only window, valid only while the switch above is false: the single charge named here may be
 * read, diagnosed and reconciled (GET only) by the controlled Master. Nothing can be created or sent.
 * Null closes it. Opened twice on 18/12/2026 for charge a598ee35-8502-4e5c-bbf8-3de97cc09072 (diagnosis, then linking) and closed both times.
 */
export const CHARGE_RECONCILIATION_ONLY: string | null = null;
/**
 * Sandbox payment-simulation window, valid only while the issue switch is false: the controlled Master may read the
 * single charge named here and ask the provider, once, to simulate the confirmation of its payment
 * (POST /sandbox/payment/{id}/confirm, which exists only in Sandbox). No RPC runs and nothing else can be sent.
 * Null closes it. Opened once on 19/12/2026 for charge a598ee35-8502-4e5c-bbf8-3de97cc09072 (one simulated confirmation, answered RECEIVED) and closed.
 */
export const CHARGE_SANDBOX_CONFIRMATION_ONLY: string | null = null;
/** The only provider payment whose confirmation may be simulated, and the only non-GET path of that window. */
export const CHARGE_SANDBOX_CONFIRMATION_PAYMENT = "pay_0_w36p161wtnsec9";
export const CHARGE_SANDBOX_CONFIRMATION_PATH = `/sandbox/payment/${CHARGE_SANDBOX_CONFIRMATION_PAYMENT}/confirm`;
export const CHARGE_SANDBOX_CONFIRMATION_BODY = "{}";
const CONFIRMATION_ACTIONS: readonly string[] = ["status", "diagnose", "simulate_confirm"];
const RECONCILIATION_ACTIONS: readonly string[] = ["status", "diagnose", "reconcile"];
const RECONCILIATION_RPCS: readonly string[] = ["record_asaas_charge_unknown", "complete_asaas_charge_send", "record_asaas_charge_bank_slip",
  "recover_asaas_financial_webhook_events"];
/** The only Master allowed to operate the first issue (same controlled Master of the payer phase). */
export const CHARGE_CONTROLLED_MASTER = "e599e99d-9156-4b8e-a5af-00b19ceec4c1";
/** First issue: at most this many charges of the store may ever have started a send through this function. */
export const CHARGE_MAX_SENT = 1;
/** The Master authorization window asked by this function (the database allows at most 15 minutes). */
export const CHARGE_AUTHORIZATION_MAX_MS = 10 * 60_000;

export interface ChargeRow {
  id: string; accountId: string; orderId: string; reference: string; token: string | null;
  state: string; status: string; providerStatus: string | null; sent: boolean; leaseExpiresAt: string | null;
  value: string; dueDate: string; billingType: string; paymentId: string | null; payerProviderId: string | null;
  invoiceUrl: string | null; bankSlipUrl: string | null; identificationField: string | null; barCode: string | null;
  lastErrorCode: string | null;
}
export interface TransportFailure { code: string; httpStatus: number | null }
export interface ChargeOperationDeps {
  enabled: () => boolean;
  /** Charge id while only its reconciliation is open; null or absent when the whole issue path is open. */
  reconcileOnly?: () => string | null;
  /** Charge id while only the Sandbox payment simulation is open; null or absent otherwise. */
  confirmOnly?: () => string | null;
  /** Validates Master, store, Sandbox and approved subaccount in the database; returns the subaccount row id. */
  scope: (actor: string) => Promise<string>;
  row: (chargeId: string) => Promise<ChargeRow | null>;
  /** Charges of the store whose send has started. */
  sentCount: () => Promise<number>;
  preflightAuthorized: (actor: string, row: ChargeRow, authorizationId: string, hash: string) => Promise<boolean>;
  /** asUser: runs with the caller's own session (auth.uid()), for the Master authorization. */
  rpc: (name: string, args: Record<string, unknown>, asUser?: boolean) => Promise<Record<string, unknown>>;
  /** One request, no retry. Throws a TransportFailure-shaped error. */
  transport: (method: "GET" | "POST", path: string, serializedBody?: string) => Promise<Record<string, unknown>>;
  now?: () => number;
}

const failure = (caught: unknown): TransportFailure => {
  const raw = caught as Partial<TransportFailure> | null;
  return { code: typeof raw?.code === "string" ? raw.code : "ASAAS_NETWORK_ERROR", httpStatus: typeof raw?.httpStatus === "number" ? raw.httpStatus : null };
};

export function createChargeOperations(deps: ChargeOperationDeps) {
  const now = () => (deps.now ? deps.now() : Date.now());
  const gate = () => { if (!deps.enabled()) throw new Error("ASAAS_CHARGE_PHASE_NOT_AUTHORIZED"); };
  const only = () => (deps.reconcileOnly ? deps.reconcileOnly() : null);
  const confirming = () => (deps.confirmOnly ? deps.confirmOnly() : null);
  const closed = () => new Error("ASAAS_CHARGE_PHASE_NOT_AUTHORIZED");
  const call = async (name: string, args: Record<string, unknown>, asUser = false) => {
    gate();
    if (confirming() !== null) throw closed();
    if (only() !== null && (asUser || !RECONCILIATION_RPCS.includes(name))) throw closed();
    return await deps.rpc(name, args, asUser);
  };
  const transport = async (actor: string, account: string, method: "GET" | "POST", path: string, body?: string) => {
    gate();
    if (confirming() !== null) {
      if (method !== "GET" && (path !== CHARGE_SANDBOX_CONFIRMATION_PATH || body !== CHARGE_SANDBOX_CONFIRMATION_BODY)) throw closed();
    } else if (path === CHARGE_SANDBOX_CONFIRMATION_PATH || (only() !== null && method !== "GET")) throw closed();
    if (await deps.scope(actor) !== account) throw new Error("ASAAS_CHARGE_SCOPE_BLOCKED");
    gate();
    return await deps.transport(method, path, body);
  };
  const view = (row: ChargeRow) => ({
    chargeId: row.id, reservationState: row.state, status: row.status, providerStatus: row.providerStatus, value: row.value, dueDate: row.dueDate,
    sendStarted: row.sent, leaseExpired: row.leaseExpiresAt !== null && Date.parse(row.leaseExpiresAt) <= now(), lastErrorCode: row.lastErrorCode,
    paymentId: row.paymentId, invoiceUrl: row.invoiceUrl, bankSlipUrl: row.bankSlipUrl, identificationField: row.identificationField, barCode: row.barCode,
  });

  return async (actor: string, input: Record<string, unknown>): Promise<Record<string, unknown>> => {
    gate();
    if (input.environment !== "sandbox" || input.storeId !== CHARGE_STORE || !isUuid(actor)) throw new Error("ASAAS_CHARGE_SCOPE_BLOCKED");
    if (actor !== CHARGE_CONTROLLED_MASTER) throw new Error("ASAAS_CHARGE_CONTROLLED_SCOPE_BLOCKED");
    const simulation = confirming();
    if (simulation !== null ? (!CONFIRMATION_ACTIONS.includes(String(input.action)) || input.chargeId !== simulation)
      : input.action === "simulate_confirm") throw closed();
    const restricted = only();
    if (simulation === null && restricted !== null && (!RECONCILIATION_ACTIONS.includes(String(input.action)) || input.chargeId !== restricted)) throw closed();
    if (input.payloadHash !== undefined || input.payload_hash !== undefined) throw new Error("ASAAS_CHARGE_CLIENT_HASH_BLOCKED");
    const account = await deps.scope(actor);
    const base = { p_actor: actor, p_store_id: CHARGE_STORE, p_environment: "sandbox", p_account_id: account };

    if (input.action === "prepare_order") {
      if (!isMoney(input.value)) throw new Error("ASAAS_CHARGE_INVALID_VALUE");
      const result = await call("prepare_asaas_homologation_order", { ...base, p_customer_id: CHARGE_PAYER, p_total: input.value });
      return { state: result.state, ...(result.orderId ? { orderId: result.orderId } : {}), ...(result.value ? { value: result.value } : {}) };
    }
    if (input.action === "reserve") {
      if (!isUuid(input.orderId) || !isDate(input.dueDate)) throw new Error("ASAAS_CHARGE_INVALID_INPUT");
      const result = await call("reserve_asaas_charge", { ...base, p_customer_id: CHARGE_PAYER, p_order_id: input.orderId, p_due_date: input.dueDate });
      // The attempt token never leaves the server.
      return { state: result.state, ...(result.chargeId ? { chargeId: result.chargeId, value: result.value, dueDate: result.dueDate } : {}) };
    }

    if (!isUuid(input.chargeId)) throw new Error("ASAAS_CHARGE_INVALID_ID");
    const row = await deps.row(input.chargeId);
    if (!row || row.accountId !== account) throw new Error("ASAAS_CHARGE_SCOPE_BLOCKED");
    if (input.action === "status") return { state: "found", ...view(row) };
    if (row.billingType !== "BOLETO") return { state: "unsupported_billing_type", chargeId: row.id };
    if (input.action === "diagnose") {
      // Read only: nothing is written and the charge is left exactly as it was.
      if (!row.sent) return { state: "send_not_claimed", chargeId: row.id };
      const read = async (path: string) => {
        try { return { body: await transport(actor, account, "GET", path), failed: null }; }
        catch (caught) { return { body: null, failed: failure(caught) }; }
      };
      const list = await read(`/payments?externalReference=${encodeURIComponent(row.reference)}&limit=100&offset=0`);
      const slip = row.state === "linked" && row.paymentId ? await read(`/payments/${row.paymentId}/identificationField`) : null;
      return { state: "diagnosed", chargeId: row.id, reservationState: row.state,
        list: list.failed ? { unavailable: list.failed } : describePaymentList(list.body, row.reference, row.payerProviderId),
        bankSlip: slip === null ? null : slip.failed ? { unavailable: slip.failed } : describeBankSlip(slip.body) };
    }
    if (input.action === "simulate_confirm") {
      // Sandbox only. Nothing is written here: the charge changes only through the authentic webhook and its official read.
      if (simulation !== row.id || row.state !== "linked" || row.paymentId !== CHARGE_SANDBOX_CONFIRMATION_PAYMENT
        || row.status !== "pending" || row.providerStatus !== "PENDING") return { state: "confirmation_not_applicable", chargeId: row.id };
      let before: Record<string, unknown>;
      try { before = await transport(actor, account, "GET", `/payments/${row.paymentId}`); }
      catch { return { state: "preflight_unavailable", chargeId: row.id }; }
      const official = normalizeProviderPayment(before);
      // One simulation, ever: only a payment the provider still shows as pending is confirmed.
      if (!official || official.id !== row.paymentId || official.externalReference !== row.reference || official.billingType !== "BOLETO"
        || official.deleted || official.status !== "PENDING" || official.value !== row.value) {
        return { state: "confirmation_not_applicable", chargeId: row.id, providerStatus: official?.status ?? null };
      }
      let response: Record<string, unknown>;
      try { response = await transport(actor, account, "POST", CHARGE_SANDBOX_CONFIRMATION_PATH, CHARGE_SANDBOX_CONFIRMATION_BODY); }
      catch (caught) {
        const failed = failure(caught);
        // Only a validation refusal proves that nothing changed. Anything else is inconclusive and is never sent again.
        return { state: failed.code === "ASAAS_VALIDATION_ERROR" && failed.httpStatus === 400 ? "provider_rejected" : "confirmation_unknown",
          chargeId: row.id, failure: failed };
      }
      const after = normalizeProviderPayment(response);
      const same = after !== null && after.id === row.paymentId && after.externalReference === row.reference;
      return { state: "confirmation_sent", chargeId: row.id, paymentId: row.paymentId, answerRecognized: same,
        providerStatus: same ? after.status : null, value: same ? after.value : null };
    }
    const identity = { ...base, p_charge_id: row.id, p_attempt_token: row.token, p_external_reference: row.reference };

    const recoverEvents = async () => {
      try {
        const result = await call("recover_asaas_financial_webhook_events", { p_store_id: CHARGE_STORE, p_limit: 25, p_include_held: false, p_ignore_schedule: true });
        const reconcile = Array.isArray(result.reconcile) ? result.reconcile.length : 0;
        return { eventsExamined: result.examined ?? 0, reconciliationPending: reconcile > 0 };
      } catch { return { eventsExamined: null, reconciliationPending: true }; }
    };
    /** Line and bar code of a linked charge. A failure here never changes the charge: it is asked again by "reconcile". */
    const storeBankSlip = async (paymentId: string, links?: ProviderPayment | null) => {
      let slip = { identificationField: null as string | null, barCode: null as string | null };
      try { slip = readBankSlip(await transport(actor, account, "GET", `/payments/${paymentId}/identificationField`)); } catch { /* asked again later */ }
      try {
        const result = await call("record_asaas_charge_bank_slip", { ...base, p_charge_id: row.id, p_payment_id: paymentId,
          p_identification_field: slip.identificationField, p_bar_code: slip.barCode,
          p_invoice_url: links?.invoiceUrl ?? null, p_bank_slip_url: links?.bankSlipUrl ?? null });
        return result.state === "stored" && result.hasIdentificationField === true ? "stored" : "pending";
      } catch { return "pending"; }
    };
    const unknown = async () => {
      await call("record_asaas_charge_unknown", { ...base, p_charge_id: row.id, p_attempt_token: row.token });
      return { state: "reconciliation_required", chargeId: row.id };
    };
    const conclude = async (count: number | null, payment: ProviderPayment | null) => {
      const result = await call("complete_asaas_charge_send", { ...identity, p_match_count: count, p_payment: count === 1 ? payment : null });
      if (result.state !== "linked" || !isPaymentId(result.paymentId)) return { state: result.state, chargeId: row.id };
      const bankSlip = await storeBankSlip(result.paymentId, payment);
      const events = await recoverEvents();
      return { state: "linked", chargeId: row.id, paymentId: result.paymentId, bankSlip, ...events,
        reconciliationPending: events.reconciliationPending || result.reconcile === true };
    };
    /** Official evidence for a send that already started. Never sends. */
    const reconcileSent = async () => {
      let list: Record<string, unknown>;
      try { list = await transport(actor, account, "GET", `/payments?externalReference=${encodeURIComponent(row.reference)}&limit=100&offset=0`); }
      catch { await unknown(); return { state: "reconciliation_unavailable", chargeId: row.id }; }
      const evidence = readPaymentList(list, row.reference);
      return await conclude(evidence.count, evidence.payment);
    };

    if (input.action === "recover") {
      if (!isUuid(row.token)) return { state: "recovery_blocked", chargeId: row.id };
      const result = await call("recover_asaas_charge_reservation", { ...base, p_charge_id: row.id, p_attempt_token: row.token });
      return { state: result.state, chargeId: row.id };
    }
    if (input.action === "reconcile") {
      if (row.state === "blocked") return { state: "administrative_review_required", chargeId: row.id, lastErrorCode: row.lastErrorCode };
      if (row.state === "linked" && row.paymentId) {
        const bankSlip = row.identificationField ? "stored" : await storeBankSlip(row.paymentId);
        return { state: "existing", chargeId: row.id, bankSlip, ...(await recoverEvents()) };
      }
      if (!row.sent || !["sending", "unknown"].includes(row.state)) return { state: "send_not_claimed", chargeId: row.id };
      return await reconcileSent();
    }

    if (row.state === "linked") return { state: "existing", chargeId: row.id };
    if (row.state === "blocked") return { state: "administrative_review_required", chargeId: row.id, lastErrorCode: row.lastErrorCode };
    // A started send is only ever reconciled.
    if (row.sent || row.state !== "reserved") return input.action === "create" ? await reconcileSent() : { state: "reconciliation_required", chargeId: row.id };
    if (!isUuid(row.token) || !row.payerProviderId) return { state: "payer_not_eligible", chargeId: row.id };
    if (!row.leaseExpiresAt || Date.parse(row.leaseExpiresAt) <= now()) return { state: "recovery_required", chargeId: row.id };
    const bytes = await serializeChargePayload({ customer: row.payerProviderId, value: row.value, dueDate: row.dueDate, externalReference: row.reference });

    if (input.action === "authorize") {
      const expires = typeof input.expiresAt === "string" ? Date.parse(input.expiresAt) : NaN;
      if (!Number.isFinite(expires) || expires <= now() || expires > now() + CHARGE_AUTHORIZATION_MAX_MS) throw new Error("ASAAS_CHARGE_INVALID_AUTHORIZATION");
      const result = await call("admin_authorize_asaas_charge_send", { p_store_id: CHARGE_STORE, p_environment: "sandbox", p_account_id: account,
        p_charge_id: row.id, p_actor_id: actor, p_external_reference: row.reference, p_attempt_token: row.token,
        p_payload_hash: bytes.hash, p_expires_at: new Date(expires).toISOString() }, true);
      return { state: "authorized", chargeId: row.id, authorizationId: result.authorizationId, value: result.value, dueDate: result.dueDate, expiresAt: result.expiresAt };
    }
    if (input.action !== "create") throw new Error("ASAAS_CHARGE_INVALID_ACTION");

    if (await deps.sentCount() >= CHARGE_MAX_SENT) return { state: "first_issue_limit_reached", chargeId: row.id };
    if (!isUuid(input.authorizationId) || !await deps.preflightAuthorized(actor, row, input.authorizationId, bytes.hash))
      return { state: "send_not_authorized", chargeId: row.id };
    // Before any send: the provider must show, completely, that no payment carries this reference.
    let before: Record<string, unknown>;
    try { before = await transport(actor, account, "GET", `/payments?externalReference=${encodeURIComponent(row.reference)}&limit=100&offset=0`); }
    catch { return { state: "preflight_unavailable", chargeId: row.id }; }
    const preflight = readPaymentList(before, row.reference);
    if (preflight.count === null) return { state: "preflight_incomplete", chargeId: row.id };
    if (preflight.count > 0) return { state: "administrative_review_required", chargeId: row.id };

    const claim = await call("claim_asaas_charge_send", { ...identity, p_authorization_id: input.authorizationId, p_payload_hash: bytes.hash });
    if (claim.state !== "claimed") return { state: claim.state, chargeId: row.id };
    if (claim.chargeId !== row.id || claim.attemptToken !== row.token || claim.externalReference !== row.reference
      || claim.asaasCustomerId !== row.payerProviderId || claim.value !== row.value || claim.dueDate !== row.dueDate) return await unknown();

    let response: Record<string, unknown>;
    try { response = await transport(actor, account, "POST", "/payments", bytes.serialized); }
    catch (caught) {
      const failed = failure(caught);
      // Only a validation refusal (HTTP 400) proves that nothing was created. Everything else is inconclusive.
      if (failed.code === "ASAAS_VALIDATION_ERROR" && failed.httpStatus === 400) {
        try {
          const result = await call("record_asaas_charge_rejected", { ...base, p_charge_id: row.id, p_attempt_token: row.token, p_http_status: 400 });
          if (result.state === "provider_rejected") return { state: "provider_rejected", chargeId: row.id };
        } catch { /* falls through to unknown */ }
      }
      return await unknown();
    }
    const payment = normalizeProviderPayment(response);
    if (!payment) return await unknown();
    try { return await conclude(1, payment); }
    catch { return await unknown(); }
  };
}
