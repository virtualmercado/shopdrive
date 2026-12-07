-- ============================================================================
-- MIGRATION 0099: ASAAS BAAS - HARDENING COMPLEMENTAR DAS FASES 1 A 5.2 (VERSAO REFINADA)
-- Estende os Controles A, B e C1 da migration 0098 as seis tabelas e as RPCs das Fases 1 a 5.2.
-- Nenhum papel administrado pela plataforma e citado. Nenhum papel, vinculo, atributo, dono ou privilegio
-- padrao e alterado. Nenhuma linha de dados e criada, alterada ou apagada.
-- As 15 funcoes existentes sao recriadas a partir da definicao exata do catalogo real, com apenas duas
-- mudancas cada: a chamada da assertiva de executor como primeira instrucao e o search_path seguro.
-- Qualquer desvio estrutural recusa a migration inteira, na mesma transacao.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO: o estado atual e exatamente o revisado. Nada desconhecido e substituido.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_bad text;
BEGIN
  -- 0.1 As 15 funcoes que serao recriadas tem hoje exatamente o corpo revisado.
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
    ('public.admin_set_asaas_homologation_ui_access(uuid,boolean,text)', 'db33d3ed00dfd0460c1239544e7350c7'),
    ('public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz)', 'c5dcf4c25ae700057b7b733f0772db73'),
    ('public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz)', '53157dc250e8c8abc267cf4461d31b84'),
    ('public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid)', 'a46804ee0eaf287635f358909fb2bd2c'),
    ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', 'c880a8ca9101661bef5604ca814be1ec'),
    ('public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid)', '54ab99152074e845b9a14688889c26c7'),
    ('public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text)', '405ceb5967b336a2417d6c9084304e41'),
    ('public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text)', 'a7ddf0075966d9a5d71da252d9d9550b'),
    ('public.fail_asaas_subaccount_creation(uuid,text,text,text,text)', 'db5c511c082245a816024be28ced1ce4'),
    ('public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text)', '873fe0053b9de893808d078fb985ffd2'),
    ('public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text)', '4db4bbfb544f37d1a4365d017372ce21'),
    ('public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text)', '91c3ea9512eb8b414153759772ca801d'),
    ('public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid)', '2fd42dd47793afa461212286f2863741'),
    ('public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)', '63f6709c7d312848b1a3e84740e3812c'),
    ('public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer)', '7be18f28a146a8ec14239413405b6713')
  ) e(sig, src_md5)
  WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                      AND p.prosecdef AND p.proconfig = ARRAY['search_path=public']);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0099_PRESTATE_FUNCTION_MISMATCH' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  -- 0.2 Nenhum objeto com os nomes desta migration existe ainda.
  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace
               AND proname IN ('_guard_asaas_core_writer', '_assert_asaas_backend_executor', '_assert_asaas_admin_executor'))
     OR EXISTS (SELECT 1 FROM pg_trigger g WHERE NOT g.tgisinternal AND g.tgrelid IN (
                 'public.store_asaas_accounts'::regclass, 'public.store_asaas_customers'::regclass,
                 'public.asaas_subaccount_creation_authorizations'::regclass, 'public.asaas_customer_send_authorizations'::regclass,
                 'public.asaas_webhook_events'::regclass, 'public.asaas_baas_ui_access'::regclass)
               AND (g.tgname LIKE 'a00\_%' OR g.tgname LIKE '%\_no\_truncate')) THEN
    RAISE EXCEPTION 'ASAAS_0099_PRESTATE_OBJECT_EXISTS' USING ERRCODE = '55000';
  END IF;
  -- 0.3 A protecao compartilhada da 0098 existe.
  IF to_regprocedure('public._block_asaas_financial_truncate()') IS NULL
     OR to_regprocedure('public._assert_asaas_financial_executor()') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0099_PHASE61_MISSING' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. CONTROLE B: ASSERCOES POSITIVAS DE IDENTIDADE DO EXECUTOR
-- ----------------------------------------------------------------------------

-- Funcoes de backend: exclusivas para authenticator + service_role ou owner/superuser
CREATE FUNCTION public._assert_asaas_backend_executor()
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

-- Funcoes administrativas: origem authenticator + authenticated, authenticator + service_role, ou owner/superuser.
-- A identidade de administrador continua verificada, sem alteracao, no corpo de cada RPC (mesmas mensagens e codigos).
CREATE FUNCTION public._assert_asaas_admin_executor()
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
             OR (v_origin = 'authenticated' AND (session_user = 'authenticator' OR session_user = v_owner
                 OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))
             OR (v_origin = 'service_role' AND (session_user = 'authenticator' OR session_user = v_owner
                 OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))) THEN
    RAISE EXCEPTION 'ASAAS_ADMIN_EXECUTOR_NOT_AUTHORIZED' USING ERRCODE = '42501';
  END IF;
END; $$;
REVOKE ALL ON FUNCTION public._assert_asaas_admin_executor() FROM PUBLIC, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. CONTROLE A: GATILHO DE GUARDA CONTRA ESCRITAS DIRETAS NAS 6 TABELAS
-- ----------------------------------------------------------------------------

CREATE FUNCTION public._guard_asaas_core_writer()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_owner name; v_role text; v_origin name;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_catalog.pg_class c JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
    WHERE c.oid = TG_RELID;
  IF v_owner IS NULL OR (current_user <> v_owner
       AND NOT coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = current_user), false)) THEN
    RAISE EXCEPTION 'ASAAS_DIRECT_WRITE_BLOCKED' USING ERRCODE = '42501';
  END IF;

  -- Acoes referenciais legitimas, executadas pelo dono da tabela, quem quer que tenha apagado o registro pai:
  -- (a) ON DELETE SET NULL de customer_profile_id em store_asaas_customers: so essa coluna muda, para NULL, e o
  --     perfil comercial ja nao existe;
  IF TG_LEVEL = 'ROW' AND TG_OP = 'UPDATE' AND TG_RELID = 'public.store_asaas_customers'::regclass THEN
    IF OLD.customer_profile_id IS NOT NULL AND NEW.customer_profile_id IS NULL
       AND (to_jsonb(NEW) - 'customer_profile_id') = (to_jsonb(OLD) - 'customer_profile_id')
       AND NOT EXISTS (SELECT 1 FROM public.customer_profiles p WHERE p.id = OLD.customer_profile_id) THEN
      RETURN NEW;
    END IF;
  END IF;
  -- (b) ON DELETE CASCADE de store_id em asaas_baas_ui_access: a loja (profiles) ja nao existe.
  IF TG_LEVEL = 'ROW' AND TG_OP = 'DELETE' AND TG_RELID = 'public.asaas_baas_ui_access'::regclass THEN
    IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = OLD.store_id) THEN
      RETURN OLD;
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

