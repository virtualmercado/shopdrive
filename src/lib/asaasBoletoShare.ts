// Sharing an Asaas boleto by WhatsApp: pure rules. The merchant starts the send; nothing here sends anything.
import { formatDay, formatDigitableLine, formatMoney, type AsaasOrderChargeView } from "@/lib/asaasOrderBoleto";

/** Only a boleto linked to the order and still payable is shared. */
export const SHAREABLE_STAGES = ["pending", "viewed", "overdue"];
/** Official boleto link returned by the provider for this charge. Only https links are used. */
export function boletoShareLink(charge: Pick<AsaasOrderChargeView, "bankSlipUrl" | "invoiceUrl">): string | null {
  const url = charge.bankSlipUrl ?? charge.invoiceUrl ?? null;
  return url && /^https:\/\/\S+$/i.test(url) ? url : null;
}
/** Cancelled, refunded, paid, released or not yet linked boletos are never shared. */
export function canShareBoleto(charge: AsaasOrderChargeView | null | undefined): boolean {
  return !!charge && SHAREABLE_STAGES.includes(charge.stage) && charge.released !== true && !!boletoShareLink(charge) && !!charge.identificationField;
}
export const SHARE_BLOCKED_MESSAGE = "Este boleto não pode ser compartilhado: ele foi pago, cancelado, estornado ou ainda não está vinculado ao pedido.";

export interface BoletoShareInput { storeName: string | null | undefined; orderNumber: string | null | undefined; charge: AsaasOrderChargeView }
/** Message with the store, the order number, the amount, the due date, the official link and the digitable line. No buyer data. */
export function buildBoletoShareMessage({ storeName, orderNumber, charge }: BoletoShareInput): string | null {
  if (!canShareBoleto(charge)) return null;
  const store = (storeName ?? "").trim() || "Nossa Loja";
  const order = (orderNumber ?? "").trim();
  return [
    `*${store}*`,
    order ? `Boleto do pedido ${order}` : "Boleto do seu pedido",
    "",
    `Valor: ${formatMoney(charge.value)}`,
    `Vencimento: ${formatDay(charge.dueDate)}`,
    "",
    "Link do boleto:",
    boletoShareLink(charge),
    "",
    "Linha digitável:",
    formatDigitableLine(charge.identificationField ?? ""),
  ].join("\n");
}
