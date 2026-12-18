-- ============================================================================
-- MIGRATION 0102 (PROPOSTA - NAO APLICADA): ASAAS BAAS - FASE 6.3 - FORMATO DO IDENTIFICADOR DE PAGAMENTO
-- O provedor passou a emitir identificadores de cobranca com sublinhado interno (por exemplo pay_<digito>_<letras
-- e digitos>), mantendo os anteriores. A regra de formato passa de
--   ^pay_[A-Za-z0-9]{6,64}$   para   ^pay_[A-Za-z0-9_]{6,64}$
-- Mesmo prefixo, mesmos limites de comprimento (6 a 64 apos o prefixo), mesma diferenciacao entre maiusculas e
-- minusculas, somente letras, digitos e sublinhado. O identificador e um valor opaco: nenhum segmento e lido.
-- Altera exclusivamente esse padrao em: 2 restricoes (uma de store_charges, migration 0098; uma de
-- asaas_financial_webhook_events, migration 0100) e 4 funcoes (3 da migration 0100, 1 da migration 0101), cujo
-- corpo e reproduzido byte a byte com essa unica substituicao. CREATE OR REPLACE preserva dono, privilegios,
-- SECURITY DEFINER e search_path. Nenhuma tabela, coluna, gatilho, politica, papel, dono, privilegio ou linha e
-- criado, alterado ou removido. Nenhum papel administrado pela plataforma e citado. O novo padrao contem o
-- anterior: toda linha existente continua valida. Qualquer desvio recusa a migration inteira, na mesma transacao.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO: exatamente o estado homologado das migrations 0098, 0100 e 0101.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = to_regclass('public.store_charges');
  IF v_owner IS NULL OR to_regclass('public.asaas_financial_webhook_events') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0102_PREVIOUS_PHASES_MISSING' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM (VALUES
    ('public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text)', '488098a895c6b3b5dd298b2cf84cd479'),
    ('public.begin_asaas_charge_reconciliation(uuid,text)', '5fe2cf6dc8bd2f2b60f730f40af4b585'),
    ('public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)', '10935c8251a83b9a044909ad1587b3cb'),
    ('public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb)', '354883f6dba860635fe2dc0dc40404a8')) e(sig, src_md5)
      WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                          AND p.prosecdef AND p.proowner = v_owner)) THEN
    RAISE EXCEPTION 'ASAAS_0102_PRESTATE_FUNCTION_MISMATCH' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM (VALUES
    ('public.store_charges', 'store_charges_payment_id_format_check', $d$CHECK (((asaas_payment_id IS NULL) OR (asaas_payment_id ~ '^pay_[A-Za-z0-9]{6,64}$'::text)))$d$),
    ('public.asaas_financial_webhook_events', 'asaas_financial_webhook_events_payment_id_check', $d$CHECK (((payment_id IS NULL) OR (payment_id ~ '^pay_[A-Za-z0-9]{6,64}$'::text)))$d$)) e(tbl, name, def)
      WHERE NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = to_regclass(e.tbl) AND c.conname = e.name
                          AND c.contype = 'c' AND c.convalidated AND pg_get_constraintdef(c.oid) = e.def)) THEN
    RAISE EXCEPTION 'ASAAS_0102_PRESTATE_CONSTRAINT_MISMATCH' USING ERRCODE = '55000';
  END IF;
  -- O padrao anterior existe somente nesses seis objetos.
  IF (SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prosrc ~ 'pay_\[') <> 4
     OR (SELECT count(*) FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND pg_get_constraintdef(oid) ~ 'pay_\[') <> 2 THEN
    RAISE EXCEPTION 'ASAAS_0102_PRESTATE_UNEXPECTED_PATTERN' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. RESTRICOES DE FORMATO (substituidas no mesmo comando: a tabela nunca fica sem a restricao).
-- ----------------------------------------------------------------------------
ALTER TABLE public.store_charges
  DROP CONSTRAINT store_charges_payment_id_format_check,
  ADD CONSTRAINT store_charges_payment_id_format_check CHECK (asaas_payment_id IS NULL OR asaas_payment_id ~ '^pay_[A-Za-z0-9_]{6,64}$');
ALTER TABLE public.asaas_financial_webhook_events
  DROP CONSTRAINT asaas_financial_webhook_events_payment_id_check,
  ADD CONSTRAINT asaas_financial_webhook_events_payment_id_check CHECK (payment_id IS NULL OR payment_id ~ '^pay_[A-Za-z0-9_]{6,64}$');

