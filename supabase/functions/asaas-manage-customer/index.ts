import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders } from "npm:@supabase/supabase-js@2/cors";
import { CUSTOMER_ACCOUNT, CUSTOMER_STORE, handleAsaasManageCustomer, type CustomerDeps } from "./customer.ts";
import { CUSTOMER_EXTERNAL_EXECUTION_ENABLED, CUSTOMER_CONTROLLED_DEADLINE, assertControlledCustomerWindow, createCustomerOperations } from "./operations.ts";
import { asaasRequest } from "../_shared/asaasClient.ts";
import { decryptSubaccountApiKey } from "../_shared/asaasCrypto.ts";

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json" },
});

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const url = Deno.env.get("SUPABASE_URL"), anon = Deno.env.get("SUPABASE_ANON_KEY"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !key) return json({ ok: false, error: "auth_configuration_unavailable" }, 503);
  const user = createClient(url, anon, { auth: { persistSession: false, autoRefreshToken: false } });
  const server = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  const authenticated = createClient(url, anon, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false, autoRefreshToken: false } });
  const rpc = async (name: string, args: Record<string, unknown>) => {
    const { data, error } = await server.rpc(name, args);
    if (error) throw new Error("ASAAS_DATABASE_ERROR");
    return data;
  };
  const deps: CustomerDeps = {
    getUserId: async (jwt) => {
      const { data, error } = await user.auth.getClaims(jwt);
      return error ? null : data?.claims?.sub ?? null;
    },
    isAdmin: async (actor) => await rpc("has_role", { _user_id: actor, _role: "admin" }) === true,
    accountId: async () => {
      const { data, error } = await server.from("store_asaas_accounts").select("id")
        .eq("store_id", CUSTOMER_STORE).eq("environment", "sandbox").maybeSingle();
      if (error) throw new Error("ASAAS_DATABASE_ERROR");
      return data?.id ?? null;
    },
    assertScope: async (actor, account) => { await rpc("_lock_asaas_customer_scope", {
      p_actor: actor, p_store_id: CUSTOMER_STORE, p_environment: "sandbox", p_account_id: account,
    }); },
    hasCommercialLink: async (profile) => {
      const { data, error } = await server.from("store_customers").select("customer_id")
        .eq("store_owner_id", CUSTOMER_STORE).eq("customer_id", profile).maybeSingle();
      if (error) throw new Error("ASAAS_DATABASE_ERROR");
      return !!data;
    },
    findLocal: async (document, profile) => {
      let query = server.from("store_asaas_customers")
        .select("id,cpf_cnpj_normalized,customer_profile_id,store_asaas_account_id,reservation_state,asaas_customer_id,external_reference,send_started_at")
        .eq("store_id", CUSTOMER_STORE).eq("environment", "sandbox");
      query = profile ? query.or(`cpf_cnpj_normalized.eq.${document},customer_profile_id.eq.${profile}`) : query.eq("cpf_cnpj_normalized", document);
      const { data, error } = await query;
      if (error) throw new Error("ASAAS_DATABASE_ERROR");
      return (data ?? []).map((row) => ({ id: row.id, document: row.cpf_cnpj_normalized, profileId: row.customer_profile_id,
        accountId: row.store_asaas_account_id, state: row.reservation_state, providerId: row.asaas_customer_id,
        externalReference: row.external_reference, sent: row.send_started_at !== null }));
    },
  };
  const run = createCustomerOperations({
    enabled: () => CUSTOMER_EXTERNAL_EXECUTION_ENABLED,
    scope: async (actor) => {
      const account = await deps.accountId();
      if (!account) throw new Error("ASAAS_CUSTOMER_ACCOUNT_NOT_APPROVED");
      await deps.assertScope(actor, account);
      return account;
    },
    row: async (id) => {
      const { data, error } = await server.from("store_asaas_customers")
        .select("id,store_asaas_account_id,cpf_cnpj_normalized,external_reference,attempt_token,reservation_state,send_started_at,customer_profile_id,lease_expires_at")
        .eq("id", id).eq("store_id", CUSTOMER_STORE).eq("environment", "sandbox").maybeSingle();
      if (error) throw new Error("ASAAS_DATABASE_ERROR");
      if (!data || !data.attempt_token || !data.store_asaas_account_id) return null;
      return { id: data.id, accountId: data.store_asaas_account_id, document: data.cpf_cnpj_normalized,
        reference: data.external_reference, token: data.attempt_token, state: data.reservation_state,
        sent: data.send_started_at !== null, profileId: data.customer_profile_id, leaseExpiresAt: data.lease_expires_at };
    },
    preflightAuthorized: async (actor, row, authorizationId, hash) => {
      const { data, error } = await server.from("asaas_customer_send_authorizations")
        .select("authorized_by,expires_at").eq("id", authorizationId).eq("enabled", true).is("consumed_at", null)
        .eq("store_id", CUSTOMER_STORE).eq("environment", "sandbox").eq("store_asaas_account_id", row.accountId)
        .eq("store_asaas_customer_id", row.id).eq("actor_id", actor).eq("cpf_cnpj_normalized", row.document)
        .eq("external_reference", row.reference).eq("attempt_token", row.token).eq("payload_hash", hash).maybeSingle();
      if (error || !data || Date.parse(data.expires_at) <= Date.now()) return false;
      return await deps.isAdmin(data.authorized_by);
    },
    rpc: async (name, args, actor) => {
      // User-context admin RPCs retain auth.uid(); service-only claim returns after commit.
      const { data, error } = await (actor ? authenticated : server).rpc(name, args);
      if (error || !data) throw new Error("ASAAS_DATABASE_ERROR");
      return data;
    },
    transport: async (method, path, serializedBody) => {
      if (!CUSTOMER_EXTERNAL_EXECUTION_ENABLED || Date.now() >= CUSTOMER_CONTROLLED_DEADLINE)
        throw new Error("ASAAS_PHASE_52_NOT_AUTHORIZED");
      const { data, error } = await server.from("store_asaas_accounts").select("encrypted_api_key")
        .eq("store_id", CUSTOMER_STORE).eq("environment", "sandbox")
        .eq("asaas_account_id", CUSTOMER_ACCOUNT).eq("status", "active").maybeSingle();
      const master = Deno.env.get("ASAAS_SUBACCOUNT_ENCRYPTION_KEY");
      if (error || !data?.encrypted_api_key || !master) throw new Error("ASAAS_CREDENTIAL_NOT_CONFIGURED");
      const apiKey = await decryptSubaccountApiKey(data.encrypted_api_key, master);
      // Audit excludes document query parameters, credentials and provider payloads.
      console.info(JSON.stringify({ event: "asaas_customer_controlled_request", environment: "sandbox", method, endpoint: "/customers" }));
      return await asaasRequest({ environment: "sandbox", apiKey, method, path, serializedBody });
    },
  });
  deps.operations = { enabled: CUSTOMER_EXTERNAL_EXECUTION_ENABLED, run: async (actor, input) => {
    assertControlledCustomerWindow(actor, input);
    return await run(actor, input);
  } };
  try {
    const result = await handleAsaasManageCustomer(req, deps);
    return json(result.body, result.status);
  } catch { return json({ ok: false, error: "internal_error" }, 500); }
});