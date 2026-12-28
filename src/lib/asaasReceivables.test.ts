import { describe, expect, it } from "vitest";
import { RECEIVABLE_INDICATORS, confirmationLabel, parseReceivables, periodValid, receivableDay, receivableStatus, settlementLabel } from "@/lib/asaasReceivables";

describe("Contas a Receber: presentation rules", () => {
  it("shows the six financial indicators, each situation once", () => {
    expect(RECEIVABLE_INDICATORS.map((i) => i.key)).toEqual(["pending", "overdue", "confirmed", "settled", "cancelled", "refunded"]);
    expect(new Set(RECEIVABLE_INDICATORS.map((i) => i.key)).size).toBe(6);
  });
  it("is not available unless the server says so", () => {
    for (const answer of [null, undefined, "x", [], {}, { available: false }, { available: "true" }]) expect(parseReceivables(answer)).toEqual({ available: false });
  });
  it("fills missing indicators with zero and never invents rows", () => {
    const view = parseReceivables({ available: true, state: "listed", page: 1, pageSize: 50, indicators: { pending: { count: 2, amount: "50.00" } }, total: { count: 2, amount: "50.00" } });
    expect(view.indicators?.pending).toEqual({ count: 2, amount: "50.00" });
    expect(view.indicators?.refunded).toEqual({ count: 0, amount: "0.00" });
    expect(view.rows).toEqual([]);
    expect(parseReceivables({ available: true, state: "invalid_filter" }).rows).toEqual([]);
  });
  it("offers boleto actions only when the server says the store is authorized; otherwise it is consultation of the history", () => {
    const row = { orderId: "o1", canCancel: true, canRefund: true, canShare: true };
    const base = { available: true, state: "listed", rows: [row], total: { count: 1, amount: "25.00" } };
    const full = parseReceivables({ ...base, mode: "full" });
    expect(full.mode).toBe("full");
    expect(full.rows?.[0]).toMatchObject({ canCancel: true, canRefund: true, canShare: true });
    for (const mode of ["history", undefined, "FULL", true]) {
      const view = parseReceivables({ ...base, mode });
      expect(view.mode).toBe("history");
      expect(view.rows?.[0]).toMatchObject({ orderId: "o1", canCancel: false, canRefund: false, canShare: false });
      expect(view.total).toEqual({ count: 1, amount: "25.00" });
    }
  });
  it("accepts only known filters from the address", () => {
    expect(receivableStatus("overdue")).toBe("overdue");
    expect(receivableStatus("paid")).toBeNull();
    expect(receivableDay("2027-01-10")).toBe("2027-01-10");
    expect(receivableDay("10/01/2027")).toBeNull();
    expect(periodValid("2027-01-10", "2027-01-01")).toBe(false);
    expect(periodValid("2027-01-01", "2027-01-10")).toBe(true);
    expect(periodValid(null, "2027-01-10")).toBe(true);
  });
  it("keeps confirmation and settlement apart", () => {
    expect(settlementLabel({ bucket: "confirmed", settledAt: null })).toBe("Aguardando liquidação");
    expect(settlementLabel({ bucket: "settled", settledAt: "2027-01-09T12:00:00Z" })).toBe("09/01/2027");
    expect(settlementLabel({ bucket: "pending", settledAt: null })).toBe("—");
    expect(confirmationLabel({ bucket: "confirmed", confirmedAt: "2027-01-08T12:00:00Z" })).toBe("08/01/2027");
    expect(confirmationLabel({ bucket: "overdue", confirmedAt: null })).toBe("—");
  });
});
