import { describe, expect, it } from "vitest";
import { buyerDocument, defaultDueDate, dueDateAllowed, formatDigitableLine, formatMoney, issueMessage, stageLabel } from "./asaasOrderBoleto";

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
});
