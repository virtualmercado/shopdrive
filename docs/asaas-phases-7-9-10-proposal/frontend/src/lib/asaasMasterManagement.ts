// Master management of the Asaas BaaS integration: pure presentation rules. The server decides everything shown here.
export interface AsaasMasterSummary {
  subaccounts: number; activeSubaccounts: number; productionSubaccounts: number; visualAccessStores: number; authorizedStores: number;
  charges: number; divergences: number; pendingEvents: number; heldEvents: number; openOperations: number; releases: number; recoverySchedules: number | null;
}
export interface AsaasMasterStore {
  storeId: string; storeName: string; homologation: boolean; visualAccess: boolean; chargeIssueEnabled: boolean; accessUpdatedAt: string | null;
  account: null | { status: string; commercial: string | null; bankAccount: string | null; documents: string | null; general: string | null;
    credentialStored: boolean; creationPending: boolean; lastSyncAt: string | null; lastErrorCode: string | null; createdAt: string };
  webhook: null | { tokenConfigured: boolean; events: number; lastEventAt: string | null; lastProcessedAt: string | null; pending: number; errors: number; held: number; conflicts: number; nextAttemptAt: string | null };
  charges: { total: number; open: number; paid: number; inProgress: number; review: number };
}
export interface AsaasMasterPendingEvent { eventRowId: string; storeId: string; storeName: string; eventType: string; status: string; outcomeCode: string | null; attempts: number; nextAttemptAt: string | null; receivedAt: string; linkedToCharge: boolean }
export interface AsaasMasterOverview { summary: AsaasMasterSummary; stores: AsaasMasterStore[]; pendingEvents: AsaasMasterPendingEvent[] }
export interface AsaasMasterCharge {
  chargeId: string; storeId: string; storeName: string; homologation: boolean; orderId: string; orderNumber: string | null; stage: string;
  value: string; paidValue: string | null; refundedValue: string | null; dueDate: string; updatedAt: string; syncStatus: string | null; syncCode: string | null;
  releaseVerdict: string; canRelease: boolean; openOperation: null | { kind: string; state: string; at: string }; release: null | { at: string; code: string; reason: string };
}

/**
 * Per-store issue authorization is prepared but cannot be changed from this screen in this stage:
 * every store stays disabled until an explicit authorization turns this on.
 */
export const ASAAS_ISSUE_AUTHORIZATION_CHANGES_ENABLED: boolean = false;

export const CHARGE_VIEWS: { value: string; label: string }[] = [
  { value: "all", label: "Todas" }, { value: "open", label: "Em aberto" }, { value: "paid", label: "Pagas" }, { value: "closed", label: "Encerradas" },
  { value: "review", label: "Divergências e revisão" }, { value: "operation", label: "Cancelamento ou estorno em andamento" },
  { value: "releasable", label: "Liberáveis" }, { value: "released", label: "Liberadas" },
];
export const chargeView = (value: string | null) => (CHARGE_VIEWS.some((v) => v.value === value) ? value as string : "all");

/** Why a charge can or cannot be released. Eligible verdicts first. */
export const RELEASE_VERDICT_LABEL: Record<string, string> = {
  NEVER_SENT: "Reserva vencida, nunca enviada ao Asaas",
  PROVIDER_REJECTED: "Emissão recusada em definitivo pelo Asaas",
  OFFICIAL_CANCELLED: "Boleto cancelado, com comprovação oficial",
  FULLY_REFUNDED: "Boleto integralmente estornado",
  ALREADY_RELEASED: "Já liberada",
  HOMOLOGATION_PROTECTED: "Loja de homologação: nunca liberada",
  ENVIRONMENT_BLOCKED: "Ambiente não permitido",
  OPERATION_IN_PROGRESS: "Cancelamento ou estorno em andamento",
  PENDING_EVENTS: "Notificações de pagamento ainda pendentes",
  SEND_INCONCLUSIVE: "Envio ao Asaas inconclusivo",
  RESERVATION_LEASE_ACTIVE: "Reserva ainda válida",
  UNDER_REVIEW: "Emissão em revisão",
  OFFICIAL_CHECK_REQUIRED: "Exige antes uma consulta oficial ao Asaas",
  CHARGE_PAID: "Boleto pago",
  CHARGE_ACTIVE: "Boleto ativo",
  NOT_FOUND: "Cobrança não encontrada",
};
export const releaseVerdictLabel = (code: string | null | undefined) => RELEASE_VERDICT_LABEL[String(code)] ?? "Não liberável";

