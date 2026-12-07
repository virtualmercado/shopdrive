-- ============================================================================
-- MIGRATION 0099: ASAAS BAAS HARDENING COMPLEMENTAR DAS FASES 1 A 5.2
-- Reutiliza os fundamentos dos Controles A, B e C1 da Migration 0098.
-- Sem mencao nominal a papeis internos da plataforma.
-- Validacao fail-closed por estrutura na mesma transacao.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. CONTROLE B: ASSERCOES POSITIVAS DE IDENTIDADE DO EXECUTOR
-- ----------------------------------------------------------------------------

-- Funcoes de backend: exclusivas para authenticator + service_role ou owner/superuser
CREATE OR REPLACE FUNCTION public._assert_asaas_backend_executor()
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_owner name; v_role text; v_origin name;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_catalog.pg_class c JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
    WHERE c.oid = 'public.store_asaas_accounts'::regclass;
  v_role := current_setting('role', true);
  v_origin := CASE WHEN coalesce(v_role, '') IN ('', 'none') THEN session_user ELSE v_role::name END;
  IF v_owner IS NULL OR current_user <> v_owner
     OR NOT (v_origin = v_owner
             OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = v_origin), false)
             OR (v_origin = 'service_role' AND (session_user = 'authenticator' OR session_user = v_owner
                 OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))) THEN
    RAISE EXCEPTION 'ASAAS_BACKEND_EXECUTOR_NOT_AUTHORIZED' USING ERRCODE = '42501';
  END IF;
END; $$;
REVOKE ALL ON FUNCTION public._assert_asaas_backend_executor() FROM PUBLIC, anon, authenticated, service_role;

-- Funcoes administrativas: authenticator + authenticated (com papel admin), authenticator + service_role, ou owner/superuser
CREATE OR REPLACE FUNCTION public._assert_asaas_admin_executor()
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_owner name; v_role text; v_origin name; v_uid uuid;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_catalog.pg_class c JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
    WHERE c.oid = 'public.store_asaas_accounts'::regclass;
  v_role := current_setting('role', true);
  v_origin := CASE WHEN coalesce(v_role, '') IN ('', 'none') THEN session_user ELSE v_role::name END;
  IF v_owner IS NULL OR current_user <> v_owner
     OR NOT (v_origin = v_owner
             OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = v_origin), false)
             OR (v_origin = 'authenticated' AND (session_user = 'authenticator' OR session_user = v_owner
                 OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))
             OR (v_origin = 'service_role' AND (session_user = 'authenticator' OR session_user = v_owner
                 OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))) THEN
    RAISE EXCEPTION 'ASAAS_ADMIN_EXECUTOR_NOT_AUTHORIZED' USING ERRCODE = '42501';
  END IF;
  v_uid := auth.uid();
  IF v_origin = 'authenticated' THEN
    IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
      RAISE EXCEPTION 'ASAAS_ADMIN_FORBIDDEN' USING ERRCODE = '42501';
    END IF;
  END IF;
END; $$;
REVOKE ALL ON FUNCTION public._assert_asaas_admin_executor() FROM PUBLIC, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. CONTROLE A: GATILHO DE GUARDA CONTRA ESCRITAS DIRETAS NAS 6 TABELAS
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public._guard_asaas_core_writer()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_owner name; v_role text; v_origin name;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_catalog.pg_class c JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
    WHERE c.oid = TG_RELID;
  IF v_owner IS NULL OR (current_user <> v_owner
       AND NOT coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = current_user), false)) THEN
    RAISE EXCEPTION 'ASAAS_DIRECT_WRITE_BLOCKED' USING ERRCODE = '42501';
  END IF;

  -- Acao referencial legitima ON DELETE SET NULL em customer_profile_id de store_asaas_customers
  IF TG_LEVEL = 'ROW' AND TG_OP = 'UPDATE' AND TG_RELID = 'public.store_asaas_customers'::regclass THEN
    IF OLD.customer_profile_id IS NOT NULL AND NEW.customer_profile_id IS NULL
       AND (to_jsonb(NEW) - 'customer_profile_id') = (to_jsonb(OLD) - 'customer_profile_id')
       AND NOT EXISTS (SELECT 1 FROM public.customer_profiles p WHERE p.id = OLD.customer_profile_id) THEN
      RETURN NEW;
    END IF;
  END IF;

  v_role := current_setting('role', true);
  v_origin := CASE WHEN coalesce(v_role, '') IN ('', 'none') THEN session_user ELSE v_role::name END;
  IF NOT (v_origin = v_owner
          OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = v_origin), false)
          OR (v_origin IN ('service_role', 'authenticated') AND (session_user = 'authenticator' OR session_user = v_owner
              OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))) THEN
    RAISE EXCEPTION 'ASAAS_DIRECT_WRITE_BLOCKED' USING ERRCODE = '42501';
  END IF;

  IF TG_LEVEL = 'STATEMENT' THEN RETURN NULL; END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_asaas_core_writer() FROM PUBLIC, anon, authenticated, service_role;

-- 2.1 Anexacao dos gatilhos a00 nas 6 tabelas
DROP TRIGGER IF EXISTS a00_asaas_account_writer_row ON public.store_asaas_accounts;
DROP TRIGGER IF EXISTS a00_asaas_account_writer_stmt ON public.store_asaas_accounts;
CREATE TRIGGER a00_asaas_account_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.store_asaas_accounts
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_account_writer_stmt
  BEFORE INSERT OR DELETE OR TRUNCATE ON public.store_asaas_accounts
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

DROP TRIGGER IF EXISTS a00_asaas_customer_writer_row ON public.store_asaas_customers;
DROP TRIGGER IF EXISTS a00_asaas_customer_writer_stmt ON public.store_asaas_customers;
CREATE TRIGGER a00_asaas_customer_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.store_asaas_customers
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_customer_writer_stmt
  BEFORE INSERT OR DELETE OR TRUNCATE ON public.store_asaas_customers
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

DROP TRIGGER IF EXISTS a00_asaas_subaccount_auth_writer_row ON public.asaas_subaccount_creation_authorizations;
DROP TRIGGER IF EXISTS a00_asaas_subaccount_auth_writer_stmt ON public.asaas_subaccount_creation_authorizations;
CREATE TRIGGER a00_asaas_subaccount_auth_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_subaccount_creation_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_subaccount_auth_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_subaccount_creation_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

DROP TRIGGER IF EXISTS a00_asaas_customer_auth_writer_row ON public.asaas_customer_send_authorizations;
DROP TRIGGER IF EXISTS a00_asaas_customer_auth_writer_stmt ON public.asaas_customer_send_authorizations;
CREATE TRIGGER a00_asaas_customer_auth_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_customer_send_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_customer_auth_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_customer_send_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

