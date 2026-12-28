-- ============================================================================
-- ASAAS FASE 6.4.4 - REVERSAO DE REFERENCIA DA MIGRATION 0106
-- Nunca executada automaticamente. Somente com aprovacao expressa, em transacao unica, e somente depois de a tela
-- e as funcoes (asaas-manage-charge) terem voltado a versao anterior: a versao nova da funcao chama funcoes que
-- esta reversao remove.
-- Recusa quando existe qualquer operacao registrada (cancelamento, estorno ou liberacao) ou qualquer reserva liberada:
-- desfazer apagaria historico e voltaria a prender ou a soltar pedidos sem registro.
-- ============================================================================
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF to_regclass('public.asaas_charge_operations') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_NOT_APPLIED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_charge_operations)
     OR EXISTS (SELECT 1 FROM public.store_charges WHERE last_error_code = 'RELEASED_BEFORE_SEND') THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_WOULD_LOSE_HISTORY' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', '738ef2f0491c457415e110f354193631'),
      ('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)', '35461077fbf274b48a3858e8d27a39fb'),
      ('public._asaas_order_binding_charge(uuid)', '4af6f194a4d4f7a0a2c73a0cc1a5a8c5'),
      ('public._sync_order_from_asaas_charge()', '484187a6b35ca0bb0c686a39110896c8'),
      ('public.get_my_asaas_order_charge(uuid)', '339f13e60b28cb81358e2cd6ec0bce1e')) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.proowner = v_owner);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_NOT_AS_EXPECTED: %', v_bad USING ERRCODE = '55000';
  END IF;
END $$;

DROP TRIGGER zz_asaas_refund_event_tracking ON public.asaas_financial_webhook_events;
DROP TRIGGER zz_asaas_charge_operations_sync ON public.store_charges;

-- Texto aplicado antes da 0106 (0103 e 0104).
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

CREATE OR REPLACE FUNCTION public.claim_order_legacy_gateway_issue(p_order_id uuid, p_user_id uuid, p_token_hash text, p_gateway text)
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

