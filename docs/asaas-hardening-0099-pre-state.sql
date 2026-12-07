-- ============================================================================
-- ASAAS HARDENING 0099 - ESTADO ANTERIOR (REFERENCIA DE REVERSAO). NAO E UMA MIGRATION.
-- Definicoes, atributos e ACLs lidos do catalogo real, somente leitura, em 07/12/2026, antes da 0099.
-- ATENCAO: executar este arquivo REINTRODUZ as vulnerabilidades demonstradas nas Fases 1 a 5.2.
-- Uso somente apos o commit da 0099, com autorizacao expressa e especifica, pelo mecanismo oficial.
-- Nunca executar automaticamente. Nao apaga registros, eventos processados nem historico.
-- ============================================================================

-- R1. Remover os 18 gatilhos criados pela 0099 (as tabelas e seus dados permanecem).
DROP TRIGGER a00_asaas_account_writer_row ON public.store_asaas_accounts;
DROP TRIGGER a00_asaas_account_writer_stmt ON public.store_asaas_accounts;
DROP TRIGGER trg_store_asaas_accounts_no_truncate ON public.store_asaas_accounts;
DROP TRIGGER a00_asaas_customer_writer_row ON public.store_asaas_customers;
DROP TRIGGER a00_asaas_customer_writer_stmt ON public.store_asaas_customers;
DROP TRIGGER trg_store_asaas_customers_no_truncate ON public.store_asaas_customers;
DROP TRIGGER a00_asaas_subaccount_auth_writer_row ON public.asaas_subaccount_creation_authorizations;
DROP TRIGGER a00_asaas_subaccount_auth_writer_stmt ON public.asaas_subaccount_creation_authorizations;
DROP TRIGGER trg_asaas_subaccount_creation_auth_no_truncate ON public.asaas_subaccount_creation_authorizations;
DROP TRIGGER a00_asaas_customer_auth_writer_row ON public.asaas_customer_send_authorizations;
DROP TRIGGER a00_asaas_customer_auth_writer_stmt ON public.asaas_customer_send_authorizations;
DROP TRIGGER trg_asaas_customer_send_auth_no_truncate ON public.asaas_customer_send_authorizations;
DROP TRIGGER a00_asaas_webhook_event_writer_row ON public.asaas_webhook_events;
DROP TRIGGER a00_asaas_webhook_event_writer_stmt ON public.asaas_webhook_events;
DROP TRIGGER trg_asaas_webhook_events_no_truncate ON public.asaas_webhook_events;
DROP TRIGGER a00_asaas_ui_access_writer_row ON public.asaas_baas_ui_access;
DROP TRIGGER a00_asaas_ui_access_writer_stmt ON public.asaas_baas_ui_access;
DROP TRIGGER trg_asaas_baas_ui_access_no_truncate ON public.asaas_baas_ui_access;

