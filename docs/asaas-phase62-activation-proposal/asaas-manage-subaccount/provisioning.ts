// Sandbox-only subaccount creation. Every provider call goes through asaasRequest once.
import { asaasRequest, AsaasError, assertAsaasPhase2Environment, sanitizeAsaasError } from "../_shared/asaasClient.ts";
import { decryptSubaccountApiKey, encryptSubaccountApiKey, fingerprintSubaccountApiKey, generateWebhookAuthToken, hashWebhookAuthToken } from "../_shared/asaasCrypto.ts";
import {
  ASAAS_ACCOUNT_STATUS_EVENTS,
  accountNumberFromResponse,
  deriveAsaasAccountStatus,
  isUuid,
  normalizeAndValidateSubaccount,
  normalizeInstitutionalEmail,
  optionalIdentifier,
  parseAsaasAccountStatuses,
  parseAsaasDocumentGroups,
  sanitizeAsaasAccount,
} from "../_shared/asaasSubaccount.ts";
import { describeAsaasWebhookConfiguration, webhookEventsFor, type WebhookEventProfile } from "./webhookEvents.ts";

export interface BeginResult {
  state: string;
  attemptToken?: string;
  account?: Record<string, unknown>;
}

export interface CaptureInput {
  attemptToken: string;
  accountId: string;
  walletId: string;
  accountNumber: string | null;
  encryptedApiKey: string;
  apiKeyFingerprint: string;
}

export interface CompleteInput {
  attemptToken: string;
  statuses: ReturnType<typeof parseAsaasAccountStatuses>;
  status: "awaiting_documents" | "under_review" | "active" | "rejected";
  errorCode: string | null;
}

export interface FailInput {
  attemptToken: string;
  errorCode: string;
  accountId?: string | null;
  walletId?: string | null;
  accountNumber?: string | null;
}

export interface OnboardingAccount {
  accountId: string;
  encryptedApiKey: string;
  createdAt: string;
}

export interface MerchantAccountRecord {
  accountId: string;
  status: string;
  commercialStatus: string | null;
  bankAccountStatus: string | null;
  documentStatus: string | null;
  generalApprovalStatus: string | null;
  lastSyncAt: string | null;
  lastErrorCode: string | null;
}

export interface AsaasProvisioningDeps {
  getUserId: (bearer: string) => Promise<string | null>;
  canManageStore: (actor: string, storeId: string) => Promise<boolean>;
  getInstitutionalEmail: () => Promise<string | null>;
  begin: (actor: string, storeId: string, webhookTokenHash: string, authorizationId: string) => Promise<BeginResult | null>;
  isAdmin: (actor: string) => Promise<boolean>;
  getOnboardingAccount: (storeId: string) => Promise<OnboardingAccount | null>;
  getMerchantAccount: (storeId: string) => Promise<MerchantAccountRecord | null>;
  reconcileEvents: (storeId: string) => Promise<Record<string, unknown>>;
  capture: (input: CaptureInput) => Promise<boolean>;
  complete: (input: CompleteInput) => Promise<boolean>;
  fail: (input: FailInput) => Promise<boolean>;
  env: (name: string) => string | undefined;
  fetchImpl: typeof fetch;
}

type Result = { status: number; body: Record<string, unknown> };

const error = (status: number, code: string): Result => ({ status, body: { ok: false, error: code } });
const accountResult = (state: string, account: Record<string, unknown>, status = 200): Result => ({
  status,
  body: { ok: true, state, account: sanitizeAsaasAccount(account) },
});

function localAccount(storeId: string, status: string, errorCode: string | null = null, accountId: string | null = null): Record<string, unknown> {
  return { storeId, environment: "sandbox", status, accountId, lastErrorCode: errorCode };
}

function webhookUrl(supabaseUrl: string | undefined): string | null {
  if (!supabaseUrl) return null;
  try {
    const base = new URL(supabaseUrl);
    if (base.protocol !== "https:" || base.username || base.password || base.search || base.hash) return null;
    return `${base.origin}${base.pathname.replace(/\/$/, "")}/functions/v1/asaas-webhook`;
  } catch {
    return null;
  }
}

function creationIdentifiers(response: Record<string, unknown>) {
  return {
    accountId: optionalIdentifier(response.id),
    walletId: optionalIdentifier(response.walletId),
    accountNumber: accountNumberFromResponse(response.accountNumber),
  };
}