export const SYNC_CODE_LABEL: Record<string, string> = {
  PAID_AFTER_RELEASE: "Boleto liberado foi pago depois",
  REACTIVATED_AFTER_RELEASE: "Boleto liberado voltou a ficar ativo",
  ORDER_APPROVED_BEFORE_PAYMENT: "Pedido já estava aprovado quando o boleto foi pago",
  ORDER_CLOSED: "Pedido encerrado quando o boleto foi pago",
  ORDER_PAYMENT_STATE_UNEXPECTED: "Situação de pagamento do pedido inesperada",
};
export const syncLabel = (status: string | null, code: string | null) =>
  !status || status === "applied" ? null : SYNC_CODE_LABEL[String(code)] ?? (status === "divergent" ? "Divergência entre boleto e pedido" : "Em revisão");

const APPROVAL: Record<string, string> = { APPROVED: "Aprovado", PENDING: "Pendente", AWAITING_APPROVAL: "Em análise", REJECTED: "Recusado" };
export const approvalLabel = (value: string | null | undefined) => (value ? APPROVAL[value] ?? value : "—");
const ACCOUNT_STATUS: Record<string, string> = { active: "Ativa", pending: "Pendente", creating: "Em criação", blocked: "Bloqueada", error: "Com erro" };
export const accountStatusLabel = (value: string | null | undefined) => (value ? ACCOUNT_STATUS[value] ?? value : "Sem subconta");
const EVENT_STATUS: Record<string, string> = { received: "Aguardando processamento", error: "Com erro, aguardando nova tentativa", held: "Retido" };
export const eventStatusLabel = (value: string) => EVENT_STATUS[value] ?? value;

/** Financial notifications of one subaccount, as the Master sees them. */
export function webhookHealth(store: Pick<AsaasMasterStore, "account" | "webhook">): { tone: "ok" | "attention" | "off"; label: string } {
  if (!store.account || !store.webhook) return { tone: "off", label: "Sem subconta" };
  if (!store.webhook.tokenConfigured) return { tone: "attention", label: "Notificações não configuradas" };
  if (store.webhook.errors > 0) return { tone: "attention", label: `${store.webhook.errors} com erro` };
  if (store.webhook.pending > 0) return { tone: "attention", label: `${store.webhook.pending} pendentes` };
  if (store.webhook.events === 0) return { tone: "off", label: "Nenhuma notificação financeira recebida" };
  return { tone: "ok", label: "Em dia" };
}
/** Scheduled recovery of pending notifications: prepared, never active in this stage. */
export function recoveryScheduleLabel(schedules: number | null | undefined) {
  if (schedules == null) return "Não foi possível confirmar se há agendamento";
  return schedules === 0 ? "Preparada, não ativada: nenhum agendamento existe" : `${schedules} agendamento(s) ativo(s)`;
}

/** Same limits the server enforces: 10 to 500 characters, no control characters. */
// eslint-disable-next-line no-control-regex
export const releaseReasonValid = (reason: string) => { const r = reason.trim(); return r.length >= 10 && r.length <= 500 && !/[\u0000-\u001f\u007f]/.test(r); };
/** Answers of the release request. `ok` marks the ones shown as success. */
export function releaseMessage(answer: { ok?: boolean; state?: string; error?: string; code?: string | null } | null | undefined): { ok: boolean; text: string } {
  if (answer?.ok && answer.state === "released") return { ok: true, text: "Cobrança liberada. O pedido e o estoque não foram alterados." };
  if (answer?.ok && answer.state === "already_released") return { ok: true, text: "Esta cobrança já estava liberada." };
  if (answer?.error === "ASAAS_CHARGE_NOT_RELEASABLE") return { ok: false, text: `Não liberada: ${releaseVerdictLabel(answer.code).toLowerCase()}.` };
  if (answer?.error === "invalid_input") return { ok: false, text: "Informe um motivo com 10 a 500 caracteres." };
  if (answer?.error === "forbidden" || answer?.error === "not_authenticated") return { ok: false, text: "Somente o Master pode liberar uma cobrança." };
  if (answer?.error === "ASAAS_CHARGE_RELEASE_NOT_ENABLED") return { ok: false, text: "A liberação administrativa está desligada." };
  return { ok: false, text: "Não foi possível liberar agora. Nada foi alterado; tente novamente em instantes." };
}
export const formatDateTime = (iso: string | null | undefined) => {
  if (!iso) return "—";
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "—" : d.toLocaleString("pt-BR", { day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });
};
