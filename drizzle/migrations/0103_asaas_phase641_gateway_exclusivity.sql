-- ============================================================================
-- ASAAS FASE 6.4.1 - MIGRATION 0103 - EXCLUSIVIDADE TRANSACIONAL ENTRE GATEWAYS POR PEDIDO
-- PROPOSTA. Nao aplicada. Aplicar somente pelo mecanismo oficial, em transacao unica, apos aprovacao por SHA-256.
--
-- O que muda (5 objetos, nenhum dado, nenhuma tabela, coluna, restricao, gatilho, politica ou privilegio existente):
--   1. claim_checkout_payment (PIX e cartao, Mercado Pago e PagBank, clientes e visitantes): uma tentativa ainda
--      nao enviada nao avanca nem e criada quando o pedido tem cobranca Asaas, em qualquer situacao.
--   2. reserve_asaas_charge e 3. claim_asaas_charge_send: passam a tomar o mesmo bloqueio por pedido do checkout,
--      antes da linha do pedido, e recusam qualquer registro de outro gateway, em qualquer situacao.
--   4. claim_order_legacy_gateway_issue (nova, somente backend): reivindicacao por pedido para os caminhos que hoje
--      enviam sem reserva previa (boleto Mercado Pago e link InfinitePay), a ser chamada antes do envio externo.
--      Para ambos exige, dentro da propria funcao, a autorizacao do checkout sobre o pedido e sua loja.
--      Sua primeira instrucao e a assertiva de executor ja usada pelas funcoes financeiras (somente backend).
--   5. expire_abandoned_checkout_attempts (rotina horaria existente): deixa de encerrar um pedido cujo registro foi
--      entregue ao boleto ou ao InfinitePay; para as tentativas nunca enviadas de PIX e cartao nada muda.
-- Ordem unica de bloqueios: [escopo da subconta, so no Asaas] -> bloqueio por pedido -> linha do pedido ->
--   tentativa de checkout / pagador / cobranca / autorizacao. O checkout nunca bloqueia a subconta.
-- Cada funcao substituida reproduz o texto aplicado (0072, 0098, 0101, 0073) com apenas as alteracoes marcadas "0103".
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO: o estado homologado, exatamente. Qualquer divergencia aborta sem alterar nada.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', '818644d27aa7d2f5f648f51c622fe160', '{search_path=public}'),
      ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'f553768beea2b8da801b66ddb745bc81', '{"search_path=pg_catalog, public, pg_temp"}'),
      ('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)', 'd424046dbf1fc9bae2c57e29c87245c9', '{"search_path=pg_catalog, public, pg_temp"}'),
      ('public.expire_abandoned_checkout_attempts(integer)', '96b7534350a62cea36480b20537bc147', '{search_path=public}')) e(sig, src_md5, cfg)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                        AND p.prosecdef AND p.proconfig::text = e.cfg AND p.proowner = v_owner
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE') AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
                        AND has_function_privilege('service_role', p.oid, 'EXECUTE')
                        AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0));
  IF v_owner IS NULL OR v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0103_PRECONDITION_FAILED: %', coalesce(v_bad, 'store_charges') USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders','public.store_charges','public.checkout_payment_attempts','public.pix_payments','public.boleto_payments']) t(n)
             WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity)) THEN
    RAISE EXCEPTION 'ASAAS_0103_TABLE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF to_regprocedure('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0103_ALREADY_APPLIED' USING ERRCODE = '55000';
  END IF;
  -- A autorizacao do checkout, reutilizada pela reivindicacao do boleto e do InfinitePay, tem de existir e ser somente backend.
  IF to_regprocedure('public.authorize_checkout_payment(uuid,uuid,text,text)') IS NULL
     OR has_function_privilege('anon', 'public.authorize_checkout_payment(uuid,uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.authorize_checkout_payment(uuid,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASAAS_0103_CHECKOUT_AUTHORIZATION_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  -- A assertiva de executor reutilizada pela funcao nova tem de existir, com o corpo homologado.
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public._assert_asaas_financial_executor()')
                   AND md5(p.prosrc) = 'a2247a174d50bbc1588bf4f79d6f582a' AND NOT p.prosecdef AND p.proowner = v_owner
                   AND NOT has_function_privilege('anon', p.oid, 'EXECUTE') AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')) THEN
    RAISE EXCEPTION 'ASAAS_0103_EXECUTOR_ASSERTION_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF to_regprocedure('extensions.gen_random_bytes(integer)') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0103_RANDOM_SOURCE_MISSING' USING ERRCODE = '55000';
  END IF;
  -- Nenhum pedido pode ja estar nos dois lados: seria um conflito anterior, a tratar antes desta protecao.
  IF EXISTS (SELECT 1 FROM public.store_charges c WHERE EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = c.order_id)
               OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = c.order_id)
               OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = c.order_id)) THEN
    RAISE EXCEPTION 'ASAAS_0103_PREEXISTING_GATEWAY_CONFLICT' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. Checkout (texto da 0072 + recusa 0103).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.claim_checkout_payment(p_order_id uuid,p_user_id uuid,p_token_hash text,p_method text,p_gateway text,p_status_only boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE a public.checkout_payment_attempts; o public.orders; v_auth jsonb;
BEGIN
 IF p_status_only THEN v_auth:=public.authorize_checkout_payment_status(p_order_id,p_user_id,p_token_hash,p_method);
 ELSE v_auth:=public.authorize_checkout_payment(p_order_id,p_user_id,p_token_hash,p_method); END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_order_id::text,0));
 SELECT * INTO o FROM public.orders WHERE id=p_order_id FOR UPDATE;
 SELECT * INTO a FROM public.checkout_payment_attempts WHERE order_id=p_order_id FOR UPDATE;
 IF NOT FOUND THEN
  IF p_user_id IS NULL THEN RAISE EXCEPTION 'Pagamento não autorizado' USING ERRCODE='42501'; END IF;
  INSERT INTO public.checkout_payment_attempts(store_owner_id,customer_id,token_hash,order_id,state,external_payment_id)
  VALUES(o.store_owner_id,o.customer_id,encode(extensions.gen_random_bytes(32),'hex'),o.id,CASE WHEN o.card_payment_id IS NOT NULL OR o.pix_payment_id IS NOT NULL THEN 'pending' ELSE 'ready' END,o.card_payment_id) RETURNING * INTO a;
 END IF;
 -- 0103: exclusividade entre gateways. Sob o bloqueio do pedido, uma tentativa que ainda nao foi enviada nunca avanca
 -- (nem e criada) quando o pedido ja tem uma cobranca Asaas, em qualquer situacao. Tentativas ja enviadas seguem inalteradas.
 IF a.state='ready' AND EXISTS(SELECT 1 FROM public.store_charges c WHERE c.order_id=p_order_id) THEN
  RAISE EXCEPTION 'order_gateway_conflict: pedido com cobranca em outro meio de pagamento' USING ERRCODE='42501';
 END IF;
 IF a.gateway IS NOT NULL AND a.gateway IS DISTINCT FROM p_gateway THEN RAISE EXCEPTION 'Gateway do pedido já definido'; END IF;
 IF o.payment_status='approved' OR o.pix_payment_status='approved' THEN
  UPDATE public.checkout_payment_attempts SET state='approved',updated_at=now() WHERE id=a.id;
  RETURN jsonb_build_object('state','approved','charge',false,'externalPaymentId',coalesce(a.external_payment_id,o.card_payment_id),'orderConfirmed',true);
 END IF;
 IF a.state='ready' AND (o.status NOT IN ('pending','pendente') OR o.payment_status NOT IN ('pending','aguardando_combinar') OR EXISTS(SELECT 1 FROM public.order_stock_movements WHERE order_id=o.id AND kind='restore')) THEN RAISE EXCEPTION 'Pedido encerrado ou estoque devolvido'; END IF;
 IF a.state='ready' AND NOT p_status_only THEN
  UPDATE public.checkout_payment_attempts SET state='submitting',gateway=p_gateway,updated_at=now() WHERE id=a.id;
  RETURN jsonb_build_object('state','submitting','charge',true,'idempotencyKey','order-'||o.id);
 END IF;
 RETURN jsonb_build_object('state',a.state,'charge',false,'externalPaymentId',a.external_payment_id,'idempotencyKey','order-'||o.id);
