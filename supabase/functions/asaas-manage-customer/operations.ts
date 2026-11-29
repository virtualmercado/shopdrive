// All dependencies are server-owned. Production injects a hard closed gate; tests inject mocks.
import { CUSTOMER_ACCOUNT, CUSTOMER_STORE, matchCustomerEvidence, normalizeCustomer, sandboxCustomerPayload } from "./customer.ts";
import { isUuid } from "../_shared/asaasSubaccount.ts";

export const CUSTOMER_EXTERNAL_EXECUTION_ENABLED = false;
// A separate human authorization is still required by the existing SQL claim.
export const CUSTOMER_CONTROLLED_MASTER = "e599e99d-9156-4b8e-a5af-00b19ceec4c1";
export const CUSTOMER_CONTROLLED_DEADLINE = Date.parse("2026-11-29T03:35:00Z");
export function assertControlledCustomerWindow(actor: string, input: Record<string, unknown>, now = Date.now()) {
  const data = input.data as Record<string, unknown> | undefined;
  if (actor !== CUSTOMER_CONTROLLED_MASTER || now >= CUSTOMER_CONTROLLED_DEADLINE ||
    input.storeId !== CUSTOMER_STORE || input.environment !== "sandbox" || input.customerProfileId != null ||
    !data || Array.isArray(data) || Object.keys(data).sort().join(",") !== "cpfCnpj,name" ||
    data.name !== "Cliente Homologação Asaas SD 01" || data.cpfCnpj !== "52998224725")
    throw new Error("ASAAS_CUSTOMER_CONTROLLED_SCOPE_BLOCKED");
  if (input.action === "authorize" && (typeof input.expiresAt !== "string" ||
    !Number.isFinite(Date.parse(input.expiresAt)) || Date.parse(input.expiresAt) <= now ||
    Date.parse(input.expiresAt) > Math.min(now + 600_000, CUSTOMER_CONTROLLED_DEADLINE)))
    throw new Error("ASAAS_CUSTOMER_CONTROLLED_AUTHORIZATION_BLOCKED");
}
export interface OperationRow {
  id: string; accountId: string; document: string; reference: string; token: string;
  state: string; sent: boolean; profileId: string | null;
  leaseExpiresAt: string | null;
}
export interface OperationDeps {
  enabled: () => boolean;
  scope: (actor: string) => Promise<string>;
  row: (id: string) => Promise<OperationRow | null>;
  preflightAuthorized: (actor: string, row: OperationRow, authorizationId: string, hash: string) => Promise<boolean>;
  rpc: (name: string, args: Record<string, unknown>, actor?: string) => Promise<Record<string, unknown>>;
  transport: (method: "GET" | "POST", path: string, serializedBody?: string) => Promise<Record<string, unknown>>;
}
export async function serializeCustomerPayload(data: unknown, reference: string) {
  const checked = normalizeCustomer(data);
  if (!checked.ok) throw new Error("ASAAS_CUSTOMER_INVALID_DATA");
  const payload = sandboxCustomerPayload(checked.data, reference);
  const sorted = Object.fromEntries(Object.entries(payload).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0));
  const serialized = JSON.stringify(sorted);
  const hash = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(serialized))),
    byte => byte.toString(16).padStart(2, "0")).join("");
  return Object.freeze({ serialized, hash, document: checked.data.cpfCnpj });
}

