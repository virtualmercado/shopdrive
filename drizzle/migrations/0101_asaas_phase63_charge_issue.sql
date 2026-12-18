-- ============================================================================
-- MIGRATION 0101 (PROPOSTA - NAO APLICADA): ASAAS BAAS - FASE 6.3 - PRIMEIRA EMISSAO DE BOLETO (SANDBOX)
-- Completa o fluxo de autorizacao e emissao sobre a infraestrutura das migrations 0098, 0099 e 0100:
--   pedido sintetico de homologacao + associacao ao pagador existente; autorizacao Master individual da emissao;
--   reivindicacao atomica do envio (consumo da autorizacao); resultado inconclusivo; vinculo da cobranca criada
--   mediante evidencia de identidade; dados de apresentacao do boleto.
-- Reutiliza os Controles A e B (0098/0099) e a trava de escopo da loja de homologacao. Nenhum papel administrado
-- pela plataforma e citado. Nenhum papel, vinculo, atributo, dono ou privilegio padrao e alterado. Nenhuma
-- funcao, gatilho, tabela, coluna ou regra das migrations anteriores e recriada ou alterada. Nenhuma linha e
-- criada pela migration. Nao altera payment_status, estoque, checkout nem gateways: a unica escrita em pedidos e
-- a INSERCAO do pedido sintetico, feita somente pela funcao 3.1, na loja de homologacao.
-- Qualquer desvio estrutural recusa a migration inteira, na mesma transacao.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regprocedure('public._assert_asaas_financial_executor()') IS NULL
     OR to_regprocedure('public._guard_asaas_financial_writer()') IS NULL
     OR to_regprocedure('public._block_asaas_financial_truncate()') IS NULL
     OR to_regprocedure('public._guard_store_charge_integrity()') IS NULL
     OR to_regprocedure('public._guard_asaas_core_writer()') IS NULL
     OR to_regprocedure('public._assert_asaas_admin_executor()') IS NULL
     OR to_regprocedure('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)') IS NULL
     OR to_regprocedure('public._guard_store_charge_financial_projection()') IS NULL
     OR to_regprocedure('public._asaas_money(text)') IS NULL
     OR to_regprocedure('public._asaas_date(text)') IS NULL
     OR to_regprocedure('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)') IS NULL
     OR to_regclass('public.asaas_financial_webhook_events') IS NULL
     OR to_regclass('public.asaas_order_payer_associations') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0101_PREVIOUS_PHASES_MISSING' USING ERRCODE = '55000';
  END IF;
  IF to_regclass('public.asaas_charge_send_authorizations') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN (
                  '_guard_asaas_charge_send_auth', 'prepare_asaas_homologation_order', 'admin_authorize_asaas_charge_send',
                  'recover_asaas_charge_reservation', 'claim_asaas_charge_send', 'record_asaas_charge_unknown', 'record_asaas_charge_rejected',
                  'complete_asaas_charge_send', 'record_asaas_charge_bank_slip')) THEN
    RAISE EXCEPTION 'ASAAS_0101_PRESTATE_OBJECT_EXISTS' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. AUTORIZACAO MASTER INDIVIDUAL DA EMISSAO. Uma linha autoriza exatamente um envio: esta cobranca, esta
-- tentativa, este conteudo (hash do corpo que sera transmitido), este valor, este vencimento, este operador,
-- ate este instante. Consumida uma unica vez, na mesma transacao que marca o inicio do envio.
-- ----------------------------------------------------------------------------
CREATE TABLE public.asaas_charge_send_authorizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  environment text NOT NULL,
  store_asaas_account_id uuid NOT NULL,
  store_charge_id uuid NOT NULL REFERENCES public.store_charges (id) ON DELETE RESTRICT,
  authorized_by uuid NOT NULL,
  actor_id uuid NOT NULL,
  external_reference text NOT NULL,
  attempt_token uuid NOT NULL,
  payload_hash text NOT NULL,
  value numeric NOT NULL,
  due_date date NOT NULL,
  enabled boolean NOT NULL DEFAULT false,
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT asaas_charge_send_auth_account_fkey
    FOREIGN KEY (store_asaas_account_id, store_id, environment)
    REFERENCES public.store_asaas_accounts (id, store_id, environment) ON DELETE RESTRICT,
  -- Production permanece bloqueado nesta fase.
  CONSTRAINT asaas_charge_send_auth_environment_check CHECK (environment = 'sandbox'),
  CONSTRAINT asaas_charge_send_auth_reference_check CHECK (
    external_reference ~ '^sd_charge_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'),
  CONSTRAINT asaas_charge_send_auth_hash_check CHECK (payload_hash ~ '^[a-f0-9]{64}$'),
  CONSTRAINT asaas_charge_send_auth_value_check CHECK (value BETWEEN 5.00 AND 99999999.99 AND value = round(value, 2)),
  CONSTRAINT asaas_charge_send_auth_consumed_check CHECK (consumed_at IS NULL OR enabled = false)
);
COMMENT ON TABLE public.asaas_charge_send_authorizations IS 'Autorizacao Master individual e de uso unico para o envio de uma cobranca ao provedor. Historico: nunca apagado.';

CREATE INDEX idx_asaas_charge_send_auth_account ON public.asaas_charge_send_authorizations (store_asaas_account_id, store_id, environment);
CREATE INDEX idx_asaas_charge_send_auth_charge ON public.asaas_charge_send_authorizations (store_charge_id);
-- No maximo uma autorizacao disponivel por cobranca.
CREATE UNIQUE INDEX idx_asaas_charge_send_auth_active
  ON public.asaas_charge_send_authorizations (store_charge_id) WHERE enabled AND consumed_at IS NULL;

ALTER TABLE public.asaas_charge_send_authorizations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.asaas_charge_send_authorizations FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.asaas_charge_send_authorizations TO service_role;

