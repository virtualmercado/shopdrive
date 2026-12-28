// Asaas Phase 6.3: first controlled boleto issue, homologation store, Sandbox only.
// Proposal. Destination when authorized: supabase/functions/asaas-manage-charge/charge.ts
// Pure rules (payload, provider evidence) and the HTTP entry. No database or provider access happens here.

export const CHARGE_STORE = "323c7e89-7d28-492f-b3bc-be9f7f014bf0";
/** Provider id of the homologation subaccount. */
export const CHARGE_ASAAS_ACCOUNT = "111ce0e7-8dd0-4348-97bd-4b25add64fb0";
/** The only payer the order association accepts (migration 0098). */
export const CHARGE_PAYER = "dc04f1b8-e19b-4695-95da-5336f4fb8650";
export const CHARGE_DESCRIPTION = "ShopDrive - cobranca de homologacao (Sandbox)";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const REFERENCE = /^sd_charge_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const MONEY = /^[0-9]{1,8}\.[0-9]{2}$/;
const DATE = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const CUSTOMER = /^cus_[A-Za-z0-9]+$/;
// Opaque provider id: prefix, then 6 to 64 letters, digits or underscores (same rule as migration 0102). No segment is read.
const PAYMENT = /^pay_[A-Za-z0-9_]{6,64}$/;
const PROVIDER_URL = /^https:\/\/([a-z0-9-]+\.)*asaas\.com\/[\x21-\x7e]{1,250}$/;

export const isUuid = (value: unknown): value is string => typeof value === "string" && UUID.test(value);
export const isMoney = (value: unknown): value is string => typeof value === "string" && MONEY.test(value);
export const isDate = (value: unknown): value is string => typeof value === "string" && DATE.test(value);
export const isPaymentId = (value: unknown): value is string => typeof value === "string" && PAYMENT.test(value);

/** Exact two-decimal text of a provider or database amount. Never rounds: an amount with more precision is null. */
export function toMoney(value: unknown): string | null {
  if (typeof value === "string") return MONEY.test(value) ? value : (/^[0-9]{1,8}(\.[0-9])?$/.test(value) ? Number(value).toFixed(2) : null);
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0 || value > 99_999_999.99) return null;
  const cents = Math.round(value * 100);
  return Math.abs(value * 100 - cents) < 1e-6 ? (cents / 100).toFixed(2) : null;
}

export interface ChargeTerms { customer: string; value: string; dueDate: string; externalReference: string }

/**
 * The exact bytes of POST /v3/payments and their SHA-256. The Master authorization stores this hash, the claim
 * compares it, and this same string is what is transmitted: no object survives to be changed in between.
 */
export async function serializeChargePayload(terms: ChargeTerms) {
  if (!CUSTOMER.test(terms.customer) || !REFERENCE.test(terms.externalReference) || !isMoney(terms.value) || !isDate(terms.dueDate)
    || Number(terms.value) < 5) throw new Error("ASAAS_CHARGE_INVALID_TERMS");
  const serialized = JSON.stringify({
    billingType: "BOLETO",
    customer: terms.customer,
    description: CHARGE_DESCRIPTION,
    dueDate: terms.dueDate,
    externalReference: terms.externalReference,
    value: Number(terms.value),
  });
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(serialized));
  const hash = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
  return Object.freeze({ serialized, hash });
}

export interface ProviderPayment {
  id: string; customer: string; externalReference: string; billingType: string; status: string; deleted: boolean;
  value: string; originalValue: string | null; dueDate: string; invoiceUrl: string | null; bankSlipUrl: string | null;
}

/**
 * The provider payment reduced to what the link needs. Anything missing or malformed makes it null (incomplete
 * evidence): identity and terms are compared by the database, never here. No payer data is kept.
 */
export function normalizeProviderPayment(raw: unknown): ProviderPayment | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const row = raw as Record<string, unknown>;
  const value = toMoney(row.value);
  const original = row.originalValue === null || row.originalValue === undefined ? null : toMoney(row.originalValue);
  if (!isPaymentId(row.id) || typeof row.customer !== "string" || typeof row.externalReference !== "string"
    || typeof row.billingType !== "string" || typeof row.status !== "string" || !/^[A-Z_]{1,60}$/.test(row.status)
    || typeof row.deleted !== "boolean" || value === null || !isDate(row.dueDate)
    || (row.originalValue !== null && row.originalValue !== undefined && original === null)) return null;
  const url = (candidate: unknown) => typeof candidate === "string" && PROVIDER_URL.test(candidate) ? candidate : null;
  return {
    id: row.id, customer: row.customer, externalReference: row.externalReference, billingType: row.billingType,
    status: row.status, deleted: row.deleted, value, originalValue: original, dueDate: row.dueDate,
    invoiceUrl: url(row.invoiceUrl), bankSlipUrl: url(row.bankSlipUrl),
  };
}

