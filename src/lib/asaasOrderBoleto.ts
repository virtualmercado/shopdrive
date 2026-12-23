// Asaas boleto on the merchant order detail: pure presentation rules. The server decides availability, eligibility and state.
export interface AsaasOrderChargeView {
  stage: string; value: string; dueDate: string; identificationField: string | null; bankSlipUrl: string | null; invoiceUrl: string | null;
  confirmedAt: string | null; settledAt: string | null; orderSync: string | null;
}
export interface AsaasOrderBoletoView {
  available: boolean; eligibility?: string; canIssue?: boolean;
  order?: { number: string | null; total: string; customerName: string };
  buyer?: { documentRequired: boolean };
  dueDate?: { min: string; max: string };
  charge?: AsaasOrderChargeView | null;
}

export const STAGE_LABEL: Record<string, string> = {
  issuing: "Emissão em andamento",
  verification_required: "Emissão em verificação",
  review_required: "Em análise pela ShopDrive",
  rejected: "Não emitido",
  pending: "Aguardando pagamento",
  viewed: "Aguardando pagamento",
  overdue: "Vencido",
  confirmed: "Pagamento confirmado",
  settled: "Pagamento confirmado",
  cancelled: "Cancelado",
  refunded: "Estornado",
};
export const stageLabel = (stage: string) => STAGE_LABEL[stage] ?? "Situação em atualização";

export const INELIGIBLE_REASON: Record<string, string> = {
  account_not_active: "Sua conta Asaas ainda não está ativa.",
  awaiting_arrangement: "Pedidos com pagamento a combinar não recebem boleto.",
  order_not_open: "Somente pedidos pendentes e ainda não pagos recebem boleto.",
  other_payment_in_progress: "Este pedido já tem outro meio de pagamento em andamento.",
  amount_not_supported: "O valor mínimo para boleto é R$ 5,00.",
};

/** Messages for the answers of the issue request. Unknown answers get a neutral message; no technical detail is shown. */
export const ISSUE_MESSAGE: Record<string, string> = {
  buyer_document_required: "Informe o CPF ou CNPJ do comprador para emitir o boleto.",
  payer_review_required: "Não foi possível confirmar os dados do comprador. A ShopDrive foi avisada para revisar.",
  other_payment_in_progress: INELIGIBLE_REASON.other_payment_in_progress,
  order_not_eligible: "Este pedido não pode receber boleto no momento.",
  verification_required: "A emissão está em verificação. Nenhum novo boleto será gerado; use \"Verificar emissão\".",
  verification_unavailable: "Não foi possível falar com o Asaas agora. Nenhum boleto foi gerado em duplicidade; tente verificar em instantes.",
  review_required: "A emissão precisa de revisão pela ShopDrive. Nenhum novo boleto será gerado.",
  rejected: "O Asaas recusou a emissão deste boleto.",
  issuing: "A emissão já está em andamento.",
};
export const issueMessage = (state: unknown) => ISSUE_MESSAGE[String(state)] ?? "Não foi possível emitir o boleto agora. Tente novamente em instantes.";

export const formatMoney = (value: string) => `R$ ${Number(value).toLocaleString("pt-BR", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
export const formatDay = (iso: string) => { const [y, m, d] = iso.slice(0, 10).split("-"); return `${d}/${m}/${y}`; };
/** Digitable line in the usual groups (47 digits); any other length is shown as it is. */
export const formatDigitableLine = (line: string) => line.length === 47
  ? `${line.slice(0, 5)}.${line.slice(5, 10)} ${line.slice(10, 15)}.${line.slice(15, 21)} ${line.slice(21, 26)}.${line.slice(26, 32)} ${line.slice(32, 33)} ${line.slice(33)}`
  : line;

const allSame = (digits: string) => /^(\d)\1+$/.test(digits);
function validCpf(d: string) {
  if (d.length !== 11 || allSame(d)) return false;
  const check = (n: number) => { let sum = 0; for (let i = 0; i < n; i++) sum += Number(d[i]) * (n + 1 - i); const r = (sum * 10) % 11; return (r === 10 ? 0 : r) === Number(d[n]); };
  return check(9) && check(10);
}
function validCnpj(d: string) {
  if (d.length !== 14 || allSame(d)) return false;
  const check = (n: number) => { let sum = 0, weight = n - 7; for (let i = 0; i < n; i++) { sum += Number(d[i]) * weight--; if (weight < 2) weight = 9; } const r = sum % 11; return (r < 2 ? 0 : 11 - r) === Number(d[n]); };
  return check(12) && check(13);
}
/** Digits of a valid CPF or CNPJ, or null. The server validates again. */
export function buyerDocument(input: string): string | null {
  const d = input.replace(/\D/g, "");
  return validCpf(d) || validCnpj(d) ? d : null;
}
export const dueDateAllowed = (value: string, limits: { min: string; max: string } | undefined) =>
  /^\d{4}-\d{2}-\d{2}$/.test(value) && !!limits && value >= limits.min && value <= limits.max;
export function defaultDueDate(limits: { min: string; max: string }) {
  const d = new Date(`${limits.min}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + 3);
  const iso = d.toISOString().slice(0, 10);
  return iso > limits.max ? limits.max : iso;
}