CREATE FUNCTION public._guard_asaas_charge_send_auth()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_AUTH_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NOT NEW.enabled OR NEW.consumed_at IS NOT NULL OR NEW.expires_at <= clock_timestamp() THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_AUTH_INVALID' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;
  -- Identidade imutavel; consumo unico; autorizacao desativada ou consumida nunca volta a valer.
  IF ROW(NEW.id, NEW.store_id, NEW.environment, NEW.store_asaas_account_id, NEW.store_charge_id, NEW.authorized_by, NEW.actor_id,
         NEW.external_reference, NEW.attempt_token, NEW.payload_hash, NEW.value, NEW.due_date, NEW.expires_at, NEW.created_at)
     IS DISTINCT FROM
     ROW(OLD.id, OLD.store_id, OLD.environment, OLD.store_asaas_account_id, OLD.store_charge_id, OLD.authorized_by, OLD.actor_id,
         OLD.external_reference, OLD.attempt_token, OLD.payload_hash, OLD.value, OLD.due_date, OLD.expires_at, OLD.created_at)
     OR (OLD.consumed_at IS NOT NULL AND NEW.consumed_at IS DISTINCT FROM OLD.consumed_at)
     OR (NOT OLD.enabled AND NEW.enabled) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_AUTH_IMMUTABLE' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_asaas_charge_send_auth() FROM PUBLIC, anon, authenticated, service_role;

-- Controle A (funcao da migration 0099, a mesma da autorizacao de envio do pagador): aceita a origem
-- administrativa autenticada (autorizacao) e a origem de backend (consumo). O nome a00_ dispara primeiro.
CREATE TRIGGER a00_asaas_charge_auth_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_charge_send_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_charge_auth_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_charge_send_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER trg_asaas_charge_send_auth_integrity
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_charge_send_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_charge_send_auth();
CREATE TRIGGER trg_asaas_charge_send_auth_no_truncate
  BEFORE TRUNCATE ON public.asaas_charge_send_authorizations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- ----------------------------------------------------------------------------