/**
 * Evidence from GET /v3/payments?externalReference=...: how many payments carry the reference, and the payment
 * when there is exactly one. Count is null unless the list is provably complete (first page, no more pages,
 * known total equal to the rows returned).
 */
export function readPaymentList(list: unknown, reference: string): { count: number | null; payment: ProviderPayment | null } {
  if (!list || typeof list !== "object" || Array.isArray(list)) return { count: null, payment: null };
  const page = list as Record<string, unknown>;
  const data = Array.isArray(page.data) ? page.data : null;
  if (!data || page.hasMore !== false || page.totalCount !== data.length || page.offset !== 0) return { count: null, payment: null };
  if (data.some((item) => !item || typeof item !== "object" || (item as Record<string, unknown>).externalReference !== reference)) {
    return { count: null, payment: null };
  }
  if (data.length !== 1) return { count: data.length, payment: null };
  const payment = normalizeProviderPayment(data[0]);
  return payment ? { count: 1, payment } : { count: null, payment: null };
}

/** GET /v3/payments/{id}/identificationField, reduced to digits-only line and bar code. */
export function readBankSlip(raw: unknown): { identificationField: string | null; barCode: string | null } {
  const row = raw && typeof raw === "object" && !Array.isArray(raw) ? raw as Record<string, unknown> : {};
  const digits = (value: unknown, pattern: RegExp) => {
    if (typeof value !== "string") return null;
    const clean = value.replace(/[\s.]/g, "");
    return pattern.test(clean) ? clean : null;
  };
  return { identificationField: digits(row.identificationField, /^[0-9]{47,48}$/), barCode: digits(row.barCode, /^[0-9]{44}$/) };
}

const kind = (value: unknown) => value === null ? "null" : Array.isArray(value) ? "array" : typeof value;
/** Length and character classes of a text, never its content. */
const shape = (value: unknown) => typeof value === "string"
  ? `${value.length}:${value.slice(0, 60).replace(/[a-z]/g, "a").replace(/[A-Z]/g, "A").replace(/[0-9]/g, "9")}` : kind(value);

/**
 * Diagnosis of GET /v3/payments?externalReference=...: which part of the answer the strict reading refuses.
 * Field names, types, enumerations, amounts, dates and the payment id only; no payer data, description or link path.
 */
export function describePaymentList(list: unknown, reference: string, customer: string | null): Record<string, unknown> {
  if (!list || typeof list !== "object" || Array.isArray(list)) return { page: kind(list) };
  const page = list as Record<string, unknown>;
  const data = Array.isArray(page.data) ? page.data : [];
  const plain = (value: unknown) => typeof value === "number" || typeof value === "boolean" || value === null ? value : kind(value);
  const enumText = (value: unknown) => typeof value === "string" && /^[A-Z_]{1,60}$/.test(value) ? value : shape(value);
  const day = (value: unknown) => isDate(value) ? value : shape(value);
  const link = (value: unknown) => {
    if (typeof value !== "string") return kind(value);
    let host: string | null = null;
    try { host = new URL(value).host.slice(0, 80); } catch { host = null; }
    return { accepted: PROVIDER_URL.test(value), length: value.length, host };
  };
  return {
    page: Object.fromEntries(Object.keys(page).slice(0, 20).map((key) => [key, key === "data" ? kind(page[key]) : plain(page[key])])),
    rows: data.length,
    evidenceCount: readPaymentList(list, reference).count,
    items: data.slice(0, 5).map((item) => {
      if (!item || typeof item !== "object" || Array.isArray(item)) return { item: kind(item) };
      const row = item as Record<string, unknown>;
      return {
        fields: Object.fromEntries(Object.keys(row).slice(0, 100).map((key) => [key, kind(row[key])])),
        normalized: normalizeProviderPayment(row) !== null,
        id: isPaymentId(row.id) ? row.id : shape(row.id),
        referenceMatches: row.externalReference === reference,
        customerMatches: customer !== null && row.customer === customer,
        billingType: enumText(row.billingType), status: enumText(row.status), deleted: plain(row.deleted),
        value: plain(row.value), valueAsMoney: toMoney(row.value), originalValue: plain(row.originalValue),
        dueDate: day(row.dueDate), originalDueDate: day(row.originalDueDate),
        invoiceUrl: link(row.invoiceUrl), bankSlipUrl: link(row.bankSlipUrl),
      };
    }),
  };
}

