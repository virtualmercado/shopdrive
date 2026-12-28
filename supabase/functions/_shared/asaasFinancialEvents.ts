// Asaas charge (PAYMENT_*) events and official reads: parsing, sanitizing and canonical hashing only.
// Phase 6.4.4 proposal: moved here unchanged from asaas-webhook/financialEvents.ts because asaas-manage-charge now reads the
// official charge state with the same rules. Destination when authorized: supabase/functions/_shared/asaasFinancialEvents.ts
// Which events are supported and what each one may change is decided by the database functions.

export interface FinancialEvent {
  eventId: string;
  eventType: string;
  accountId: string;
  paymentId: string | null;
  eventCreatedAt: string | null;
  payload: Record<string, unknown>;
  payloadHash: string;
}

/** Summary of a refund list. `doneTotal` is a money text only when the list is complete and has concluded refunds. */
export interface RefundEvidence {
  complete: boolean;
  count: number;
  doneCount: number;
  doneTotal: string | null;
}

// Opaque provider id: prefix, then 6 to 64 letters, digits or underscores (same rule as migration 0102). No segment is read.
const PAYMENT_ID = /^pay_[A-Za-z0-9_]{6,64}$/;
const CUSTOMER_ID = /^cus_[A-Za-z0-9]{1,64}$/;
const ENUM = /^[A-Z][A-Z0-9_]{0,59}$/;
const DAY = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const MOMENT = /^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$/;
const PRINTABLE = /^[\x21-\x7e]+$/;
const MAX_CENTS = 9_999_999_999;
// Refund situations documented for GET /v3/payments/{id}/refunds. Only DONE is returned money.
const REFUND_STATUSES = new Set(["PENDING", "AWAITING_CRITICAL_ACTION_AUTHORIZATION", "AWAITING_CUSTOMER_EXTERNAL_AUTHORIZATION", "CANCELLED", "DONE"]);
const MONEY_FIELDS = ["value", "netValue", "originalValue", "interestValue"] as const;
/** Documented page size limit of the provider lists; also the size the backend asks for. */
export const REFUND_PAGE_LIMIT = 100;
/** Above this many pages the list is treated as incomplete instead of being read without bound. */
export const REFUND_MAX_PAGES = 20;

export function isFinancialEventType(value: unknown): value is string {
  return typeof value === "string" && /^PAYMENT_[A-Z0-9_]{1,110}$/.test(value);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function matching(value: unknown, pattern: RegExp, max: number): string | null {
  return typeof value === "string" && value.length > 0 && value.length <= max && pattern.test(value) ? value : null;
}

function cents(value: unknown): number | null {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0 || value > 99_999_999.99) return null;
  const scaled = value * 100;
  const rounded = Math.round(scaled);
  // Excessive precision is rejected, never rounded.
  return Math.abs(scaled - rounded) > 1e-6 ? null : rounded;
}

function centsText(value: number): string {
  return `${Math.floor(value / 100)}.${String(value % 100).padStart(2, "0")}`;
}

/** Exact two-decimal text for the database, or null when the amount is absent or not exact. */
export function moneyText(value: unknown): string | null {
  const exact = cents(value);
  return exact === null ? null : centsText(exact);
}

const nonNegativeInteger = (value: unknown): value is number => typeof value === "number" && Number.isSafeInteger(value) && value >= 0;

/**
 * Adds up the concluded refunds of a list. Every item is read: nothing is cut off. A list is not complete, and
 * yields no total, when any item is unreadable, has an undocumented situation, or is concluded without an exact
 * positive amount. An incomplete list is never presented as a financial total.
 */
export function summarizeRefunds(items: unknown): RefundEvidence {
  if (!Array.isArray(items)) return { complete: false, count: 0, doneCount: 0, doneTotal: null };
  let complete = true;
  let doneCount = 0;
  let total = 0;
  for (const item of items) {
    const status = isRecord(item) ? matching(item.status, ENUM, 60) : null;
    if (!isRecord(item) || !status || !REFUND_STATUSES.has(status)) {
      complete = false;
      continue;
    }
    if (status !== "DONE") continue;
    const amount = cents(item.value);
    if (amount === null || amount <= 0) {
      complete = false;
      continue;
    }
    doneCount += 1;
    total += amount;
  }
  if (total > MAX_CENTS) complete = false;
  return { complete, count: items.length, doneCount, doneTotal: complete && doneCount > 0 ? centsText(total) : null };
}