-- 2. AUTORIZACAO (RPC administrativa). A identidade Master vem da sessao (auth.uid()), nunca de um argumento.
-- Nao grava em store_charges: a autorizacao termina, no maximo, junto com a reserva local e em 15 minutos.
-- ----------------------------------------------------------------------------
CREATE FUNCTION public.admin_authorize_asaas_charge_send(
  p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_actor_id uuid,
  p_external_reference text, p_attempt_token uuid, p_payload_hash text, p_expires_at timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_admin uuid := auth.uid(); ch public.store_charges%ROWTYPE; v_id uuid; v_now timestamptz;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_admin IS NULL OR NOT public.has_role(v_admin, 'admin')
     OR p_actor_id IS NULL OR NOT public.has_role(p_actor_id, 'admin') THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(v_admin, p_store_id, p_environment, p_account_id);
  IF p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$' OR p_charge_id IS NULL OR p_attempt_token IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO ch FROM public.store_charges
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR SHARE;
  v_now := clock_timestamp();
  IF NOT FOUND OR p_expires_at IS NULL OR p_expires_at <= v_now OR p_expires_at > v_now + interval '15 minutes'
     OR ch.reservation_state IS DISTINCT FROM 'reserved' OR ch.send_started_at IS NOT NULL OR ch.asaas_payment_id IS NOT NULL
     OR ch.billing_type IS DISTINCT FROM 'BOLETO'
     OR ch.lease_expires_at IS NULL OR ch.lease_expires_at <= v_now OR p_expires_at > ch.lease_expires_at
     OR ch.external_reference IS DISTINCT FROM p_external_reference
     OR ch.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  UPDATE public.asaas_charge_send_authorizations SET enabled = false
    WHERE store_charge_id = ch.id AND enabled AND consumed_at IS NULL AND expires_at <= v_now;
  IF EXISTS (SELECT 1 FROM public.asaas_charge_send_authorizations
             WHERE store_charge_id = ch.id AND enabled AND consumed_at IS NULL) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_AUTHORIZATION_EXISTS' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.asaas_charge_send_authorizations(store_id, environment, store_asaas_account_id, store_charge_id,
    authorized_by, actor_id, external_reference, attempt_token, payload_hash, value, due_date, enabled, expires_at)
  VALUES(p_store_id, p_environment, p_account_id, ch.id, v_admin, p_actor_id, ch.external_reference, ch.attempt_token,
    p_payload_hash, ch.original_value, ch.original_due_date, true, p_expires_at)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('authorizationId', v_id, 'chargeId', ch.id, 'externalReference', ch.external_reference,
    'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date, 'expiresAt', p_expires_at);
END; $$;
REVOKE ALL ON FUNCTION public.admin_authorize_asaas_charge_send(uuid,text,uuid,uuid,uuid,text,uuid,text,timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_authorize_asaas_charge_send(uuid,text,uuid,uuid,uuid,text,uuid,text,timestamptz) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. FUNCOES DE BACKEND (origem: authenticator + service_role; Controle B da migration 0098 antes de tudo).
-- O operador (p_actor) e o administrador cuja sessao o backend validou; a trava de escopo confirma o papel
-- de administrador, a loja de homologacao, o Sandbox e a subconta aprovada. Ordem de bloqueio, sempre a mesma:
-- subconta -> pedido -> pagador -> cobranca -> autorizacao.
-- ----------------------------------------------------------------------------

-- 3.1 Pedido sintetico de homologacao e sua associacao ao pagador existente, na mesma transacao.
-- O pedido nao tem itens (nenhum estoque), nao tem cliente nem dados de comprador (o nome vazio impede o
-- cadastro automatico de cliente e mantem o pedido sem vinculo comercial) e nao tem meio de pagamento.
-- A associacao e validada pelas regras da migration 0098 (pedido sem cliente, pagador vinculado sem perfil,
-- loja/ambiente/pagador de homologacao). Um pedido sintetico pendente por vez.
CREATE FUNCTION public.prepare_asaas_homologation_order(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_customer_id uuid, p_total numeric)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_order uuid; v_customer uuid; v_open uuid;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_customer_id IS NULL OR p_total IS NULL OR NOT (p_total BETWEEN 5.00 AND 100.00) OR p_total <> round(p_total, 2) THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  SELECT a.order_id INTO v_open FROM public.asaas_order_payer_associations a
    WHERE a.store_id = p_store_id AND a.environment = p_environment
      AND NOT EXISTS (SELECT 1 FROM public.store_charges c
                      WHERE c.store_id = a.store_id AND c.environment = a.environment AND c.order_id = a.order_id
                        AND c.reservation_state IN ('linked', 'blocked'))
    ORDER BY a.created_at LIMIT 1;
  IF v_open IS NOT NULL THEN
    RETURN jsonb_build_object('state', 'pending_order_exists', 'orderId', v_open);
  END IF;
  INSERT INTO public.orders(store_owner_id, customer_name, total_amount, subtotal, delivery_fee, status, payment_status,
    order_source, is_guest_order, notes)
  VALUES(p_store_id, '', p_total, p_total, 0, 'pending', 'pending', 'manual', false,
    'Pedido sintetico de homologacao Asaas (Sandbox). Sem itens, sem cliente e sem valor comercial.')
  RETURNING id INTO v_order;
  SELECT customer_id INTO v_customer FROM public.orders WHERE id = v_order;
  IF v_customer IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_HOMOLOGATION_ORDER_NOT_SYNTHETIC' USING ERRCODE = '55000';
  END IF;
  INSERT INTO public.asaas_order_payer_associations(store_id, environment, store_asaas_account_id, store_asaas_customer_id,
    order_id, authorized_by)
  VALUES(p_store_id, p_environment, p_account_id, p_customer_id, v_order, p_actor);
  RETURN jsonb_build_object('state', 'prepared', 'orderId', v_order, 'value', to_char(p_total, 'FM99999990.00'));
END; $$;
REVOKE ALL ON FUNCTION public.prepare_asaas_homologation_order(uuid,uuid,text,uuid,uuid,numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.prepare_asaas_homologation_order(uuid,uuid,text,uuid,uuid,numeric) TO service_role;

-- 3.2 Renovacao de uma reserva vencida que nunca iniciou envio: nova tentativa, novo prazo. Autorizacoes
-- anteriores deixam de valer. Uma cobranca cujo envio ja comecou nunca e renovada.
CREATE FUNCTION public.recover_asaas_charge_reservation(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_attempt_token uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE ch public.store_charges%ROWTYPE; v_token uuid; v_lease timestamptz;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  SELECT * INTO ch FROM public.store_charges
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  IF NOT FOUND OR p_attempt_token IS NULL OR ch.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RETURN jsonb_build_object('state', 'stale_attempt');
  END IF;
  IF ch.reservation_state IS DISTINCT FROM 'reserved' OR ch.send_started_at IS NOT NULL OR ch.asaas_payment_id IS NOT NULL
     OR ch.lease_expires_at IS NULL OR ch.lease_expires_at > clock_timestamp() THEN
    RETURN jsonb_build_object('state', 'recovery_blocked', 'chargeId', ch.id);
  END IF;
  UPDATE public.asaas_charge_send_authorizations SET enabled = false
    WHERE store_charge_id = ch.id AND enabled AND consumed_at IS NULL;
  v_token := gen_random_uuid();
  v_lease := clock_timestamp() + interval '15 minutes';
  UPDATE public.store_charges SET attempt_token = v_token, lease_expires_at = v_lease, last_error_code = NULL WHERE id = ch.id;
  RETURN jsonb_build_object('state', 'recovered', 'chargeId', ch.id, 'externalReference', ch.external_reference,
    'attemptToken', v_token, 'leaseExpiresAt', v_lease);
END; $$;
REVOKE ALL ON FUNCTION public.recover_asaas_charge_reservation(uuid,uuid,text,uuid,uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.recover_asaas_charge_reservation(uuid,uuid,text,uuid,uuid,uuid) TO service_role;

-- 3.3 Reivindicacao atomica do envio. Reconfere, sob bloqueio, imediatamente antes do envio: a elegibilidade
-- financeira do pedido e a exclusividade em relacao aos meios de pagamento existentes (somente leitura; nenhum
-- gateway e alterado), os termos autorizados, o pagador e a autorizacao Master exata. Consome a autorizacao e
-- marca o inicio do envio juntos. Depois disso a cobranca nunca volta a 'reserved': um segundo envio nao existe.
CREATE FUNCTION public.claim_asaas_charge_send(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_authorization_id uuid,
  p_attempt_token uuid, p_external_reference text, p_payload_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE ch public.store_charges%ROWTYPE; o public.orders%ROWTYPE; c public.store_asaas_customers%ROWTYPE;
  g public.asaas_charge_send_authorizations%ROWTYPE; v_now timestamptz; v_order uuid; v_sent timestamptz;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_charge_id IS NULL OR p_attempt_token IS NULL OR p_external_reference IS NULL THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  -- Leitura sem bloqueio apenas para conhecer o pedido (identidade imutavel da cobranca).
  SELECT order_id INTO v_order FROM public.store_charges
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = v_order AND store_owner_id = p_store_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  SELECT * INTO ch FROM public.store_charges WHERE id = p_charge_id FOR UPDATE;
  SELECT * INTO c FROM public.store_asaas_customers WHERE id = ch.store_asaas_customer_id FOR SHARE;
  IF ch.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RETURN jsonb_build_object('state', 'stale_attempt');
  END IF;
  IF ch.external_reference IS DISTINCT FROM p_external_reference THEN
    RETURN jsonb_build_object('state', 'identity_conflict');
  END IF;
  IF ch.reservation_state = 'linked' THEN
    RETURN jsonb_build_object('state', 'existing', 'chargeId', ch.id);
  END IF;
  IF ch.send_started_at IS NOT NULL OR ch.reservation_state IS DISTINCT FROM 'reserved' THEN
    RETURN jsonb_build_object('state', 'reconciliation_required', 'chargeId', ch.id);
  END IF;
  v_now := clock_timestamp();
  IF ch.lease_expires_at IS NULL OR ch.lease_expires_at <= v_now THEN
    RETURN jsonb_build_object('state', 'recovery_required', 'chargeId', ch.id);
  END IF;
  IF ch.billing_type IS DISTINCT FROM 'BOLETO' THEN
    RETURN jsonb_build_object('state', 'unsupported_billing_type', 'chargeId', ch.id);
  END IF;
  -- Elegibilidade e exclusividade, com as mesmas regras da reserva (migration 0098), agora no instante do envio.
  IF o.status IS DISTINCT FROM 'pending' OR o.payment_status IS DISTINCT FROM 'pending'
     OR o.payment_method IS NOT DISTINCT FROM 'whatsapp' THEN
    RETURN jsonb_build_object('state', 'order_not_eligible', 'chargeId', ch.id);
  END IF;
  IF o.pix_payment_id IS NOT NULL OR coalesce(o.pix_payment_status, 'pending') <> 'pending'
     OR o.boleto_payment_id IS NOT NULL OR o.boleto_payment_status IS NOT NULL
     OR o.card_payment_id IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = o.id AND x.status IN ('pending','approved'))
     OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = o.id)
     OR EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = o.id
                AND t.state IN ('ready','submitting','unknown','pending','approved')) THEN
    RETURN jsonb_build_object('state', 'payment_conflict', 'chargeId', ch.id);
  END IF;
  IF o.total_amount IS DISTINCT FROM ch.original_value
     OR ch.original_due_date < (v_now AT TIME ZONE 'America/Sao_Paulo')::date THEN
    RETURN jsonb_build_object('state', 'terms_divergence', 'chargeId', ch.id);
  END IF;
  IF c.id IS NULL OR c.reservation_state <> 'linked' OR c.asaas_customer_id IS NULL OR c.asaas_customer_id !~ '^cus_[A-Za-z0-9]+$'
     OR o.customer_id IS DISTINCT FROM c.customer_profile_id
     OR (o.customer_id IS NULL AND NOT EXISTS (
           SELECT 1 FROM public.asaas_order_payer_associations a
           WHERE a.store_id = ch.store_id AND a.environment = ch.environment AND a.order_id = ch.order_id
             AND a.store_asaas_customer_id = ch.store_asaas_customer_id
             AND a.store_asaas_account_id = ch.store_asaas_account_id)) THEN
    RETURN jsonb_build_object('state', 'payer_not_eligible', 'chargeId', ch.id);
  END IF;
  IF p_authorization_id IS NULL OR p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('state', 'send_not_authorized', 'chargeId', ch.id);
  END IF;
  SELECT * INTO g FROM public.asaas_charge_send_authorizations WHERE id = p_authorization_id FOR UPDATE;
  -- Os dois prazos sao reconferidos depois de todos os bloqueios, imediatamente antes do consumo.
  v_now := clock_timestamp();
  IF NOT FOUND OR NOT g.enabled OR g.consumed_at IS NOT NULL OR g.expires_at <= v_now
     OR g.store_id IS DISTINCT FROM p_store_id OR g.environment IS DISTINCT FROM p_environment
     OR g.store_asaas_account_id IS DISTINCT FROM p_account_id OR g.store_charge_id IS DISTINCT FROM ch.id
     OR g.actor_id IS DISTINCT FROM p_actor OR NOT public.has_role(g.authorized_by, 'admin')
     OR g.external_reference IS DISTINCT FROM ch.external_reference
     OR g.attempt_token IS DISTINCT FROM ch.attempt_token
     OR g.payload_hash IS DISTINCT FROM p_payload_hash
     OR g.value IS DISTINCT FROM ch.original_value OR g.due_date IS DISTINCT FROM ch.original_due_date THEN
    RETURN jsonb_build_object('state', 'send_not_authorized', 'chargeId', ch.id);
  END IF;
  IF ch.lease_expires_at <= v_now THEN
    RETURN jsonb_build_object('state', 'recovery_required', 'chargeId', ch.id);
  END IF;
  UPDATE public.asaas_charge_send_authorizations SET consumed_at = v_now, enabled = false WHERE id = g.id;
  UPDATE public.store_charges
    SET reservation_state = 'sending', send_started_at = v_now, lease_expires_at = v_now + interval '2 minutes',
        last_error_code = NULL
    WHERE id = ch.id
    RETURNING send_started_at INTO v_sent;
  RETURN jsonb_build_object('state', 'claimed', 'chargeId', ch.id, 'externalReference', ch.external_reference,
    'attemptToken', ch.attempt_token, 'sendStartedAt', v_sent, 'asaasCustomerId', c.asaas_customer_id,
    'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date);
END; $$;
REVOKE ALL ON FUNCTION public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text) TO service_role;

-- 3.4 Resultado inconclusivo de um envio ja iniciado. Nunca devolve a cobranca a um estado que permita novo envio.
CREATE FUNCTION public.record_asaas_charge_unknown(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_attempt_token uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  UPDATE public.store_charges SET reservation_state = 'unknown', last_error_code = 'RESULT_UNKNOWN'
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
      AND attempt_token = p_attempt_token AND send_started_at IS NOT NULL AND reservation_state IN ('sending', 'unknown');
  RETURN jsonb_build_object('state', CASE WHEN FOUND THEN 'reconciliation_required' ELSE 'not_applicable' END);
END; $$;
REVOKE ALL ON FUNCTION public.record_asaas_charge_unknown(uuid,uuid,text,uuid,uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_asaas_charge_unknown(uuid,uuid,text,uuid,uuid,uuid) TO service_role;

-- 3.4b Recusa definitiva do provedor (resposta HTTP 400 de validacao ao envio: nenhum pagamento foi criado).
-- So a partir de 'sending' (nunca de um resultado inconclusivo). A cobranca fica bloqueada, sem novo envio; uma
-- nova emissao exige outro pedido sintetico, outra reserva e outra autorizacao Master.
CREATE FUNCTION public.record_asaas_charge_rejected(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_attempt_token uuid, p_http_status integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_http_status IS DISTINCT FROM 400 THEN
    RETURN jsonb_build_object('state', 'not_applicable');
  END IF;
  UPDATE public.store_charges SET reservation_state = 'blocked', last_error_code = 'PROVIDER_REJECTED'
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
      AND attempt_token = p_attempt_token AND send_started_at IS NOT NULL AND reservation_state = 'sending';
  RETURN jsonb_build_object('state', CASE WHEN FOUND THEN 'provider_rejected' ELSE 'not_applicable' END);
END; $$;
REVOKE ALL ON FUNCTION public.record_asaas_charge_rejected(uuid,uuid,text,uuid,uuid,uuid,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_asaas_charge_rejected(uuid,uuid,text,uuid,uuid,uuid,integer) TO service_role;

-- 3.5 Conclusao do envio: vincula a cobranca ao pagamento criado no provedor somente com evidencia suficiente de
-- identidade e emissao, lida pelo backend com a credencial da subconta (resposta do envio ou consulta oficial
-- completa pela referencia externa). p_match_count: quantos pagamentos o provedor mostra com esta referencia
-- (NULL = evidencia incompleta). Exatamente um, com a mesma referencia, o mesmo pagador, boleto, o mesmo valor e
-- o mesmo vencimento: vincula. Mais de um, ou um com identidade ou termos diferentes: bloqueia para revisao
-- administrativa. Nenhum ou evidencia incompleta: permanece inconclusiva, sem novo envio.
-- A situacao financeira vinculada e sempre 'pending'; qualquer outra situacao oficial e projetada depois, pelas
-- regras de evidencia da migration 0100 (reconcile = true). Eventos financeiros que chegaram antes do vinculo
-- voltam a ficar imediatamente recuperaveis.
CREATE FUNCTION public.complete_asaas_charge_send(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_attempt_token uuid,
  p_external_reference text, p_match_count integer, p_payment jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE ch public.store_charges%ROWTYPE; v_customer text; v_id text; v_status text; v_pending boolean; v_events integer;
  v_url constant text := '^https://([a-z0-9-]+\.)*asaas\.com/[\x21-\x7e]{1,250}$';
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  SELECT * INTO ch FROM public.store_charges
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  IF NOT FOUND OR p_attempt_token IS NULL OR ch.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RETURN jsonb_build_object('state', 'stale_attempt');
  END IF;
  IF ch.external_reference IS DISTINCT FROM p_external_reference THEN
    RETURN jsonb_build_object('state', 'identity_conflict');
  END IF;
  v_id := p_payment->>'id';
  IF ch.reservation_state = 'linked' THEN
    RETURN jsonb_build_object('state', CASE WHEN p_match_count = 1 AND v_id = ch.asaas_payment_id THEN 'existing' ELSE 'identity_conflict' END,
      'chargeId', ch.id);
  END IF;
  IF ch.reservation_state = 'blocked' THEN
    RETURN jsonb_build_object('state', 'administrative_review_required', 'chargeId', ch.id);
  END IF;
  IF ch.send_started_at IS NULL OR ch.reservation_state NOT IN ('sending', 'unknown') THEN
    RETURN jsonb_build_object('state', 'send_not_claimed', 'chargeId', ch.id);
  END IF;
  IF p_match_count > 1 THEN
    UPDATE public.store_charges SET reservation_state = 'blocked', last_error_code = 'MULTIPLE_MATCHES' WHERE id = ch.id;
    RETURN jsonb_build_object('state', 'administrative_review_required', 'chargeId', ch.id);
  END IF;
  IF p_match_count = 0 THEN
    UPDATE public.store_charges SET reservation_state = 'unknown', last_error_code = 'NO_MATCH' WHERE id = ch.id;
    RETURN jsonb_build_object('state', 'reconciliation_required', 'chargeId', ch.id);
  END IF;
  -- Evidencia incompleta: nada e concluido.
  IF p_match_count IS DISTINCT FROM 1 OR p_payment IS NULL OR jsonb_typeof(p_payment) <> 'object' OR pg_column_size(p_payment) > 8192
     OR v_id IS NULL OR v_id !~ '^pay_[A-Za-z0-9]{6,64}$'
     OR p_payment->>'externalReference' IS NULL OR p_payment->>'customer' IS NULL OR p_payment->>'billingType' IS NULL
     OR p_payment->>'status' IS NULL OR p_payment->>'status' !~ '^[A-Z_]{1,60}$'
     OR jsonb_typeof(p_payment->'deleted') IS DISTINCT FROM 'boolean'
     OR public._asaas_money(p_payment->>'value') IS NULL OR public._asaas_date(p_payment->>'dueDate') IS NULL
     OR (p_payment->>'originalValue' IS NOT NULL AND public._asaas_money(p_payment->>'originalValue') IS NULL) THEN
    UPDATE public.store_charges SET reservation_state = 'unknown', last_error_code = 'RESULT_UNKNOWN' WHERE id = ch.id;
    RETURN jsonb_build_object('state', 'reconciliation_required', 'chargeId', ch.id);
  END IF;
  SELECT c.asaas_customer_id INTO v_customer FROM public.store_asaas_customers c WHERE c.id = ch.store_asaas_customer_id;
  -- Um pagamento com a nossa referencia e outra identidade ou outros termos nunca e vinculado.
  IF p_payment->>'externalReference' <> ch.external_reference OR v_customer IS NULL OR p_payment->>'customer' <> v_customer
     OR p_payment->>'billingType' <> ch.billing_type
     OR public._asaas_money(coalesce(p_payment->>'originalValue', p_payment->>'value')) <> ch.original_value
     OR public._asaas_date(p_payment->>'dueDate') <> ch.original_due_date THEN
    UPDATE public.store_charges SET reservation_state = 'blocked', last_error_code = 'IDENTITY_CONFLICT' WHERE id = ch.id;
    RETURN jsonb_build_object('state', 'administrative_review_required', 'chargeId', ch.id);
  END IF;
  v_status := p_payment->>'status';
  v_pending := v_status = 'PENDING' AND p_payment->>'deleted' = 'false';
  BEGIN
    UPDATE public.store_charges SET
      asaas_payment_id = v_id, reservation_state = 'linked', status = 'pending',
      provider_status = CASE WHEN v_pending THEN 'PENDING' END,
      invoice_url = CASE WHEN p_payment->>'invoiceUrl' ~ v_url THEN p_payment->>'invoiceUrl' END,
      bank_slip_url = CASE WHEN p_payment->>'bankSlipUrl' ~ v_url THEN p_payment->>'bankSlipUrl' END,
      lease_expires_at = NULL, last_error_code = NULL
    WHERE id = ch.id;
  EXCEPTION WHEN unique_violation THEN
    -- O pagamento ja pertence a outra cobranca local.
    UPDATE public.store_charges SET reservation_state = 'blocked', last_error_code = 'IDENTITY_CONFLICT' WHERE id = ch.id;
    RETURN jsonb_build_object('state', 'administrative_review_required', 'chargeId', ch.id);
  END;
  UPDATE public.asaas_financial_webhook_events SET next_attempt_at = NULL
    WHERE store_asaas_account_id = ch.store_asaas_account_id AND store_id = ch.store_id AND environment = ch.environment
      AND payment_id = v_id AND processing_status IN ('received', 'error') AND next_attempt_at IS NOT NULL;
  SELECT count(*) INTO v_events FROM public.asaas_financial_webhook_events
    WHERE store_asaas_account_id = ch.store_asaas_account_id AND store_id = ch.store_id AND environment = ch.environment
      AND payment_id = v_id AND processing_status IN ('received', 'error');
  RETURN jsonb_build_object('state', 'linked', 'chargeId', ch.id, 'paymentId', v_id, 'reconcile', NOT v_pending,
    'pendingEvents', v_events);
END; $$;
REVOKE ALL ON FUNCTION public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb) TO service_role;

-- 3.6 Dados de apresentacao e compartilhamento do boleto de uma cobranca ja vinculada, lidos pelo backend no
-- provedor. Cada campo e gravado uma unica vez; um valor diferente do ja gravado nunca o substitui.
CREATE FUNCTION public.record_asaas_charge_bank_slip(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_payment_id text,
  p_identification_field text, p_bar_code text, p_invoice_url text, p_bank_slip_url text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE ch public.store_charges%ROWTYPE;
  v_url constant text := '^https://([a-z0-9-]+\.)*asaas\.com/[\x21-\x7e]{1,250}$';
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  SELECT * INTO ch FROM public.store_charges
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  IF NOT FOUND OR ch.reservation_state <> 'linked' OR p_payment_id IS NULL OR ch.asaas_payment_id IS DISTINCT FROM p_payment_id THEN
    RETURN jsonb_build_object('state', 'charge_not_linked');
  END IF;
  IF (p_identification_field IS NOT NULL AND p_identification_field !~ '^[0-9]{47,48}$')
     OR (p_bar_code IS NOT NULL AND p_bar_code !~ '^[0-9]{44}$')
     OR (p_invoice_url IS NOT NULL AND p_invoice_url !~ v_url)
     OR (p_bank_slip_url IS NOT NULL AND p_bank_slip_url !~ v_url) THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  IF (ch.identification_field IS NOT NULL AND p_identification_field IS NOT NULL AND ch.identification_field <> p_identification_field)
     OR (ch.bar_code IS NOT NULL AND p_bar_code IS NOT NULL AND ch.bar_code <> p_bar_code)
     OR (ch.invoice_url IS NOT NULL AND p_invoice_url IS NOT NULL AND ch.invoice_url <> p_invoice_url)
     OR (ch.bank_slip_url IS NOT NULL AND p_bank_slip_url IS NOT NULL AND ch.bank_slip_url <> p_bank_slip_url) THEN
    RETURN jsonb_build_object('state', 'divergent');
  END IF;
  UPDATE public.store_charges SET
    identification_field = coalesce(identification_field, p_identification_field),
    bar_code = coalesce(bar_code, p_bar_code),
    invoice_url = coalesce(invoice_url, p_invoice_url),
    bank_slip_url = coalesce(bank_slip_url, p_bank_slip_url)
  WHERE id = ch.id
  RETURNING * INTO ch;
  RETURN jsonb_build_object('state', 'stored', 'chargeId', ch.id,
    'hasIdentificationField', ch.identification_field IS NOT NULL, 'hasBarCode', ch.bar_code IS NOT NULL,
    'hasInvoiceUrl', ch.invoice_url IS NOT NULL, 'hasBankSlipUrl', ch.bank_slip_url IS NOT NULL);
END; $$;
REVOKE ALL ON FUNCTION public.record_asaas_charge_bank_slip(uuid,uuid,text,uuid,uuid,text,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_asaas_charge_bank_slip(uuid,uuid,text,uuid,uuid,text,text,text,text,text) TO service_role;

-- ----------------------------------------------------------------------------
-- 4. FAIL CLOSED E CONTROLE C1 (padrao das migrations 0098, 0099 e 0100): privilegios e estrutura exatamente os
-- pretendidos, na mesma transacao. Nenhum papel e assumido. As condicoes sobre os papeis administrados pela
-- plataforma sao conferidas fora desta transacao, somente leitura, antes e depois da aplicacao
-- (docs/asaas-phase63-0101-pre-conference.sql e -post-conference.sql). Prova estrutura, nao comportamento.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_priv text; v_role text; v_fn oid; v_bad text;
  v_table constant regclass := 'public.asaas_charge_send_authorizations'::regclass;
  v_none constant name[] := ARRAY['anon', 'authenticator'];
  v_app constant name[] := ARRAY['anon', 'authenticated', 'authenticator', 'service_role'];
  v_safe constant text[] := ARRAY['search_path=pg_catalog, public, pg_temp'];
  v_admin constant oid := 'public.admin_authorize_asaas_charge_send(uuid,text,uuid,uuid,uuid,text,uuid,text,timestamptz)'::regprocedure::oid;
  v_backend constant oid[] := ARRAY[
    'public.prepare_asaas_homologation_order(uuid,uuid,text,uuid,uuid,numeric)'::regprocedure::oid,
    'public.recover_asaas_charge_reservation(uuid,uuid,text,uuid,uuid,uuid)'::regprocedure::oid,
    'public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)'::regprocedure::oid,
    'public.record_asaas_charge_unknown(uuid,uuid,text,uuid,uuid,uuid)'::regprocedure::oid,
    'public.record_asaas_charge_rejected(uuid,uuid,text,uuid,uuid,uuid,integer)'::regprocedure::oid,
    'public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb)'::regprocedure::oid,
    'public.record_asaas_charge_bank_slip(uuid,uuid,text,uuid,uuid,text,text,text,text,text)'::regprocedure::oid];
  v_internal constant oid := 'public._guard_asaas_charge_send_auth()'::regprocedure::oid;
BEGIN
  -- 4.1 Um unico dono: os Controles A e B comparam o executor com o dono das tabelas.
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF v_owner IS NULL
     OR EXISTS (SELECT 1 FROM pg_class WHERE relowner <> v_owner AND oid IN (v_table, 'public.store_asaas_accounts'::regclass,
                  'public.asaas_order_payer_associations'::regclass, 'public.asaas_financial_webhook_events'::regclass, 'public.orders'::regclass))
     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_backend || v_admin || v_internal) AND proowner <> v_owner) THEN
    RAISE EXCEPTION 'ASAAS_0101_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;
  IF NOT (has_table_privilege(v_owner, 'public.orders', 'INSERT') AND has_table_privilege(v_owner, 'public.orders', 'SELECT')
      AND has_table_privilege(v_owner, 'public.orders', 'UPDATE')) THEN
    RAISE EXCEPTION 'ASAAS_0101_OWNER_PRIVILEGES_MISSING' USING ERRCODE = '42501';
  END IF;

  -- 4.2 Tabela nova. Concessoes diretas alem das do dono: nunca repassaveis, nunca para PUBLIC, nunca por coluna,
  -- nunca diferentes de SELECT ou INSERT; anon, authenticated e authenticator nada; service_role apenas SELECT.
  -- Privilegios efetivos: nenhum papel alem do dono e de superusuarios tem UPDATE, DELETE, TRUNCATE, REFERENCES ou
  -- TRIGGER; nenhum papel da aplicacao tem INSERT.
  FOREACH v_priv IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE'] LOOP
    IF NOT has_table_privilege(v_owner, v_table, v_priv) THEN
      RAISE EXCEPTION 'ASAAS_0101_OWNER_PRIVILEGES_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;
  IF (SELECT relacl IS NULL FROM pg_class WHERE oid = v_table)
     OR EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
                WHERE c.oid = v_table AND a.grantee <> v_owner
                  AND (a.is_grantable OR a.privilege_type NOT IN ('SELECT', 'INSERT') OR a.grantee = 0
                       OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none || ARRAY['authenticated']::name[]))
                       OR (a.grantee = 'service_role'::regrole AND a.privilege_type <> 'SELECT')))
     OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = v_table AND attacl IS NOT NULL)
     OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none || ARRAY['authenticated']::name[])
                  AND has_table_privilege(r.oid, v_table, 'SELECT')) THEN
    RAISE EXCEPTION 'ASAAS_0101_UNEXPECTED_TABLE_PRIVILEGE' USING ERRCODE = '42501';
  END IF;
  FOR v_role IN SELECT r.rolname FROM pg_roles r WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> v_owner LOOP
    FOREACH v_priv IN ARRAY ARRAY['UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] LOOP
      IF has_table_privilege(v_role, v_table, v_priv) THEN
        RAISE EXCEPTION 'ASAAS_0101_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
  FOREACH v_role IN ARRAY v_app LOOP
    IF has_table_privilege(v_role, v_table, 'INSERT') THEN
      RAISE EXCEPTION 'ASAAS_0101_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', v_table, 'SELECT') THEN
    RAISE EXCEPTION 'ASAAS_0101_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
  END IF;

  -- 4.3 EXECUTE, direto e efetivo: nada repassavel, nada para PUBLIC, anon ou authenticator; authenticated apenas
  -- na RPC administrativa; service_role nas oito RPCs e nunca na funcao interna.
  FOREACH v_fn IN ARRAY v_backend || v_admin || v_internal LOOP
    IF (SELECT proacl IS NULL FROM pg_proc WHERE oid = v_fn)
       OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a
                  WHERE p.oid = v_fn AND a.grantee <> v_owner
                    AND (a.is_grantable OR a.grantee = 0
                         OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none))
                         OR (a.grantee = 'authenticated'::regrole AND v_fn <> v_admin)
                         OR (a.grantee = 'service_role'::regrole AND v_fn = v_internal)))
       OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none) AND has_function_privilege(r.oid, v_fn, 'EXECUTE'))
       OR has_function_privilege('authenticated', v_fn, 'EXECUTE') <> (v_fn = v_admin)
       OR has_function_privilege('service_role', v_fn, 'EXECUTE') <> (v_fn <> v_internal) THEN
      RAISE EXCEPTION 'ASAAS_0101_UNEXPECTED_FUNCTION_PRIVILEGE' USING ERRCODE = '42501', DETAIL = v_fn::regprocedure::text;
    END IF;
  END LOOP;

  -- 4.4 Atributos. As oito RPCs: SECURITY DEFINER, PL/pgSQL, VOLATILE, search_path seguro como unica configuracao,
  -- retorno jsonb unico, nao leakproof, e a assertiva de executor (Controle B) antes de qualquer outra instrucao:
  -- a financeira nas sete de backend, a administrativa na autorizacao. A funcao interna nunca e SECURITY DEFINER.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p
    WHERE (p.oid = ANY (v_backend || v_admin) AND NOT (p.prosecdef AND p.proconfig = v_safe AND p.prokind = 'f' AND NOT p.proretset
             AND NOT p.proleakproof AND p.prorettype = 'jsonb'::regtype AND p.provolatile = 'v'
             AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
             AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ CASE WHEN p.oid = v_admin
                   THEN '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_admin_executor\(\);'
                   ELSE '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_financial_executor\(\);' END))
       OR (p.oid = v_internal AND (p.prosecdef OR p.proconfig IS DISTINCT FROM v_safe OR p.proleakproof
             OR p.prorettype <> 'trigger'::regtype OR p.prolang <> (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0101_FUNCTION_NOT_SAFE' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 4.5 Protecoes compartilhadas das migrations 0098, 0099 e 0100 das quais esta fase depende: existem com o
  -- corpo homologado e continuam executando com os privilegios do executor real (a trava de escopo, como
  -- homologada, e a unica SECURITY DEFINER).
  SELECT string_agg(e.sig, ', ') INTO v_bad
    FROM (VALUES
      ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca', false),
      ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a', false),
      ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8', false),
      ('public._guard_store_charge_integrity()', '19f52adb1e76675558281b5911bb1a6a', false),
      ('public._guard_asaas_core_writer()', '75dfe4ee16d228e014b5f431a876dd0b', false),
      ('public._assert_asaas_admin_executor()', '673a7118ec2e51728ee4a22bc0ae7d31', false),
      ('public._guard_store_charge_financial_projection()', 'c6a99c0c4ecd780847007bd7eafe1446', false),
      ('public._guard_asaas_order_payer_association()', '8517e18482deafe7acc1c2a1f94d301f', false),
      ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', '67dd7f3a1c627cb4f309139b20bda341', true),
      ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'f553768beea2b8da801b66ddb745bc81', true)
    ) e(sig, src_md5, secdef)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                        AND p.prosecdef = e.secdef AND p.proowner = v_owner);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0101_SHARED_PROTECTION_NOT_AS_EXPECTED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 4.6 RLS ativo na tabela nova e nenhuma politica.
  IF EXISTS (SELECT 1 FROM pg_class WHERE oid = v_table AND NOT relrowsecurity)
     OR EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = v_table) THEN
    RAISE EXCEPTION 'ASAAS_0101_RLS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 4.7 Gatilhos da tabela nova exatamente como criados (bits de tgtype: 1 linha, 2 before, 4 insert, 8 delete,
  -- 16 update, 32 truncate), todos ativos, e a guarda dispara primeiro. Os gatilhos das tabelas das fases
  -- anteriores continuam na mesma quantidade: nenhum foi criado, removido ou desligado.
  SELECT string_agg(e.name, ', ') INTO v_bad
    FROM (VALUES
      ('a00_asaas_charge_auth_writer_row', 'public._guard_asaas_core_writer()'::regprocedure::oid, 31),
      ('a00_asaas_charge_auth_writer_stmt', 'public._guard_asaas_core_writer()'::regprocedure::oid, 62),
      ('trg_asaas_charge_send_auth_integrity', v_internal, 31),
      ('trg_asaas_charge_send_auth_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure::oid, 34)
    ) e(name, fn, typ)
    WHERE NOT EXISTS (SELECT 1 FROM pg_trigger g
      WHERE g.tgrelid = v_table AND g.tgname = e.name AND g.tgfoid = e.fn AND g.tgtype = e.typ
        AND g.tgenabled = 'O' AND NOT g.tgisinternal AND g.tgqual IS NULL AND g.tgattr::text = ''
        AND g.tgconstraint = 0 AND g.tgparentid = 0);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0101_PROTECTION_TRIGGER_NOT_AS_EXPECTED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  IF (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = v_table AND NOT g.tgisinternal) <> 4
     OR (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.store_charges'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') <> 7
     OR (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_order_payer_associations'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') <> 4
     OR (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_financial_webhook_events'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') <> 4 THEN
    RAISE EXCEPTION 'ASAAS_0101_UNEXPECTED_TRIGGER' USING ERRCODE = '55000';
  END IF;

  -- 4.8 Estrutura criada: Sandbox obrigatorio e uma unica autorizacao disponivel por cobranca.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = v_table AND conname = 'asaas_charge_send_auth_environment_check'
                   AND convalidated AND pg_get_constraintdef(oid) = 'CHECK ((environment = ''sandbox''::text))')
     OR NOT EXISTS (SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                    WHERE i.indrelid = v_table AND c.relname = 'idx_asaas_charge_send_auth_active' AND i.indisunique AND i.indisvalid
                      AND i.indpred IS NOT NULL) THEN
    RAISE EXCEPTION 'ASAAS_0101_STRUCTURE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 4.9 As unicas origens operacionais aceitas: authenticator trocado para service_role ou para authenticated.
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated' AND NOT rolsuper)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper)
     OR NOT pg_has_role('authenticator', 'service_role', 'SET') OR NOT pg_has_role('authenticator', 'authenticated', 'SET') THEN
    RAISE EXCEPTION 'ASAAS_0101_API_PATH_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