END $$;

-- ----------------------------------------------------------------------------
-- 2. Reserva Asaas (texto da 0098 + bloqueio por pedido e conflito em qualquer situacao).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reserve_asaas_charge(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_order_id uuid, p_due_date date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE o public.orders%ROWTYPE;
  c public.store_asaas_customers%ROWTYPE; ch public.store_charges%ROWTYPE; v_today date;
BEGIN
  -- Control B: before any read, lock or write.
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  -- 0103: mesmo bloqueio por pedido usado pelo checkout, sempre antes do bloqueio da linha do pedido.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_order_id::text, 0));

  -- FOR UPDATE: amount, customer and financial situation cannot change while the reservation is decided,
  -- and legacy payment rows (which reference the order) cannot be inserted concurrently.
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.store_owner_id IS DISTINCT FROM p_store_id THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers WHERE id = p_customer_id FOR SHARE;
  IF NOT FOUND OR c.store_id IS DISTINCT FROM p_store_id OR c.environment IS DISTINCT FROM p_environment
     OR c.store_asaas_account_id IS DISTINCT FROM p_account_id THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_PAYER_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;

  -- An existing charge of this order is only reported (never re-issued), whatever the order became.
  SELECT * INTO ch FROM public.store_charges
    WHERE store_id = p_store_id AND environment = p_environment AND order_id = p_order_id FOR UPDATE;
  IF FOUND THEN
    IF ch.store_asaas_customer_id IS DISTINCT FROM p_customer_id OR ch.store_asaas_account_id IS DISTINCT FROM p_account_id THEN
      RETURN jsonb_build_object('state', 'identity_conflict');
    END IF;
    RETURN jsonb_build_object(
      'state', CASE
        WHEN ch.reservation_state = 'blocked' THEN 'blocked'
        WHEN ch.reservation_state IN ('sending','unknown') THEN 'reconciliation_required'
        WHEN ch.reservation_state = 'reserved' AND ch.lease_expires_at <= clock_timestamp() THEN 'reservation_expired'
        WHEN ch.reservation_state = 'reserved' THEN 'reservation_exists'
        WHEN ch.status = 'overdue' THEN 'existing_overdue'
        WHEN ch.status IN ('confirmed','settled') THEN 'existing_paid'
        WHEN ch.status IN ('cancelled','refunded') THEN 'replacement_not_available'
        ELSE 'existing' END,
      'chargeId', ch.id, 'externalReference', ch.external_reference,
      'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date);
  END IF;

  IF c.reservation_state <> 'linked' OR nullif(btrim(c.asaas_customer_id), '') IS NULL THEN
    RETURN jsonb_build_object('state', 'payer_not_linked');
  END IF;

  -- Financial eligibility, using only the situations the orders table really uses: an open order
  -- (status pending) awaiting payment (payment_status pending). Paid, confirmed, delivered, cancelled,
  -- approved, expired or "to be arranged" orders are not charged. "To be arranged" is recognized by both
  -- real markers: payment_status 'aguardando_combinar' and payment_method 'whatsapp' (older orders of that
  -- kind were recorded with payment_status 'pending').
  IF o.status IS DISTINCT FROM 'pending' OR o.payment_status IS DISTINCT FROM 'pending'
     OR o.payment_method IS NOT DISTINCT FROM 'whatsapp' THEN
    RETURN jsonb_build_object('state', 'order_not_eligible');
  END IF;
  -- Conflicts with the existing payment means (read only; the gateways are not modified).
  -- 0103: any payment record of another gateway blocks, whatever its state (rejected, cancelled and expired
  -- included); the checkout and the legacy gateways refuse, under the same locks, an order that has a charge here.
  IF o.pix_payment_id IS NOT NULL OR coalesce(o.pix_payment_status, 'pending') <> 'pending'
     OR o.boleto_payment_id IS NOT NULL OR o.boleto_payment_status IS NOT NULL
     OR o.card_payment_id IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = p_order_id)
     OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = p_order_id)
     OR EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = p_order_id) THEN
    RETURN jsonb_build_object('state', 'payment_conflict');
  END IF;

  -- Identity: a registered customer must be the payer's own commercial profile; a visitor order needs
  -- its explicit association to this exact payer (NULL on both sides proves nothing).
  IF o.customer_id IS DISTINCT FROM c.customer_profile_id THEN
    RETURN jsonb_build_object('state', 'payer_order_mismatch');
  END IF;
  IF o.customer_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.asaas_order_payer_associations a
       WHERE a.store_id = p_store_id AND a.environment = p_environment AND a.order_id = p_order_id
         AND a.store_asaas_customer_id = p_customer_id AND a.store_asaas_account_id = p_account_id) THEN
    RETURN jsonb_build_object('state', 'guest_identity_not_proven');
  END IF;

  -- Amount comes only from the order; excessive precision is rejected, never rounded.
  -- R$ 5.00 minimum, 60-day due window and 15-minute lease are provisional homologation policies.
  IF o.total_amount IS NULL OR NOT (o.total_amount BETWEEN 5.00 AND 99999999.99) OR o.total_amount <> round(o.total_amount, 2) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_AMOUNT' USING ERRCODE = '22023';
  END IF;
  v_today := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
  IF p_due_date IS NULL OR p_due_date < v_today OR p_due_date > v_today + 60 THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_DUE_DATE' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.store_charges(store_id, environment, store_asaas_account_id, store_asaas_customer_id, order_id,
    customer_profile_id, provider, billing_type, value, original_value, due_date, original_due_date, currency,
    reservation_state, status, attempt_token, lease_expires_at, reserved_by)
  VALUES(p_store_id, p_environment, p_account_id, p_customer_id, p_order_id, o.customer_id, 'asaas', 'BOLETO',
    o.total_amount, o.total_amount, p_due_date, p_due_date, 'BRL', 'reserved', 'creating', gen_random_uuid(),
    clock_timestamp() + interval '15 minutes', p_actor)
  RETURNING * INTO ch;
  RETURN jsonb_build_object('state', 'reserved', 'chargeId', ch.id, 'externalReference', ch.external_reference,
    'attemptToken', ch.attempt_token, 'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date);
END; $$;

-- ----------------------------------------------------------------------------
-- 3. Reivindicacao do envio Asaas (texto da 0101 + bloqueio por pedido e conflito em qualquer situacao).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.claim_asaas_charge_send(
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
  -- 0103: mesmo bloqueio por pedido usado pelo checkout, sempre antes do bloqueio da linha do pedido.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_order::text, 0));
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
     OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = o.id)
     OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = o.id)
     OR EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = o.id) THEN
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