export function createCustomerOperations(deps: OperationDeps) {
  const gate = () => { if (!deps.enabled()) throw new Error("ASAAS_PHASE_52_NOT_AUTHORIZED"); };
  const call = async (name: string, args: Record<string, unknown>, actor?: string) => {
    gate();
    // The adapter resolves only after the PostgREST RPC transaction has committed.
    return await deps.rpc(name, args, actor);
  };
  const transport = async (actor: string, account: string, method: "GET" | "POST", path: string, body?: string) => {
    gate();
    if (await deps.scope(actor) !== account) throw new Error("ASAAS_CUSTOMER_SCOPE_BLOCKED");
    gate();
    return await deps.transport(method, path, body);
  };
  return async (actor: string, input: Record<string, unknown>): Promise<Record<string, unknown>> => {
    gate();
    if (input.environment !== "sandbox" || input.storeId !== CUSTOMER_STORE || !isUuid(actor))
      throw new Error("ASAAS_CUSTOMER_SCOPE_BLOCKED");
    if (input.payloadHash !== undefined || input.payload_hash !== undefined)
      throw new Error("ASAAS_CUSTOMER_CLIENT_HASH_BLOCKED");
    const account = await deps.scope(actor);
    const base = { p_actor: actor, p_store_id: CUSTOMER_STORE, p_environment: "sandbox", p_account_id: account };
    if (input.action === "reserve") {
      const checked = normalizeCustomer(input.data);
      if (!checked.ok || (input.customerProfileId != null && !isUuid(input.customerProfileId)))
        throw new Error("ASAAS_CUSTOMER_INVALID_DATA");
      const result = await call("reserve_asaas_customer", { ...base, p_document: checked.data.cpfCnpj,
        p_name: checked.data.name, p_customer_profile_id: input.customerProfileId ?? null,
        p_email: checked.data.email ?? null, p_phone: checked.data.phone ?? checked.data.mobilePhone ?? null });
      return { state: result.state, ...(result.customerId ? { customerId: result.customerId } : {}) };
    }
    if (!isUuid(input.customerId)) throw new Error("ASAAS_CUSTOMER_INVALID_ID");
    const row = await deps.row(input.customerId);
    if (!row || row.accountId !== account || !isUuid(row.token)) throw new Error("ASAAS_CUSTOMER_SCOPE_BLOCKED");
    const checked = normalizeCustomer(input.data);
    if (!checked.ok || checked.data.cpfCnpj !== row.document ||
      (input.customerProfileId != null && input.customerProfileId !== row.profileId))
      return { state: "identity_conflict" };
    const identity = { ...base, p_customer_id: row.id, p_attempt_token: row.token,
      p_external_reference: row.reference, p_document: row.document };
    if (input.action === "recover") {
      const { p_actor: _actor, ...args } = identity;
      const result = await call("admin_recover_asaas_customer_reservation", { ...args, p_actor_id: actor }, actor);
      return { state: result.state, customerId: row.id };
    }
    if (row.state === "linked" && input.action !== "lookup_external") return { state: "existing", customerId: row.id };
    if (row.state === "blocked") return { state: "administrative_review_required", customerId: row.id };
    const bytes = await serializeCustomerPayload(checked.data, row.reference);
    if (input.action === "authorize") {
      if (typeof input.expiresAt !== "string" || !Number.isFinite(Date.parse(input.expiresAt)))
        throw new Error("ASAAS_CUSTOMER_INVALID_AUTHORIZATION");
      const { p_actor: _actor, ...args } = identity;
      const result = await call("admin_authorize_asaas_customer_send", { ...args, p_actor_id: actor,
        p_payload_hash: bytes.hash, p_expires_at: input.expiresAt }, actor);
      return { state: "authorized", customerId: row.id, authorizationId: result.authorizationId, expiresAt: result.expiresAt };
    }
    // A preflight GET also requires a current exact unused grant. It cannot be used
    // as a generic provider lookup; this read never consumes authority for POST.
    if (!row.sent && row.state !== "linked" && !["sending", "unknown"].includes(row.state)) {
      if (!row.leaseExpiresAt || Date.parse(row.leaseExpiresAt) <= Date.now())
        return { state: "recovery_required", customerId: row.id };
      if (!isUuid(input.authorizationId) || !await deps.preflightAuthorized(actor, row, input.authorizationId, bytes.hash))
        return { state: "send_not_authorized", customerId: row.id };
    }
    const complete = async (count: number | null, provider: string | null) => {
      const result = await call("complete_asaas_customer_reservation", { ...identity, p_match_count: count, p_provider_id: provider });
      return { state: result.state, customerId: row.id };
    };
    const unknown = async () => {
      await call("record_asaas_customer_unknown", { ...base, p_customer_id: row.id, p_attempt_token: row.token });
      return { state: "reconciliation_required", customerId: row.id };
    };
    let list: Record<string, unknown>;
    try {
      list = await transport(actor, account, "GET", `/customers?cpfCnpj=${encodeURIComponent(row.document)}&limit=100&offset=0`);
    } catch { return row.sent ? await unknown() : { state: "preflight_unavailable", customerId: row.id }; }
    const data = Array.isArray(list.data) ? list.data : [];
    // Complete evidence means unpaginated, known total, exact full data and first offset.
    const full = Array.isArray(list.data) && list.hasMore === false && list.totalCount === data.length && list.offset === 0;
    const match = matchCustomerEvidence(row.reference, row.document, CUSTOMER_ACCOUNT,
      { accountId: CUSTOMER_ACCOUNT, complete: full, data });
    if (row.state === "linked") {
      const candidate = data[0];
      if (match.state !== "matched" || !match.providerId || !candidate || typeof candidate !== "object" ||
        (candidate as Record<string, unknown>).notificationDisabled !== true)
        return { state: "reconciliation_required", customerId: row.id };
      const result = await complete(1, match.providerId);
      return { ...result, ...(result.state === "existing" ? { remoteConfirmed: true, notificationDisabled: true } : {}) };
    }
    if (row.sent || ["sending", "unknown"].includes(row.state)) {
      if (match.state === "matched" && match.providerId) return await complete(1, match.providerId);
      if (full && data.length > 1) return await complete(data.length, null);
      if (match.state === "identity_conflict") return await complete(1, null);
      return await complete(full && data.length === 0 ? 0 : null, null);
    }
    if (!full) return { state: "preflight_incomplete", customerId: row.id };
    // Even exact pre-send matches cannot be attached by this sent-only completion protocol.
    if (data.length > 1) return await complete(data.length, null);
    if (data.length) return { state: match.state === "matched" ? "administrative_review_required" : "identity_conflict", customerId: row.id };
    if (input.action === "lookup_external") return { state: "external_absence_confirmed", customerId: row.id };
    if (input.action !== "create") return { state: "send_not_claimed", customerId: row.id };
    if (!isUuid(input.authorizationId)) return { state: "send_not_authorized", customerId: row.id };
    const claim = await call("claim_asaas_customer_send", { ...identity, p_authorization_id: input.authorizationId, p_payload_hash: bytes.hash });
    if (claim.state !== "claimed") return { state: claim.state, customerId: row.id };
    if (claim.customerId !== row.id || claim.attemptToken !== row.token || claim.externalReference !== row.reference ||
      typeof claim.sendStartedAt !== "string" || !Number.isFinite(Date.parse(claim.sendStartedAt))) return await unknown();
    // The immutable string hashed before claim is exactly the string sent; no object survives to be mutated.
    let response: Record<string, unknown>;
    try { response = await transport(actor, account, "POST", "/customers", bytes.serialized); }
    catch { return await unknown(); }
    const evidence = matchCustomerEvidence(row.reference, row.document, CUSTOMER_ACCOUNT,
      { accountId: CUSTOMER_ACCOUNT, complete: true, data: [response] });
    if (evidence.state !== "matched" || !evidence.providerId) return await unknown();
    try { return await complete(1, evidence.providerId); }
    catch { return await unknown(); }
  };
}