DROP TRIGGER IF EXISTS a00_asaas_webhook_event_writer_row ON public.asaas_webhook_events;
DROP TRIGGER IF EXISTS a00_asaas_webhook_event_writer_stmt ON public.asaas_webhook_events;
CREATE TRIGGER a00_asaas_webhook_event_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_webhook_events
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_webhook_event_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_webhook_events
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

DROP TRIGGER IF EXISTS a00_asaas_ui_access_writer_row ON public.asaas_baas_ui_access;
DROP TRIGGER IF EXISTS a00_asaas_ui_access_writer_stmt ON public.asaas_baas_ui_access;
CREATE TRIGGER a00_asaas_ui_access_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_baas_ui_access
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_ui_access_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_baas_ui_access
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

-- 2.2 Bloqueio de TRUNCATE em todas as 6 tabelas
DROP TRIGGER IF EXISTS trg_store_asaas_accounts_no_truncate ON public.store_asaas_accounts;
CREATE TRIGGER trg_store_asaas_accounts_no_truncate
  BEFORE TRUNCATE ON public.store_asaas_accounts
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

DROP TRIGGER IF EXISTS trg_store_asaas_customers_no_truncate ON public.store_asaas_customers;
CREATE TRIGGER trg_store_asaas_customers_no_truncate
  BEFORE TRUNCATE ON public.store_asaas_customers
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

DROP TRIGGER IF EXISTS trg_asaas_subaccount_creation_auth_no_truncate ON public.asaas_subaccount_creation_authorizations;
CREATE TRIGGER trg_asaas_subaccount_creation_auth_no_truncate
  BEFORE TRUNCATE ON public.asaas_subaccount_creation_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

DROP TRIGGER IF EXISTS trg_asaas_customer_send_auth_no_truncate ON public.asaas_customer_send_authorizations;
CREATE TRIGGER trg_asaas_customer_send_auth_no_truncate
  BEFORE TRUNCATE ON public.asaas_customer_send_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

DROP TRIGGER IF EXISTS trg_asaas_webhook_events_no_truncate ON public.asaas_webhook_events;
CREATE TRIGGER trg_asaas_webhook_events_no_truncate
  BEFORE TRUNCATE ON public.asaas_webhook_events
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

DROP TRIGGER IF EXISTS trg_asaas_baas_ui_access_no_truncate ON public.asaas_baas_ui_access;
CREATE TRIGGER trg_asaas_baas_ui_access_no_truncate
  BEFORE TRUNCATE ON public.asaas_baas_ui_access
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- 2.3 Revogacao de privilegios de escrita direta
REVOKE ALL ON public.store_asaas_accounts, public.store_asaas_customers,
  public.asaas_subaccount_creation_authorizations, public.asaas_customer_send_authorizations,
  public.asaas_webhook_events, public.asaas_baas_ui_access FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT ON public.store_asaas_accounts, public.store_asaas_customers,
  public.asaas_subaccount_creation_authorizations, public.asaas_customer_send_authorizations,
  public.asaas_webhook_events TO service_role;

GRANT SELECT ON public.asaas_baas_ui_access TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. ATUALIZACAO DAS FUNCOES COM ASSERCOES DE EXECUTOR (CONTROLE B)
-- ----------------------------------------------------------------------------

-- 3.1 Funcoes Administrativas

CREATE OR REPLACE FUNCTION public.admin_set_asaas_homologation_ui_access(
  p_store_id uuid,
  p_enabled boolean,
  p_notes text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  v_uid uuid;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  v_uid := auth.uid();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;

  IF p_store_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_store_id) THEN
    RAISE EXCEPTION 'Loja não encontrada.' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.asaas_baas_ui_access (store_id, enabled, notes, updated_by, updated_at)
  VALUES (p_store_id, COALESCE(p_enabled, false), p_notes, v_uid, clock_timestamp())
  ON CONFLICT (store_id) DO UPDATE SET
    enabled = EXCLUDED.enabled,
    notes = COALESCE(EXCLUDED.notes, public.asaas_baas_ui_access.notes),
    updated_by = v_uid,
    updated_at = clock_timestamp();

  RETURN jsonb_build_object(
    'ok', true,
    'storeId', p_store_id,
    'enabled', COALESCE(p_enabled, false)
  );
