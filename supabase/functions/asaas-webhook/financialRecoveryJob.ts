// Asaas Phase 10: entry of the scheduled recovery of stored financial notifications. PREPARED AND OFF.
// It reuses the existing recovery (handleFinancialRecoveryJob in financialWiring.ts) without changing it.
// Nothing schedules it: no cron job exists, and while the switch below is false the request is refused before
// the job token is read, before any database call and before any official read at the provider.
import { FINANCIAL_RECOVERY_JOB, handleFinancialRecoveryJob, type ScopedFinancialWebhookDeps } from "./financialWiring.ts";

/** Scheduled recovery of pending financial notifications. Turned on only by an authorized publication. */
export const FINANCIAL_SCHEDULED_RECOVERY_ENABLED: boolean = false;
/** A request carrying this header is a scheduled recovery run and never reaches the webhook handlers. */
export const FINANCIAL_RECOVERY_JOB_HEADER = "x-asaas-financial-recovery-job";

export interface ScheduledRecoveryDeps {
  enabled: () => boolean;
  verifyJobToken: (job: string, token: string) => Promise<boolean>;
  /** Built only after the switch allowed the run. */
  financial: () => ScopedFinancialWebhookDeps | null;
}

/** Null when the request is not a scheduled recovery run. */
export async function routeScheduledFinancialRecovery(req: Request, deps: ScheduledRecoveryDeps): Promise<{ status: number; body: Record<string, unknown> } | null> {
  if (!req.headers.has(FINANCIAL_RECOVERY_JOB_HEADER)) return null;
  if (req.method !== "POST") return { status: 405, body: { error: "method_not_allowed" } };
  if (deps.enabled() !== true) return { status: 503, body: { error: "scheduled_recovery_not_enabled" } };
  return await handleFinancialRecoveryJob(req, { verifyJobToken: deps.verifyJobToken, financial: deps.financial() });
}
export { FINANCIAL_RECOVERY_JOB };
