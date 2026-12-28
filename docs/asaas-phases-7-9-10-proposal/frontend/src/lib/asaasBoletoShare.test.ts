import { describe, expect, it } from "vitest";
import { buildBoletoShareMessage, canShareBoleto } from "@/lib/asaasBoletoShare";
import type { AsaasOrderChargeView } from "@/lib/asaasOrderBoleto";

const LINE = "23793381286000000012345678901234567890123456789";
const charge = (over: Partial<AsaasOrderChargeView> = {}): AsaasOrderChargeView => ({
  stage: "pending", value: "140.00", dueDate: "2027-01-10", identificationField: LINE, bankSlipUrl: "https://sandbox.asaas.example.invalid/b/pdf/synthetic",
  invoiceUrl: null, confirmedAt: null, settledAt: null, orderSync: null, released: false, ...over,
});

describe("sharing an Asaas boleto by WhatsApp", () => {
  it("is offered only for a linked boleto that can still be paid", () => {
    expect(["pending", "viewed", "overdue"].map((stage) => canShareBoleto(charge({ stage })))).toEqual([true, true, true]);
    for (const stage of ["cancelled", "refunded", "confirmed", "settled", "issuing", "verification_required", "review_required", "rejected", "not_issued"]) {
      expect(canShareBoleto(charge({ stage }))).toBe(false);
    }
  });
  it("is refused without the official link, without the digitable line, with a link that is not https, when released or without a charge", () => {
    expect(canShareBoleto(charge({ bankSlipUrl: null, invoiceUrl: null }))).toBe(false);
    expect(canShareBoleto(charge({ identificationField: null }))).toBe(false);
    expect(canShareBoleto(charge({ bankSlipUrl: "javascript:alert(1)" }))).toBe(false);
    expect(canShareBoleto(charge({ released: true }))).toBe(false);
    expect(canShareBoleto(null)).toBe(false);
    expect(canShareBoleto(charge({ bankSlipUrl: null, invoiceUrl: "https://sandbox.asaas.example.invalid/i/synthetic" }))).toBe(true);
  });
  it("builds the message with store, order number, amount, due date, official link and digitable line", () => {
    const message = buildBoletoShareMessage({ storeName: "Loja Fixture", orderNumber: "#000401", charge: charge() });
    expect(message).toBe([
      "*Loja Fixture*", "Boleto do pedido #000401", "", "Valor: R$ 140,00", "Vencimento: 10/01/2027", "",
      "Link do boleto:", "https://sandbox.asaas.example.invalid/b/pdf/synthetic", "",
      "Linha digitável:", "23793.38128 60000.000123 45678.901234 5 67890123456789",
    ].join("\n"));
  });
  it("builds no message for a boleto that cannot be shared", () => {
    expect(buildBoletoShareMessage({ storeName: "Loja Fixture", orderNumber: "#000401", charge: charge({ stage: "cancelled" }) })).toBeNull();
    expect(buildBoletoShareMessage({ storeName: "Loja Fixture", orderNumber: "#000401", charge: charge({ stage: "refunded" }) })).toBeNull();
  });
});
