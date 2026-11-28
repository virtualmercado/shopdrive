-- PROPOSAL ONLY: Phase 5.2 complementary migration for single-use customer send authorization.
-- Await explicit approval before applying. No authorizations or operational rows are seeded.
CREATE TABLE public.asaas_customer_send_authorizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  environment text NOT NULL CHECK (environment = 'sandbox'),
  store_asaas_account_id uuid NOT NULL,
  store_asaas_customer_id uuid NOT NULL REFERENCES public.store_asaas_customers(id) ON DELETE RESTRICT,
  authorized_by uuid NOT NULL,
  actor_id uuid NOT NULL,
  cpf_cnpj_normalized text NOT NULL CHECK (cpf_cnpj_normalized ~ '^[0-9]{11}([0-9]{3})?$'),
  external_reference text NOT NULL CHECK (
    external_reference ~ '^sd_customer_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  attempt_token uuid NOT NULL,
  payload_hash text NOT NULL CHECK (payload_hash ~ '^[a-f0-9]{64}$'),
  enabled boolean NOT NULL DEFAULT false,
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT asaas_customer_send_auth_account_fkey
    FOREIGN KEY (store_asaas_account_id, store_id, environment)
    REFERENCES public.store_asaas_accounts(id, store_id, environment) ON DELETE RESTRICT,
  CONSTRAINT asaas_customer_send_auth_consumed_check CHECK (
    consumed_at IS NULL OR enabled = false
  )
);
REVOKE ALL ON public.asaas_customer_send_authorizations FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.asaas_customer_send_authorizations TO service_role;
ALTER TABLE public.asaas_customer_send_authorizations ENABLE ROW LEVEL SECURITY;
CREATE INDEX idx_asaas_customer_send_auth_store ON public.asaas_customer_send_authorizations(store_id, environment);
CREATE INDEX idx_asaas_customer_send_auth_account ON public.asaas_customer_send_authorizations(store_asaas_account_id);
CREATE INDEX idx_asaas_customer_send_auth_customer ON public.asaas_customer_send_authorizations(store_asaas_customer_id);
CREATE INDEX idx_asaas_customer_send_auth_actor ON public.asaas_customer_send_authorizations(actor_id);
CREATE INDEX idx_asaas_customer_send_auth_admin ON public.asaas_customer_send_authorizations(authorized_by);
CREATE UNIQUE INDEX idx_asaas_customer_send_auth_active
  ON public.asaas_customer_send_authorizations(store_asaas_customer_id)
  WHERE enabled AND consumed_at IS NULL;

CREATE FUNCTION public._guard_asaas_customer_send_auth() RETURNS trigger
LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF ROW(NEW.id, NEW.store_id, NEW.environment, NEW.store_asaas_account_id, NEW.store_asaas_customer_id,
         NEW.authorized_by, NEW.actor_id, NEW.cpf_cnpj_normalized, NEW.external_reference,
         NEW.attempt_token, NEW.payload_hash, NEW.expires_at, NEW.created_at)
     IS DISTINCT FROM
     ROW(OLD.id, OLD.store_id, OLD.environment, OLD.store_asaas_account_id, OLD.store_asaas_customer_id,
         OLD.authorized_by, OLD.actor_id, OLD.cpf_cnpj_normalized, OLD.external_reference,
         OLD.attempt_token, OLD.payload_hash, OLD.expires_at, OLD.created_at)
     OR (OLD.consumed_at IS NOT NULL AND (NEW.consumed_at IS DISTINCT FROM OLD.consumed_at OR NEW.enabled))
     OR (NOT OLD.enabled AND NEW.enabled) THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_AUTH_IMMUTABLE' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END; $$;
CREATE TRIGGER trg_asaas_customer_send_auth_immutable
  BEFORE UPDATE ON public.asaas_customer_send_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_customer_send_auth();