export async function runAsaasSubaccountCreate(
  actor: string,
  input: Record<string, unknown>,
  deps: AsaasProvisioningDeps,
): Promise<Result> {
  if (input.action !== "create") return error(400, "invalid_action");
  if (input.environment !== undefined && input.environment !== "sandbox") {
    return error(input.environment === "production" ? 403 : 400, input.environment === "production" ? "ASAAS_PRODUCTION_BLOCKED" : "ASAAS_INVALID_ENVIRONMENT");
  }
  if (!isUuid(input.storeId)) return error(400, "invalid_store_id");
  const storeId = input.storeId;
  if (!(await deps.canManageStore(actor, storeId).catch(() => false))) return error(403, "forbidden");
  if (!isUuid(input.authorizationId)) return error(403, "creation_not_authorized");

  try {
    assertAsaasPhase2Environment(deps.env("ASAAS_ENVIRONMENT")?.trim());
  } catch (caught) {
    const sanitized = sanitizeAsaasError(caught);
    return error(sanitized.code === "ASAAS_PRODUCTION_BLOCKED" ? 403 : 503, sanitized.code);
  }
  const validated = normalizeAndValidateSubaccount(input.data);
  if (!validated.ok) return { status: 400, body: { ok: false, error: "invalid_subaccount_data", field: validated.field, code: validated.error } };
  const data = validated.data;

  const parentKey = deps.env("ASAAS_SANDBOX_API_KEY")?.trim() ?? "";
  const masterKey = deps.env("ASAAS_SUBACCOUNT_ENCRYPTION_KEY") ?? "";
  const notificationEmail = normalizeInstitutionalEmail(await deps.getInstitutionalEmail().catch(() => null));
  const destination = webhookUrl(deps.env("SUPABASE_URL"));
  if (!parentKey) return error(503, "ASAAS_CREDENTIAL_NOT_CONFIGURED");
  if (masterKey.length < 32) return error(503, "ASAAS_CRYPTO_NOT_CONFIGURED");
  if (!notificationEmail) return error(503, "ASAAS_INSTITUTIONAL_EMAIL_NOT_CONFIGURED");
  if (!destination) return error(503, "ASAAS_WEBHOOK_URL_NOT_CONFIGURED");

  let rawWebhookToken = generateWebhookAuthToken();
  const webhookTokenHash = await hashWebhookAuthToken(rawWebhookToken);
  const begin = await deps.begin(actor, storeId, webhookTokenHash, input.authorizationId).catch(() => null);
  if (!begin) return error(503, "ASAAS_RESERVATION_FAILED");
  if (begin.state === "creation_in_progress") return { status: 202, body: { ok: true, state: "creation_in_progress" } };
  if (begin.state === "forbidden") return error(403, "forbidden");
  if (begin.state === "creation_not_authorized") return error(403, "creation_not_authorized");
  if (begin.state === "reconciliation_required") return error(409, "ASAAS_RECONCILIATION_REQUIRED");
  if (begin.state === "existing" && begin.account) return accountResult("existing", begin.account);
  if (begin.state !== "claimed" || !isUuid(begin.attemptToken)) return error(503, "ASAAS_RESERVATION_FAILED");
  const attemptToken = begin.attemptToken;

  const fail = async (details: FailInput) => {
    await deps.fail(details).catch(() => false);
    return accountResult("error", localAccount(storeId, "error", details.errorCode, details.accountId ?? null), 409);
  };
  const webhook = {
    name: "ShopDrive — situação cadastral",
    url: destination,
    email: notificationEmail,
    apiVersion: 3,
    enabled: true,
    interrupted: false,
    sendType: "SEQUENTIALLY",
    authToken: rawWebhookToken,
    events: [...ASAAS_ACCOUNT_STATUS_EVENTS],
  };
  const payload: Record<string, unknown> = { ...data, webhooks: [webhook] };
  let created: Record<string, unknown>;
  try {
    created = await asaasRequest({
      environment: "sandbox",
      apiKey: parentKey,
      path: "/accounts",
      method: "POST",
      body: payload,
      fetchImpl: deps.fetchImpl,
    });
  } catch (caught) {
    rawWebhookToken = "";
    webhook.authToken = "";
    const sanitized = sanitizeAsaasError(caught);
    if (caught instanceof AsaasError && caught.httpStatus !== null && caught.httpStatus >= 400 && caught.httpStatus < 500 && caught.httpStatus !== 429) {
      return await fail({ attemptToken, errorCode: "ASAAS_CREATE_REJECTED" });
    }
    return await fail({ attemptToken, errorCode: "ASAAS_RECONCILIATION_REQUIRED" });
  }
  rawWebhookToken = "";
  webhook.authToken = "";

  const identifiers = creationIdentifiers(created);
  let rawApiKey = typeof created.apiKey === "string" && created.apiKey.length > 0 && created.apiKey.length <= 4096
    ? created.apiKey
    : null;
  if (!identifiers.accountId || !identifiers.walletId || !rawApiKey) {
    rawApiKey = null;
    // A document lookup cannot distinguish two stores of the same titular.
    return await fail({ attemptToken, errorCode: "ASAAS_RECONCILIATION_REQUIRED" });
  }

  let encryptedApiKey: string;
  let apiKeyFingerprint: string;
  try {
    // Capture and encrypt before any persistence; neither raw key nor provider response is logged.
    encryptedApiKey = await encryptSubaccountApiKey(rawApiKey, masterKey);
    apiKeyFingerprint = await fingerprintSubaccountApiKey(rawApiKey);
  } catch {
    rawApiKey = null;
    return await fail({ attemptToken, errorCode: "ASAAS_SUBACCOUNT_CREATED_API_KEY_NOT_CAPTURED", ...identifiers });
  }
  rawApiKey = null;

  const captured = await deps.capture({
    attemptToken,
    accountId: identifiers.accountId,
    walletId: identifiers.walletId,
    accountNumber: identifiers.accountNumber,
    encryptedApiKey,
    apiKeyFingerprint,
  }).catch(() => false);
  if (!captured) {
    return await fail({ attemptToken, errorCode: "ASAAS_SUBACCOUNT_CREATED_API_KEY_NOT_CAPTURED", ...identifiers });
  }

  let subaccountKey = "";
  try {
    subaccountKey = await decryptSubaccountApiKey(encryptedApiKey, masterKey);
    const statusResponse = await asaasRequest({
      environment: "sandbox",
      apiKey: subaccountKey,
      path: "/myAccount/status",
      method: "GET",
      fetchImpl: deps.fetchImpl,
    });
    const statuses = parseAsaasAccountStatuses(statusResponse);
    if (!statuses) throw new Error("ASAAS_INVALID_RESPONSE");
    const status = deriveAsaasAccountStatus(statuses);
    const completed = await deps.complete({ attemptToken, statuses, status, errorCode: null }).catch(() => false);
    if (!completed) return error(503, "ASAAS_STATUS_PERSISTENCE_FAILED");
    return accountResult("created", localAccount(storeId, status, null, identifiers.accountId), 201);
  } catch {
    await deps.complete({ attemptToken, statuses: null, status: "under_review", errorCode: "ASAAS_STATUS_SYNC_FAILED" }).catch(() => false);
    return accountResult("created", localAccount(storeId, "under_review", "ASAAS_STATUS_SYNC_FAILED", identifiers.accountId), 201);
  } finally {
    subaccountKey = "";
    encryptedApiKey = "";
    apiKeyFingerprint = "";
  }
}

