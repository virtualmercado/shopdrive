// Asaas charge (PAYMENT_*) webhook events: parsing, sanitizing and canonical hashing only.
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

const PAYMENT_ID = /^pay_[A-Za-z0-9]{6,64}$/;
const CUSTOMER_ID = /^cus_[A-Za-z0-9]{1,64}$/;
const ENUM = /^[A-Z][A-Z0-9_]{0,59}$/;
const DAY = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const MOMENT = /^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$/;
const PRINTABLE = /^[\x21-\x7e]+$/;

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

/**
 * Keeps only what charge reconciliation needs, in a fixed key order. Payer documents, names, addresses, card
 * data, descriptions and links are never copied.
 */
export function sanitizePayment(value: unknown): Record<string, unknown> | null {
  if (!isRecord(value)) return null;
  const id = matching(value.id, PAYMENT_ID, 70);
  if (!id) return null;
  const refunds: Array<Record<string, unknown>> = [];
  let refunded = 0;
  let done = false;
  if (Array.isArray(value.refunds)) {
    for (const item of value.refunds.slice(0, 50)) {
      if (!isRecord(item)) continue;
      const status = matching(item.status, ENUM, 60);
      const amount = cents(item.value);
      refunds.push({ status, value: amount === null ? null : centsText(amount), dateCreated: matching(item.dateCreated, MOMENT, 19) });
      // Only concluded refunds count as returned money.
      if (status === "DONE" && amount !== null) {
        refunded += amount;
        done = true;
      }
    }
  }
  return {
    id,
    customer: matching(value.customer, CUSTOMER_ID, 70),
    externalReference: matching(value.externalReference, PRINTABLE, 100),
    billingType: matching(value.billingType, ENUM, 60),
    status: matching(value.status, ENUM, 60),
    value: moneyText(value.value),
    netValue: moneyText(value.netValue),
    originalValue: moneyText(value.originalValue),
    interestValue: moneyText(value.interestValue),
    dueDate: matching(value.dueDate, DAY, 10),
    originalDueDate: matching(value.originalDueDate, DAY, 10),
    paymentDate: matching(value.paymentDate, DAY, 10),
    clientPaymentDate: matching(value.clientPaymentDate, DAY, 10),
    confirmedDate: matching(value.confirmedDate, DAY, 10),
    creditDate: matching(value.creditDate, DAY, 10),
    deleted: value.deleted === true,
    refundedValue: done && refunded <= 9_999_999_999 ? centsText(refunded) : null,
    refunds,
  };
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