REVOKE ALL ON FUNCTION public._guard_asaas_customer_send_auth() FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.admin_authorize_asaas_customer_send(
  p_store_id uuid,
  p_environment text,
  p_account_id uuid,
  p_customer_id uuid,
  p_actor_id uuid,
  p_document text,
  p_external_reference text,
  p_attempt_token uuid,
  p_payload_hash text,
  p_expires_at timestamptz
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_admin uuid := auth.uid();
  c public.store_asaas_customers%ROWTYPE;
  v_id uuid;
BEGIN
  IF v_admin IS NULL OR NOT public.has_role(v_admin, 'admin')
     OR p_actor_id IS NULL OR NOT public.has_role(p_actor_id, 'admin') THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(v_admin, p_store_id, p_environment, p_account_id);
  IF p_expires_at IS NULL OR p_expires_at <= now() OR p_expires_at > now() + interval '1 hour'
     OR p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$'
     OR p_customer_id IS NULL OR p_attempt_token IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id
      AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  IF NOT FOUND OR c.reservation_state IS DISTINCT FROM 'reserved'
     OR c.send_started_at IS NOT NULL OR c.asaas_customer_id IS NOT NULL
     OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document
     OR c.external_reference IS DISTINCT FROM p_external_reference
     OR c.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  UPDATE public.asaas_customer_send_authorizations
    SET enabled = false
    WHERE store_asaas_customer_id = c.id AND enabled AND consumed_at IS NULL AND expires_at <= now();
  IF EXISTS (
    SELECT 1 FROM public.asaas_customer_send_authorizations
    WHERE store_asaas_customer_id = c.id AND enabled AND consumed_at IS NULL AND expires_at > now()
  ) THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_AUTHORIZATION_EXISTS' USING ERRCODE = '22023';
  END IF;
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
REVOKE ALL ON FUNCTION public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz) TO authenticated, service_role;

CREATE FUNCTION public.claim_asaas_customer_send(
  p_actor uuid,
  p_store_id uuid,
  p_environment text,
  p_account_id uuid,
  p_customer_id uuid,
  p_authorization_id uuid,
  p_attempt_token uuid,
  p_document text,
  p_external_reference text,
  p_payload_hash text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  c public.store_asaas_customers%ROWTYPE;
  g public.asaas_customer_send_authorizations%ROWTYPE;
  v_sent_at timestamptz;
BEGIN
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_customer_id IS NULL OR p_authorization_id IS NULL OR p_attempt_token IS NULL
     OR p_document IS NULL OR p_document !~ '^[0-9]{11}([0-9]{3})?$'
     OR p_external_reference IS NULL OR p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id
      AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('state', 'not_found');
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
  IF c.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RETURN jsonb_build_object('state', 'stale_attempt');
  END IF;
  IF c.cpf_cnpj_normalized IS DISTINCT FROM p_document OR c.external_reference IS DISTINCT FROM p_external_reference THEN
    RETURN jsonb_build_object('state', 'identity_conflict');
  END IF;
  SELECT * INTO g FROM public.asaas_customer_send_authorizations
    WHERE id = p_authorization_id FOR UPDATE;
  IF NOT FOUND OR NOT g.enabled OR g.consumed_at IS NOT NULL OR g.expires_at <= now()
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
  UPDATE public.asaas_customer_send_authorizations
    SET consumed_at = clock_timestamp(), enabled = false
    WHERE id = g.id;
  UPDATE public.store_asaas_customers
    SET reservation_state = 'sending',
        send_started_at = clock_timestamp(),
        lease_expires_at = clock_timestamp() + interval '2 minutes',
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

-- Require prior send evidence (send_started_at + sending/unknown state) before linking a payer.
CREATE OR REPLACE FUNCTION public.complete_asaas_customer_reservation(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_attempt_token uuid, p_external_reference text,
  p_document text, p_provider_id text, p_match_count integer
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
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
  IF p_match_count IS DISTINCT FROM 1 OR c.external_reference IS DISTINCT FROM p_external_reference
    OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document OR p_provider_id IS NULL OR p_provider_id !~ '^cus_[A-Za-z0-9]+$' THEN
    UPDATE public.store_asaas_customers SET reservation_state = 'blocked', last_error_code = CASE
      WHEN p_match_count = 0 THEN 'NO_MATCH' WHEN p_match_count > 1 THEN 'MULTIPLE_MATCHES' ELSE 'IDENTITY_CONFLICT' END WHERE id = c.id;
    RETURN jsonb_build_object('state', 'reconciliation_required');
  END IF;
  IF c.send_started_at IS NULL OR c.reservation_state NOT IN ('sending', 'unknown') THEN
    RETURN jsonb_build_object('state', 'send_not_claimed');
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