const PHASE_4_1_STORE_ID = "323c7e89-7d28-492f-b3bc-be9f7f014bf0";
const PHASE_4_1_ACCOUNT_ID = "111ce0e7-8dd0-4348-97bd-4b25add64fb0";

function merchantStateResult(
  storeId: string,
  state: string,
  account?: Record<string, unknown>,
): Result {
  return {
    status: 200,
    body: {
      ok: true,
      state,
      environment: "sandbox",
      storeId,
      ...(account ? { account: sanitizeAsaasAccount(account) } : {}),
    },
  };
}

/** Persisted webhook state only: no credential read, provider request or status write. */
export async function runAsaasMerchantAccountStatus(
  actor: string,
  input: Record<string, unknown>,
  deps: AsaasProvisioningDeps,
): Promise<Result> {
  if (input.action !== "get_my_account_status") return error(400, "invalid_action");
  if (input.environment !== undefined && input.environment !== "sandbox") {
    return error(input.environment === "production" ? 403 : 400, input.environment === "production" ? "ASAAS_PRODUCTION_BLOCKED" : "ASAAS_INVALID_ENVIRONMENT");
  }
  if (!isUuid(input.storeId)) return error(400, "invalid_store_id");
  if (input.storeId !== PHASE_4_1_STORE_ID || actor !== input.storeId) return error(403, "forbidden");
  try {
    assertAsaasPhase2Environment(deps.env("ASAAS_ENVIRONMENT")?.trim());
  } catch (caught) {
    const sanitized = sanitizeAsaasError(caught);
    return error(sanitized.code === "ASAAS_PRODUCTION_BLOCKED" ? 403 : 503, sanitized.code);
  }

  let record: MerchantAccountRecord | null;
  try {
    record = await deps.getMerchantAccount(input.storeId);
  } catch {
    return merchantStateResult(input.storeId, "unavailable");
  }
  if (!record) return merchantStateResult(input.storeId, "no_account");
  if (record.accountId !== PHASE_4_1_ACCOUNT_ID) {
    return merchantStateResult(input.storeId, "reconciliation_required");
  }

  const statuses = parseAsaasAccountStatuses({
    commercialInfo: record.commercialStatus,
    bankAccountInfo: record.bankAccountStatus,
    documentation: record.documentStatus,
    general: record.generalApprovalStatus,
  });
  if (!statuses) return merchantStateResult(input.storeId, "unavailable");
  const derivedStatus = deriveAsaasAccountStatus(statuses);
  const lastSyncTime = record.lastSyncAt ? Date.parse(record.lastSyncAt) : Number.NaN;
  if (!Number.isFinite(lastSyncTime) || lastSyncTime > Date.now()) {
    return merchantStateResult(input.storeId, "unavailable");
  }
  const account = {
    storeId: input.storeId,
    environment: "sandbox",
    status: derivedStatus,
    commercialStatus: statuses.commercialInfo,
    bankAccountStatus: statuses.bankAccountInfo,
    documentStatus: statuses.documentation,
    generalApprovalStatus: statuses.general,
    lastSyncAt: new Date(lastSyncTime).toISOString(),
  };
  if (record.lastErrorCode === "ASAAS_RECONCILIATION_REQUIRED") {
    return merchantStateResult(input.storeId, "reconciliation_required", account);
  }
  if (record.lastErrorCode) return merchantStateResult(input.storeId, "communication_failed", account);
  const allAreasApproved = Object.values(statuses).every((status) => status === "APPROVED");
  if (record.status !== derivedStatus || (derivedStatus === "active" && !allAreasApproved)) {
    return merchantStateResult(input.storeId, "reconciliation_required", account);
  }
  return merchantStateResult(input.storeId, derivedStatus, account);
}

