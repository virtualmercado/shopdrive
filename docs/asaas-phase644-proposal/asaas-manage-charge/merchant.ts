// Asaas Phase 6.4.3: boleto issue by the store owner, from the order detail of the merchant panel.
// Proposal. Destination when authorized: supabase/functions/asaas-manage-charge/merchant.ts
// Reuses the homologated database functions and provider rules. One POST per charge, ever: a started send is only
// reconciled by GET. Amount, payer, reference and hash come from the database, never from the request.
import { validCnpj, validCpf } from "../_shared/asaasSubaccount.ts";
import { isDate, isMoney, isPaymentId, isUuid, normalizeProviderPayment, readBankSlip, readPaymentList, type ProviderPayment } from "./charge.ts";

/** Opens the merchant issue path. While false every merchant action answers 403 and nothing is read, written or called. */
export const MERCHANT_CHARGE_EXECUTION_ENABLED: boolean = false;
/** Window of the owner's own confirmation (the database allows at most 15 minutes). */
export const MERCHANT_AUTHORIZATION_MS = 5 * 60_000;
const CUSTOMER_REFERENCE = /^sd_customer_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const CHARGE_REFERENCE = /^sd_charge_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const PROVIDER_CUSTOMER = /^cus_[A-Za-z0-9]+$/;

export interface MerchantOrder { id: string; number: string | null; customerId: string | null; customerName: string; profileDocument: string | null }
export interface MerchantPayer { id: string; document: string; reference: string; token: string | null; state: string; sent: boolean;
  leaseExpiresAt: string | null; providerId: string | null; profileId: string | null }
export interface MerchantCharge { id: string; payerId: string; reference: string; token: string | null; state: string; status: string; sent: boolean;
  leaseExpiresAt: string | null; value: string; dueDate: string; paymentId: string | null; identificationField: string | null; lastErrorCode: string | null }
export interface MerchantDeps {
  enabled: () => boolean;
  /** Row id of the store's own approved Sandbox subaccount, or null. */
  accountId: (store: string) => Promise<string | null>;
  /** The order only when it belongs to this store. */
  order: (store: string, orderId: string) => Promise<MerchantOrder | null>;
  charge: (store: string, orderId: string) => Promise<MerchantCharge | null>;
  payer: (store: string, by: { id?: string; profileId?: string; document?: string; orderId?: string }) => Promise<MerchantPayer | null>;
  rpc: (name: string, args: Record<string, unknown>) => Promise<Record<string, unknown>>;
  /** One request, no retry, with the store's own subaccount key. Throws { code, httpStatus }. */
  transport: (store: string, method: "GET" | "POST", path: string, serializedBody?: string) => Promise<Record<string, unknown>>;
  now?: () => number;
}

const sha256 = async (text: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text))),
  (byte) => byte.toString(16).padStart(2, "0")).join("");
const digits = (value: unknown) => typeof value === "string" && /^[\d\s./-]+$/.test(value) ? value.replace(/\D/g, "") : "";
const cleanName = (value: unknown) => typeof value === "string" && value.trim().length > 0 && value.trim().length <= 160
  && !/[\u0000-\u001f\u007f]/.test(value) ? value.trim() : "";