-- ----------------------------------------------------------------------------
-- 2. FUNCOES: corpo identico ao aplicado pelas migrations 0100 e 0101, com a unica substituicao do padrao.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_asaas_financial_webhook_event(
  p_store_id uuid, p_webhook_token_hash text, p_event_id text, p_event_type text, p_account_id text,
  p_payment_id text, p_payload jsonb, p_payload_hash text, p_event_created_at text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; e public.asaas_financial_webhook_events%ROWTYPE;
  v_id uuid; v_created timestamptz; v_mismatch boolean;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  SELECT * INTO a FROM public.store_asaas_accounts
    WHERE store_id = p_store_id AND environment = 'sandbox' AND webhook_token_hash = p_webhook_token_hash
    FOR KEY SHARE;
  IF NOT FOUND OR p_webhook_token_hash IS NULL THEN
    RETURN jsonb_build_object('state', 'unauthorized');
  END IF;
  IF a.asaas_account_id IS NULL OR a.encrypted_api_key IS NULL OR a.creation_attempt_token IS NOT NULL
     OR p_event_id IS NULL OR p_event_id !~ '^[\x21-\x7e]{1,200}$'
     OR p_event_type IS NULL OR p_event_type !~ '^PAYMENT_[A-Z0-9_]{1,110}$'
     OR p_account_id IS NULL OR p_account_id !~ '^[\x21-\x7e]{1,200}$'
     OR (p_payment_id IS NOT NULL AND p_payment_id !~ '^pay_[A-Za-z0-9_]{6,64}$')
     OR p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' OR pg_column_size(p_payload) > 16384
     OR p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('state', 'invalid_event');
  END IF;
  IF p_event_created_at ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$' THEN
    BEGIN
      v_created := (p_event_created_at::timestamp) AT TIME ZONE 'America/Sao_Paulo';
    EXCEPTION WHEN OTHERS THEN v_created := NULL;
    END;
  END IF;
  v_mismatch := a.asaas_account_id <> p_account_id;

  INSERT INTO public.asaas_financial_webhook_events(environment, store_id, store_asaas_account_id, asaas_account_id,
    event_id, event_type, payment_id, payload_hash, payload_sanitized, event_created_at, processing_status, outcome_code)
  VALUES(a.environment, a.store_id, a.id, p_account_id, p_event_id, p_event_type, p_payment_id, p_payload_hash, p_payload,
    v_created, CASE WHEN v_mismatch THEN 'held' ELSE 'received' END, CASE WHEN v_mismatch THEN 'ACCOUNT_MISMATCH' END)
  ON CONFLICT (provider, environment, store_asaas_account_id, event_id) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NOT NULL THEN
    RETURN jsonb_build_object('state', CASE WHEN v_mismatch THEN 'held' ELSE 'recorded' END, 'eventRowId', v_id);
  END IF;

  SELECT * INTO e FROM public.asaas_financial_webhook_events
    WHERE provider = 'asaas' AND environment = a.environment AND store_asaas_account_id = a.id AND event_id = p_event_id
    FOR UPDATE;
  -- O mesmo identificador com outro conteudo nao substitui nem reaproveita o evento ja registrado.
  IF e.event_type <> p_event_type OR e.payment_id IS DISTINCT FROM p_payment_id OR e.payload_hash <> p_payload_hash
     OR e.asaas_account_id <> p_account_id THEN
    UPDATE public.asaas_financial_webhook_events
      SET conflict_count = conflict_count + 1, last_conflict_at = clock_timestamp() WHERE id = e.id;
    RETURN jsonb_build_object('state', 'identity_conflict', 'eventRowId', e.id);
  END IF;
  RETURN jsonb_build_object('state', 'duplicate', 'eventRowId', e.id, 'status', e.processing_status);
END; $$;

CREATE OR REPLACE FUNCTION public.begin_asaas_charge_reconciliation(p_store_id uuid, p_payment_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; ch public.store_charges%ROWTYPE; v_revision bigint;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL OR p_payment_id IS NULL OR p_payment_id !~ '^pay_[A-Za-z0-9_]{6,64}$' THEN
    RETURN jsonb_build_object('state', 'invalid_request');
  END IF;
  SELECT * INTO a FROM public.store_asaas_accounts
    WHERE store_id = p_store_id AND environment = 'sandbox' FOR KEY SHARE;
  IF NOT FOUND OR a.asaas_account_id IS NULL OR a.encrypted_api_key IS NULL THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;
  SELECT * INTO ch FROM public.store_charges
    WHERE asaas_payment_id = p_payment_id AND store_id = a.store_id AND environment = a.environment
      AND store_asaas_account_id = a.id
    FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('state', CASE WHEN EXISTS (SELECT 1 FROM public.store_charges c WHERE c.asaas_payment_id = p_payment_id)
                                            THEN 'forbidden' ELSE 'charge_not_linked' END);
  END IF;
  UPDATE public.store_charges
    SET reconciliation_ticket_at = greatest(clock_timestamp(), coalesce(reconciliation_ticket_at, clock_timestamp())),
        provider_state_revision = provider_state_revision + 1
    WHERE id = ch.id
    RETURNING provider_state_revision INTO v_revision;
  RETURN jsonb_build_object('state', 'ready', 'revision', v_revision, 'status', ch.status);
END; $$;

CREATE OR REPLACE FUNCTION public.apply_asaas_charge_provider_snapshot(p_store_id uuid, p_payment_id text, p_snapshot jsonb, p_expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; ch public.store_charges%ROWTYPE; r record;
  v_verdict text; v_cur text; v_new text; v_status text; v_refund numeric; v_now timestamptz; v_changed boolean;
  v_events integer := 0; v_later integer; v_net numeric; v_paid numeric; v_refs jsonb; v_complete boolean := false; v_done numeric; v_via_confirmed boolean;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL OR p_payment_id IS NULL OR p_payment_id !~ '^pay_[A-Za-z0-9_]{6,64}$'
     OR p_snapshot IS NULL OR jsonb_typeof(p_snapshot) <> 'object' OR pg_column_size(p_snapshot) > 16384
     OR p_snapshot->>'id' IS DISTINCT FROM p_payment_id THEN
    RETURN jsonb_build_object('state', 'invalid_snapshot');
  END IF;
  SELECT * INTO a FROM public.store_asaas_accounts
    WHERE store_id = p_store_id AND environment = 'sandbox' FOR KEY SHARE;
  IF NOT FOUND OR a.asaas_account_id IS NULL OR a.encrypted_api_key IS NULL THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;
  SELECT * INTO ch FROM public.store_charges
    WHERE asaas_payment_id = p_payment_id AND store_id = a.store_id AND environment = a.environment
      AND store_asaas_account_id = a.id
    FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('state', CASE WHEN EXISTS (SELECT 1 FROM public.store_charges c WHERE c.asaas_payment_id = p_payment_id)
                                            THEN 'forbidden' ELSE 'charge_not_linked' END);
  END IF;
  -- Controle de revisao: o estado foi lido antes de outra mudanca da cobranca ou de outra consulta.
  IF p_expected_revision IS NULL OR ch.reconciliation_ticket_at IS NULL OR ch.provider_state_revision <> p_expected_revision THEN
    RETURN jsonb_build_object('state', 'stale_snapshot', 'revision', ch.provider_state_revision);
  END IF;
  v_verdict := public._asaas_charge_payload_verdict(ch.id, p_snapshot);
  v_status := p_snapshot->>'status';
  IF v_verdict IS NULL AND v_status = 'RECEIVED_IN_CASH' THEN v_verdict := 'CASH_RECEIPT_NOT_SUPPORTED'; END IF;
  IF v_verdict IS NOT NULL THEN
    RETURN jsonb_build_object('state', 'held', 'outcome', v_verdict);
  END IF;

  v_cur := ch.status;
  v_new := CASE WHEN p_snapshot->>'deleted' = 'true' THEN 'cancelled'
                WHEN v_status = 'PENDING' THEN 'pending'
                WHEN v_status = 'OVERDUE' THEN 'overdue'
                WHEN v_status = 'CONFIRMED' THEN 'confirmed'
                WHEN v_status = 'RECEIVED' THEN 'settled'
                WHEN v_status = 'REFUNDED' THEN 'refunded'
                ELSE NULL END;
  IF v_new IS NULL THEN
    RETURN jsonb_build_object('state', 'unsupported_provider_status');
  END IF;
  v_now := clock_timestamp();
  IF v_new = 'pending' AND v_cur = 'viewed' THEN v_new := 'viewed'; END IF;
  -- Estorno oficial de uma cobranca cujo pagamento nao foi registrado localmente: o registro do pagamento
  -- (confirmacao) e projetado antes (duas transicoes validas da matriz da migration 0098), com as mesmas evidencias
  -- exigidas abaixo. A liquidacao bancaria nao e presumida: settled_at permanece vazio.
  v_via_confirmed := v_new = 'refunded' AND v_cur NOT IN ('confirmed', 'settled', 'refunded')
                   AND public._asaas_charge_transition_allowed(v_cur, 'confirmed');
  IF v_new <> v_cur AND NOT v_via_confirmed AND NOT public._asaas_charge_transition_allowed(v_cur, v_new) THEN
    RETURN jsonb_build_object('state', 'regression_blocked', 'status', v_cur);
  END IF;

  v_refund := ch.refunded_value;
  IF v_new IN ('confirmed', 'settled', 'refunded') THEN
    v_paid := public._asaas_money(p_snapshot->>'value');
    IF v_paid IS NULL OR v_paid < 0.01 OR (ch.paid_value IS NOT NULL AND ch.paid_value <> v_paid) THEN
      RETURN jsonb_build_object('state', 'held', 'outcome', 'PAID_VALUE_DIVERGENCE');
    END IF;
    v_net := public._asaas_money(p_snapshot->>'netValue');
    v_refs := p_snapshot->'officialRefunds';
    IF jsonb_typeof(v_refs) = 'object' AND v_refs->>'complete' = 'true' AND v_refs->>'doneCount' ~ '^[0-9]{1,6}$' THEN
      IF (v_refs->>'doneCount')::integer = 0 AND v_refs->>'doneTotal' IS NULL THEN
        v_complete := true;
      ELSIF (v_refs->>'doneCount')::integer > 0 AND public._asaas_money(v_refs->>'doneTotal') >= 0.01 THEN
        v_complete := true; v_done := public._asaas_money(v_refs->>'doneTotal');
      END IF;
    END IF;
    -- Estorno integral exige evidencia: o total concluido da lista oficial completa. Nunca o valor original.
    IF v_new = 'refunded' AND v_done IS NULL THEN
      RETURN jsonb_build_object('state', 'refund_evidence_required');
    END IF;
    IF v_done IS NOT NULL AND v_done > v_paid THEN
      RETURN jsonb_build_object('state', 'held', 'outcome', 'REFUND_EVIDENCE_INCONSISTENT');
    END IF;
    -- Estorno integral declarado com total devolvido menor que o valor efetivamente pago: a devolucao integral nao
    -- esta comprovada. Nada e gravado, a revisao nao avanca e os eventos continuam pendentes e recuperaveis.
    IF v_new = 'refunded' AND v_done <> v_paid THEN
      RETURN jsonb_build_object('state', 'refund_evidence_required', 'outcome', 'REFUND_BELOW_PAID_VALUE');
    END IF;
    IF v_done IS NOT NULL AND v_done > coalesce(ch.refunded_value, 0) THEN v_refund := v_done; END IF;
  END IF;

  v_changed := v_new <> v_cur OR (ch.paid_value IS NULL AND v_paid IS NOT NULL) OR (ch.net_value IS NULL AND v_net IS NOT NULL)
               OR v_refund IS DISTINCT FROM ch.refunded_value;
  IF v_via_confirmed THEN
    UPDATE public.store_charges SET status = 'confirmed', confirmed_at = coalesce(confirmed_at, v_now), paid_value = v_paid
    WHERE id = ch.id;
  END IF;
  -- A revisao sempre avanca: o mesmo estado lido nao pode ser aplicado duas vezes.
  UPDATE public.store_charges SET
    status = v_new,
    provider_status = v_status,
    confirmed_at = CASE WHEN v_new IN ('confirmed', 'settled') THEN coalesce(confirmed_at, v_now) ELSE confirmed_at END,
    settled_at = CASE WHEN v_new = 'settled' THEN coalesce(settled_at, v_now) ELSE settled_at END,
    cancelled_at = CASE WHEN v_new = 'cancelled' THEN coalesce(cancelled_at, v_now) ELSE cancelled_at END,
    paid_value = coalesce(paid_value, v_paid),
    net_value = coalesce(net_value, v_net),
    refunded_value = v_refund,
    refunded_at = CASE WHEN v_refund IS NOT NULL THEN coalesce(refunded_at, v_now) ELSE refunded_at END,
    provider_state_at = ch.reconciliation_ticket_at,
    provider_state_revision = ch.provider_state_revision + 1
  WHERE id = ch.id;

  -- Somente os eventos pendentes recebidos antes do inicio desta consulta sao avaliados contra o estado oficial.
  -- Os recebidos depois continuam pendentes e recuperaveis pela matriz normal.
  FOR r IN SELECT id FROM public.asaas_financial_webhook_events
           WHERE store_asaas_account_id = ch.store_asaas_account_id AND payment_id = p_payment_id
             AND processing_status IN ('received', 'error') AND received_at <= ch.reconciliation_ticket_at
           ORDER BY event_created_at NULLS LAST, received_at, id LOOP
    PERFORM public._process_asaas_financial_event(r.id, ch.id, v_complete);
    v_events := v_events + 1;
  END LOOP;
  UPDATE public.asaas_financial_webhook_events SET next_attempt_at = NULL
    WHERE store_asaas_account_id = ch.store_asaas_account_id AND payment_id = p_payment_id
      AND processing_status IN ('received', 'error') AND next_attempt_at IS NOT NULL
      AND received_at > ch.reconciliation_ticket_at;
  GET DIAGNOSTICS v_later = ROW_COUNT;
  RETURN jsonb_build_object('state', 'reconciled', 'changed', v_changed, 'status', v_new, 'events', v_events,
                            'later', v_later, 'refundsComplete', v_complete);
END; $$;

CREATE OR REPLACE FUNCTION public.complete_asaas_charge_send(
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
     OR v_id IS NULL OR v_id !~ '^pay_[A-Za-z0-9_]{6,64}$'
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

-- ----------------------------------------------------------------------------
-- 3. FAIL CLOSED: estrutura exatamente a pretendida, na mesma transacao. Prova estrutura, nao comportamento.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  -- 3.1 As quatro funcoes: corpo esperado, mesmo dono, SECURITY DEFINER, search_path fixo, executaveis somente
  -- pelo papel de servico entre os papeis de aplicacao, sem concessao a PUBLIC.
  IF EXISTS (SELECT 1 FROM (VALUES
    ('public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text)', '1e013e0a4f6459b3467e0d25cafe6172'),
    ('public.begin_asaas_charge_reconciliation(uuid,text)', '39a8d91153627f270c0d1ed39e57ae55'),
    ('public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)', 'e3b85e33840229fddaf912da4aa1d320'),
    ('public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb)', '16b5cdb127ef2eeb424764f83737e506')) e(sig, src_md5)
      WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                          AND p.prosecdef AND p.proowner = v_owner
                          AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp']
                          AND has_function_privilege('service_role', p.oid, 'EXECUTE')
                          AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
                          AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
                          AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0))) THEN
    RAISE EXCEPTION 'ASAAS_0102_FUNCTION_VERIFICATION_FAILED' USING ERRCODE = '55000';
  END IF;
  -- 3.2 As duas restricoes: definicao esperada e validada contra todas as linhas.
  IF EXISTS (SELECT 1 FROM (VALUES
    ('public.store_charges', 'store_charges_payment_id_format_check', $d$CHECK (((asaas_payment_id IS NULL) OR (asaas_payment_id ~ '^pay_[A-Za-z0-9_]{6,64}$'::text)))$d$),
    ('public.asaas_financial_webhook_events', 'asaas_financial_webhook_events_payment_id_check', $d$CHECK (((payment_id IS NULL) OR (payment_id ~ '^pay_[A-Za-z0-9_]{6,64}$'::text)))$d$)) e(tbl, name, def)
      WHERE NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = to_regclass(e.tbl) AND c.conname = e.name
                          AND c.contype = 'c' AND c.convalidated AND pg_get_constraintdef(c.oid) = e.def)) THEN
    RAISE EXCEPTION 'ASAAS_0102_CONSTRAINT_VERIFICATION_FAILED' USING ERRCODE = '55000';
  END IF;
  -- 3.3 O padrao anterior nao permanece em nenhuma funcao nem restricao; o novo existe somente nos seis objetos.
  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prosrc ~ 'pay_\[A-Za-z0-9\]')
     OR EXISTS (SELECT 1 FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND pg_get_constraintdef(oid) ~ 'pay_\[A-Za-z0-9\]')
     OR (SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prosrc ~ 'pay_\[') <> 4
     OR (SELECT count(*) FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND pg_get_constraintdef(oid) ~ 'pay_\[') <> 2 THEN
    RAISE EXCEPTION 'ASAAS_0102_PATTERN_VERIFICATION_FAILED' USING ERRCODE = '55000';
  END IF;
END $$;