/** Three explicit reads, never a scheduled poll or a document/status write. */
export async function runAsaasOnboardingInspection(
  actor: string,
  input: Record<string, unknown>,
  deps: AsaasProvisioningDeps,
): Promise<Result> {
  if (input.action !== "inspect_onboarding") return error(400, "invalid_action");
  if (input.environment !== undefined && input.environment !== "sandbox") {
    return error(input.environment === "production" ? 403 : 400, input.environment === "production" ? "ASAAS_PRODUCTION_BLOCKED" : "ASAAS_INVALID_ENVIRONMENT");
  }
  if (!isUuid(input.storeId)) return error(400, "invalid_store_id");
  if (!(await deps.isAdmin(actor).catch(() => false))) return error(403, "forbidden");
  if (input.storeId !== PHASE_4_1_STORE_ID) return error(403, "forbidden");
  try {
    assertAsaasPhase2Environment(deps.env("ASAAS_ENVIRONMENT")?.trim());
  } catch (caught) {
    const sanitized = sanitizeAsaasError(caught);
    return error(sanitized.code === "ASAAS_PRODUCTION_BLOCKED" ? 403 : 503, sanitized.code);
  }
  const expectedWebhookUrl = webhookUrl(deps.env("SUPABASE_URL"));
  if (!expectedWebhookUrl) return error(503, "ASAAS_WEBHOOK_URL_NOT_CONFIGURED");

  let key = "";
  try {
    const account = await deps.getOnboardingAccount(input.storeId);
    if (!account || account.accountId !== PHASE_4_1_ACCOUNT_ID || !account.encryptedApiKey) {
      return error(409, "ASAAS_ACCOUNT_BINDING_MISMATCH");
    }
    const createdAt = Date.parse(account.createdAt);
    if (!Number.isFinite(createdAt) || createdAt > Date.now()) return error(409, "ASAAS_INVALID_ACCOUNT_CREATION_DATE");
    if (Date.now() - createdAt < 15_000) return error(409, "ASAAS_DOCUMENTS_TOO_EARLY");

    key = await decryptSubaccountApiKey(account.encryptedApiKey, deps.env("ASAAS_SUBACCOUNT_ENCRYPTION_KEY") ?? "");
    const documentResponse = await asaasRequest({
      environment: "sandbox", apiKey: key, path: "/myAccount/documents", method: "GET", fetchImpl: deps.fetchImpl,
    });
    const documents = parseAsaasDocumentGroups(documentResponse);
    if (!documents) throw new AsaasError("ASAAS_INVALID_RESPONSE");

    // The same official status parser/mapping used by creation and event reconciliation.
    const statusResponse = await asaasRequest({
      environment: "sandbox", apiKey: key, path: "/myAccount/status", method: "GET", fetchImpl: deps.fetchImpl,
    });
    const statuses = parseAsaasAccountStatuses(statusResponse);
    if (!statuses) throw new AsaasError("ASAAS_INVALID_RESPONSE");

    const webhookResponse = await asaasRequest({
      environment: "sandbox", apiKey: key, path: "/webhooks", method: "GET", fetchImpl: deps.fetchImpl,
    });
    const webhook = describeAsaasWebhookConfiguration(webhookResponse, expectedWebhookUrl);
    if (!webhook) throw new AsaasError("ASAAS_INVALID_RESPONSE");

    return {
      status: 200,
      body: {
        ok: true,
        state: "inspected",
        environment: "sandbox",
        storeId: input.storeId,
        accountId: account.accountId,
        documents,
        officialAccount: { ...statuses, status: deriveAsaasAccountStatus(statuses) },
        webhook,
      },
    };
  } catch (caught) {
    const sanitized = sanitizeAsaasError(caught);
    const status = sanitized.code === "ASAAS_TIMEOUT" ? 504 : sanitized.code === "ASAAS_RATE_LIMITED" ? 429 : 502;
    return error(status, sanitized.code);
  } finally {
    key = "";
  }
}