-- ----------------------------------------------------------------------------
-- 4. Reivindicacao dos caminhos sem tentativa de checkout (boleto Mercado Pago, link InfinitePay).
-- ----------------------------------------------------------------------------
CREATE FUNCTION public.claim_order_legacy_gateway_issue(p_order_id uuid, p_user_id uuid, p_token_hash text, p_gateway text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE o public.orders%ROWTYPE; a public.checkout_payment_attempts%ROWTYPE;
BEGIN
  -- Primeira instrucao: somente o backend executa. O REVOKE abaixo nao basta, porque os privilegios padrao do esquema
  -- concedem EXECUTE em funcoes novas tambem a papeis de manutencao da plataforma; a assertiva recusa qualquer origem
  -- que nao seja o backend, antes de ler ou gravar qualquer coisa.
  PERFORM public._assert_asaas_financial_executor();
  IF p_order_id IS NULL OR p_gateway IS NULL OR p_gateway NOT IN ('mercadopago_boleto', 'infinitepay') THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  -- Mesma ordem do checkout: bloqueio por pedido, linha do pedido, linha da tentativa.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_order_id::text, 0));
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  -- Boleto Mercado Pago e link InfinitePay: a mesma regra do checkout (cliente do pedido, dono da loja, administrador
  -- ou a capacidade do visitante vinculada ao pedido e a loja) e exigida aqui, antes de revelar ou gravar qualquer coisa.
  -- Conhecer os identificadores do pedido e da loja nao autoriza nada.
  BEGIN
    PERFORM public.authorize_checkout_payment(p_order_id, p_user_id, p_token_hash, o.payment_method);
  EXCEPTION WHEN insufficient_privilege THEN
    RETURN jsonb_build_object('state', 'not_authorized');
  END;
  -- Uma cobranca Asaas do pedido, em qualquer situacao, impede a emissao por outro gateway.
  IF EXISTS (SELECT 1 FROM public.store_charges c WHERE c.order_id = p_order_id) THEN
    RETURN jsonb_build_object('state', 'gateway_conflict');
  END IF;
  -- Reserva persistida antes do envio externo: o registro de tentativa do pedido, marcado com este gateway. Criado aqui
  -- quando nao existe (sem token utilizavel, sem conteudo); o pedido nunca e alterado e a situacao do registro tambem
  -- nao (permanece a inicial: cancelamento pelo lojista e demais operacoes do pedido seguem como hoje). Um registro
  -- que ja pertence a outro gateway, ou que ja saiu da situacao inicial por outro caminho, recusa.
  SELECT * INTO a FROM public.checkout_payment_attempts t WHERE t.order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    INSERT INTO public.checkout_payment_attempts(store_owner_id, customer_id, token_hash, order_id, state, gateway)
    VALUES(o.store_owner_id, o.customer_id, encode(extensions.gen_random_bytes(32), 'hex'), o.id, 'ready', p_gateway);
  ELSIF a.state = 'ready' AND a.gateway IS NULL THEN
    UPDATE public.checkout_payment_attempts SET gateway = p_gateway, updated_at = now() WHERE id = a.id;
  ELSIF a.gateway IS DISTINCT FROM p_gateway THEN
    RETURN jsonb_build_object('state', 'gateway_conflict');
  END IF;
  RETURN jsonb_build_object('state', 'clear');