-- 2.1 Gatilhos de guarda (12). O nome a00_ os faz disparar antes de qualquer outro gatilho de cada tabela.
-- Nivel de instrucao: sem UPDATE em store_asaas_customers e sem DELETE em asaas_baas_ui_access, porque as acoes
-- referenciais (a) e (b) executam uma instrucao desse tipo; as linhas continuam protegidas pelo gatilho de linha.
CREATE TRIGGER a00_asaas_account_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.store_asaas_accounts
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_account_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.store_asaas_accounts
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

CREATE TRIGGER a00_asaas_customer_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.store_asaas_customers
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_customer_writer_stmt
  BEFORE INSERT OR DELETE OR TRUNCATE ON public.store_asaas_customers
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

CREATE TRIGGER a00_asaas_subaccount_auth_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_subaccount_creation_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_subaccount_auth_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_subaccount_creation_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

CREATE TRIGGER a00_asaas_customer_auth_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_customer_send_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_customer_auth_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_customer_send_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

CREATE TRIGGER a00_asaas_webhook_event_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_webhook_events
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_webhook_event_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_webhook_events
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

CREATE TRIGGER a00_asaas_ui_access_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_baas_ui_access
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_ui_access_writer_stmt
  BEFORE INSERT OR UPDATE OR TRUNCATE ON public.asaas_baas_ui_access
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();

-- 2.2 Bloqueio de TRUNCATE nas 6 tabelas (6 gatilhos), com a funcao compartilhada da migration 0098.
CREATE TRIGGER trg_store_asaas_accounts_no_truncate
  BEFORE TRUNCATE ON public.store_asaas_accounts
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();
CREATE TRIGGER trg_store_asaas_customers_no_truncate
  BEFORE TRUNCATE ON public.store_asaas_customers
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();
CREATE TRIGGER trg_asaas_subaccount_creation_auth_no_truncate
  BEFORE TRUNCATE ON public.asaas_subaccount_creation_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();
CREATE TRIGGER trg_asaas_customer_send_auth_no_truncate
  BEFORE TRUNCATE ON public.asaas_customer_send_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();
CREATE TRIGGER trg_asaas_webhook_events_no_truncate
  BEFORE TRUNCATE ON public.asaas_webhook_events
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();
CREATE TRIGGER trg_asaas_baas_ui_access_no_truncate
  BEFORE TRUNCATE ON public.asaas_baas_ui_access
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- 2.3 Privilegios minimos nas 6 tabelas: nenhum papel da aplicacao escreve diretamente; a leitura e preservada.
REVOKE ALL ON public.store_asaas_accounts, public.store_asaas_customers,
  public.asaas_subaccount_creation_authorizations, public.asaas_customer_send_authorizations,
  public.asaas_webhook_events, public.asaas_baas_ui_access FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT ON public.store_asaas_accounts, public.store_asaas_customers,
  public.asaas_subaccount_creation_authorizations, public.asaas_customer_send_authorizations,
  public.asaas_webhook_events TO service_role;

-- asaas_baas_ui_access: a consulta administrativa legitima (politica RLS existente, so administradores) e preservada.
GRANT SELECT ON public.asaas_baas_ui_access TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. CONTROLE B NAS 15 FUNCOES EXISTENTES
-- Cada definicao abaixo e a do catalogo real (pg_get_functiondef), com exatamente duas mudancas:
--   (1) primeira instrucao: PERFORM public._assert_asaas_<admin|backend>_executor();
--   (2) SET search_path: de 'public' para 'pg_catalog', 'public', 'pg_temp'.
-- Assinatura, nomes e padroes dos parametros, tipo de retorno, linguagem, volatilidade, SECURITY DEFINER,
-- dono e ACL permanecem os mesmos (CREATE OR REPLACE preserva dono e ACL).
-- Nao sao recriadas: get_my_asaas_homologation_ui_access(uuid) (somente leitura),
-- begin_asaas_subaccount_creation(uuid,uuid,text) (retorna uma constante, nao le nem grava) e
-- _asaas_derive_account_status(text,text,text,text) (funcao pura).
-- ----------------------------------------------------------------------------

-- 3.1 Funcoes administrativas (origem: authenticator + authenticated ou service_role; identidade admin no corpo)

