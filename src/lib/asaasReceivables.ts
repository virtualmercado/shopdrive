// Contas a Receber (Asaas boletos of the store's sales orders): pure presentation rules. The server classifies and totals.
export type ReceivableBucket = "pending" | "overdue" | "confirmed" | "settled" | "cancelled" | "refunded" | "in_progress";
export interface ReceivableRow {
  orderId: string; orderNumber: string | null; customerName: string | null; stage: string; bucket: ReceivableBucket;
  value: string; dueDate: string; paidValue: string | null; confirmedAt: string | null; settledAt: string | null;
  cancelledAt: string | null; refundedAt: string | null; orderSync: string | null; released: boolean; operationOpen: boolean;
  canCancel: boolean; canRefund: boolean; canShare: boolean;
}
export type ReceivablesMode = "full" | "history";
export interface ReceivableTotal { count: number; amount: string }
export interface ReceivablesView {
  available: boolean; state?: string; page?: number; pageSize?: number;
  /** "full": store authorized to issue. "history": no issue authorization, consultation of earlier charges only. */
  mode?: ReceivablesMode;
  indicators?: Record<ReceivableBucket, ReceivableTotal>; total?: ReceivableTotal; rows?: ReceivableRow[];
}

/** The six financial indicators, in display order. Each charge is in exactly one of them (or still being issued). */
export const RECEIVABLE_INDICATORS: { key: ReceivableBucket; label: string; hint: string }[] = [
  { key: "pending", label: "Pendentes", hint: "Aguardando pagamento" },
  { key: "overdue", label: "Vencidos", hint: "Vencidos e ainda não pagos" },
  { key: "confirmed", label: "Confirmados", hint: "Pagos, aguardando liquidação" },
  { key: "settled", label: "Liquidados", hint: "Valor liquidado na conta" },
  { key: "cancelled", label: "Cancelados", hint: "Boletos cancelados" },
  { key: "refunded", label: "Estornados", hint: "Valor devolvido ao comprador" },
];
export const RECEIVABLE_STATUS_OPTIONS: { value: ReceivableBucket; label: string }[] = [
  ...RECEIVABLE_INDICATORS.map(({ key, label }) => ({ value: key, label })),
  { value: "in_progress", label: "Em emissão ou revisão" },
];
const BUCKETS = RECEIVABLE_STATUS_OPTIONS.map((o) => o.value) as string[];
export const receivableStatus = (value: string | null): ReceivableBucket | null => (value && BUCKETS.includes(value) ? value as ReceivableBucket : null);
const ISO_DAY = /^\d{4}-\d{2}-\d{2}$/;
export const receivableDay = (value: string | null): string | null => (value && ISO_DAY.test(value) ? value : null);
/** A period is sent to the server only when it is not inverted. */
export const periodValid = (from: string | null, to: string | null) => !from || !to || from <= to;

const ZERO: ReceivableTotal = { count: 0, amount: "0.00" };
/** Fail-closed reading of the server answer: anything unexpected is "not available". */
export function parseReceivables(data: unknown): ReceivablesView {
  if (!data || typeof data !== "object" || Array.isArray(data) || (data as any).available !== true) return { available: false };
  const view = data as ReceivablesView;
  // Fail closed: only an explicit "full" offers actions; anything else is consultation of the history.
  const mode: ReceivablesMode = (view as any).mode === "full" ? "full" : "history";
  if (view.state !== "listed") return { available: true, state: view.state ?? "invalid_filter", mode, rows: [], total: ZERO, indicators: undefined };
  const indicators = Object.fromEntries(BUCKETS.map((key) => [key, { ...ZERO, ...((view.indicators as any)?.[key] ?? {}) }])) as Record<ReceivableBucket, ReceivableTotal>;
  const rows = (Array.isArray(view.rows) ? view.rows : []).map((row) => (mode === "full" ? row : { ...row, canCancel: false, canRefund: false, canShare: false }));
  return { ...view, mode, indicators, total: { ...ZERO, ...(view.total ?? {}) }, rows };
}
export const HISTORY_ONLY_NOTICE =
  "A emissão de boletos Asaas não está habilitada para esta loja. Você continua consultando os boletos já emitidos; emitir, cancelar, estornar e compartilhar não estão disponíveis.";

const day = (iso: string) => { const [y, m, d] = iso.slice(0, 10).split("-"); return `${d}/${m}/${y}`; };
/** Payment confirmation shown in the list. */
export const confirmationLabel = (row: Pick<ReceivableRow, "confirmedAt" | "bucket">) =>
  row.confirmedAt ? day(row.confirmedAt) : ["confirmed", "settled", "refunded"].includes(row.bucket) ? "Confirmado" : "—";
/** Settlement shown in the list: a confirmed payment is not settled until the provider says so. */
export const settlementLabel = (row: Pick<ReceivableRow, "settledAt" | "bucket">) =>
  row.settledAt ? day(row.settledAt) : row.bucket === "confirmed" ? "Aguardando liquidação" : "—";