/** The only webhook this action may change: the one created with the homologation subaccount. */
const FINANCIAL_WEBHOOK_ID = "05d63ef9-8285-4761-afbd-6955d19e1661";

/**
 * Adds or removes the charge events on the existing webhook. One read, at most one PUT that carries only
 * `events` (every omitted field keeps its value at the provider), one confirming read. Never creates a webhook.
 */
export async function runAsaasWebhookEventsUpdate(
  actor: string,
  input: Record<string, unknown>,
  deps: AsaasProvisioningDeps,
): Promise<Result> {
  if (input.action !== "update_webhook_events") return error(400, "invalid_action");
  if (input.environment !== "sandbox") {
    return error(input.environment === "production" ? 403 : 400, input.environment === "production" ? "ASAAS_PRODUCTION_BLOCKED" : "ASAAS_INVALID_ENVIRONMENT");
  }
  if (!isUuid(input.storeId)) return error(400, "invalid_store_id");
  if (input.mode !== "enable_financial" && input.mode !== "disable_financial") return error(400, "invalid_mode");
  // Charge events may only be subscribed after financial processing is active, or the provider queue would see 503s.
  if (input.mode === "enable_financial" && input.confirmProcessingActive !== true) return error(400, "processing_confirmation_required");
  if (!(await deps.isAdmin(actor).catch(() => false))) return error(403, "forbidden");
  if (input.storeId !== PHASE_4_1_STORE_ID) return error(403, "forbidden");
  try {
    assertAsaasPhase2Environment(deps.env("ASAAS_ENVIRONMENT")?.trim());
  } catch (caught) {
    const sanitized = sanitizeAsaasError(caught);
    return error(sanitized.code === "ASAAS_PRODUCTION_BLOCKED" ? 403 : 503, sanitized.code);
  }
  const expectedWebhookUrl = webhookUrl(deps.env("SUPABASE_URL"));
  if (!expectedWebhookUrl) return error(503, "ASAAS_WEBHOOK_URL_NOT_CONFIGURED");
  const target: WebhookEventProfile = input.mode === "enable_financial" ? "account_and_financial" : "account";
  const result = (status: number, state: string, webhook: Record<string, unknown>): Result => ({
    status,
    body: { ok: status === 200, ...(status === 200 ? { state } : { error: state }), environment: "sandbox", storeId: input.storeId, target, webhook },
  });

  let key = "";
  try {
    const account = await deps.getOnboardingAccount(input.storeId);
    if (!account || account.accountId !== PHASE_4_1_ACCOUNT_ID || !account.encryptedApiKey) {
      return error(409, "ASAAS_ACCOUNT_BINDING_MISMATCH");
    }
    key = await decryptSubaccountApiKey(account.encryptedApiKey, deps.env("ASAAS_SUBACCOUNT_ENCRYPTION_KEY") ?? "");
    const read = async () => {
      const webhook = describeAsaasWebhookConfiguration(await asaasRequest({
        environment: "sandbox", apiKey: key, path: "/webhooks", method: "GET", fetchImpl: deps.fetchImpl,
      }), expectedWebhookUrl);
      if (!webhook) throw new AsaasError("ASAAS_INVALID_RESPONSE");
      return webhook;
    };
    const before = await read();
    // Wrong identifier, paused queue, disabled, non-sequential or any event set other than the two known ones: no write.
    if (before.id !== FINANCIAL_WEBHOOK_ID || before.configurationValid !== true) {
      return result(409, "ASAAS_WEBHOOK_UNEXPECTED_CONFIGURATION", before);
    }
    if (before.profile === target) return result(200, "unchanged", before);

    await asaasRequest({
      environment: "sandbox", apiKey: key, path: `/webhooks/${FINANCIAL_WEBHOOK_ID}`, method: "PUT",
      body: { events: webhookEventsFor(target) }, fetchImpl: deps.fetchImpl,
    });
    const after = await read();
    if (after.id !== FINANCIAL_WEBHOOK_ID || after.configurationValid !== true || after.profile !== target) {
      return result(409, "ASAAS_WEBHOOK_UPDATE_NOT_CONFIRMED", after);
    }
    return result(200, "updated", after);
  } catch (caught) {
    const sanitized = sanitizeAsaasError(caught);
    const status = sanitized.code === "ASAAS_TIMEOUT" ? 504 : sanitized.code === "ASAAS_RATE_LIMITED" ? 429 : 502;
    return error(status, sanitized.code);
  } finally {
    key = "";
  }
}