/** The exact bytes of POST /v3/customers (same shape and key order as the homologated payer serialization) and their hash. */
export async function serializePayerPayload(name: string, document: string, reference: string) {
  if (!cleanName(name) || !(validCpf(document) || validCnpj(document)) || !CUSTOMER_REFERENCE.test(reference)) throw new Error("ASAAS_MERCHANT_INVALID_PAYER");
  const serialized = JSON.stringify({ cpfCnpj: document, externalReference: reference, name: cleanName(name), notificationDisabled: true });
  return Object.freeze({ serialized, hash: await sha256(serialized) });
}
/** The exact bytes of POST /v3/payments for a commercial order and their hash. */
export async function serializeMerchantChargePayload(terms: { customer: string; value: string; dueDate: string; externalReference: string; orderNumber: string | null }) {
  if (!PROVIDER_CUSTOMER.test(terms.customer) || !CHARGE_REFERENCE.test(terms.externalReference) || !isMoney(terms.value) || !isDate(terms.dueDate)
    || Number(terms.value) < 5) throw new Error("ASAAS_MERCHANT_INVALID_TERMS");
  const label = (terms.orderNumber ?? "").replace(/[^A-Za-z0-9#-]/g, "").slice(0, 30);
  const serialized = JSON.stringify({ billingType: "BOLETO", customer: terms.customer, description: label ? `Pedido ${label}` : "Pedido",
    dueDate: terms.dueDate, externalReference: terms.externalReference, value: Number(terms.value) });
  return Object.freeze({ serialized, hash: await sha256(serialized) });
}

type Out = Record<string, unknown>;
const failure = (caught: unknown) => {
  const raw = caught as { code?: unknown; httpStatus?: unknown } | null;
  return { code: typeof raw?.code === "string" ? raw.code : "ASAAS_NETWORK_ERROR", httpStatus: typeof raw?.httpStatus === "number" ? raw.httpStatus : null };
};

export function createMerchantOperations(deps: MerchantDeps) {
  const now = () => (deps.now ? deps.now() : Date.now());
  const gate = () => { if (!deps.enabled()) throw new Error("ASAAS_MERCHANT_ISSUE_NOT_ENABLED"); };
  const live = (lease: string | null) => lease !== null && Date.parse(lease) > now();

  return async (store: string, input: Out): Promise<Out> => {
    gate();
    if (!isUuid(store) || !isUuid(input.orderId)) throw new Error("ASAAS_MERCHANT_INVALID_INPUT");
    const account = await deps.accountId(store);
    const order = account ? await deps.order(store, input.orderId) : null;
    // Unknown order, another store's order and a store without approved subaccount answer the same.
    if (!account || !order) return { state: "not_available" };
    const base = { p_actor: store, p_store_id: store, p_environment: "sandbox", p_account_id: account };
    const call = async (name: string, args: Out) => { gate(); return await deps.rpc(name, args); };
    const http = async (method: "GET" | "POST", path: string, body?: string) => { gate(); return await deps.transport(store, method, path, body); };

    const storeBankSlip = async (charge: MerchantCharge, paymentId: string, links?: ProviderPayment | null) => {
      let slip = { identificationField: null as string | null, barCode: null as string | null };
      try { slip = readBankSlip(await http("GET", `/payments/${paymentId}/identificationField`)); } catch { /* asked again by "reconcile" */ }
      try {
        await call("record_asaas_charge_bank_slip", { ...base, p_charge_id: charge.id, p_payment_id: paymentId, p_identification_field: slip.identificationField,
          p_bar_code: slip.barCode, p_invoice_url: links?.invoiceUrl ?? null, p_bank_slip_url: links?.bankSlipUrl ?? null });
      } catch { /* asked again by "reconcile" */ }
    };
    const unknown = async (charge: MerchantCharge) => {
      await call("record_asaas_charge_unknown", { ...base, p_charge_id: charge.id, p_attempt_token: charge.token });
      return { state: "verification_required" };
    };
    const conclude = async (charge: MerchantCharge, count: number | null, payment: ProviderPayment | null) => {
      const result = await call("complete_asaas_charge_send", { ...base, p_charge_id: charge.id, p_attempt_token: charge.token,
        p_external_reference: charge.reference, p_match_count: count, p_payment: count === 1 ? payment : null });
      if (result.state !== "linked" || !isPaymentId(result.paymentId)) {
        return { state: result.state === "administrative_review_required" ? "review_required" : "verification_required" };
      }
      await storeBankSlip(charge, result.paymentId, payment);
      return { state: "issued" };
    };
    /** Official evidence for a send that already started. Never sends. */
    const reconcileSent = async (charge: MerchantCharge) => {
      let list: Out;
      try { list = await http("GET", `/payments?externalReference=${encodeURIComponent(charge.reference)}&limit=100&offset=0`); }
      catch { await unknown(charge); return { state: "verification_unavailable" }; }
      const evidence = readPaymentList(list, charge.reference);
      return await conclude(charge, evidence.count, evidence.payment);
    };
    const existing = async (charge: MerchantCharge): Promise<Out | null> => {
      if (charge.state === "linked") {
        if (!charge.identificationField && charge.paymentId) await storeBankSlip(charge, charge.paymentId);
        return { state: "existing" };
      }
      if (charge.state === "blocked") return { state: charge.lastErrorCode === "PROVIDER_REJECTED" ? "rejected" : "review_required" };
      if (charge.sent || charge.state !== "reserved") return await reconcileSent(charge);
      return null;
    };

    let charge = await deps.charge(store, order.id);
    if (input.action === "reconcile") {
      if (!charge) return { state: "no_charge" };
      return (await existing(charge)) ?? { state: "issuing" };
    }
    if (input.action !== "issue") throw new Error("ASAAS_MERCHANT_INVALID_ACTION");
    if (charge) {
      const done = await existing(charge);
      if (done) return done;
    }

    // ---- Payer: the buyer registered once per store in the existing payer registry. ----
    const ensurePayer = async (): Promise<MerchantPayer | Out> => {
      let payer = charge ? await deps.payer(store, { id: charge.payerId })
        : order.customerId ? await deps.payer(store, { profileId: order.customerId }) : await deps.payer(store, { orderId: order.id });
      if (payer?.state === "linked" && payer.providerId) return payer;
      const raw = input.buyer && typeof input.buyer === "object" && !Array.isArray(input.buyer) ? input.buyer as Out : {};
      const document = payer?.document ?? order.profileDocument ?? digits(raw.cpfCnpj);
      const name = cleanName(raw.name) || cleanName(order.customerName);
      if (!(validCpf(document) || validCnpj(document)) || !name) return { state: "buyer_document_required" };
      if (!payer) {
        const reserved = await call("reserve_asaas_customer", { ...base, p_document: document, p_name: name, p_customer_profile_id: order.customerId, p_email: null, p_phone: null });
        if (!isUuid(reserved.customerId) || !["reserved", "existing", "reservation_exists", "reconciliation_required"].includes(String(reserved.state))) return { state: "payer_review_required" };
        payer = await deps.payer(store, { id: reserved.customerId });
      }
      if (!payer || payer.document !== document) return { state: "payer_review_required" };
      // A payer registered for another customer profile is never reused for this order.
      if ((order.customerId ?? null) !== payer.profileId) return { state: "payer_review_required" };
      if (payer.state === "linked" && payer.providerId) return payer;
      if (payer.state === "blocked" || !isUuid(payer.token)) return { state: "payer_review_required" };
      const identity = { ...base, p_customer_id: payer.id, p_attempt_token: payer.token, p_external_reference: payer.reference, p_document: payer.document };
      const complete = async (count: number | null, provider: string | null) => {
        const result = await call("complete_asaas_customer_reservation", { ...identity, p_match_count: count, p_provider_id: provider });
        const again = ["linked", "existing"].includes(String(result.state)) ? await deps.payer(store, { id: payer!.id }) : null;
        return again?.state === "linked" && again.providerId ? again : { state: "payer_review_required" };
      };
      const lookup = async () => {
        const list = await http("GET", `/customers?cpfCnpj=${encodeURIComponent(payer!.document)}&limit=100&offset=0`);
        const data = Array.isArray(list.data) ? list.data as Out[] : [];
        const full = Array.isArray(list.data) && list.hasMore === false && list.totalCount === data.length && list.offset === 0;
        const match = full && data.length === 1 && data[0]?.externalReference === payer!.reference && digits(data[0]?.cpfCnpj) === payer!.document
          && typeof data[0]?.id === "string" && PROVIDER_CUSTOMER.test(data[0].id as string) ? data[0].id as string : null;
        return { full, count: data.length, match };
      };
      if (payer.sent || ["sending", "unknown"].includes(payer.state)) {
        let seen;
        try { seen = await lookup(); } catch { return { state: "verification_unavailable" }; }
        if (seen.match) return await complete(1, seen.match);
        await complete(seen.full ? seen.count : null, null);
        return { state: "payer_review_required" };
      }
      if (!live(payer.leaseExpiresAt)) return { state: "payer_review_required" };
      const bytes = await serializePayerPayload(name, payer.document, payer.reference);
      let seen;
      try { seen = await lookup(); } catch { return { state: "verification_unavailable" }; }
      // A buyer that already exists at the provider outside this registry is never attached automatically.
      if (!seen.full || seen.count > 0) return { state: "payer_review_required" };
      let grant: Out;
      try {
        grant = await call("merchant_authorize_asaas_customer_send", { ...base, p_customer_id: payer.id, p_document: payer.document, p_external_reference: payer.reference,
          p_attempt_token: payer.token, p_payload_hash: bytes.hash, p_expires_at: new Date(now() + MERCHANT_AUTHORIZATION_MS).toISOString() });
      } catch { return { state: "payer_review_required" }; }
      const claim = await call("claim_asaas_customer_send", { ...identity, p_authorization_id: grant.authorizationId, p_payload_hash: bytes.hash });
      if (claim.state !== "claimed") return { state: "payer_review_required" };
      const lost = async () => {
        await call("record_asaas_customer_unknown", { ...base, p_customer_id: payer!.id, p_attempt_token: payer!.token });
        return { state: "verification_required" };
      };
      let response: Out;
      try { response = await http("POST", "/customers", bytes.serialized); } catch { return await lost(); }
      if (response.externalReference !== payer.reference || digits(response.cpfCnpj) !== payer.document
        || typeof response.id !== "string" || !PROVIDER_CUSTOMER.test(response.id)) return await lost();
      try { return await complete(1, response.id); } catch { return await lost(); }
    };
    const payer = await ensurePayer();
    if (!("id" in payer)) return payer as Out;
    const linkedPayer = payer as MerchantPayer;
    if (!order.customerId) {
      const bound = await call("merchant_associate_asaas_order_payer", { ...base, p_customer_id: linkedPayer.id, p_order_id: order.id });
      if (!["associated", "existing"].includes(String(bound.state))) return { state: bound.state === "order_not_eligible" ? "order_not_eligible" : "payer_review_required" };
    }

    // ---- Charge: amount from the order; the owner chooses only the due date. ----
    if (!charge) {
      if (!isDate(input.dueDate)) throw new Error("ASAAS_MERCHANT_INVALID_INPUT");
      let reserved: Out;
      try { reserved = await call("reserve_asaas_charge", { ...base, p_customer_id: linkedPayer.id, p_order_id: order.id, p_due_date: input.dueDate }); }
      catch { return { state: "order_not_eligible" }; }
      if (reserved.state !== "reserved") {
        const map: Record<string, string> = { payment_conflict: "other_payment_in_progress", order_not_eligible: "order_not_eligible",
          payer_order_mismatch: "payer_review_required", guest_identity_not_proven: "payer_review_required", payer_not_linked: "payer_review_required" };
        if (map[String(reserved.state)]) return { state: map[String(reserved.state)] };
      }
      charge = await deps.charge(store, order.id);
      if (!charge) return { state: "order_not_eligible" };
      const done = await existing(charge);
      if (done) return done;
    }
    if (!isUuid(charge.token) || charge.payerId !== linkedPayer.id || !linkedPayer.providerId) return { state: "review_required" };
    if (!live(charge.leaseExpiresAt)) {
      const recovered = await call("recover_asaas_charge_reservation", { ...base, p_charge_id: charge.id, p_attempt_token: charge.token });
      charge = recovered.state === "recovered" ? await deps.charge(store, order.id) : null;
      if (!charge || !isUuid(charge.token) || !live(charge.leaseExpiresAt)) return { state: "review_required" };
    }
    const bytes = await serializeMerchantChargePayload({ customer: linkedPayer.providerId, value: charge.value, dueDate: charge.dueDate,
      externalReference: charge.reference, orderNumber: order.number });
    // Before any send: the provider must show, completely, that no payment carries this reference.
    let before: Out;
    try { before = await http("GET", `/payments?externalReference=${encodeURIComponent(charge.reference)}&limit=100&offset=0`); }
    catch { return { state: "verification_unavailable" }; }
    const preflight = readPaymentList(before, charge.reference);
    if (preflight.count === null) return { state: "verification_unavailable" };
    if (preflight.count > 0) return { state: "review_required" };
    let grant: Out;
    try {
      grant = await call("merchant_authorize_asaas_charge_send", { ...base, p_charge_id: charge.id, p_external_reference: charge.reference, p_attempt_token: charge.token,
        p_payload_hash: bytes.hash, p_expires_at: new Date(now() + MERCHANT_AUTHORIZATION_MS).toISOString() });
    } catch { return { state: "issuing" }; }   // another confirmation of the same owner is in progress
    const identity = { ...base, p_charge_id: charge.id, p_attempt_token: charge.token, p_external_reference: charge.reference };
    const claim = await call("claim_asaas_charge_send", { ...identity, p_authorization_id: grant.authorizationId, p_payload_hash: bytes.hash });
    if (claim.state !== "claimed") {
      const map: Record<string, string> = { existing: "existing", reconciliation_required: "verification_required", payment_conflict: "other_payment_in_progress",
        order_not_eligible: "order_not_eligible", terms_divergence: "order_not_eligible" };
      return { state: map[String(claim.state)] ?? "review_required" };
    }
    if (claim.chargeId !== charge.id || claim.attemptToken !== charge.token || claim.externalReference !== charge.reference
      || claim.asaasCustomerId !== linkedPayer.providerId || claim.value !== charge.value || claim.dueDate !== charge.dueDate) return await unknown(charge);
    let response: Out;
    try { response = await http("POST", "/payments", bytes.serialized); }
    catch (caught) {
      const failed = failure(caught);
      // Only a validation refusal (HTTP 400) proves that nothing was created. Everything else is inconclusive.
      if (failed.code === "ASAAS_VALIDATION_ERROR" && failed.httpStatus === 400) {
        try {
          const result = await call("record_asaas_charge_rejected", { ...base, p_charge_id: charge.id, p_attempt_token: charge.token, p_http_status: 400 });
          if (result.state === "provider_rejected") return { state: "rejected" };
        } catch { /* falls through to unknown */ }
      }
      return await unknown(charge);
    }
    const payment = normalizeProviderPayment(response);
    if (!payment) return await unknown(charge);
    try { return await conclude(charge, 1, payment); } catch { return await unknown(charge); }
  };
}

type Result = { status: number; body: Record<string, unknown> };
const OK = new Set(["issued", "existing"]);
const FIELDS: Readonly<Record<string, readonly string[]>> = Object.freeze({ issue: ["orderId", "dueDate", "buyer"], reconcile: ["orderId"] });
/** HTTP entry of the merchant scope. The actor is the signed-in user and the store is the actor: no store id is accepted. */
export async function handleMerchantCharge(input: Record<string, unknown>, actor: string,
  run: ((store: string, input: Record<string, unknown>) => Promise<Record<string, unknown>>) | null): Promise<Result> {
  const refuse = (status: number, error: string): Result => ({ status, body: { ok: false, error } });
  const allowed = typeof input.action === "string" ? FIELDS[input.action] : undefined;
  if (!allowed) return refuse(400, "invalid_action");
  if (Object.keys(input).some((field) => !["scope", "action", ...allowed].includes(field))) return refuse(400, "invalid_input");
  if (input.buyer !== undefined && (typeof input.buyer !== "object" || input.buyer === null || Array.isArray(input.buyer)
    || Object.keys(input.buyer).some((field) => !["cpfCnpj", "name"].includes(field)))) return refuse(400, "invalid_input");
  if (!isUuid(input.orderId) || (input.action === "issue" && !isDate(input.dueDate))) return refuse(400, "invalid_input");
  if (!run) return refuse(403, "ASAAS_MERCHANT_ISSUE_NOT_ENABLED");
  try {
    const result = await run(actor, input);
    if (result.state === "not_available") return refuse(403, "ASAAS_MERCHANT_ORDER_NOT_AVAILABLE");
    return { status: OK.has(String(result.state)) ? 200 : 409, body: { ok: OK.has(String(result.state)), ...result } };
  } catch (caught) {
    const code = caught instanceof Error && /^ASAAS_MERCHANT_[A-Z_]+$/.test(caught.message) ? caught.message : "ASAAS_MERCHANT_OPERATION_FAILED";
    return refuse(code === "ASAAS_MERCHANT_ISSUE_NOT_ENABLED" ? 403 : code === "ASAAS_MERCHANT_OPERATION_FAILED" ? 503 : 400, code);
  }
}
