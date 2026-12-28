import { describe, expect, it } from "vitest";
import {
  ASAAS_ISSUE_AUTHORIZATION_CHANGES_ENABLED, chargeView, recoveryScheduleLabel, releaseMessage, releaseReasonValid, releaseVerdictLabel, syncLabel, webhookHealth,
} from "@/lib/asaasMasterManagement";

const account = { status: "active", commercial: "APPROVED", bankAccount: "APPROVED", documents: "APPROVED", general: "APPROVED", credentialStored: true, creationPending: false, lastSyncAt: null, lastErrorCode: null, createdAt: "2026-12-01T00:00:00Z" };
const webhook = { tokenConfigured: true, events: 3, lastEventAt: null, lastProcessedAt: null, pending: 0, errors: 0, held: 0, conflicts: 0, nextAttemptAt: null };

describe("Master management of Asaas BaaS: presentation rules", () => {
  it("keeps the per-store issue authorization unchangeable in this stage", () => {
    expect(ASAAS_ISSUE_AUTHORIZATION_CHANGES_ENABLED).toBe(false);
  });
  it("requires a release reason of 10 to 500 characters without control characters", () => {
    expect(releaseReasonValid("curto")).toBe(false);
    expect(releaseReasonValid("   123456789   ")).toBe(false);
    expect(releaseReasonValid("Boleto cancelado com comprovação oficial")).toBe(true);
    expect(releaseReasonValid("a".repeat(501))).toBe(false);
    expect(releaseReasonValid("motivo com\u0007 controle")).toBe(false);
  });
  it("never presents a refused release as done", () => {
    expect(releaseMessage({ ok: true, state: "released" }).ok).toBe(true);
    expect(releaseMessage({ ok: false, error: "ASAAS_CHARGE_NOT_RELEASABLE", code: "CHARGE_PAID" })).toEqual({ ok: false, text: "Não liberada: boleto pago." });
    expect(releaseMessage({ ok: false, error: "forbidden" }).ok).toBe(false);
    expect(releaseMessage(undefined).ok).toBe(false);
    expect(releaseMessage({ ok: true, state: "something_else" }).ok).toBe(false);
  });
  it("explains every verdict and falls back to not releasable", () => {
    expect(releaseVerdictLabel("OFFICIAL_CANCELLED")).toBe("Boleto cancelado, com comprovação oficial");
    expect(releaseVerdictLabel("UNKNOWN_CODE")).toBe("Não liberável");
    expect(chargeView("releasable")).toBe("releasable");
    expect(chargeView("drop table")).toBe("all");
  });
  it("reports the notification health of a subaccount", () => {
    expect(webhookHealth({ account: null, webhook: null }).tone).toBe("off");
    expect(webhookHealth({ account, webhook }).label).toBe("Em dia");
    expect(webhookHealth({ account, webhook: { ...webhook, pending: 2 } })).toEqual({ tone: "attention", label: "2 pendentes" });
    expect(webhookHealth({ account, webhook: { ...webhook, errors: 1, pending: 2 } }).label).toBe("1 com erro");
    expect(webhookHealth({ account, webhook: { ...webhook, tokenConfigured: false } }).tone).toBe("attention");
  });
  it("describes the scheduled recovery as prepared and not active when no schedule exists", () => {
    expect(recoveryScheduleLabel(0)).toBe("Preparada, não ativada: nenhum agendamento existe");
    expect(recoveryScheduleLabel(null)).toBe("Não foi possível confirmar se há agendamento");
  });
  it("shows divergences only when the order and the boleto disagree", () => {
    expect(syncLabel("applied", null)).toBeNull();
    expect(syncLabel(null, null)).toBeNull();
    expect(syncLabel("review", "PAID_AFTER_RELEASE")).toBe("Boleto liberado foi pago depois");
    expect(syncLabel("divergent", "SOMETHING")).toBe("Divergência entre boleto e pedido");
  });
});
