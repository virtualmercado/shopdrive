// Asaas Phase 6.3: entry point of the first controlled boleto issue (homologation store, Sandbox).
// Proposal. Destination when authorized: supabase/functions/asaas-manage-charge/index.ts
// Phase 6.4.3: requests with scope "merchant" go to the store owner's issue path (merchant.ts); everything else is unchanged.
// Phase 6.4.4: merchant actions "cancel", "refund" and "check", and the Master scope "master" (release), go to lifecycle.ts.
import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders } from "npm:@supabase/supabase-js@2/cors";
import { asaasRequest, assertAsaasPhase2Environment, sanitizeAsaasError } from "../_shared/asaasClient.ts";
import { decryptSubaccountApiKey } from "../_shared/asaasCrypto.ts";
import { CHARGE_ASAAS_ACCOUNT, CHARGE_STORE, handleAsaasManageCharge, toMoney } from "./charge.ts";
import { CHARGE_EXTERNAL_EXECUTION_ENABLED, CHARGE_RECONCILIATION_ONLY, CHARGE_SANDBOX_CONFIRMATION_BODY, CHARGE_SANDBOX_CONFIRMATION_ONLY,
  CHARGE_SANDBOX_CONFIRMATION_PATH, createChargeOperations, type ChargeRow } from "./operations.ts";