END; $$;
REVOKE ALL ON FUNCTION public.claim_order_legacy_gateway_issue(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_order_legacy_gateway_issue(uuid, uuid, text, text) TO service_role;
COMMENT ON FUNCTION public.claim_order_legacy_gateway_issue(uuid, uuid, text, text) IS
  'Asaas x gateways existentes: reivindicacao por pedido antes do envio externo dos caminhos sem tentativa de checkout (boleto Mercado Pago, link InfinitePay); ambos exigem a autorizacao do checkout sobre o pedido. Somente backend.';

-- ----------------------------------------------------------------------------
-- 5. Expiracao de tentativas abandonadas (texto da 0073 + exclusao dos registros entregues a um gateway legado).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.expire_abandoned_checkout_attempts(p_limit integer DEFAULT 200)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE r record; a public.checkout_payment_attempts; o public.orders; n integer:=0;
BEGIN
 FOR r IN SELECT order_id FROM public.checkout_payment_attempts
  WHERE state='ready' AND order_id IS NOT NULL AND intent IS NOT NULL AND expires_at<=now()
  -- 0103: um registro entregue ao boleto Mercado Pago ou ao link InfinitePay nao e mais uma tentativa nunca enviada;
  -- o pedido segue aberto, como hoje acontece com os pedidos desses dois meios.
  AND gateway IS NULL
  ORDER BY expires_at LIMIT greatest(1,least(coalesce(p_limit,200),1000))
 LOOP
  PERFORM pg_advisory_xact_lock(hashtextextended(r.order_id::text,0));
  SELECT * INTO o FROM public.orders WHERE id=r.order_id FOR UPDATE;
  SELECT * INTO a FROM public.checkout_payment_attempts WHERE order_id=r.order_id FOR UPDATE;
  -- Only attempts that never reached the gateway: still ready, no external reference, order still open.
  CONTINUE WHEN a.state<>'ready' OR a.external_payment_id IS NOT NULL OR a.expires_at>now() OR a.gateway IS NOT NULL -- 0103
   OR o.card_payment_id IS NOT NULL OR o.pix_payment_id IS NOT NULL
   OR o.status NOT IN ('pending','pendente') OR o.payment_status NOT IN ('pending','aguardando_combinar');
  UPDATE public.checkout_payment_attempts SET state='expired',updated_at=now() WHERE id=a.id;
  UPDATE public.orders SET status='cancelled',payment_status='expired' WHERE id=o.id;
  n:=n+1;
 END LOOP;
 RETURN n;
END $$;

-- ----------------------------------------------------------------------------
-- 6. FAIL CLOSED: estrutura exatamente a pretendida, na mesma transacao. Prova estrutura, nao comportamento.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', 'afa0709d56b3ca5c7fe34532ef889e35', '{search_path=public}'),
      ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'da2d30e540e0757bd993f23d96c28419', '{"search_path=pg_catalog, public, pg_temp"}'),
      ('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)', '3bf2cf574b6d71664ec8ae8a5d88c1b1', '{"search_path=pg_catalog, public, pg_temp"}'),
      ('public.expire_abandoned_checkout_attempts(integer)', 'dd8080a106c7eed3ee6004b30faf4b3b', '{search_path=public}')) e(sig, src_md5, cfg)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                        AND p.prosecdef AND p.proconfig::text = e.cfg AND p.proowner = v_owner
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE') AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
                        AND has_function_privilege('service_role', p.oid, 'EXECUTE')
                        AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0));
  IF v_owner IS NULL OR v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0103_FUNCTION_NOT_AS_EXPECTED: %', coalesce(v_bad, 'store_charges') USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders','public.store_charges','public.checkout_payment_attempts','public.pix_payments','public.boleto_payments']) t(n)
             WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity)) THEN
    RAISE EXCEPTION 'ASAAS_0103_TABLE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)')
                   AND p.prosecdef AND p.proconfig::text = '{"search_path=pg_catalog, public, pg_temp"}' AND p.proowner = v_owner
                   AND p.provolatile = 'v' AND pg_get_function_result(p.oid) = 'jsonb' AND md5(p.prosrc) = 'e3384d25028f507c81d4f9d26aa42a20'
                   AND NOT has_function_privilege('anon', p.oid, 'EXECUTE') AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
                   AND has_function_privilege('service_role', p.oid, 'EXECUTE')
                   AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0)) THEN
    RAISE EXCEPTION 'ASAAS_0103_GATE_FUNCTION_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
END $$;
