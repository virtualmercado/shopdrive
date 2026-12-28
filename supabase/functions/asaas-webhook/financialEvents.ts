// Asaas charge (PAYMENT_*) webhook events. Phase 6.4.4 proposal: the rules moved, unchanged, to the shared module, so that the
// charge function reads the official state with exactly the same sanitizers. Destination when authorized: supabase/functions/asaas-webhook/financialEvents.ts
export * from "../_shared/asaasFinancialEvents.ts";