END; $$;
REVOKE ALL ON FUNCTION public.admin_set_asaas_homologation_ui_access(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_asaas_homologation_ui_access(uuid, boolean, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_authorize_asaas_subaccount_creation(
  p_store_id uuid, p_actor_id uuid, p_expires_at timestamptz
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_id uuid; v_actor uuid;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  v_actor := auth.uid();
  IF v_actor IS NULL OR NOT public.has_role(v_actor, 'admin') THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF p_expires_at IS NULL OR p_expires_at <= clock_timestamp() OR p_expires_at > clock_timestamp() + interval '1 hour'
     OR p_actor_id IS NULL OR NOT public.can_actor_manage_marca_store(p_actor_id, p_store_id) THEN
    RAISE EXCEPTION 'invalid_authorization' USING ERRCODE = '22023';
  END IF;
  PERFORM 1 FROM public.profiles WHERE id = p_store_id AND deleted_at IS NULL AND account_status = 'active' FOR UPDATE;
  IF NOT FOUND OR EXISTS (SELECT 1 FROM public.store_asaas_accounts WHERE store_id = p_store_id AND environment = 'sandbox') THEN
    RAISE EXCEPTION 'reconciliation_required' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_subaccount_creation_authorizations
             WHERE store_id = p_store_id AND enabled AND consumed_at IS NULL AND expires_at > clock_timestamp()) THEN
    RAISE EXCEPTION 'authorization_already_exists' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.asaas_subaccount_creation_authorizations(store_id, actor_id, authorized_by, enabled, expires_at)
  VALUES (p_store_id, p_actor_id, v_actor, true, p_expires_at) RETURNING id INTO v_id;
  RETURN jsonb_build_object('authorizationId', v_id, 'storeId', p_store_id, 'environment', 'sandbox');
END; $$;
REVOKE ALL ON FUNCTION public.admin_authorize_asaas_subaccount_creation(uuid, uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_authorize_asaas_subaccount_creation(uuid, uuid, timestamptz) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_authorize_asaas_customer_send(
  p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid,
  p_actor_id uuid, p_document text, p_external_reference text, p_attempt_token uuid,
  p_payload_hash text, p_expires_at timestamptz
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  v_admin uuid;
  c public.store_asaas_customers%ROWTYPE;
  v_id uuid;
  v_now timestamptz;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  v_admin := auth.uid();
  IF v_admin IS NULL OR NOT public.has_role(v_admin, 'admin')
     OR p_actor_id IS NULL OR NOT public.has_role(p_actor_id, 'admin') THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(v_admin, p_store_id, p_environment, p_account_id);
  IF p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$'
     OR p_customer_id IS NULL OR p_attempt_token IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id
      AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  v_now := clock_timestamp();
  IF p_expires_at IS NULL OR p_expires_at <= v_now OR p_expires_at > v_now + interval '1 hour'
     OR NOT FOUND OR c.reservation_state IS DISTINCT FROM 'reserved'
     OR c.send_started_at IS NOT NULL OR c.asaas_customer_id IS NOT NULL
     OR c.lease_expires_at IS NULL OR c.lease_expires_at <= v_now
     OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document
     OR c.external_reference IS DISTINCT FROM p_external_reference
     OR c.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  UPDATE public.asaas_customer_send_authorizations
    SET enabled = false
    WHERE store_asaas_customer_id = c.id AND enabled AND consumed_at IS NULL AND expires_at <= v_now;
  IF EXISTS (
    SELECT 1 FROM public.asaas_customer_send_authorizations
    WHERE store_asaas_customer_id = c.id AND enabled AND consumed_at IS NULL AND expires_at > v_now
  ) THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_AUTHORIZATION_EXISTS' USING ERRCODE = '22023';
  END IF;
  UPDATE public.store_asaas_customers SET lease_expires_at = p_expires_at WHERE id = c.id;
  INSERT INTO public.asaas_customer_send_authorizations (
    store_id, environment, store_asaas_account_id, store_asaas_customer_id,
    authorized_by, actor_id, cpf_cnpj_normalized, external_reference,
    attempt_token, payload_hash, enabled, expires_at
  ) VALUES (
    p_store_id, p_environment, p_account_id, c.id,
    v_admin, p_actor_id, c.cpf_cnpj_normalized, c.external_reference,
    c.attempt_token, p_payload_hash, true, p_expires_at
  ) RETURNING id INTO v_id;
  RETURN jsonb_build_object(
    'authorizationId', v_id,
    'storeId', p_store_id,
    'environment', p_environment,
    'customerId', c.id,
    'externalReference', c.external_reference,
    'expiresAt', p_expires_at
  );
END; $$;
REVOKE ALL ON FUNCTION public.admin_authorize_asaas_customer_send(uuid, text, uuid, uuid, uuid, text, text, uuid, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_authorize_asaas_customer_send(uuid, text, uuid, uuid, uuid, text, text, uuid, text, timestamptz) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_recover_asaas_customer_reservation(
  p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid,
  p_actor_id uuid, p_document text, p_external_reference text, p_attempt_token uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  v_admin uuid;
  c public.store_asaas_customers%ROWTYPE;
  v_now timestamptz;
  v_attempt_token uuid;
  v_lease_expires_at timestamptz;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  v_admin := auth.uid();
  IF v_admin IS NULL OR NOT public.has_role(v_admin, 'admin')
     OR p_actor_id IS NULL OR NOT public.has_role(p_actor_id, 'admin') THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(v_admin, p_store_id, p_environment, p_account_id);
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id
      AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  v_now := clock_timestamp();
  IF NOT FOUND OR c.reservation_state IS DISTINCT FROM 'reserved'
     OR c.send_started_at IS NOT NULL OR c.asaas_customer_id IS NOT NULL
     OR c.lease_expires_at IS NULL OR c.lease_expires_at > v_now
     OR c.attempt_token IS DISTINCT FROM p_attempt_token
     OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document
     OR c.external_reference IS DISTINCT FROM p_external_reference THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_RECOVERY_BLOCKED' USING ERRCODE = '22023';
  END IF;
  UPDATE public.asaas_customer_send_authorizations
    SET enabled = false
    WHERE store_asaas_customer_id = c.id AND enabled AND consumed_at IS NULL;
  v_attempt_token := gen_random_uuid();
  v_lease_expires_at := clock_timestamp() + interval '15 minutes';
  UPDATE public.store_asaas_customers
    SET attempt_token = v_attempt_token,
        lease_expires_at = v_lease_expires_at,
        last_error_code = NULL
    WHERE id = c.id;
  RETURN jsonb_build_object(
    'state', 'recovered',
    'customerId', c.id,
    'externalReference', c.external_reference,
    'attemptToken', v_attempt_token,
    'leaseExpiresAt', v_lease_expires_at
  );
END; $$;
REVOKE ALL ON FUNCTION public.admin_recover_asaas_customer_reservation(uuid, text, uuid, uuid, uuid, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_recover_asaas_customer_reservation(uuid, text, uuid, uuid, uuid, text, text, uuid) TO authenticated, service_role;

-- 3.2 Funcao de Consulta do Lojista
CREATE OR REPLACE FUNCTION public.get_my_asaas_homologation_ui_access(
  p_store_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  v_owner name; v_role text; v_origin name;
  v_uid uuid := auth.uid();
  v_store_id uuid;
  v_enabled boolean := false;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_catalog.pg_class c JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
    WHERE c.oid = 'public.asaas_baas_ui_access'::regclass;
  v_role := current_setting('role', true);
  v_origin := CASE WHEN coalesce(v_role, '') IN ('', 'none') THEN session_user ELSE v_role::name END;
  IF NOT (v_origin = v_owner
          OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = v_origin), false)
          OR (v_origin IN ('authenticated', 'service_role') AND (session_user = 'authenticator' OR session_user = v_owner
              OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))) THEN
    RETURN jsonb_build_object('enabled', false, 'mode', 'homologation_only');
  END IF;

  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('enabled', false, 'mode', 'homologation_only');
  END IF;

  v_store_id := COALESCE(p_store_id, v_uid);

  IF v_store_id <> v_uid AND NOT public.can_actor_manage_marca_store(v_uid, v_store_id) THEN
    RETURN jsonb_build_object('enabled', false, 'mode', 'homologation_only');
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.asaas_baas_ui_access a
    JOIN public.profiles p ON p.id = a.store_id
    WHERE a.store_id = v_store_id
      AND a.enabled = true
      AND p.account_status = 'active'
  ) INTO v_enabled;

  RETURN jsonb_build_object(
    'enabled', v_enabled,
    'mode', 'homologation_only',
    'storeId', v_store_id
  );
END; $$;
REVOKE ALL ON FUNCTION public.get_my_asaas_homologation_ui_access(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_asaas_homologation_ui_access(uuid) TO authenticated, service_role;

-- 3.3 Funcoes Exclusivas do Backend

CREATE OR REPLACE FUNCTION public._lock_asaas_customer_scope(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE;
BEGIN
  -- Permite backend service_role ou authenticated admin legitimo
  PERFORM public._assert_asaas_admin_executor();

  IF p_actor IS NULL OR NOT public.has_role(p_actor, 'admin') THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  IF p_environment IS DISTINCT FROM 'sandbox'
     OR p_store_id IS DISTINCT FROM '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO a FROM public.store_asaas_accounts
    WHERE id = p_account_id AND store_id = p_store_id AND environment = p_environment FOR UPDATE;
  IF NOT FOUND OR a.asaas_account_id IS DISTINCT FROM '111ce0e7-8dd0-4348-97bd-4b25add64fb0'
    OR a.status IS DISTINCT FROM 'active'
    OR a.commercial_status IS DISTINCT FROM 'APPROVED' OR a.bank_account_status IS DISTINCT FROM 'APPROVED'
    OR a.document_status IS DISTINCT FROM 'APPROVED' OR a.general_approval_status IS DISTINCT FROM 'APPROVED'
    OR nullif(btrim(a.encrypted_api_key),'') IS NULL
    OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id=p_store_id AND deleted_at IS NULL AND account_status='active') THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_ACCOUNT_NOT_APPROVED' USING ERRCODE = '42501';
  END IF;
END; $$;
REVOKE ALL ON FUNCTION public._lock_asaas_customer_scope(uuid,uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._lock_asaas_customer_scope(uuid,uuid,text,uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.begin_asaas_subaccount_creation(
  p_actor uuid, p_store_id uuid, p_webhook_token_hash text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  RETURN jsonb_build_object('state', 'creation_not_authorized');
END; $$;
REVOKE ALL ON FUNCTION public.begin_asaas_subaccount_creation(uuid,uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.begin_asaas_subaccount_creation(uuid,uuid,text) TO service_role;

CREATE OR REPLACE FUNCTION public.begin_asaas_subaccount_creation(
  p_actor uuid, p_store_id uuid, p_webhook_token_hash text, p_authorization_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  r public.store_asaas_accounts%ROWTYPE;
  v_attempt uuid;
  g public.asaas_subaccount_creation_authorizations%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  IF p_actor IS NULL OR p_store_id IS NULL OR p_webhook_token_hash IS NULL OR p_webhook_token_hash !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  IF NOT public.can_actor_manage_marca_store(p_actor, p_store_id) THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;

  PERFORM 1 FROM public.profiles
    WHERE id = p_store_id AND deleted_at IS NULL AND coalesce(account_status, 'active') = 'active'
    FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'forbidden'); END IF;
  IF NOT public.can_actor_manage_marca_store(p_actor, p_store_id) THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;

  SELECT * INTO r FROM public.store_asaas_accounts
    WHERE store_id = p_store_id AND environment = 'sandbox'
    FOR UPDATE;

  IF FOUND THEN
    IF r.status = 'pending_creation' AND r.creation_lease_expires_at > clock_timestamp() THEN
      RETURN jsonb_build_object('state', 'creation_in_progress');
    END IF;
    IF r.asaas_account_id IS NOT NULL OR r.status NOT IN ('pending_creation', 'error') THEN
      RETURN jsonb_build_object('state', 'existing', 'account', jsonb_build_object(
        'storeId', r.store_id, 'environment', r.environment, 'status', r.status,
        'accountId', r.asaas_account_id, 'commercialStatus', r.commercial_status,
        'bankAccountStatus', r.bank_account_status, 'documentStatus', r.document_status,
        'generalApprovalStatus', r.general_approval_status, 'lastSyncAt', r.last_sync_at,
        'lastErrorCode', r.last_error_code
      ));
    END IF;
    RETURN jsonb_build_object('state', 'reconciliation_required');
  END IF;

  SELECT * INTO g FROM public.asaas_subaccount_creation_authorizations
    WHERE id = p_authorization_id AND store_id = p_store_id AND actor_id = p_actor
    FOR UPDATE;
  IF NOT FOUND OR NOT g.enabled OR g.consumed_at IS NOT NULL OR g.expires_at <= clock_timestamp()
    OR NOT public.has_role(g.authorized_by, 'admin') THEN
    RETURN jsonb_build_object('state', 'creation_not_authorized');
  END IF;
  v_attempt := g.attempt_token;
  UPDATE public.asaas_subaccount_creation_authorizations SET consumed_at = clock_timestamp(), enabled = false WHERE id = g.id;
  INSERT INTO public.store_asaas_accounts(store_id, environment, status, creation_attempt_token, creation_lease_expires_at, webhook_token_hash)
    VALUES(p_store_id, 'sandbox', 'pending_creation', v_attempt, clock_timestamp() + interval '2 minutes', p_webhook_token_hash);

  RETURN jsonb_build_object('state', 'claimed', 'attemptToken', v_attempt);
END; $$;
REVOKE ALL ON FUNCTION public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.capture_asaas_subaccount_credentials(
  p_attempt_token uuid, p_asaas_account_id text, p_wallet_id text,
  p_account_number text, p_encrypted_api_key text, p_api_key_fingerprint text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE r public.store_asaas_accounts%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  IF p_attempt_token IS NULL OR nullif(btrim(p_asaas_account_id), '') IS NULL
    OR nullif(btrim(p_wallet_id), '') IS NULL OR nullif(btrim(p_encrypted_api_key), '') IS NULL
    OR p_api_key_fingerprint !~ '^sha256:[a-f0-9]{64}$' THEN RETURN false; END IF;
  SELECT * INTO r FROM public.store_asaas_accounts
    WHERE creation_attempt_token = p_attempt_token AND environment = 'sandbox'
      AND status = 'pending_creation' AND creation_lease_expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  UPDATE public.store_asaas_accounts SET
    asaas_account_id = p_asaas_account_id, wallet_id = p_wallet_id,
    account_number = nullif(btrim(p_account_number), ''),
    encrypted_api_key = p_encrypted_api_key, api_key_fingerprint = p_api_key_fingerprint,
    status = 'under_review', last_error_code = NULL,
    creation_lease_expires_at = clock_timestamp() + interval '2 minutes'
  WHERE id = r.id;
  RETURN true;
END; $$;
REVOKE ALL ON FUNCTION public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.complete_asaas_subaccount_creation(
  p_attempt_token uuid, p_commercial_status text, p_bank_account_status text,
  p_document_status text, p_general_approval_status text, p_status text, p_last_error_code text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE r public.store_asaas_accounts%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  IF p_attempt_token IS NULL OR p_status NOT IN ('awaiting_documents','under_review','active','rejected') THEN
    RETURN false;
  END IF;
  SELECT * INTO r FROM public.store_asaas_accounts
    WHERE creation_attempt_token = p_attempt_token AND environment = 'sandbox'
      AND status IN ('under_review','awaiting_documents','active','rejected')
      AND encrypted_api_key IS NOT NULL
    FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  UPDATE public.store_asaas_accounts SET
    commercial_status = p_commercial_status, bank_account_status = p_bank_account_status,
    document_status = p_document_status, general_approval_status = p_general_approval_status,
    status = p_status, last_sync_at = CASE WHEN p_last_error_code IS NULL THEN clock_timestamp() ELSE last_sync_at END,
    last_error_code = p_last_error_code, creation_attempt_token = NULL,
    creation_lease_expires_at = NULL, status_revision = status_revision + 1
  WHERE id = r.id;
  RETURN true;
END; $$;
REVOKE ALL ON FUNCTION public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.fail_asaas_subaccount_creation(
  p_attempt_token uuid, p_error_code text, p_asaas_account_id text,
  p_wallet_id text, p_account_number text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE r public.store_asaas_accounts%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  IF p_attempt_token IS NULL OR nullif(btrim(p_error_code), '') IS NULL THEN RETURN false; END IF;
  SELECT * INTO r FROM public.store_asaas_accounts
    WHERE creation_attempt_token = p_attempt_token AND environment = 'sandbox'
      AND status = 'pending_creation'
    FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  IF r.asaas_account_id IS NOT NULL AND r.asaas_account_id IS DISTINCT FROM p_asaas_account_id THEN RETURN false; END IF;
  UPDATE public.store_asaas_accounts SET
    status = 'error', last_error_code = p_error_code,
    asaas_account_id = coalesce(r.asaas_account_id, nullif(btrim(p_asaas_account_id), '')),
    wallet_id = coalesce(r.wallet_id, nullif(btrim(p_wallet_id), '')),
    account_number = coalesce(r.account_number, nullif(btrim(p_account_number), '')),
    creation_attempt_token = NULL, creation_lease_expires_at = NULL
  WHERE id = r.id;
  RETURN true;
END; $$;
REVOKE ALL ON FUNCTION public.fail_asaas_subaccount_creation(uuid,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fail_asaas_subaccount_creation(uuid,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.apply_asaas_account_webhook(
  p_store_id uuid, p_webhook_token_hash text, p_event_id text, p_event_type text,
  p_account_id text, p_payload jsonb, p_commercial_status text, p_bank_account_status text,
  p_document_status text, p_general_approval_status text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; e public.asaas_webhook_events%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  SELECT * INTO a FROM public.store_asaas_accounts
    WHERE store_id = p_store_id AND environment = 'sandbox' AND webhook_token_hash = p_webhook_token_hash
    FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'unauthorized'); END IF;
  IF nullif(btrim(p_event_id), '') IS NULL OR nullif(btrim(p_account_id), '') IS NULL
     OR p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
    RETURN jsonb_build_object('state', 'invalid_event');
  END IF;
  INSERT INTO public.asaas_webhook_events(event_id, account_id, event_type, store_id, payload_sanitized, processing_status)
  VALUES(p_event_id, p_account_id, p_event_type, p_store_id, p_payload, 'received') ON CONFLICT(event_id) DO NOTHING;
  SELECT * INTO e FROM public.asaas_webhook_events WHERE event_id = p_event_id FOR UPDATE;
  IF e.store_id IS DISTINCT FROM p_store_id OR e.account_id IS DISTINCT FROM p_account_id OR e.event_type IS DISTINCT FROM p_event_type THEN
    RETURN jsonb_build_object('state', 'unauthorized');
  END IF;
  IF e.processing_status IN ('processed', 'ignored') THEN RETURN jsonb_build_object('state', 'duplicate'); END IF;
  IF a.asaas_account_id IS NULL OR a.encrypted_api_key IS NULL OR a.creation_attempt_token IS NOT NULL THEN
    RETURN jsonb_build_object('state', 'deferred');
  END IF;
  IF a.asaas_account_id <> p_account_id OR p_event_type NOT LIKE 'ACCOUNT_STATUS\_%' ESCAPE '\' THEN
    UPDATE public.asaas_webhook_events SET processing_status = 'ignored', processed_at = clock_timestamp(),
      error_code = 'ASAAS_ACCOUNT_MISMATCH_OR_UNSUPPORTED_EVENT' WHERE id = e.id;
    RETURN jsonb_build_object('state', 'ignored');
  END IF;
  RETURN jsonb_build_object('state', 'reconciliation_required');
END; $$;
REVOKE ALL ON FUNCTION public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.reconcile_asaas_account_events(
  p_store_id uuid, p_account_id text, p_webhook_token_hash text, p_expected_revision bigint,
  p_through timestamptz, p_commercial_status text, p_bank_account_status text,
  p_document_status text, p_general_approval_status text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; v_count integer;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  SELECT * INTO a FROM public.store_asaas_accounts WHERE store_id = p_store_id AND environment = 'sandbox' FOR UPDATE;
  IF NOT FOUND OR a.asaas_account_id IS DISTINCT FROM p_account_id OR a.webhook_token_hash IS DISTINCT FROM p_webhook_token_hash
    OR a.encrypted_api_key IS NULL OR (a.creation_attempt_token IS NOT NULL AND coalesce(a.creation_lease_expires_at, clock_timestamp() + interval '1 minute') > clock_timestamp()) THEN
    RETURN jsonb_build_object('state', 'deferred');
  END IF;
  IF a.status_revision IS DISTINCT FROM p_expected_revision THEN RETURN jsonb_build_object('state', 'stale_observation'); END IF;
  IF p_through IS NULL OR p_through > clock_timestamp() OR p_general_approval_status IS NULL
    OR p_general_approval_status NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED')
    OR coalesce(p_commercial_status, 'PENDING') NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED')
    OR coalesce(p_bank_account_status, 'PENDING') NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED')
    OR coalesce(p_document_status, 'PENDING') NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED') THEN
    RETURN jsonb_build_object('state', 'deferred');
  END IF;
  UPDATE public.asaas_webhook_events SET processing_status = CASE WHEN account_id = p_account_id AND event_type LIKE 'ACCOUNT_STATUS\_%' ESCAPE '\' THEN 'processed' ELSE 'ignored' END,
    processed_at = clock_timestamp(), error_code = CASE WHEN account_id = p_account_id THEN NULL ELSE 'ASAAS_ACCOUNT_MISMATCH' END
  WHERE store_id = p_store_id AND processing_status IN ('received', 'error') AND received_at <= p_through;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count = 0 THEN RETURN jsonb_build_object('state', 'duplicate'); END IF;
  UPDATE public.store_asaas_accounts SET commercial_status = p_commercial_status, bank_account_status = p_bank_account_status,
    document_status = p_document_status, general_approval_status = p_general_approval_status,
    status = public._asaas_derive_account_status(p_commercial_status, p_bank_account_status, p_document_status, p_general_approval_status),
    last_sync_at = clock_timestamp(), last_error_code = NULL, status_revision = status_revision + 1,
    creation_attempt_token = NULL, creation_lease_expires_at = NULL WHERE id = a.id;
  RETURN jsonb_build_object('state', 'processed', 'events', v_count);
END; $$;
REVOKE ALL ON FUNCTION public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.reserve_asaas_customer(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_document text, p_name text, p_customer_profile_id uuid DEFAULT NULL,
  p_email text DEFAULT NULL, p_phone text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE c public.store_asaas_customers%ROWTYPE; v_matches uuid[];
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_document IS NULL OR p_document !~ '^[0-9]{11}([0-9]{3})?$' OR nullif(btrim(p_name), '') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_IDENTITY' USING ERRCODE = '22023';
  END IF;
  IF p_customer_profile_id IS NOT NULL THEN
    PERFORM 1 FROM public.customer_profiles WHERE id = p_customer_profile_id FOR KEY SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'ASAAS_CUSTOMER_COMMERCIAL_SCOPE_BLOCKED' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM public.store_customers
      WHERE customer_id = p_customer_profile_id AND store_owner_id = p_store_id FOR KEY SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'ASAAS_CUSTOMER_COMMERCIAL_SCOPE_BLOCKED' USING ERRCODE = '42501';
    END IF;
  END IF;
  SELECT array_agg(m.id) INTO v_matches FROM (
    SELECT id FROM public.store_asaas_customers WHERE store_id = p_store_id AND environment = p_environment
      AND (cpf_cnpj_normalized = p_document OR (p_customer_profile_id IS NOT NULL AND customer_profile_id = p_customer_profile_id))
    ORDER BY id FOR UPDATE
  ) m;
  IF coalesce(cardinality(v_matches), 0) > 1 THEN
    RETURN jsonb_build_object('state', 'identity_conflict');
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers WHERE id = v_matches[1] FOR UPDATE;
  IF FOUND THEN
    IF c.store_asaas_account_id IS DISTINCT FROM p_account_id OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document
      OR (p_customer_profile_id IS NOT NULL AND c.customer_profile_id IS DISTINCT FROM p_customer_profile_id) THEN
      RETURN jsonb_build_object('state', 'identity_conflict');
    END IF;
    IF c.reservation_state = 'linked' THEN
      RETURN jsonb_build_object('state', 'existing', 'customerId', c.id, 'asaasCustomerId', c.asaas_customer_id, 'externalReference', c.external_reference);
    END IF;
    RETURN jsonb_build_object('state', CASE WHEN c.send_started_at IS NOT NULL THEN 'reconciliation_required' ELSE 'reservation_exists' END,
      'customerId', c.id, 'externalReference', c.external_reference);
  END IF;
  INSERT INTO public.store_asaas_customers(store_id, environment, store_asaas_account_id, cpf_cnpj_normalized, name,
    customer_profile_id, email, phone, attempt_token, lease_expires_at)
  VALUES(p_store_id, p_environment, p_account_id, p_document, btrim(p_name), p_customer_profile_id, p_email, p_phone,
    gen_random_uuid(), clock_timestamp() + interval '15 minutes') RETURNING * INTO c;
  RETURN jsonb_build_object('state', 'reserved', 'customerId', c.id, 'externalReference', c.external_reference, 'attemptToken', c.attempt_token);
END; $$;
REVOKE ALL ON FUNCTION public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.record_asaas_customer_unknown(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_attempt_token uuid, p_document text, p_external_reference text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE c public.store_asaas_customers%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  IF NOT FOUND OR c.attempt_token IS DISTINCT FROM p_attempt_token OR p_attempt_token IS NULL
     OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document OR c.external_reference IS DISTINCT FROM p_external_reference THEN
    RETURN jsonb_build_object('state', 'stale_attempt');
  END IF;
  IF c.reservation_state = 'linked' THEN
    RETURN jsonb_build_object('state', 'existing', 'customerId', c.id, 'asaasCustomerId', c.asaas_customer_id);
  END IF;
  IF c.send_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'send_not_claimed');
  END IF;
  UPDATE public.store_asaas_customers
    SET reservation_state = 'unknown', last_error_code = 'RESULT_UNKNOWN'
    WHERE id = c.id;
  RETURN jsonb_build_object('state', 'recorded_unknown', 'customerId', c.id);
END; $$;
REVOKE ALL ON FUNCTION public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.claim_asaas_customer_send(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_authorization_id uuid, p_attempt_token uuid,
  p_document text, p_external_reference text, p_payload_hash text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  c public.store_asaas_customers%ROWTYPE;
  g public.asaas_customer_send_authorizations%ROWTYPE;
  v_sent_at timestamptz;
  v_now timestamptz;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_customer_id IS NULL OR p_attempt_token IS NULL
     OR p_document IS NULL OR p_document !~ '^[0-9]{11}([0-9]{3})?$'
     OR p_external_reference IS NULL THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id
      AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  IF c.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RETURN jsonb_build_object('state', 'stale_attempt');
  END IF;
  IF c.cpf_cnpj_normalized IS DISTINCT FROM p_document OR c.external_reference IS DISTINCT FROM p_external_reference THEN
    RETURN jsonb_build_object('state', 'identity_conflict');
  END IF;
  IF c.reservation_state = 'linked' THEN
    RETURN jsonb_build_object('state', 'existing', 'customerId', c.id,
      'asaasCustomerId', c.asaas_customer_id, 'externalReference', c.external_reference);
  END IF;
  IF c.send_started_at IS NOT NULL OR c.reservation_state IN ('sending', 'unknown', 'blocked') THEN
    RETURN jsonb_build_object('state', 'reconciliation_required', 'customerId', c.id);
  END IF;
  IF c.reservation_state IS DISTINCT FROM 'reserved' THEN
    RETURN jsonb_build_object('state', 'reconciliation_required', 'customerId', c.id);
  END IF;
  v_now := clock_timestamp();
  IF c.lease_expires_at IS NULL OR c.lease_expires_at <= v_now THEN
    RETURN jsonb_build_object('state', 'recovery_required', 'customerId', c.id);
  END IF;
  IF p_authorization_id IS NULL OR p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  SELECT * INTO g FROM public.asaas_customer_send_authorizations
    WHERE id = p_authorization_id FOR UPDATE;
  v_now := clock_timestamp();
  IF NOT FOUND OR NOT g.enabled OR g.consumed_at IS NOT NULL OR g.expires_at <= v_now
     OR g.store_id IS DISTINCT FROM p_store_id
     OR g.environment IS DISTINCT FROM p_environment
     OR g.store_asaas_account_id IS DISTINCT FROM p_account_id
     OR g.store_asaas_customer_id IS DISTINCT FROM p_customer_id
     OR g.actor_id IS DISTINCT FROM p_actor
     OR NOT public.has_role(g.authorized_by, 'admin')
     OR g.cpf_cnpj_normalized IS DISTINCT FROM p_document
     OR g.external_reference IS DISTINCT FROM p_external_reference
     OR g.attempt_token IS DISTINCT FROM p_attempt_token
     OR g.payload_hash IS DISTINCT FROM p_payload_hash THEN
    RETURN jsonb_build_object('state', 'send_not_authorized');
  END IF;
  IF c.lease_expires_at IS NULL OR c.lease_expires_at <= v_now THEN
    RETURN jsonb_build_object('state', 'recovery_required', 'customerId', c.id);
  END IF;
  UPDATE public.asaas_customer_send_authorizations
    SET consumed_at = v_now, enabled = false
    WHERE id = g.id;
  UPDATE public.store_asaas_customers
    SET reservation_state = 'sending',
        send_started_at = v_now,
        lease_expires_at = v_now + interval '2 minutes',
        last_error_code = NULL
    WHERE id = c.id
    RETURNING send_started_at INTO v_sent_at;
  RETURN jsonb_build_object(
    'state', 'claimed',
    'customerId', c.id,
    'externalReference', c.external_reference,
    'attemptToken', c.attempt_token,
    'sendStartedAt', v_sent_at
  );
END; $$;
REVOKE ALL ON FUNCTION public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.complete_asaas_customer_reservation(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_attempt_token uuid, p_external_reference text,
  p_document text, p_provider_id text, p_match_count integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE c public.store_asaas_customers%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id FOR UPDATE;
  IF NOT FOUND OR c.attempt_token IS DISTINCT FROM p_attempt_token OR p_attempt_token IS NULL THEN
    RETURN jsonb_build_object('state', 'stale_attempt');
  END IF;
  IF c.reservation_state = 'linked' THEN
    RETURN jsonb_build_object('state', CASE WHEN c.asaas_customer_id = p_provider_id AND c.external_reference = p_external_reference
      AND c.cpf_cnpj_normalized = p_document AND p_match_count = 1 THEN 'existing' ELSE 'identity_conflict' END);
  END IF;
  IF c.reservation_state = 'blocked' THEN
    RETURN jsonb_build_object('state', 'administrative_review_required');
  END IF;
  IF c.external_reference IS DISTINCT FROM p_external_reference OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document THEN
    UPDATE public.store_asaas_customers SET reservation_state = 'blocked', last_error_code = 'IDENTITY_CONFLICT' WHERE id = c.id;
    RETURN jsonb_build_object('state', 'reconciliation_required');
  END IF;
  IF p_match_count > 1 THEN
    UPDATE public.store_asaas_customers SET reservation_state = 'blocked', last_error_code = 'MULTIPLE_MATCHES' WHERE id = c.id;
    RETURN jsonb_build_object('state', 'reconciliation_required');
  END IF;
  IF c.send_started_at IS NULL OR c.reservation_state NOT IN ('sending', 'unknown') THEN
    RETURN jsonb_build_object('state', 'send_not_claimed');
  END IF;
  IF p_match_count IS NULL OR p_match_count = 0 THEN
    UPDATE public.store_asaas_customers SET reservation_state = 'unknown', last_error_code = 'RESULT_UNKNOWN' WHERE id = c.id;
    RETURN jsonb_build_object('state', 'reconciliation_required');
  END IF;
  IF p_match_count IS DISTINCT FROM 1 OR p_provider_id IS NULL OR p_provider_id !~ '^cus_[A-Za-z0-9]+$' THEN
    UPDATE public.store_asaas_customers SET reservation_state = 'blocked', last_error_code = 'IDENTITY_CONFLICT' WHERE id = c.id;
    RETURN jsonb_build_object('state', 'reconciliation_required');
  END IF;
  BEGIN
    UPDATE public.store_asaas_customers SET asaas_customer_id = p_provider_id, reservation_state = 'linked',
      lease_expires_at = NULL, last_error_code = NULL WHERE id = c.id;
  EXCEPTION WHEN unique_violation THEN
    UPDATE public.store_asaas_customers SET reservation_state = 'blocked', last_error_code = 'IDENTITY_CONFLICT' WHERE id = c.id;
    RETURN jsonb_build_object('state', 'identity_conflict');
  END;
  RETURN jsonb_build_object('state', 'linked', 'customerId', c.id, 'asaasCustomerId', p_provider_id);
END; $$;
REVOKE ALL ON FUNCTION public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer) TO service_role;

-- ----------------------------------------------------------------------------
-- 4. CONTROLE C1: VERIFICACOES ESTRUTURAIS FAIL-CLOSED NA MESMA TRANSACAO
-- ----------------------------------------------------------------------------

DO $$
DECLARE
  v_owner oid;
  v_priv text;
  v_role text;
  v_table text;
  v_bad text;
  v_tables constant regclass[] := ARRAY[
    'public.store_asaas_accounts'::regclass,
    'public.store_asaas_customers'::regclass,
    'public.asaas_subaccount_creation_authorizations'::regclass,
    'public.asaas_customer_send_authorizations'::regclass,
    'public.asaas_webhook_events'::regclass,
    'public.asaas_baas_ui_access'::regclass
  ];
  v_core_guard constant regprocedure := 'public._guard_asaas_core_writer()'::regprocedure;
  v_truncate_guard constant regprocedure := 'public._block_asaas_financial_truncate()'::regprocedure;
  v_backend_assert constant regprocedure := 'public._assert_asaas_backend_executor()'::regprocedure;
  v_admin_assert constant regprocedure := 'public._assert_asaas_admin_executor()'::regprocedure;

  v_admin_rpcs constant oid[] := ARRAY[
    'public.admin_set_asaas_homologation_ui_access(uuid,boolean,text)'::regprocedure::oid,
    'public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz)'::regprocedure::oid,
    'public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz)'::regprocedure::oid,
    'public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid)'::regprocedure::oid
  ];
  v_backend_rpcs constant oid[] := ARRAY[
    'public.begin_asaas_subaccount_creation(uuid,uuid,text)'::regprocedure::oid,
    'public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid)'::regprocedure::oid,
    'public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text)'::regprocedure::oid,
    'public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text)'::regprocedure::oid,
    'public.fail_asaas_subaccount_creation(uuid,text,text,text,text)'::regprocedure::oid,
    'public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text)'::regprocedure::oid,
    'public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text)'::regprocedure::oid,
    'public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text)'::regprocedure::oid,
    'public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid,text,text)'::regprocedure::oid,
    'public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)'::regprocedure::oid,
    'public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer)'::regprocedure::oid
  ];
  v_fns constant oid[] := v_admin_rpcs || v_backend_rpcs || ARRAY[
    'public._lock_asaas_customer_scope(uuid,uuid,text,uuid)'::regprocedure::oid,
    'public.get_my_asaas_homologation_ui_access(uuid)'::regprocedure::oid,
    v_core_guard::oid,
    v_backend_assert::oid,
    v_admin_assert::oid
  ];
BEGIN
  -- 4.1 Propriedade: todas as 6 tabelas e funcoes compartilham o mesmo dono da base
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_asaas_accounts'::regclass;
  IF v_owner IS NULL
     OR EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND relowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_fns) AND proowner <> v_owner) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;

  -- 4.2 Privilegios do proprietario
  FOREACH v_table IN ARRAY ARRAY['store_asaas_accounts','store_asaas_customers',
                                 'asaas_subaccount_creation_authorizations','asaas_customer_send_authorizations',
                                 'asaas_webhook_events','asaas_baas_ui_access'] LOOP
    IF NOT (has_table_privilege(v_owner, 'public.' || v_table, 'SELECT')
        AND has_table_privilege(v_owner, 'public.' || v_table, 'INSERT')
        AND has_table_privilege(v_owner, 'public.' || v_table, 'UPDATE')) THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_OWNER_PRIVILEGES_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;

  -- 4.3 Revogacao de escrita para service_role
  FOREACH v_table IN ARRAY ARRAY['store_asaas_accounts','store_asaas_customers',
                                 'asaas_subaccount_creation_authorizations','asaas_customer_send_authorizations',
                                 'asaas_webhook_events','asaas_baas_ui_access'] LOOP
    FOREACH v_priv IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE'] LOOP
      IF has_table_privilege('service_role', 'public.' || v_table, v_priv) THEN
        RAISE EXCEPTION 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;

  -- 4.4 Permissao de leitura para service_role em todas as 6 tabelas
  FOREACH v_table IN ARRAY ARRAY['store_asaas_accounts','store_asaas_customers',
                                 'asaas_subaccount_creation_authorizations','asaas_customer_send_authorizations',
                                 'asaas_webhook_events','asaas_baas_ui_access'] LOOP
    IF NOT has_table_privilege('service_role', 'public.' || v_table, 'SELECT') THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;

  -- 4.5 Nenhum papel da aplicacao possui INSERT, UPDATE, DELETE ou TRUNCATE
  FOREACH v_table IN ARRAY ARRAY['store_asaas_accounts','store_asaas_customers',
                                 'asaas_subaccount_creation_authorizations','asaas_customer_send_authorizations',
                                 'asaas_webhook_events','asaas_baas_ui_access'] LOOP
    FOR v_role IN SELECT r.rolname FROM pg_roles r
        WHERE NOT r.rolsuper AND r.rolname !~ '^pg_'
          AND r.oid <> (SELECT relowner FROM pg_class WHERE oid = ('public.' || v_table)::regclass) LOOP
      FOREACH v_priv IN ARRAY ARRAY['UPDATE','DELETE','TRUNCATE'] LOOP
        IF has_table_privilege(v_role, 'public.' || v_table, v_priv) THEN
          RAISE EXCEPTION 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
        END IF;
      END LOOP;
    END LOOP;
    FOREACH v_role IN ARRAY ARRAY['anon','authenticated','authenticator','service_role'] LOOP
      IF has_table_privilege(v_role, 'public.' || v_table, 'INSERT') THEN
        RAISE EXCEPTION 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;

  -- 4.6 Seguranca de funcoes: plpgsql, search_path estrito, security definer e chamadas assert
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p
    WHERE p.oid = ANY (v_fns)
      AND (p.prolang <> (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
           OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog, public, pg_temp']
           OR (p.oid = v_core_guard::oid AND p.prosecdef)
           OR (p.oid = ANY (v_admin_rpcs) AND NOT p.prosecdef)
           OR (p.oid = ANY (v_backend_rpcs) AND NOT p.prosecdef)
           OR (p.oid = ANY (v_admin_rpcs) AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '')
                 !~ '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_admin_executor\(\);')
           OR (p.oid = ANY (v_backend_rpcs) AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '')
                 !~ '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_backend_executor\(\);')
           OR (p.oid = v_core_guard::oid AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_DIRECT_WRITE_BLOCKED''%')
           OR (p.oid = v_backend_assert::oid AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_BACKEND_EXECUTOR_NOT_AUTHORIZED''%')
           OR (p.oid = v_admin_assert::oid AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_ADMIN_EXECUTOR_NOT_AUTHORIZED''%'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_FUNCTION_NOT_SAFE' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 4.7 RLS permanece ativo nas 6 tabelas
  IF EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND NOT relrowsecurity) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_RLS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 4.8 Triggers a00 ordenados primeiro
  SELECT string_agg(g.tgrelid::regclass::text || '.' || g.tgname, ', ') INTO v_bad FROM pg_trigger g
    WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal
      AND g.tgname NOT LIKE 'a00_%'
      AND g.tgname::text COLLATE "C" < 'a00_asaas_zzzz' COLLATE "C"
      AND g.tgname::text COLLATE "C" < (
        SELECT min(t.tgname)::text COLLATE "C" FROM pg_trigger t
        WHERE t.tgrelid = g.tgrelid AND t.tgname LIKE 'a00_%'
      );
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_GUARD_NOT_FIRST' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 4.9 API path authenticator -> service_role / authenticated
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper)
     OR NOT pg_has_role('authenticator', 'service_role', 'SET') THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_API_PATH_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