CREATE OR REPLACE FUNCTION public._asaas_order_binding_charge(p_order_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT EXISTS (SELECT 1 FROM public.store_charges c WHERE c.order_id = p_order_id
    AND NOT ((c.reservation_state = 'blocked' AND c.last_error_code = 'PROVIDER_REJECTED')
             OR (c.reservation_state = 'linked' AND c.status IN ('cancelled', 'refunded', 'failed'))));
$$;

CREATE OR REPLACE FUNCTION public._sync_order_from_asaas_charge() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE o public.orders%ROWTYPE; c public.store_asaas_customers%ROWTYPE; v_code text; v_found boolean;
  v_bad_status constant text[] := ARRAY['cancelled','canceled','cancelado','expired','expirado','refused','rejected','recusado','invalid','invalidated','invalido'];
  v_bad_pay constant text[] := ARRAY['cancelled','canceled','expired','refused','rejected','refunded','chargeback','invalid'];
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  IF NEW.status = 'refunded' THEN
    -- Estorno depois da aprovacao do pedido: o pedido nao e tocado (Fase 6.4.4); fica registrado para revisao.
    IF OLD.order_sync_status = 'applied' THEN
      NEW.order_sync_status := 'review'; NEW.order_sync_code := 'CHARGE_REFUNDED_AFTER_ORDER_APPROVAL'; NEW.order_synced_at := clock_timestamp();
    END IF;
    RETURN NEW;
  END IF;
  -- Confirmado e liquidado sao situacoes distintas da cobranca; para o pedido, a primeira ja aprova e a segunda nao repete.
  IF NEW.status NOT IN ('confirmed', 'settled') OR OLD.order_sync_status = 'applied'
     OR OLD.order_sync_code = 'CHARGE_REFUNDED_AFTER_ORDER_APPROVAL' THEN
    RETURN NEW;
  END IF;
  -- O bloqueio por pedido ja pertence a esta transacao (secao 3). Se outra transacao o detem, nada e aplicado:
  -- a mudanca da cobranca e desfeita com esta instrucao e o evento continua pendente e recuperavel.
  IF NOT pg_try_advisory_xact_lock(hashtextextended(NEW.order_id::text, 0)) THEN
    RAISE EXCEPTION 'ASAAS_ORDER_SYNC_LOCK_ORDER' USING ERRCODE = '55P03';
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = NEW.order_id FOR UPDATE;
  v_found := FOUND;
  SELECT * INTO c FROM public.store_asaas_customers WHERE id = NEW.store_asaas_customer_id;
  v_code := CASE
    WHEN NOT v_found OR o.store_owner_id IS DISTINCT FROM NEW.store_id THEN 'ORDER_SCOPE_MISMATCH'
    WHEN NEW.reservation_state <> 'linked' OR NEW.asaas_payment_id IS NULL THEN 'CHARGE_NOT_LINKED'
    WHEN NOT EXISTS (SELECT 1 FROM public.store_asaas_accounts a WHERE a.id = NEW.store_asaas_account_id AND a.store_id = NEW.store_id
                       AND a.environment = NEW.environment AND nullif(btrim(a.asaas_account_id), '') IS NOT NULL) THEN 'ACCOUNT_SCOPE_MISMATCH'
    WHEN c.id IS NULL OR c.store_id IS DISTINCT FROM NEW.store_id OR c.environment IS DISTINCT FROM NEW.environment
         OR c.store_asaas_account_id IS DISTINCT FROM NEW.store_asaas_account_id
         OR o.customer_id IS DISTINCT FROM c.customer_profile_id
         OR (o.customer_id IS NULL AND NOT EXISTS (
               SELECT 1 FROM public.asaas_order_payer_associations s
               WHERE s.store_id = NEW.store_id AND s.environment = NEW.environment AND s.order_id = NEW.order_id
                 AND s.store_asaas_customer_id = NEW.store_asaas_customer_id
                 AND s.store_asaas_account_id = NEW.store_asaas_account_id)) THEN 'PAYER_MISMATCH'
    WHEN o.total_amount IS DISTINCT FROM NEW.original_value THEN 'ORDER_VALUE_MISMATCH'
    WHEN NEW.paid_value IS NULL OR NEW.paid_value < NEW.original_value THEN 'PAID_BELOW_AUTHORIZED'
    WHEN lower(coalesce(o.status, '')) = ANY (v_bad_status) OR lower(coalesce(o.payment_status, '')) = ANY (v_bad_pay) THEN 'ORDER_CLOSED'
    WHEN o.payment_status IS DISTINCT FROM 'pending' THEN 'ORDER_PAYMENT_STATE_UNEXPECTED'
  END;
  IF v_code IS NULL THEN
    -- Mesma transicao comercial do checkout aprovado: pagamento aprovado e pedido pendente confirmado.
    -- Situacoes comerciais mais avancadas sao preservadas. Nenhuma baixa ou devolucao de estoque.
    UPDATE public.orders SET payment_status = 'approved',
      status = CASE WHEN status = 'pending' THEN 'confirmed' ELSE status END
    WHERE id = o.id;
    NEW.order_sync_status := 'applied'; NEW.order_sync_code := NULL;
  ELSE
    NEW.order_sync_status := CASE WHEN v_code = 'ORDER_PAYMENT_STATE_UNEXPECTED' AND o.payment_status = 'approved' THEN 'review' ELSE 'divergent' END;
    NEW.order_sync_code := CASE WHEN v_code = 'ORDER_PAYMENT_STATE_UNEXPECTED' AND o.payment_status = 'approved' THEN 'ORDER_APPROVED_BEFORE_PAYMENT' ELSE v_code END;
  END IF;
  NEW.order_synced_at := clock_timestamp();
  RETURN NEW;
END; $$;

CREATE OR REPLACE FUNCTION public.get_my_asaas_order_charge(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); o public.orders%ROWTYPE; ch public.store_charges%ROWTYPE; a public.store_asaas_accounts%ROWTYPE;
  v_has_charge boolean; v_account boolean; v_payer boolean := false; v_document boolean := false; v_code text; v_today date;
BEGIN
  IF v_uid IS NULL OR p_order_id IS NULL OR NOT public._asaas_merchant_charge_issue_enabled(v_uid) THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id AND store_owner_id = v_uid;
  IF NOT FOUND THEN RETURN jsonb_build_object('available', false); END IF;
  SELECT * INTO a FROM public.store_asaas_accounts WHERE store_id = v_uid AND environment = 'sandbox';
  v_account := FOUND AND a.status = 'active' AND nullif(btrim(a.asaas_account_id), '') IS NOT NULL
    AND a.commercial_status = 'APPROVED' AND a.bank_account_status = 'APPROVED' AND a.document_status = 'APPROVED'
    AND a.general_approval_status = 'APPROVED' AND nullif(btrim(a.encrypted_api_key), '') IS NOT NULL AND a.creation_attempt_token IS NULL;
  SELECT * INTO ch FROM public.store_charges WHERE order_id = o.id AND store_id = v_uid ORDER BY created_at DESC LIMIT 1;
  v_has_charge := FOUND;
  IF v_account THEN
    v_payer := CASE WHEN o.customer_id IS NOT NULL THEN EXISTS (SELECT 1 FROM public.store_asaas_customers c
                       WHERE c.store_id = v_uid AND c.environment = 'sandbox' AND c.store_asaas_account_id = a.id
                         AND c.customer_profile_id = o.customer_id AND c.reservation_state = 'linked')
                    ELSE EXISTS (SELECT 1 FROM public.asaas_order_payer_associations s
                       WHERE s.store_id = v_uid AND s.environment = 'sandbox' AND s.order_id = o.id) END;
    v_document := o.customer_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.customer_profiles p
                       WHERE p.id = o.customer_id AND p.cpf_normalized ~ '^[0-9]{11}([0-9]{3})?$');
  END IF;
  v_code := CASE
    WHEN v_has_charge THEN 'charge_exists'
    WHEN NOT v_account THEN 'account_not_active'
    WHEN o.payment_method IS NOT DISTINCT FROM 'whatsapp' OR o.payment_status IS NOT DISTINCT FROM 'aguardando_combinar' THEN 'awaiting_arrangement'
    WHEN o.status IS DISTINCT FROM 'pending' OR o.payment_status IS DISTINCT FROM 'pending' THEN 'order_not_open'
    WHEN o.pix_payment_id IS NOT NULL OR coalesce(o.pix_payment_status, 'pending') <> 'pending'
         OR o.boleto_payment_id IS NOT NULL OR o.boleto_payment_status IS NOT NULL OR o.card_payment_id IS NOT NULL
         OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = o.id)
         OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = o.id)
         OR EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = o.id) THEN 'other_payment_in_progress'
    WHEN o.total_amount IS NULL OR o.total_amount < 5.00 OR o.total_amount > 99999999.99 OR o.total_amount <> round(o.total_amount, 2) THEN 'amount_not_supported'
    ELSE 'eligible' END;
  v_today := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
  RETURN jsonb_build_object('available', true, 'eligibility', v_code, 'canIssue', v_code = 'eligible',
    'order', jsonb_build_object('number', o.order_number, 'total', to_char(o.total_amount, 'FM99999990.00'), 'customerName', o.customer_name),
    'buyer', jsonb_build_object('documentRequired', NOT (v_payer OR v_document)),
    'dueDate', jsonb_build_object('min', v_today, 'max', v_today + 60),
    'charge', CASE WHEN v_has_charge THEN jsonb_build_object(
      'stage', CASE WHEN ch.reservation_state = 'reserved' THEN 'issuing'
                    WHEN ch.reservation_state IN ('sending', 'unknown') THEN 'verification_required'
                    WHEN ch.reservation_state = 'blocked' AND ch.last_error_code = 'PROVIDER_REJECTED' THEN 'rejected'
                    WHEN ch.reservation_state = 'blocked' THEN 'review_required'
                    ELSE ch.status END,
      'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date,
      'identificationField', ch.identification_field, 'bankSlipUrl', ch.bank_slip_url, 'invoiceUrl', ch.invoice_url,
      'confirmedAt', ch.confirmed_at, 'settledAt', ch.settled_at,
      'orderSync', ch.order_sync_status) END);
