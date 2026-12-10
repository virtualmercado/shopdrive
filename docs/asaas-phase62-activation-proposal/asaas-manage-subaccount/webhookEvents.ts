// Event sets of the single subaccount webhook: the 16 account events alone, or those plus the charge events.
import { ASAAS_ACCOUNT_STATUS_EVENTS, parseAsaasWebhookConfiguration } from "../_shared/asaasSubaccount.ts";

/** Charge events the financial path (migration 0100) recognizes. No other PAYMENT_* event is ever subscribed. */
export const ASAAS_FINANCIAL_WEBHOOK_EVENTS = Object.freeze([
  "PAYMENT_CREATED", "PAYMENT_UPDATED", "PAYMENT_CONFIRMED", "PAYMENT_RECEIVED", "PAYMENT_OVERDUE", "PAYMENT_DELETED",
  "PAYMENT_RESTORED", "PAYMENT_REFUNDED", "PAYMENT_PARTIALLY_REFUNDED", "PAYMENT_REFUND_IN_PROGRESS", "PAYMENT_REFUND_DENIED",
  "PAYMENT_BANK_SLIP_VIEWED", "PAYMENT_BANK_SLIP_CANCELLED", "PAYMENT_CHECKOUT_VIEWED",
]);

export type WebhookEventProfile = "account" | "account_and_financial";

export function webhookEventsFor(profile: WebhookEventProfile): string[] {
  return profile === "account" ? [...ASAAS_ACCOUNT_STATUS_EVENTS] : [...ASAAS_ACCOUNT_STATUS_EVENTS, ...ASAAS_FINANCIAL_WEBHOOK_EVENTS];
}

/**
 * The existing account-webhook description, widened to accept exactly two event sets. Anything else
 * (a missing event, a partial financial set, an unknown event, a duplicate) is reported as invalid.
 */
export function describeAsaasWebhookConfiguration(value: unknown, expectedUrl: string): Record<string, unknown> | null {
  const base = parseAsaasWebhookConfiguration(value, expectedUrl);
  if (!base || base.matched !== true) return base;
  const missingAccount = base.missingEvents as string[];
  const outside = base.unexpectedEvents as string[];
  const financial = ASAAS_FINANCIAL_WEBHOOK_EVENTS.filter((event) => outside.includes(event));
  const unexpectedEvents = outside.filter((event) => !ASAAS_FINANCIAL_WEBHOOK_EVENTS.includes(event));
  const missingFinancialEvents = financial.length === 0 ? [] : ASAAS_FINANCIAL_WEBHOOK_EVENTS.filter((event) => !financial.includes(event));
  const expectedEventCount = ASAAS_ACCOUNT_STATUS_EVENTS.length + (financial.length === 0 ? 0 : ASAAS_FINANCIAL_WEBHOOK_EVENTS.length);
  const exactSet = missingAccount.length === 0 && unexpectedEvents.length === 0 && missingFinancialEvents.length === 0 &&
    base.eventCount === expectedEventCount;
  const profile: WebhookEventProfile | "unexpected" = !exactSet ? "unexpected" : financial.length === 0 ? "account" : "account_and_financial";
  return {
    ...base,
    expectedEventCount,
    unexpectedEvents,
    financialEventCount: financial.length,
    missingFinancialEvents,
    profile,
    configurationValid: exactSet && base.enabled === true && base.sequential === true && base.notInterrupted === true && base.apiVersion === 3,
  };
}