/** Diagnosis of GET /v3/payments/{id}/identificationField: field names, types and digit counts, never the digits. */
export function describeBankSlip(raw: unknown): Record<string, unknown> {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return { answer: kind(raw) };
  const row = raw as Record<string, unknown>;
  const digits = (value: unknown) => typeof value === "string"
    ? { length: value.length, digits: value.replace(/[^0-9]/g, "").length, onlyDigitsSpacesDots: /^[0-9\s.]+$/.test(value) } : kind(value);
  const accepted = readBankSlip(raw);
  return {
    fields: Object.fromEntries(Object.keys(row).slice(0, 20).map((key) => [key, kind(row[key])])),
    identificationField: digits(row.identificationField), barCode: digits(row.barCode),
    accepted: { identificationField: accepted.identificationField !== null, barCode: accepted.barCode !== null },
  };
}

type Result = { status: number; body: Record<string, unknown> };
export interface ChargeHttpDeps {
  getUserId: (bearer: string) => Promise<string | null>;
  isAdmin: (actor: string) => Promise<boolean>;
  /** Null while the phase is closed. */
  run: ((actor: string, input: Record<string, unknown>) => Promise<Record<string, unknown>>) | null;
}

const FIELDS: Readonly<Record<string, readonly string[]>> = Object.freeze({
  prepare_order: ["value"],
  reserve: ["orderId", "dueDate"],
  status: ["chargeId"],
  authorize: ["chargeId", "expiresAt"],
  recover: ["chargeId"],
  create: ["chargeId", "authorizationId"],
  reconcile: ["chargeId"],
  diagnose: ["chargeId"],
  simulate_confirm: ["chargeId"],
});
const OK_STATES = new Set(["prepared", "reserved", "found", "authorized", "recovered", "linked", "existing", "diagnosed", "confirmation_sent"]);
const refuse = (status: number, code: string): Result => ({ status, body: { ok: false, error: code } });

export async function handleAsaasManageCharge(req: Request, deps: ChargeHttpDeps): Promise<Result> {
  if (req.method !== "POST") return refuse(405, "method_not_allowed");
  const bearer = req.headers.get("Authorization")?.match(/^Bearer\s+(\S+)$/i)?.[1];
  if (!bearer) return refuse(401, "not_authenticated");
  const actor = await deps.getUserId(bearer).catch(() => null);
  if (!isUuid(actor)) return refuse(401, "not_authenticated");
  if (!(await deps.isAdmin(actor).catch(() => false))) return refuse(403, "forbidden");
  const text = await req.text();
  if (text.length > 4_096) return refuse(400, "invalid_input");
  let input: Record<string, unknown>;
  try {
    const raw: unknown = JSON.parse(text);
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) return refuse(400, "invalid_input");
    input = raw as Record<string, unknown>;
  } catch { return refuse(400, "invalid_json"); }
  if (input.environment !== "sandbox") {
    return refuse(input.environment === "production" ? 403 : 400, input.environment === "production" ? "ASAAS_PRODUCTION_BLOCKED" : "ASAAS_INVALID_ENVIRONMENT");
  }
  if (input.storeId !== CHARGE_STORE) return refuse(403, "ASAAS_CHARGE_SCOPE_BLOCKED");
  const allowed = typeof input.action === "string" ? FIELDS[input.action] : undefined;
  if (!allowed) return refuse(400, "invalid_action");
  // Amount, payer, reference, hash and every other term come from the database, never from the request.
  if (Object.keys(input).some((field) => !["action", "storeId", "environment", ...allowed].includes(field))) return refuse(400, "invalid_input");
  if (!deps.run) return refuse(403, "ASAAS_PHASE_63_NOT_AUTHORIZED");
  try {
    const result = await deps.run(actor, input);
    const ok = OK_STATES.has(String(result.state));
    return { status: ok ? 200 : 409, body: { ok, environment: "sandbox", ...result } };
  } catch (caught) {
    const code = caught instanceof Error && /^ASAAS_CHARGE_[A-Z_]+$/.test(caught.message) ? caught.message : "ASAAS_CHARGE_OPERATION_FAILED";
    return refuse(code === "ASAAS_CHARGE_OPERATION_FAILED" ? 503 : 400, code);
  }
}