END; $$;

DROP FUNCTION public.admin_list_asaas_charge_lifecycle();
DROP FUNCTION public.admin_release_asaas_order_charge(uuid, uuid, text);
DROP FUNCTION public.settle_asaas_charge_operation(uuid, uuid, text, uuid, uuid, jsonb);
DROP FUNCTION public.record_asaas_charge_operation_result(uuid, uuid, text, uuid, uuid, uuid, text, integer, text);
DROP FUNCTION public.begin_asaas_charge_operation(uuid, uuid, text, uuid, uuid, text);
DROP FUNCTION public._track_asaas_refund_events();
DROP FUNCTION public._sync_asaas_charge_operations();
DROP FUNCTION public._asaas_charge_release_verdict(uuid);
DROP FUNCTION public._asaas_charge_has_pending_events(uuid);
DROP FUNCTION public._asaas_order_gateway_locked(uuid);
DROP FUNCTION public._asaas_charge_closed(text, text, text);
DROP FUNCTION public._asaas_charge_released(uuid);
DROP TABLE public.asaas_charge_operations;
DROP FUNCTION public._guard_asaas_charge_operation();

ALTER TABLE public.store_charges
  DROP CONSTRAINT store_charges_error_check,
  ADD CONSTRAINT store_charges_error_check CHECK (last_error_code IS NULL OR last_error_code IN (
    'RESULT_UNKNOWN', 'IDENTITY_CONFLICT', 'MULTIPLE_MATCHES', 'NO_MATCH', 'PERSISTENCE_FAILED', 'PROVIDER_REJECTED'));

DO $$
DECLARE v_bad text;
BEGIN
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', 'afa0709d56b3ca5c7fe34532ef889e35'),
      ('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)', 'e3384d25028f507c81d4f9d26aa42a20'),
      ('public._asaas_order_binding_charge(uuid)', 'a08c5ecb27cccba78527bf12bbee0114'),
      ('public._sync_order_from_asaas_charge()', '7bba88a922c0bfb963903c372db0ca46'),
      ('public.get_my_asaas_order_charge(uuid)', 'ee0629c9f7212f42bec3b2f5b25e2a39')) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE'));
  IF v_bad IS NOT NULL OR to_regclass('public.asaas_charge_operations') IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_RESULT_NOT_AS_EXPECTED: %', coalesce(v_bad, 'table') USING ERRCODE = '55000';
  END IF;
END $$;