import { createMerchantOperations, handleMerchantCharge, MERCHANT_CHARGE_EXECUTION_ENABLED } from "./merchant.ts";
import { createLifecycleOperations, handleMasterRelease, handleMerchantLifecycle, MASTER_CHARGE_RELEASE_ENABLED, MERCHANT_CHARGE_CANCEL_EXECUTION_ENABLED,
  MERCHANT_CHARGE_REFUND_EXECUTION_ENABLED } from "./lifecycle.ts";

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json" },
});

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const url = Deno.env.get("SUPABASE_URL"), anon = Deno.env.get("SUPABASE_ANON_KEY"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !key) return json({ ok: false, error: "auth_configuration_unavailable" }, 503);
  const options = { auth: { persistSession: false, autoRefreshToken: false } };
  const user = createClient(url, anon, options);
  const server = createClient(url, key, options);
  const authenticated = createClient(url, anon, { ...options, global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
  let sandbox = true;
  try { assertAsaasPhase2Environment(Deno.env.get("ASAAS_ENVIRONMENT")?.trim()); } catch { sandbox = false; }
  const issuing = CHARGE_EXTERNAL_EXECUTION_ENABLED === true;
  // With issuing closed, only the reconciliation of one charge may be open: reads and GETs, never a send.
  // The Sandbox payment simulation is a third, separate window: one charge, one fixed path, never while issuing is open.
  const simulation = issuing ? null : CHARGE_SANDBOX_CONFIRMATION_ONLY;
  const enabled = () => (issuing || CHARGE_RECONCILIATION_ONLY !== null || simulation !== null) && sandbox;

  const account = async () => {
    const { data, error } = await server.from("store_asaas_accounts").select("id,asaas_account_id,status,encrypted_api_key,creation_attempt_token")
      .eq("store_id", CHARGE_STORE).eq("environment", "sandbox").maybeSingle();
    if (error || !data || data.asaas_account_id !== CHARGE_ASAAS_ACCOUNT || data.status !== "active" || data.creation_attempt_token) {
      throw new Error("ASAAS_CHARGE_ACCOUNT_UNAVAILABLE");
    }
    return data;
  };
  const run = createChargeOperations({
    enabled,
    reconcileOnly: () => (issuing ? null : CHARGE_RECONCILIATION_ONLY),
    confirmOnly: () => simulation,
    scope: async (actor) => {
      const row = await account();
      const { error } = await server.rpc("_lock_asaas_customer_scope", { p_actor: actor, p_store_id: CHARGE_STORE, p_environment: "sandbox", p_account_id: row.id });
      if (error) throw new Error("ASAAS_CHARGE_SCOPE_BLOCKED");
      return row.id;
    },
    row: async (id): Promise<ChargeRow | null> => {
      const { data, error } = await server.from("store_charges")
        .select("id,store_asaas_account_id,store_asaas_customer_id,order_id,external_reference,attempt_token,reservation_state,status,provider_status,send_started_at,lease_expires_at,original_value,original_due_date,billing_type,asaas_payment_id,invoice_url,bank_slip_url,identification_field,bar_code,last_error_code")
        .eq("id", id).eq("store_id", CHARGE_STORE).eq("environment", "sandbox").maybeSingle();
      if (error) throw new Error("ASAAS_DATABASE_ERROR");
      const value = data ? toMoney(data.original_value) : null;
      if (!data || value === null) return null;
      const payer = await server.from("store_asaas_customers").select("asaas_customer_id,reservation_state")
        .eq("id", data.store_asaas_customer_id).eq("store_id", CHARGE_STORE).eq("environment", "sandbox").maybeSingle();
      if (payer.error) throw new Error("ASAAS_DATABASE_ERROR");
      return {
        id: data.id, accountId: data.store_asaas_account_id, orderId: data.order_id, reference: data.external_reference, token: data.attempt_token,
        state: data.reservation_state, status: data.status, providerStatus: data.provider_status, sent: data.send_started_at !== null,
        leaseExpiresAt: data.lease_expires_at, value, dueDate: data.original_due_date, billingType: data.billing_type, paymentId: data.asaas_payment_id,
        payerProviderId: payer.data?.reservation_state === "linked" ? payer.data.asaas_customer_id : null,
        invoiceUrl: data.invoice_url, bankSlipUrl: data.bank_slip_url, identificationField: data.identification_field, barCode: data.bar_code,
        lastErrorCode: data.last_error_code,
      };
    },
    sentCount: async () => {
      const { count, error } = await server.from("store_charges").select("id", { count: "exact", head: true })
        .eq("store_id", CHARGE_STORE).eq("environment", "sandbox").not("send_started_at", "is", null);
      if (error || typeof count !== "number") throw new Error("ASAAS_DATABASE_ERROR");
      return count;
    },
    preflightAuthorized: async (actor, row, authorizationId, hash) => {
      const { data, error } = await server.from("asaas_charge_send_authorizations").select("authorized_by,expires_at")
        .eq("id", authorizationId).eq("enabled", true).is("consumed_at", null).eq("store_id", CHARGE_STORE).eq("environment", "sandbox")
        .eq("store_asaas_account_id", row.accountId).eq("store_charge_id", row.id).eq("actor_id", actor)
        .eq("external_reference", row.reference).eq("attempt_token", row.token).eq("payload_hash", hash).maybeSingle();
      if (error || !data || Date.parse(data.expires_at) <= Date.now()) return false;
      const admin = await server.rpc("has_role", { _user_id: data.authorized_by, _role: "admin" });
      return !admin.error && admin.data === true;
    },
    rpc: async (name, args, asUser) => {
      // The Master authorization keeps auth.uid(); backend RPCs return only after their transaction committed.
      const { data, error } = await (asUser ? authenticated : server).rpc(name, args);
      if (error || !data || typeof data !== "object" || Array.isArray(data)) throw new Error("ASAAS_DATABASE_ERROR");
      return data as Record<string, unknown>;
    },
    transport: async (method, path, serializedBody) => {
      // Transport layer: while issuing is closed nothing but GET leaves this function.
      const simulated = simulation !== null && method === "POST" && path === CHARGE_SANDBOX_CONFIRMATION_PATH && serializedBody === CHARGE_SANDBOX_CONFIRMATION_BODY;
      if (!enabled() || (method !== "GET" && !issuing && !simulated) || (path === CHARGE_SANDBOX_CONFIRMATION_PATH && !simulated)) {
        throw new Error("ASAAS_CHARGE_PHASE_NOT_AUTHORIZED");
      }
      const row = await account();
      const master = Deno.env.get("ASAAS_SUBACCOUNT_ENCRYPTION_KEY");
      if (typeof row.encrypted_api_key !== "string" || !master) throw Object.assign(new Error("ASAAS_CREDENTIAL_NOT_CONFIGURED"), { code: "ASAAS_CREDENTIAL_NOT_CONFIGURED", httpStatus: null });
      let apiKey = "";
      try {
        apiKey = await decryptSubaccountApiKey(row.encrypted_api_key, master);
        // Audit without identifiers, credentials or provider payloads.
        console.info(JSON.stringify({ event: "asaas_charge_controlled_request", environment: "sandbox", method, endpoint: simulated ? "/sandbox/payment/confirm" : "/payments" }));
        return await asaasRequest({ environment: "sandbox", apiKey, method, path, serializedBody });
      } catch (caught) {
        const safe = sanitizeAsaasError(caught);
        throw Object.assign(new Error(safe.code), safe);
      } finally { apiKey = ""; }
    },
  });

  // ---- Phase 6.4.3: merchant scope (store owner). The store is always the signed-in user; no store id is accepted. ----
  let peek: Record<string, unknown> | null = null;
  if (req.method === "POST") {
    try { const raw: unknown = JSON.parse((await req.clone().text()).slice(0, 4_097)); peek = raw && typeof raw === "object" && !Array.isArray(raw) ? raw as Record<string, unknown> : null; }
    catch { peek = null; }
  }
  // ---- Phase 6.4.4: Master release of closed charges. Database only; the caller must be a platform administrator. ----
  if (peek?.scope === "master") {
    const bearer = req.headers.get("Authorization")?.match(/^Bearer\s+(\S+)$/i)?.[1];
    const claims = bearer ? await user.auth.getClaims(bearer).catch(() => null) : null;
    const actor = claims && !claims.error ? claims.data?.claims?.sub ?? null : null;
    if (typeof actor !== "string") return json({ ok: false, error: "not_authenticated" }, 401);
    try {
      const result = await handleMasterRelease(peek, actor, {
        enabled: () => MASTER_CHARGE_RELEASE_ENABLED === true && sandbox,
        isAdmin: async (id) => {
          const { data, error } = await server.rpc("has_role", { _user_id: id, _role: "admin" });
          return !error && data === true;
        },
        rpc: async (name, args) => {
          const { data, error } = await server.rpc(name, args);
          if (error || !data || typeof data !== "object" || Array.isArray(data)) throw new Error("ASAAS_DATABASE_ERROR");
          return data as Record<string, unknown>;
        },
      });
      return json(result.body, result.status);
    } catch { return json({ ok: false, error: "internal_error" }, 500); }
  }
  if (peek?.scope === "merchant") {
    const bearer = req.headers.get("Authorization")?.match(/^Bearer\s+(\S+)$/i)?.[1];
    const claims = bearer ? await user.auth.getClaims(bearer).catch(() => null) : null;
    const actor = claims && !claims.error ? claims.data?.claims?.sub ?? null : null;
    if (typeof actor !== "string") return json({ ok: false, error: "not_authenticated" }, 401);
    const open = () => MERCHANT_CHARGE_EXECUTION_ENABLED === true && sandbox;
    const fail = () => new Error("ASAAS_DATABASE_ERROR");
    const merchantAccount = async (store: string) => {
      const { data, error } = await server.from("store_asaas_accounts").select("id,asaas_account_id,status,encrypted_api_key,creation_attempt_token")
        .eq("store_id", store).eq("environment", "sandbox").maybeSingle();
      if (error) throw fail();
      return data && data.status === "active" && data.asaas_account_id && data.encrypted_api_key && !data.creation_attempt_token ? data : null;
    };
    // ---- Phase 6.4.4: cancellation, refund request and official follow-up of the store's own boleto. ----
    if (typeof peek.action === "string" && ["cancel", "refund", "check"].includes(peek.action)) {
      const cancelOpen = () => MERCHANT_CHARGE_CANCEL_EXECUTION_ENABLED === true && sandbox;
      const refundOpen = () => MERCHANT_CHARGE_REFUND_EXECUTION_ENABLED === true && sandbox;
      const PAYMENT_PATH = /^\/payments\/pay_[A-Za-z0-9_]{6,64}$/;
      const runLifecycle = createLifecycleOperations({
        cancelEnabled: cancelOpen,
        refundEnabled: refundOpen,
        accountId: async (store) => (await merchantAccount(store))?.id ?? null,
        ownsOrder: async (store, orderId) => {
          const { data, error } = await server.from("orders").select("id").eq("id", orderId).eq("store_owner_id", store).maybeSingle();
          if (error) throw fail();
          return !!data;
        },
        charge: async (store, orderId) => {
          const { data, error } = await server.from("store_charges").select("id,reservation_state,status,asaas_payment_id")
            .eq("store_id", store).eq("environment", "sandbox").eq("order_id", orderId).maybeSingle();
          if (error) throw fail();
          return data ? { id: data.id, state: data.reservation_state, status: data.status, paymentId: data.asaas_payment_id } : null;
        },
        openOperation: async (store, chargeId) => {
          const { data, error } = await server.from("asaas_charge_operations").select("id,kind,state")
            .eq("store_id", store).eq("environment", "sandbox").eq("store_charge_id", chargeId)
            .in("state", ["claimed", "unknown", "requested", "processing"]).maybeSingle();
          if (error) throw fail();
          return data ? { id: data.id, kind: data.kind, state: data.state } : null;
        },
        rpc: async (name, args) => {
          const { data, error } = await server.rpc(name, args);
          if (error || !data || typeof data !== "object" || Array.isArray(data)) throw fail();
          return data as Record<string, unknown>;
        },
        transport: async (store, method, path) => {
          // Transport layer: official reads while either action is open; the DELETE only with cancellation open and only
          // for the payment itself; the POST only with refund open and only for the boleto refund of that payment.
          const read = method === "GET" && (PAYMENT_PATH.test(path) || /^\/payments\/pay_[A-Za-z0-9_]{6,64}\/refunds\?offset=[0-9]{1,6}&limit=[0-9]{1,3}$/.test(path));
          const remove = method === "DELETE" && PAYMENT_PATH.test(path) && cancelOpen();
          const refund = method === "POST" && /^\/payments\/pay_[A-Za-z0-9_]{6,64}\/bankSlip\/refund$/.test(path) && refundOpen();
          if (!(cancelOpen() || refundOpen()) || !(read || remove || refund)) throw new Error("ASAAS_MERCHANT_LIFECYCLE_NOT_ENABLED");
          const row = await merchantAccount(store);
          const master = Deno.env.get("ASAAS_SUBACCOUNT_ENCRYPTION_KEY");
          if (!row || typeof row.encrypted_api_key !== "string" || !master) throw Object.assign(new Error("ASAAS_CREDENTIAL_NOT_CONFIGURED"), { code: "ASAAS_CREDENTIAL_NOT_CONFIGURED", httpStatus: null });
          let apiKey = "";
          try {
            apiKey = await decryptSubaccountApiKey(row.encrypted_api_key, master);
            console.info(JSON.stringify({ event: "asaas_merchant_lifecycle_request", environment: "sandbox", method, endpoint: refund ? "/payments/bankSlip/refund" : path.includes("/refunds") ? "/payments/refunds" : "/payments" }));
            return await asaasRequest({ environment: "sandbox", apiKey, method, path });
          } catch (caught) {
            const safe = sanitizeAsaasError(caught);
            throw Object.assign(new Error(safe.code), safe);
          } finally { apiKey = ""; }
        },
      });
      const allowed = peek.action === "cancel" ? cancelOpen() : peek.action === "refund" ? refundOpen() : cancelOpen() || refundOpen();
      try {
        const result = await handleMerchantLifecycle(peek, actor, allowed ? runLifecycle : null);
        return json(result.body, result.status);
      } catch { return json({ ok: false, error: "internal_error" }, 500); }
    }
    const payerRow = (row: Record<string, unknown> | null) => row ? { id: row.id as string, document: row.cpf_cnpj_normalized as string, reference: row.external_reference as string,
      token: row.attempt_token as string | null, state: row.reservation_state as string, sent: row.send_started_at !== null,
      leaseExpiresAt: row.lease_expires_at as string | null, providerId: row.asaas_customer_id as string | null, profileId: row.customer_profile_id as string | null } : null;
    const PAYER = "id,cpf_cnpj_normalized,external_reference,attempt_token,reservation_state,send_started_at,lease_expires_at,asaas_customer_id,customer_profile_id";
    const runMerchant = createMerchantOperations({
      enabled: open,
      accountId: async (store) => (await merchantAccount(store))?.id ?? null,
      order: async (store, orderId) => {
        const { data, error } = await server.from("orders").select("id,order_number,customer_id,customer_name").eq("id", orderId).eq("store_owner_id", store).maybeSingle();
        if (error) throw fail();
        if (!data) return null;
        let document: string | null = null;
        if (data.customer_id) {
          const profile = await server.from("customer_profiles").select("cpf_normalized").eq("id", data.customer_id).maybeSingle();
          if (profile.error) throw fail();
          document = typeof profile.data?.cpf_normalized === "string" && /^[0-9]{11}([0-9]{3})?$/.test(profile.data.cpf_normalized) ? profile.data.cpf_normalized : null;
        }
        return { id: data.id, number: data.order_number, customerId: data.customer_id, customerName: data.customer_name ?? "", profileDocument: document };
      },
      charge: async (store, orderId) => {
        const { data, error } = await server.from("store_charges")
          .select("id,store_asaas_customer_id,external_reference,attempt_token,reservation_state,status,send_started_at,lease_expires_at,original_value,original_due_date,asaas_payment_id,identification_field,last_error_code")
          .eq("store_id", store).eq("environment", "sandbox").eq("order_id", orderId).maybeSingle();
        if (error) throw fail();
        const value = data ? toMoney(data.original_value) : null;
        if (!data || value === null) return null;
        return { id: data.id, payerId: data.store_asaas_customer_id, reference: data.external_reference, token: data.attempt_token, state: data.reservation_state,
          status: data.status, sent: data.send_started_at !== null, leaseExpiresAt: data.lease_expires_at, value, dueDate: data.original_due_date,
          paymentId: data.asaas_payment_id, identificationField: data.identification_field, lastErrorCode: data.last_error_code };
      },
      payer: async (store, by) => {
        let id = by.id ?? null;
        if (!id && by.orderId) {
          const bound = await server.from("asaas_order_payer_associations").select("store_asaas_customer_id").eq("store_id", store).eq("environment", "sandbox").eq("order_id", by.orderId).maybeSingle();
          if (bound.error) throw fail();
          id = bound.data?.store_asaas_customer_id ?? null;
          if (!id) return null;
        }
        let query = server.from("store_asaas_customers").select(PAYER).eq("store_id", store).eq("environment", "sandbox");
        query = id ? query.eq("id", id) : by.profileId ? query.eq("customer_profile_id", by.profileId) : query.eq("cpf_cnpj_normalized", by.document ?? "");
        const { data, error } = await query.maybeSingle();
        if (error) throw fail();
        return payerRow(data as Record<string, unknown> | null);
      },
      rpc: async (name, args) => {
        const { data, error } = await server.rpc(name, args);
        if (error || !data || typeof data !== "object" || Array.isArray(data)) throw fail();
        return data as Record<string, unknown>;
      },
      transport: async (store, method, path, serializedBody) => {
        if (!open()) throw new Error("ASAAS_MERCHANT_ISSUE_NOT_ENABLED");
        const row = await merchantAccount(store);
        const master = Deno.env.get("ASAAS_SUBACCOUNT_ENCRYPTION_KEY");
        if (!row || typeof row.encrypted_api_key !== "string" || !master) throw Object.assign(new Error("ASAAS_CREDENTIAL_NOT_CONFIGURED"), { code: "ASAAS_CREDENTIAL_NOT_CONFIGURED", httpStatus: null });
        let apiKey = "";
        try {
          apiKey = await decryptSubaccountApiKey(row.encrypted_api_key, master);
          console.info(JSON.stringify({ event: "asaas_merchant_charge_request", environment: "sandbox", method, endpoint: path.startsWith("/customers") ? "/customers" : "/payments" }));
          return await asaasRequest({ environment: "sandbox", apiKey, method, path, serializedBody });
        } catch (caught) {
          const safe = sanitizeAsaasError(caught);
          throw Object.assign(new Error(safe.code), safe);
        } finally { apiKey = ""; }
      },
    });
    try {
      const result = await handleMerchantCharge(peek, actor, open() ? runMerchant : null);
      return json(result.body, result.status);
    } catch { return json({ ok: false, error: "internal_error" }, 500); }
  }

  try {
    const result = await handleAsaasManageCharge(req, {
      getUserId: async (jwt) => {
        const { data, error } = await user.auth.getClaims(jwt);
        return error ? null : data?.claims?.sub ?? null;
      },
      isAdmin: async (actor) => {
        const { data, error } = await server.rpc("has_role", { _user_id: actor, _role: "admin" });
        return !error && data === true;
      },
      run: enabled() ? run : null,
    });
    return json(result.body, result.status);
  } catch { return json({ ok: false, error: "internal_error" }, 500); }
});
