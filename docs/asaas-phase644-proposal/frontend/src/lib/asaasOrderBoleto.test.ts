import { describe, expect, it } from "vitest";
import { buyerDocument, closedNotice, defaultDueDate, dueDateAllowed, formatDigitableLine, formatMoney, issueMessage, lifecycleMessage, operationNotice, operationOpen, stageLabel,
  type AsaasOrderChargeView } from "./asaasOrderBoleto";

describe("Asaas boleto on the order detail", () => {
  it("accepts only a valid CPF or CNPJ as the buyer document", () => {
    expect(buyerDocument("529.982.247-25")).toBe("52998224725");
    expect(buyerDocument("11.222.333/0001-81")).toBe("11222333000181");
    for (const bad of ["", "111.111.111-11", "529.982.247-26", "12345678", "11.222.333/0001-82"]) expect(buyerDocument(bad)).toBeNull();
  });
  it("keeps the due date inside the limits informed by the server", () => {
    const limits = { min: "2027-01-05", max: "2027-03-06" };
    expect(dueDateAllowed("2027-01-05", limits)).toBe(true);
    expect(dueDateAllowed("2027-03-06", limits)).toBe(true);
    expect(dueDateAllowed("2027-01-04", limits)).toBe(false);
    expect(dueDateAllowed("2027-03-07", limits)).toBe(false);
    expect(dueDateAllowed("05/01/2027", limits)).toBe(false);
    expect(dueDateAllowed("2027-01-05", undefined)).toBe(false);
    expect(defaultDueDate(limits)).toBe("2027-01-08");
    expect(defaultDueDate({ min: "2027-01-05", max: "2027-01-06" })).toBe("2027-01-06");
  });
  it("never shows a confirmed payment for an unpaid or unknown situation", () => {
    expect(stageLabel("confirmed")).toBe("Pagamento confirmado");
    expect(stageLabel("settled")).toBe("Pagamento confirmado");
    for (const stage of ["pending", "viewed", "overdue", "issuing", "verification_required", "review_required", "anything"]) {
      expect(stageLabel(stage)).not.toContain("confirmado");
    }
  });
  it("formats amount and digitable line, and maps unknown answers to a neutral message", () => {
    expect(formatMoney("1250.50").replace(/\s/g, " ")).toBe("R$ 1.250,50");
    expect(formatDigitableLine("1".repeat(47))).toBe("11111.11111 11111.111111 11111.111111 1 11111111111111");
    expect(issueMessage("something_new")).toContain("Tente novamente");
  });

  const charge = (stage: string, extra: Partial<AsaasOrderChargeView> = {}): AsaasOrderChargeView => ({ stage, value: "25.00", dueDate: "2027-01-12", identificationField: null,
    bankSlipUrl: null, invoiceUrl: null, confirmedAt: null, settledAt: null, orderSync: null, ...extra });
  const op = (kind: "cancel" | "refund", state: string) => ({ kind, state, at: "2027-01-08T12:00:00Z", payerUrl: null });
  it("never tells that a boleto was cancelled or that money was returned before the official confirmation", () => {
    for (const state of ["claimed", "unknown"]) {
      expect(operationNotice(charge("pending", { operation: op("cancel", state) }))).toContain("continua válido");
      expect(operationNotice(charge("settled", { operation: op("refund", state) }))).toContain("Nenhum valor foi devolvido");
    }
    for (const state of ["requested", "processing"]) expect(operationNotice(charge("settled", { operation: op("refund", state) }))).toContain("ainda não foi devolvido");
    for (const state of ["denied", "refused", "not_applied"]) expect(operationNotice(charge("settled", { operation: op("refund", state) }))).toContain("continua confirmado");
    expect(operationNotice(charge("refunded", { operation: op("refund", "done") }))).toBeNull();
    expect(operationNotice(charge("pending"))).toBeNull();
    for (const state of ["cancel_verification_required", "refund_verification_required", "refund_requested", "refund_processing", "verification_unavailable", "something_new"]) {
      expect(lifecycleMessage(state).text).not.toMatch(/Boleto cancelado|Estorno concluído|foi devolvido ao comprador/);
    }
    expect(lifecycleMessage("cancelled").ok).toBe(true);
    expect(lifecycleMessage("something_new").ok).toBe(false);
    expect(["claimed", "unknown", "requested", "processing"].every((state) => operationOpen(op("refund", state)))).toBe(true);
    expect(["done", "refused", "not_applied", "denied"].some((state) => operationOpen(op("refund", state)))).toBe(false);
  });
  it("tells that a closed boleto does not cancel the order and that another payment method needs the release", () => {
    expect(closedNotice(charge("cancelled", { cancelledAt: "2027-01-09T12:00:00Z" }))).toBe("Boleto cancelado em 09/01/2027. Para receber este pedido por outro meio de pagamento, solicite a liberação à ShopDrive.");
    expect(closedNotice(charge("cancelled", { released: true }))).toContain("foi liberado pela ShopDrive");
    expect(closedNotice(charge("refunded", { refundedAt: "2027-01-20T12:00:00Z" }))).toContain("O pedido e o estoque não foram alterados.");
    for (const stage of ["pending", "overdue", "confirmed", "settled", "verification_required"]) expect(closedNotice(charge(stage))).toBeNull();
    expect(stageLabel("overdue")).toBe("Vencido");
    expect(stageLabel("not_issued")).toBe("Não emitido");
  });
});