export async function handleAsaasManageSubaccount(req: Request, deps: AsaasProvisioningDeps): Promise<Result> {
  if (req.method !== "POST") return error(405, "method_not_allowed");
  const authorization = req.headers.get("Authorization") ?? "";
  const bearer = /^Bearer\s+\S+$/i.test(authorization) ? authorization.replace(/^Bearer\s+/i, "") : null;
  if (!bearer) return error(401, "not_authenticated");
  const actor = await deps.getUserId(bearer).catch(() => null);
  if (!isUuid(actor)) return error(401, "not_authenticated");
  const text = await req.text();
  if (text.length > 32_768) return error(400, "invalid_input");
  let input: unknown;
  try {
    input = JSON.parse(text);
  } catch {
    return error(400, "invalid_json");
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) return error(400, "invalid_input");
  const parsed = input as Record<string, unknown>;
  if (parsed.action === "get_my_account_status") {
    return await runAsaasMerchantAccountStatus(actor, parsed, deps);
  }
  if (parsed.action === "inspect_onboarding") {
    return await runAsaasOnboardingInspection(actor, parsed, deps);
  }
  if (parsed.action === "update_webhook_events") {
    return await runAsaasWebhookEventsUpdate(actor, parsed, deps);
  }
  if (parsed.action === "reconcile_events") {
    if (parsed.environment !== undefined && parsed.environment !== "sandbox") return error(403, "ASAAS_PRODUCTION_BLOCKED");
    if (!isUuid(parsed.storeId)) return error(400, "invalid_store_id");
    if (!(await deps.isAdmin(actor).catch(() => false))) return error(403, "forbidden");
    const result = await deps.reconcileEvents(parsed.storeId).catch(() => ({ state: "deferred" }));
    return { status: 200, body: { ok: true, ...result } };
  }
  return await runAsaasSubaccountCreate(actor, input as Record<string, unknown>, deps);
}