-- R2. Restaurar as 15 definicoes exatas (pg_get_functiondef do catalogo real; dono e ACL sao preservados por CREATE OR REPLACE).
-- public.admin_set_asaas_homologation_ui_access(uuid,boolean,text)  md5(prosrc)=db33d3ed00dfd0460c1239544e7350c7  ACL={postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.admin_set_asaas_homologation_ui_access(p_store_id uuid, p_enabled boolean, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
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

-- public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz)  md5(prosrc)=c5dcf4c25ae700057b7b733f0772db73  ACL={postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.admin_authorize_asaas_subaccount_creation(p_store_id uuid, p_actor_id uuid, p_expires_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_id uuid; v_actor uuid:=auth.uid();
BEGIN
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

-- public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz)  md5(prosrc)=53157dc250e8c8abc267cf4461d31b84  ACL={postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.admin_authorize_asaas_customer_send(p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_actor_id uuid, p_document text, p_external_reference text, p_attempt_token uuid, p_payload_hash text, p_expires_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_admin uuid := auth.uid();
  c public.store_asaas_customers%ROWTYPE;
  v_id uuid;
  v_now timestamptz;
BEGIN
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

-- public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid)  md5(prosrc)=a46804ee0eaf287635f358909fb2bd2c  ACL={postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.admin_recover_asaas_customer_reservation(p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_actor_id uuid, p_document text, p_external_reference text, p_attempt_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_admin uuid := auth.uid();
  c public.store_asaas_customers%ROWTYPE;
  v_now timestamptz;
  v_attempt_token uuid;
  v_lease_expires_at timestamptz;
BEGIN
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

-- public._lock_asaas_customer_scope(uuid,uuid,text,uuid)  md5(prosrc)=c880a8ca9101661bef5604ca814be1ec  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public._lock_asaas_customer_scope(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE a public.store_asaas_accounts%ROWTYPE;
BEGIN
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

-- public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid)  md5(prosrc)=54ab99152074e845b9a14688889c26c7  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.begin_asaas_subaccount_creation(p_actor uuid, p_store_id uuid, p_webhook_token_hash text, p_authorization_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  r public.store_asaas_accounts%ROWTYPE;
  v_attempt uuid;
  g public.asaas_subaccount_creation_authorizations%ROWTYPE;
BEGIN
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

-- public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text)  md5(prosrc)=405ceb5967b336a2417d6c9084304e41  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.capture_asaas_subaccount_credentials(p_attempt_token uuid, p_asaas_account_id text, p_wallet_id text, p_account_number text, p_encrypted_api_key text, p_api_key_fingerprint text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE r public.store_asaas_accounts%ROWTYPE;
BEGIN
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

-- public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text)  md5(prosrc)=a7ddf0075966d9a5d71da252d9d9550b  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.complete_asaas_subaccount_creation(p_attempt_token uuid, p_commercial_status text, p_bank_account_status text, p_document_status text, p_general_approval_status text, p_status text, p_last_error_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE r public.store_asaas_accounts%ROWTYPE;
BEGIN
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

-- public.fail_asaas_subaccount_creation(uuid,text,text,text,text)  md5(prosrc)=db5c511c082245a816024be28ced1ce4  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.fail_asaas_subaccount_creation(p_attempt_token uuid, p_error_code text, p_asaas_account_id text, p_wallet_id text, p_account_number text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE r public.store_asaas_accounts%ROWTYPE;
BEGIN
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

-- public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text)  md5(prosrc)=873fe0053b9de893808d078fb985ffd2  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.apply_asaas_account_webhook(p_store_id uuid, p_webhook_token_hash text, p_event_id text, p_event_type text, p_account_id text, p_payload jsonb, p_commercial_status text, p_bank_account_status text, p_document_status text, p_general_approval_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE a public.store_asaas_accounts%ROWTYPE; e public.asaas_webhook_events%ROWTYPE;
BEGIN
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

-- public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text)  md5(prosrc)=4db4bbfb544f37d1a4365d017372ce21  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.reconcile_asaas_account_events(p_store_id uuid, p_account_id text, p_webhook_token_hash text, p_expected_revision bigint, p_through timestamp with time zone, p_commercial_status text, p_bank_account_status text, p_document_status text, p_general_approval_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE a public.store_asaas_accounts%ROWTYPE; v_count integer;
BEGIN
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

-- public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text)  md5(prosrc)=91c3ea9512eb8b414153759772ca801d  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.reserve_asaas_customer(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_document text, p_name text, p_customer_profile_id uuid DEFAULT NULL::uuid, p_email text DEFAULT NULL::text, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c public.store_asaas_customers%ROWTYPE; v_matches uuid[];
BEGIN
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

-- public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid)  md5(prosrc)=2fd42dd47793afa461212286f2863741  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.record_asaas_customer_unknown(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_attempt_token uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM public._lock_asaas_customer_scope(p_actor,p_store_id,p_environment,p_account_id);
  UPDATE public.store_asaas_customers SET reservation_state='unknown',last_error_code='RESULT_UNKNOWN'
  WHERE id=p_customer_id AND store_id=p_store_id AND environment=p_environment AND store_asaas_account_id=p_account_id
    AND attempt_token=p_attempt_token AND send_started_at IS NOT NULL AND reservation_state IN ('sending','unknown');
  RETURN FOUND;
END; $function$;

-- public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)  md5(prosrc)=63f6709c7d312848b1a3e84740e3812c  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.claim_asaas_customer_send(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_authorization_id uuid, p_attempt_token uuid, p_document text, p_external_reference text, p_payload_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  c public.store_asaas_customers%ROWTYPE;
  g public.asaas_customer_send_authorizations%ROWTYPE;
  v_sent_at timestamptz;
  v_now timestamptz;
BEGIN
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

-- public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer)  md5(prosrc)=7be18f28a146a8ec14239413405b6713  ACL={postgres=X/postgres,service_role=X/postgres,sandbox_exec_nkoogfznnqlnragbauez=X/postgres}
CREATE OR REPLACE FUNCTION public.complete_asaas_customer_reservation(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_attempt_token uuid, p_external_reference text, p_document text, p_provider_id text, p_match_count integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c public.store_asaas_customers%ROWTYPE;
BEGIN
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

-- R3. Remover as 3 funcoes criadas pela 0099 (somente depois de R1 e R2).
DROP FUNCTION public._guard_asaas_core_writer();
DROP FUNCTION public._assert_asaas_backend_executor();
DROP FUNCTION public._assert_asaas_admin_executor();

-- R4. Restaurar exatamente as ACLs anteriores das seis tabelas (a 0099 so altera concessoes de PUBLIC, anon,
-- authenticated e service_role; as concessoes dos papeis administrados pela plataforma nao sao tocadas).
-- asaas_baas_ui_access: relacl anterior = {postgres=arwdDxtm/postgres,anon=arwdDxtm/postgres,authenticated=arwdDxtm/postgres,service_role=arwdDxtm/postgres,<papel-interno>=ar/postgres,<papel-interno>=ar/postgres}
-- asaas_customer_send_authorizations: relacl anterior = {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,<papel-interno>=ar/postgres,<papel-interno>=ar/postgres}
-- asaas_subaccount_creation_authorizations: relacl anterior = {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,<papel-interno>=ar/postgres,<papel-interno>=ar/postgres}
-- asaas_webhook_events: relacl anterior = {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,<papel-interno>=ar/postgres,<papel-interno>=ar/postgres}
-- store_asaas_accounts: relacl anterior = {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,<papel-interno>=ar/postgres,<papel-interno>=ar/postgres}
-- store_asaas_customers: relacl anterior = {postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres,<papel-interno>=ar/postgres,<papel-interno>=ar/postgres}
GRANT ALL ON public.store_asaas_accounts, public.store_asaas_customers,
  public.asaas_subaccount_creation_authorizations, public.asaas_customer_send_authorizations,
  public.asaas_webhook_events TO service_role;
GRANT ALL ON public.asaas_baas_ui_access TO anon, authenticated, service_role;
-- As ACLs das 15 funcoes nao sao alteradas pela 0099 (as instrucoes REVOKE/GRANT da 0099 repetem o estado existente).
