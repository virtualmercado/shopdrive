// Payment id format (migration 0102): earlier and new provider formats accepted, anything else refused. No network.
import { assertEquals } from "jsr:@std/assert@1";
import { isPaymentId, normalizeProviderPayment, readPaymentList } from "./charge.ts";

const REF = "sd_charge_cccc0000-0000-4000-8000-000000000001";
const VALID = ["pay_abc123456", "pay_080225913252", "pay_5_k42m913abcdef6", "pay_abc123", `pay_${"a".repeat(64)}`, "pay_A_b_C_1"];
const INVALID = ["pay_abc12", `pay_${"a".repeat(65)}`, "PAY_abc123456", "pay-abc123456", "pay_abc 123456", "pay_abc-123456", "pay_abc.123456",
  "xpay_abc123456", "pay_abc123456/x", "pay_abc%123456", "pay_a\u00e7ao123456", "pay_abc123456\n", "", null, 123];
const payment = (id: unknown) => ({ id, customer: "cus_000001", externalReference: REF, billingType: "BOLETO", status: "PENDING", deleted: false,
  value: 10, dueDate: "2027-01-10", invoiceUrl: "https://sandbox.asaas.com/i/abc", bankSlipUrl: "https://sandbox.asaas.com/b/pdf/abc" });

Deno.test("payment id: earlier and new formats are accepted as opaque values", () => {
  for (const id of VALID) {
    assertEquals(isPaymentId(id), true, id);
    assertEquals(normalizeProviderPayment(payment(id))?.id, id);
  }
});
Deno.test("payment id: invalid ids are refused", () => {
  for (const id of INVALID) {
    assertEquals(isPaymentId(id), false, String(id));
    assertEquals(normalizeProviderPayment(payment(id)), null);
  }
});
Deno.test("payment id: the complete official list with a new-format payment is exactly one piece of evidence", () => {
  const list = { object: "list", hasMore: false, totalCount: 1, limit: 100, offset: 0, data: [payment("pay_5_k42m913abcdef6")] };
  const evidence = readPaymentList(list, REF);
  assertEquals([evidence.count, evidence.payment?.id, evidence.payment?.value], [1, "pay_5_k42m913abcdef6", "10.00"]);
});