CREATE OR REPLACE FUNCTION public.admin_set_asaas_homologation_ui_access(p_store_id uuid, p_enabled boolean, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;

  IF p_store_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_store_id) THEN
    RAISE EXCEPTION 'Loja não encontrada.' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.asaas_baas_ui_access (store_id, enabled, notes, updated_by, updated_at)
  VALUES (p_store_id, COALESCE(p_enabled, false), p_notes, v_uid, now())
  ON CONFLICT (store_id) DO UPDATE SET
    enabled = EXCLUDED.enabled,
    notes = COALESCE(EXCLUDED.notes, public.asaas_baas_ui_access.notes),
    updated_by = v_uid,
    updated_at = now();

  RETURN jsonb_build_object(
    'ok', true,
    'storeId', p_store_id,
    'enabled', COALESCE(p_enabled, false)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_asaas_homologation_ui_access(uuid,boolean,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_asaas_homologation_ui_access(uuid,boolean,text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_authorize_asaas_subaccount_creation(p_store_id uuid, p_actor_id uuid, p_expires_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE v_id uuid; v_actor uuid:=auth.uid();
BEGIN
  PERFORM public._assert_asaas_admin_executor();
 IF v_actor IS NULL OR NOT public.has_role(v_actor,'admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF p_expires_at IS NULL OR p_expires_at<=now() OR p_expires_at>now()+interval '1 hour'
   OR p_actor_id IS NULL OR NOT public.can_actor_manage_marca_store(p_actor_id,p_store_id) THEN
   RAISE EXCEPTION 'invalid_authorization' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM public.profiles WHERE id=p_store_id AND deleted_at IS NULL AND account_status='active' FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM public.store_asaas_accounts WHERE store_id=p_store_id AND environment='sandbox') THEN
   RAISE EXCEPTION 'reconciliation_required' USING ERRCODE='22023';
 END IF;
 IF EXISTS(SELECT 1 FROM public.asaas_subaccount_creation_authorizations WHERE store_id=p_store_id AND enabled AND consumed_at IS NULL AND expires_at>now()) THEN
   RAISE EXCEPTION 'authorization_already_exists' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.asaas_subaccount_creation_authorizations(store_id,actor_id,authorized_by,enabled,expires_at)
 VALUES(p_store_id,p_actor_id,v_actor,true,p_expires_at) RETURNING id INTO v_id;
 RETURN jsonb_build_object('authorizationId',v_id,'storeId',p_store_id,'environment','sandbox');
END $function$;
REVOKE ALL ON FUNCTION public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_authorize_asaas_customer_send(p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_actor_id uuid, p_document text, p_external_reference text, p_attempt_token uuid, p_payload_hash text, p_expires_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin uuid := auth.uid();
  c public.store_asaas_customers%ROWTYPE;
  v_id uuid;
  v_now timestamptz;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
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
  -- The human approval window and the local reservation lease end together.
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
END; $function$;
REVOKE ALL ON FUNCTION public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_recover_asaas_customer_reservation(p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_actor_id uuid, p_document text, p_external_reference text, p_attempt_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin uuid := auth.uid();
  c public.store_asaas_customers%ROWTYPE;
  v_now timestamptz;
  v_attempt_token uuid;
  v_lease_expires_at timestamptz;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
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
END; $function$;
REVOKE ALL ON FUNCTION public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid) TO authenticated, service_role;

-- 3.2 Trava de escopo compartilhada com a migration 0098 (chamada pelas RPCs administrativas e de backend)

CREATE OR REPLACE FUNCTION public._lock_asaas_customer_scope(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE a public.store_asaas_accounts%ROWTYPE;
BEGIN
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
END; $function$;
REVOKE ALL ON FUNCTION public._lock_asaas_customer_scope(uuid,uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._lock_asaas_customer_scope(uuid,uuid,text,uuid) TO service_role;

-- 3.3 Funcoes exclusivas do backend (origem: authenticator + service_role)

CREATE OR REPLACE FUNCTION public.begin_asaas_subaccount_creation(p_actor uuid, p_store_id uuid, p_webhook_token_hash text, p_authorization_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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

  -- The profile row is the per-store mutex, including the first insert.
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
    IF r.status = 'pending_creation' AND r.creation_lease_expires_at > now() THEN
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
    -- Expiration is not evidence that the external POST never happened.
    RETURN jsonb_build_object('state', 'reconciliation_required');
  END IF;

  SELECT * INTO g FROM public.asaas_subaccount_creation_authorizations
    WHERE id=p_authorization_id AND store_id=p_store_id AND actor_id=p_actor
    FOR UPDATE;
  IF NOT FOUND OR NOT g.enabled OR g.consumed_at IS NOT NULL OR g.expires_at<=now()
    OR NOT public.has_role(g.authorized_by,'admin') THEN
    RETURN jsonb_build_object('state','creation_not_authorized');
  END IF;
  v_attempt := g.attempt_token;
  UPDATE public.asaas_subaccount_creation_authorizations SET consumed_at=now(), enabled=false WHERE id=g.id;
  INSERT INTO public.store_asaas_accounts(store_id,environment,status,creation_attempt_token,creation_lease_expires_at,webhook_token_hash)
    VALUES(p_store_id,'sandbox','pending_creation',v_attempt,now()+interval '2 minutes',p_webhook_token_hash);

  RETURN jsonb_build_object('state', 'claimed', 'attemptToken', v_attempt);
END;
$function$;
REVOKE ALL ON FUNCTION public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.capture_asaas_subaccount_credentials(p_attempt_token uuid, p_asaas_account_id text, p_wallet_id text, p_account_number text, p_encrypted_api_key text, p_api_key_fingerprint text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE r public.store_asaas_accounts%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  IF p_attempt_token IS NULL OR nullif(btrim(p_asaas_account_id), '') IS NULL
    OR nullif(btrim(p_wallet_id), '') IS NULL OR nullif(btrim(p_encrypted_api_key), '') IS NULL
    OR p_api_key_fingerprint !~ '^sha256:[a-f0-9]{64}$' THEN RETURN false; END IF;
  SELECT * INTO r FROM public.store_asaas_accounts
    WHERE creation_attempt_token = p_attempt_token AND environment = 'sandbox'
      AND status = 'pending_creation' AND creation_lease_expires_at > now()
    FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  UPDATE public.store_asaas_accounts SET
    asaas_account_id = p_asaas_account_id, wallet_id = p_wallet_id,
    account_number = nullif(btrim(p_account_number), ''),
    encrypted_api_key = p_encrypted_api_key, api_key_fingerprint = p_api_key_fingerprint,
    status = 'under_review', last_error_code = NULL,
    creation_lease_expires_at = now() + interval '2 minutes'
  WHERE id = r.id;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.complete_asaas_subaccount_creation(p_attempt_token uuid, p_commercial_status text, p_bank_account_status text, p_document_status text, p_general_approval_status text, p_status text, p_last_error_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    status = p_status, last_sync_at = CASE WHEN p_last_error_code IS NULL THEN now() ELSE last_sync_at END,
    last_error_code = p_last_error_code, creation_attempt_token = NULL,
    creation_lease_expires_at = NULL, status_revision=status_revision+1
  WHERE id = r.id;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.fail_asaas_subaccount_creation(p_attempt_token uuid, p_error_code text, p_asaas_account_id text, p_wallet_id text, p_account_number text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
END;
$function$;
REVOKE ALL ON FUNCTION public.fail_asaas_subaccount_creation(uuid,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fail_asaas_subaccount_creation(uuid,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.apply_asaas_account_webhook(p_store_id uuid, p_webhook_token_hash text, p_event_id text, p_event_type text, p_account_id text, p_payload jsonb, p_commercial_status text, p_bank_account_status text, p_document_status text, p_general_approval_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE a public.store_asaas_accounts%ROWTYPE; e public.asaas_webhook_events%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
 SELECT * INTO a FROM public.store_asaas_accounts WHERE store_id=p_store_id AND environment='sandbox' AND webhook_token_hash=p_webhook_token_hash FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','unauthorized'); END IF;
 IF nullif(btrim(p_event_id),'') IS NULL OR nullif(btrim(p_account_id),'') IS NULL OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' THEN
   RETURN jsonb_build_object('state','invalid_event');
 END IF;
 INSERT INTO public.asaas_webhook_events(event_id,account_id,event_type,store_id,payload_sanitized,processing_status)
 VALUES(p_event_id,p_account_id,p_event_type,p_store_id,p_payload,'received') ON CONFLICT(event_id) DO NOTHING;
 SELECT * INTO e FROM public.asaas_webhook_events WHERE event_id=p_event_id FOR UPDATE;
 IF e.store_id IS DISTINCT FROM p_store_id OR e.account_id IS DISTINCT FROM p_account_id OR e.event_type IS DISTINCT FROM p_event_type THEN
   RETURN jsonb_build_object('state','unauthorized');
 END IF;
 IF e.processing_status IN ('processed','ignored') THEN RETURN jsonb_build_object('state','duplicate'); END IF;
 IF a.asaas_account_id IS NULL OR a.encrypted_api_key IS NULL OR a.creation_attempt_token IS NOT NULL THEN
   RETURN jsonb_build_object('state','deferred');
 END IF;
 IF a.asaas_account_id<>p_account_id OR p_event_type NOT LIKE 'ACCOUNT_STATUS\_%' ESCAPE '\' THEN
   UPDATE public.asaas_webhook_events SET processing_status='ignored',processed_at=now(),error_code='ASAAS_ACCOUNT_MISMATCH_OR_UNSUPPORTED_EVENT' WHERE id=e.id;
   RETURN jsonb_build_object('state','ignored');
 END IF;
 RETURN jsonb_build_object('state','reconciliation_required');
END $function$;
REVOKE ALL ON FUNCTION public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.reconcile_asaas_account_events(p_store_id uuid, p_account_id text, p_webhook_token_hash text, p_expected_revision bigint, p_through timestamp with time zone, p_commercial_status text, p_bank_account_status text, p_document_status text, p_general_approval_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE a public.store_asaas_accounts%ROWTYPE; v_count integer;
BEGIN
  PERFORM public._assert_asaas_backend_executor();
 SELECT * INTO a FROM public.store_asaas_accounts WHERE store_id=p_store_id AND environment='sandbox' FOR UPDATE;
 IF NOT FOUND OR a.asaas_account_id IS DISTINCT FROM p_account_id OR a.webhook_token_hash IS DISTINCT FROM p_webhook_token_hash
   OR a.encrypted_api_key IS NULL OR (a.creation_attempt_token IS NOT NULL AND coalesce(a.creation_lease_expires_at,now()+interval '1 minute')>now()) THEN RETURN jsonb_build_object('state','deferred'); END IF;
 IF a.status_revision IS DISTINCT FROM p_expected_revision THEN RETURN jsonb_build_object('state','stale_observation'); END IF;
 IF p_through IS NULL OR p_through>now() OR p_general_approval_status IS NULL
   OR p_general_approval_status NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED')
   OR coalesce(p_commercial_status,'PENDING') NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED')
   OR coalesce(p_bank_account_status,'PENDING') NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED')
   OR coalesce(p_document_status,'PENDING') NOT IN ('PENDING','AWAITING_APPROVAL','APPROVED','REJECTED') THEN
   RETURN jsonb_build_object('state','deferred');
 END IF;
 UPDATE public.asaas_webhook_events SET processing_status=CASE WHEN account_id=p_account_id AND event_type LIKE 'ACCOUNT_STATUS\_%' ESCAPE '\' THEN 'processed' ELSE 'ignored' END,
   processed_at=now(),error_code=CASE WHEN account_id=p_account_id THEN NULL ELSE 'ASAAS_ACCOUNT_MISMATCH' END
 WHERE store_id=p_store_id AND processing_status IN ('received','error') AND received_at<=p_through;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 IF v_count=0 THEN RETURN jsonb_build_object('state','duplicate'); END IF;
 UPDATE public.store_asaas_accounts SET commercial_status=p_commercial_status,bank_account_status=p_bank_account_status,
 document_status=p_document_status,general_approval_status=p_general_approval_status,
 status=public._asaas_derive_account_status(p_commercial_status,p_bank_account_status,p_document_status,p_general_approval_status),
 last_sync_at=now(),last_error_code=NULL,status_revision=status_revision+1,creation_attempt_token=NULL,creation_lease_expires_at=NULL WHERE id=a.id;
 RETURN jsonb_build_object('state','processed','events',v_count);
END $function$;
REVOKE ALL ON FUNCTION public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.reserve_asaas_customer(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_document text, p_name text, p_customer_profile_id uuid DEFAULT NULL::uuid, p_email text DEFAULT NULL::text, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE c public.store_asaas_customers%ROWTYPE; v_matches uuid[];
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor,p_store_id,p_environment,p_account_id);
  IF p_document IS NULL OR p_document !~ '^[0-9]{11}([0-9]{3})?$' OR nullif(btrim(p_name),'') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_IDENTITY' USING ERRCODE='22023';
  END IF;
  IF p_customer_profile_id IS NOT NULL THEN
    PERFORM 1 FROM public.customer_profiles WHERE id=p_customer_profile_id FOR KEY SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'ASAAS_CUSTOMER_COMMERCIAL_SCOPE_BLOCKED' USING ERRCODE='42501';
    END IF;
    PERFORM 1 FROM public.store_customers
      WHERE customer_id=p_customer_profile_id AND store_owner_id=p_store_id FOR KEY SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'ASAAS_CUSTOMER_COMMERCIAL_SCOPE_BLOCKED' USING ERRCODE='42501';
    END IF;
  END IF;
  SELECT array_agg(m.id) INTO v_matches FROM (
    SELECT id FROM public.store_asaas_customers WHERE store_id=p_store_id AND environment=p_environment
      AND (cpf_cnpj_normalized=p_document OR (p_customer_profile_id IS NOT NULL AND customer_profile_id=p_customer_profile_id))
    ORDER BY id FOR UPDATE
  ) m;
  IF coalesce(cardinality(v_matches),0)>1 THEN
    RETURN jsonb_build_object('state','identity_conflict');
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers WHERE id=v_matches[1] FOR UPDATE;
  IF FOUND THEN
    IF c.store_asaas_account_id IS DISTINCT FROM p_account_id OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document
      OR (p_customer_profile_id IS NOT NULL AND c.customer_profile_id IS DISTINCT FROM p_customer_profile_id) THEN
      RETURN jsonb_build_object('state','identity_conflict');
    END IF;
    IF c.reservation_state='linked' THEN
      RETURN jsonb_build_object('state','existing','customerId',c.id,'asaasCustomerId',c.asaas_customer_id,'externalReference',c.external_reference);
    END IF;
    RETURN jsonb_build_object('state',CASE WHEN c.send_started_at IS NOT NULL THEN 'reconciliation_required' ELSE 'reservation_exists' END,
      'customerId',c.id,'externalReference',c.external_reference);
  END IF;
  INSERT INTO public.store_asaas_customers(store_id,environment,store_asaas_account_id,cpf_cnpj_normalized,name,
    customer_profile_id,email,phone,attempt_token,lease_expires_at)
  VALUES(p_store_id,p_environment,p_account_id,p_document,btrim(p_name),p_customer_profile_id,p_email,p_phone,
    gen_random_uuid(),clock_timestamp()+interval '15 minutes') RETURNING * INTO c;
  RETURN jsonb_build_object('state','reserved','customerId',c.id,'externalReference',c.external_reference,'attemptToken',c.attempt_token);
END; $function$;
REVOKE ALL ON FUNCTION public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.record_asaas_customer_unknown(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_attempt_token uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
BEGIN
  PERFORM public._assert_asaas_backend_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor,p_store_id,p_environment,p_account_id);
  UPDATE public.store_asaas_customers SET reservation_state='unknown',last_error_code='RESULT_UNKNOWN'
  WHERE id=p_customer_id AND store_id=p_store_id AND environment=p_environment AND store_asaas_account_id=p_account_id
    AND attempt_token=p_attempt_token AND send_started_at IS NOT NULL AND reservation_state IN ('sending','unknown');
  RETURN FOUND;
END; $function$;
REVOKE ALL ON FUNCTION public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.claim_asaas_customer_send(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_authorization_id uuid, p_attempt_token uuid, p_document text, p_external_reference text, p_payload_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
  IF NOT FOUND THEN
    RETURN jsonb_build_object('state', 'not_found');
  END IF;
  -- Never disclose a linked provider ID for a different attempt or payer identity.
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
  -- Recheck both deadlines after every lock, immediately before atomic consumption.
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
END; $function$;
REVOKE ALL ON FUNCTION public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.complete_asaas_customer_reservation(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_attempt_token uuid, p_external_reference text, p_document text, p_provider_id text, p_match_count integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
END; $function$;
REVOKE ALL ON FUNCTION public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer) TO service_role;

-- ----------------------------------------------------------------------------
-- 4. FAIL CLOSED: privilegios exatamente os pretendidos (mesmo padrao das secoes 10 e 10b da migration 0098)
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_priv text; v_role text; v_table regclass; v_fn oid; v_is_ui boolean;
  v_tables constant regclass[] := ARRAY[
    'public.store_asaas_accounts'::regclass, 'public.store_asaas_customers'::regclass,
    'public.asaas_subaccount_creation_authorizations'::regclass, 'public.asaas_customer_send_authorizations'::regclass,
    'public.asaas_webhook_events'::regclass, 'public.asaas_baas_ui_access'::regclass];
  v_none constant name[] := ARRAY['anon', 'authenticator'];
  v_app constant name[] := ARRAY['anon', 'authenticated', 'authenticator', 'service_role'];
  v_admin_rpcs constant oid[] := ARRAY[
    'public.admin_set_asaas_homologation_ui_access(uuid,boolean,text)'::regprocedure::oid,
    'public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz)'::regprocedure::oid,
    'public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz)'::regprocedure::oid,
    'public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid)'::regprocedure::oid
  ];
  v_backend_rpcs constant oid[] := ARRAY[
    'public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid)'::regprocedure::oid,
    'public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text)'::regprocedure::oid,
    'public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text)'::regprocedure::oid,
    'public.fail_asaas_subaccount_creation(uuid,text,text,text,text)'::regprocedure::oid,
    'public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text)'::regprocedure::oid,
    'public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text)'::regprocedure::oid,
    'public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text)'::regprocedure::oid,
    'public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid)'::regprocedure::oid,
    'public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)'::regprocedure::oid,
    'public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer)'::regprocedure::oid,
    'public._lock_asaas_customer_scope(uuid,uuid,text,uuid)'::regprocedure::oid
  ];
  v_internal constant oid[] := ARRAY[
    'public._guard_asaas_core_writer()'::regprocedure::oid,
    'public._assert_asaas_backend_executor()'::regprocedure::oid,
    'public._assert_asaas_admin_executor()'::regprocedure::oid,
    'public._block_asaas_financial_truncate()'::regprocedure::oid
  ];
BEGIN
  -- 4.1 Um unico dono: os Controles A e B comparam o executor com o dono das tabelas.
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_asaas_accounts'::regclass;
  IF v_owner IS NULL
     OR EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND relowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_admin_rpcs || v_backend_rpcs || v_internal) AND proowner <> v_owner) THEN
    RAISE EXCEPTION 'ASAAS_0099_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;

  FOREACH v_table IN ARRAY v_tables LOOP
    v_is_ui := v_table = 'public.asaas_baas_ui_access'::regclass;
    -- 4.2 O dono das RPCs le e grava tudo o que elas usam (inclusive o DELETE da acao referencial em cascata).
    FOREACH v_priv IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE'] LOOP
      IF NOT has_table_privilege(v_owner, v_table, v_priv) THEN
        RAISE EXCEPTION 'ASAAS_0099_OWNER_PRIVILEGES_MISSING' USING ERRCODE = '42501';
      END IF;
    END LOOP;
    -- 4.3 Concessoes diretas alem das do dono: nada repassavel, nada para PUBLIC, nada por coluna, nenhum tipo
    -- diferente de SELECT ou INSERT; anon e authenticator nada; authenticated so SELECT e so na tabela de
    -- visibilidade; service_role so SELECT.
    IF (SELECT relacl IS NULL FROM pg_class WHERE oid = v_table)
       OR EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
                  WHERE c.oid = v_table AND a.grantee <> v_owner
                    AND (a.is_grantable
                         OR a.privilege_type NOT IN ('SELECT', 'INSERT')
                         OR a.grantee = 0
                         OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none))
                         OR (a.grantee = 'authenticated'::regrole AND (NOT v_is_ui OR a.privilege_type <> 'SELECT'))
                         OR (a.grantee = 'service_role'::regrole AND a.privilege_type <> 'SELECT')))
       OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = v_table AND attacl IS NOT NULL) THEN
      RAISE EXCEPTION 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE' USING ERRCODE = '42501', DETAIL = v_table::text;
    END IF;
    -- 4.4 Privilegios efetivos (diretos ou herdados por qualquer vinculo): fora o dono e superusuarios, nenhum
    -- papel tem UPDATE, DELETE, TRUNCATE, REFERENCES ou TRIGGER; nenhum papel da aplicacao tem INSERT.
    FOR v_role IN SELECT r.rolname FROM pg_roles r
        WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> v_owner LOOP
      FOREACH v_priv IN ARRAY ARRAY['UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] LOOP
        IF has_table_privilege(v_role, v_table, v_priv) THEN
          RAISE EXCEPTION 'ASAAS_0099_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501', DETAIL = v_table::text;
        END IF;
      END LOOP;
    END LOOP;
    FOREACH v_role IN ARRAY v_app LOOP
      IF has_table_privilege(v_role, v_table, 'INSERT') THEN
        RAISE EXCEPTION 'ASAAS_0099_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501', DETAIL = v_table::text;
      END IF;
    END LOOP;
    -- 4.5 Leitura efetiva dos papeis da aplicacao: exatamente a necessaria.
    IF EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none) AND has_table_privilege(r.oid, v_table, 'SELECT'))
       OR has_table_privilege('authenticated', v_table, 'SELECT') <> v_is_ui THEN
      RAISE EXCEPTION 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE' USING ERRCODE = '42501', DETAIL = v_table::text;
    END IF;
    IF NOT has_table_privilege('service_role', v_table, 'SELECT') THEN
      RAISE EXCEPTION 'ASAAS_0099_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501', DETAIL = v_table::text;
    END IF;
  END LOOP;

  -- 4.6 EXECUTE, direto e efetivo: nada repassavel, nada para PUBLIC, anon ou authenticator; authenticated so nas
  -- 4 RPCs administrativas; service_role nas RPCs administrativas e de backend e em nenhuma funcao interna.
  FOREACH v_fn IN ARRAY v_admin_rpcs || v_backend_rpcs || v_internal LOOP
    IF (SELECT proacl IS NULL FROM pg_proc WHERE oid = v_fn)
       OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a
                  WHERE p.oid = v_fn AND a.grantee <> v_owner
                    AND (a.is_grantable
                         OR a.grantee = 0
                         OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none))
                         OR (a.grantee = 'authenticated'::regrole AND v_fn <> ALL (v_admin_rpcs))
                         OR (a.grantee = 'service_role'::regrole AND v_fn = ANY (v_internal))))
       OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none) AND has_function_privilege(r.oid, v_fn, 'EXECUTE'))
       OR has_function_privilege('authenticated', v_fn, 'EXECUTE') <> (v_fn = ANY (v_admin_rpcs))
       OR has_function_privilege('service_role', v_fn, 'EXECUTE') = (v_fn = ANY (v_internal)) THEN
      RAISE EXCEPTION 'ASAAS_0099_UNEXPECTED_FUNCTION_PRIVILEGE' USING ERRCODE = '42501', DETAIL = v_fn::regprocedure::text;
    END IF;
  END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 5. CONTROLE C1: fail closed por estrutura, na mesma transacao (mesmo padrao da secao 11 da migration 0098).
-- Nenhum papel e assumido; nenhum papel, vinculo, atributo ou privilegio protegido e alterado. As condicoes
-- sobre os papeis administrados pela plataforma nao podem ser escritas aqui (uma migration nao pode cita-los):
-- sao conferidas, somente leitura, fora desta transacao, imediatamente antes e depois da aplicacao
-- (docs/asaas-hardening-0099.md). Esta secao prova estrutura, nao comportamento.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
  v_tables constant regclass[] := ARRAY[
    'public.store_asaas_accounts'::regclass, 'public.store_asaas_customers'::regclass,
    'public.asaas_subaccount_creation_authorizations'::regclass, 'public.asaas_customer_send_authorizations'::regclass,
    'public.asaas_webhook_events'::regclass, 'public.asaas_baas_ui_access'::regclass];
  v_ui constant regclass := 'public.asaas_baas_ui_access'::regclass;
  v_guard constant regprocedure := 'public._guard_asaas_core_writer()'::regprocedure;
  v_truncate constant regprocedure := 'public._block_asaas_financial_truncate()'::regprocedure;
  v_backend_assert constant regprocedure := 'public._assert_asaas_backend_executor()'::regprocedure;
  v_admin_assert constant regprocedure := 'public._assert_asaas_admin_executor()'::regprocedure;
  v_safe constant text[] := ARRAY['search_path=pg_catalog, public, pg_temp'];
  v_plpgsql constant oid := (SELECT oid FROM pg_language WHERE lanname = 'plpgsql');
BEGIN
  -- 5.1 Dono unico das seis tabelas e das dezenove funcoes.
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_asaas_accounts'::regclass;
  IF v_owner IS NULL OR EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND relowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid IN (v_guard, v_truncate, v_backend_assert, v_admin_assert) AND proowner <> v_owner) THEN
    RAISE EXCEPTION 'ASAAS_0099_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;

  -- 5.2 As 15 RPCs: mesmo contrato de antes (assinatura, retorno, volatilidade), executam como o dono, sao
  -- PL/pgSQL com o search_path seguro como unica configuracao, chamam a assertiva de executor antes de qualquer
  -- outra instrucao, e o corpo e exatamente o anterior acrescido dessa unica linha.
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
    ('public.admin_set_asaas_homologation_ui_access(uuid,boolean,text)', 'admin', 'jsonb', 'db33d3ed00dfd0460c1239544e7350c7'),
    ('public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz)', 'admin', 'jsonb', 'c5dcf4c25ae700057b7b733f0772db73'),
    ('public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz)', 'admin', 'jsonb', '53157dc250e8c8abc267cf4461d31b84'),
    ('public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid)', 'admin', 'jsonb', 'a46804ee0eaf287635f358909fb2bd2c'),
    ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', 'admin', 'void', 'c880a8ca9101661bef5604ca814be1ec'),
    ('public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid)', 'backend', 'jsonb', '54ab99152074e845b9a14688889c26c7'),
    ('public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text)', 'backend', 'boolean', '405ceb5967b336a2417d6c9084304e41'),
    ('public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text)', 'backend', 'boolean', 'a7ddf0075966d9a5d71da252d9d9550b'),
    ('public.fail_asaas_subaccount_creation(uuid,text,text,text,text)', 'backend', 'boolean', 'db5c511c082245a816024be28ced1ce4'),
    ('public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text)', 'backend', 'jsonb', '873fe0053b9de893808d078fb985ffd2'),
    ('public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text)', 'backend', 'jsonb', '4db4bbfb544f37d1a4365d017372ce21'),
    ('public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text)', 'backend', 'jsonb', '91c3ea9512eb8b414153759772ca801d'),
    ('public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid)', 'backend', 'boolean', '2fd42dd47793afa461212286f2863741'),
    ('public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)', 'backend', 'jsonb', '63f6709c7d312848b1a3e84740e3812c'),
    ('public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer)', 'backend', 'jsonb', '7be18f28a146a8ec14239413405b6713')
  ) e(sig, kind, ret, src_md5)
  WHERE NOT EXISTS (SELECT 1 FROM pg_proc p
    WHERE p.oid = to_regprocedure(e.sig) AND p.proowner = v_owner AND p.prolang = v_plpgsql
      AND p.prosecdef AND p.proconfig = v_safe AND p.provolatile = 'v' AND NOT p.proisstrict AND NOT p.proretset
      AND p.prorettype = e.ret::regtype
      AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '')
            ~ ('^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_' || e.kind || '_executor\(\);')
      AND md5(replace(p.prosrc, E'\n  PERFORM public._assert_asaas_' || e.kind || '_executor();', '')) = e.src_md5);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0099_FUNCTION_NOT_SAFE' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 5.3 As guardas e assertivas executam com os privilegios do executor real (nunca SECURITY DEFINER) e ainda
  -- contem a recusa. Inclui a funcao compartilhada com a migration 0098.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p
    WHERE p.oid IN (v_guard, v_truncate, v_backend_assert, v_admin_assert)
      AND (p.prolang <> v_plpgsql OR p.proconfig IS DISTINCT FROM v_safe OR p.prosecdef
           OR (p.oid = v_guard AND (p.prorettype <> 'trigger'::regtype
                 OR p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_DIRECT_WRITE_BLOCKED''%'))
           OR (p.oid = v_truncate AND (p.prorettype <> 'trigger'::regtype
                 OR p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_HISTORY_IMMUTABLE''%'))
           OR (p.oid = v_backend_assert AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_BACKEND_EXECUTOR_NOT_AUTHORIZED''%')
           OR (p.oid = v_admin_assert AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_ADMIN_EXECUTOR_NOT_AUTHORIZED''%'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0099_FUNCTION_NOT_SAFE' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 5.4 Compatibilidade com a migration 0098: as duas RPCs de cobranca continuam chamando a propria assertiva
  -- antes de tudo e a guarda financeira continua como criada.
  IF EXISTS (SELECT 1 FROM (VALUES
        ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'),
        ('public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)')) e(sig)
      WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND p.prosecdef AND p.proconfig = v_safe
        AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_financial_executor\(\);'))
     OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public._guard_asaas_financial_writer()')
        AND NOT p.prosecdef AND p.proconfig = v_safe AND p.prosrc LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED''%')
     OR (SELECT count(*) FROM pg_trigger g WHERE NOT g.tgisinternal AND g.tgenabled = 'O'
           AND g.tgrelid IN ('public.store_charges'::regclass, 'public.asaas_order_payer_associations'::regclass)
           AND (g.tgname, g.tgtype) IN (('a00_asaas_financial_writer_row', 31), ('a00_asaas_financial_writer_stmt', 46),
             ('a00_asaas_financial_writer_stmt', 62), ('trg_store_charge_integrity', 31), ('trg_store_charges_no_truncate', 34),
             ('trg_asaas_order_payer_association', 31), ('trg_asaas_order_payer_association_no_truncate', 34))) <> 8 THEN
    RAISE EXCEPTION 'ASAAS_0099_PHASE61_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 5.5 RLS ativo nas seis tabelas. Cinco sem nenhuma politica; a tabela de visibilidade com exatamente a
  -- politica existente de consulta administrativa (SELECT, permissiva, so authenticated, so administradores).
  IF EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND NOT relrowsecurity)
     OR EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = ANY (v_tables) AND polrelid <> v_ui)
     OR (SELECT count(*) FROM pg_policy WHERE polrelid = v_ui) <> 1
     OR NOT EXISTS (SELECT 1 FROM pg_policy o WHERE o.polrelid = v_ui
          AND o.polname = 'Admins read asaas baas ui access' AND o.polcmd = 'r' AND o.polpermissive
          AND o.polroles = ARRAY['authenticated'::regrole::oid] AND o.polwithcheck IS NULL
          AND pg_get_expr(o.polqual, o.polrelid) ~ '^\(?(public\.)?has_role\(auth\.uid\(\), ''admin''::(public\.)?app_role\)\)?$') THEN
    RAISE EXCEPTION 'ASAAS_0099_RLS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 5.6 Gatilhos. Cada um dos 18 gatilhos de protecao existe exatamente como criado: tabela, funcao, nivel,
  -- momento, eventos, ativo, sem condicao e sem lista de colunas. Bits de tgtype: 1 linha, 2 before, 4 insert,
  -- 8 delete, 16 update, 32 truncate. Os 4 gatilhos anteriores das tabelas continuam como estavam, e nao ha
  -- nenhum outro gatilho nas seis tabelas.
  SELECT string_agg(e.rel::text || '.' || e.name, ', ') INTO v_bad
    FROM (VALUES
      ('public.store_asaas_accounts'::regclass, 'a00_asaas_account_writer_row', v_guard::oid, 31),
      ('public.store_asaas_accounts'::regclass, 'a00_asaas_account_writer_stmt', v_guard::oid, 62),
      ('public.store_asaas_accounts'::regclass, 'trg_store_asaas_accounts_no_truncate', v_truncate::oid, 34),
      ('public.store_asaas_customers'::regclass, 'a00_asaas_customer_writer_row', v_guard::oid, 31),
      ('public.store_asaas_customers'::regclass, 'a00_asaas_customer_writer_stmt', v_guard::oid, 46),
      ('public.store_asaas_customers'::regclass, 'trg_store_asaas_customers_no_truncate', v_truncate::oid, 34),
      ('public.asaas_subaccount_creation_authorizations'::regclass, 'a00_asaas_subaccount_auth_writer_row', v_guard::oid, 31),
      ('public.asaas_subaccount_creation_authorizations'::regclass, 'a00_asaas_subaccount_auth_writer_stmt', v_guard::oid, 62),
      ('public.asaas_subaccount_creation_authorizations'::regclass, 'trg_asaas_subaccount_creation_auth_no_truncate', v_truncate::oid, 34),
      ('public.asaas_customer_send_authorizations'::regclass, 'a00_asaas_customer_auth_writer_row', v_guard::oid, 31),
      ('public.asaas_customer_send_authorizations'::regclass, 'a00_asaas_customer_auth_writer_stmt', v_guard::oid, 62),
      ('public.asaas_customer_send_authorizations'::regclass, 'trg_asaas_customer_send_auth_no_truncate', v_truncate::oid, 34),
      ('public.asaas_webhook_events'::regclass, 'a00_asaas_webhook_event_writer_row', v_guard::oid, 31),
      ('public.asaas_webhook_events'::regclass, 'a00_asaas_webhook_event_writer_stmt', v_guard::oid, 62),
      ('public.asaas_webhook_events'::regclass, 'trg_asaas_webhook_events_no_truncate', v_truncate::oid, 34),
      ('public.asaas_baas_ui_access'::regclass, 'a00_asaas_ui_access_writer_row', v_guard::oid, 31),
      ('public.asaas_baas_ui_access'::regclass, 'a00_asaas_ui_access_writer_stmt', v_guard::oid, 54),
      ('public.asaas_baas_ui_access'::regclass, 'trg_asaas_baas_ui_access_no_truncate', v_truncate::oid, 34),
      ('public.store_asaas_accounts'::regclass, 'trg_store_asaas_accounts_updated_at', 'public.update_updated_at_column()'::regprocedure::oid, 19),
      ('public.store_asaas_customers'::regclass, 'trg_store_asaas_customers_updated_at', 'public.update_updated_at_column()'::regprocedure::oid, 19),
      ('public.store_asaas_customers'::regclass, 'trg_asaas_customer_identity', 'public._guard_asaas_customer_identity()'::regprocedure::oid, 23),
      ('public.asaas_customer_send_authorizations'::regclass, 'trg_asaas_customer_send_auth_immutable', 'public._guard_asaas_customer_send_auth()'::regprocedure::oid, 19)
    ) e(rel, name, fn, typ)
    WHERE NOT EXISTS (SELECT 1 FROM pg_trigger g
      WHERE g.tgrelid = e.rel AND g.tgname = e.name AND g.tgfoid = e.fn AND g.tgtype = e.typ
        AND g.tgenabled = 'O' AND NOT g.tgisinternal AND g.tgqual IS NULL AND g.tgattr::text = ''
        AND g.tgconstraint = 0 AND g.tgparentid = 0);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0099_PROTECTION_TRIGGER_NOT_AS_EXPECTED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  IF (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal) <> 22 THEN
    RAISE EXCEPTION 'ASAAS_0099_UNEXPECTED_TRIGGER' USING ERRCODE = '55000';
  END IF;
  -- Nenhum gatilho das seis tabelas esta desligado ou limitado ao modo replica.
  SELECT string_agg(g.tgrelid::regclass::text || '.' || g.tgname, ', ') INTO v_bad FROM pg_trigger g
    WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal AND g.tgenabled NOT IN ('O', 'A');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0099_TRIGGER_DISABLED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  -- A guarda dispara primeiro: todo outro gatilho de cada tabela ordena depois dos dois gatilhos de guarda
  -- (os de instrucao disparam antes dos de linha, cada nivel em ordem de nome).
  SELECT string_agg(g.tgrelid::regclass::text || '.' || g.tgname, ', ') INTO v_bad FROM pg_trigger g
    WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal AND g.tgfoid <> v_guard
      AND g.tgname::text COLLATE "C" < (SELECT max(t.tgname::text COLLATE "C") FROM pg_trigger t
                                         WHERE t.tgrelid = g.tgrelid AND t.tgfoid = v_guard);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0099_GUARD_NOT_FIRST' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 5.7 As unicas origens operacionais aceitas: papel de login authenticator trocado para service_role (backend)
  -- ou para authenticated (administrador). Nenhum deles pode ser superusuario.
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated' AND NOT rolsuper AND NOT rolbypassrls)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper)
     OR NOT pg_has_role('authenticator', 'service_role', 'SET')
     OR NOT pg_has_role('authenticator', 'authenticated', 'SET') THEN
    RAISE EXCEPTION 'ASAAS_0099_API_PATH_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