/**
 * Official refund list, page by page (GET /v3/payments/{id}/refunds: object, hasMore, totalCount, limit, offset,
 * data). The result is complete only when the pages are contiguous from offset 0, the last one says there is no
 * more, every page agrees on totalCount and the items read are exactly totalCount. Anything else is incomplete.
 */
export function sanitizeRefundPages(pages: unknown): RefundEvidence {
  const incomplete: RefundEvidence = { complete: false, count: 0, doneCount: 0, doneTotal: null };
  if (!Array.isArray(pages) || pages.length === 0 || pages.length > REFUND_MAX_PAGES) return incomplete;
  const items: unknown[] = [];
  let totalCount: number | null = null;
  for (let index = 0; index < pages.length; index += 1) {
    const page = pages[index];
    if (!isRecord(page) || !Array.isArray(page.data) || typeof page.hasMore !== "boolean"
      || !nonNegativeInteger(page.totalCount) || !nonNegativeInteger(page.offset)) return incomplete;
    if (page.offset !== items.length || page.hasMore !== (index < pages.length - 1)) return incomplete;
    if (totalCount !== null && page.totalCount !== totalCount) return incomplete;
    if (page.hasMore && page.data.length === 0) return incomplete;
    totalCount = page.totalCount;
    for (const item of page.data) items.push(item);
  }
  if (totalCount !== items.length) return { ...incomplete, count: items.length };
  return summarizeRefunds(items);
}

/**
 * Keeps only what charge reconciliation needs, in a fixed key order. Payer documents, names, addresses, card
 * data, descriptions and links are never copied. A monetary field that is present but not an exact amount is
 * listed in invalidFields (an absent optional field is just null). The refund list embedded in a notification
 * is kept as a summary and is evidence only: refund totals come from the official list.
 */
export function sanitizePayment(value: unknown): Record<string, unknown> | null {
  if (!isRecord(value)) return null;
  const id = matching(value.id, PAYMENT_ID, 70);
  if (!id) return null;
  const money: Record<string, string | null> = {};
  const invalidFields: string[] = [];
  for (const field of MONEY_FIELDS) {
    const raw = value[field];
    money[field] = moneyText(raw);
    if (raw !== undefined && raw !== null && money[field] === null) invalidFields.push(field);
  }
  const embedded = value.refunds === undefined || value.refunds === null ? null : summarizeRefunds(value.refunds);
  return {
    id,
    customer: matching(value.customer, CUSTOMER_ID, 70),
    externalReference: matching(value.externalReference, PRINTABLE, 100),
    billingType: matching(value.billingType, ENUM, 60),
    status: matching(value.status, ENUM, 60),
    value: money.value,
    netValue: money.netValue,
    originalValue: money.originalValue,
    interestValue: money.interestValue,
    invalidFields,
    dueDate: matching(value.dueDate, DAY, 10),
    originalDueDate: matching(value.originalDueDate, DAY, 10),
    paymentDate: matching(value.paymentDate, DAY, 10),
    clientPaymentDate: matching(value.clientPaymentDate, DAY, 10),
    confirmedDate: matching(value.confirmedDate, DAY, 10),
    creditDate: matching(value.creditDate, DAY, 10),
    // Required: an absent or non-boolean indicator is null and the database holds the event.
    deleted: typeof value.deleted === "boolean" ? value.deleted : null,
    embeddedRefunds: embedded,
  };
}

/** Official payment state plus the official refund evidence, as sent to the database. */
export function buildOfficialSnapshot(payment: Record<string, unknown>, refunds: RefundEvidence | null): Record<string, unknown> {
  return { ...payment, officialRefunds: refunds };
}

async function sha256Hex(text: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return Array.from(digest, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** Returns null when the body is not an identifiable charge event. */
export async function parseFinancialWebhook(value: unknown): Promise<FinancialEvent | null> {
  if (!isRecord(value)) return null;
  const eventId = matching(value.id, PRINTABLE, 200);
  const eventType = isFinancialEventType(value.event) ? value.event : null;
  const accountId = isRecord(value.account) ? matching(value.account.id, PRINTABLE, 200) : null;
  if (!eventId || !eventType || !accountId) return null;
  // An event without a usable payment is still stored: it stays identifiable and is held without effect.
  const payment = sanitizePayment(value.payment);
  const eventCreatedAt = matching(value.dateCreated, MOMENT, 19);
  const payload = { event: eventType, accountId, dateCreated: eventCreatedAt, payment };
  return {
    eventId,
    eventType,
    accountId,
    paymentId: payment ? payment.id as string : null,
    eventCreatedAt,
    payload,
    payloadHash: await sha256Hex(JSON.stringify(payload)),
  };
}
