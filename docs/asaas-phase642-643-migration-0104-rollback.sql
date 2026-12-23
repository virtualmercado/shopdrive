-- ============================================================================
-- ASAAS FASES 6.4.2 E 6.4.3 - REVERSAO DE REFERENCIA DA MIGRATION 0104
-- NAO EXECUTAR AUTOMATICAMENTE. Somente com autorizacao expressa, pelo mecanismo oficial, em transacao unica.
-- Restaura o texto homologado das sete funcoes, remove os gatilhos e as funcoes novas.
-- Preserva todo o historico: as colunas novas permanecem (marcadas como descontinuadas), com o que registraram.
-- A restricao da associacao comprador-pedido so volta ao texto original se nenhuma loja comercial a utilizou.
-- Recusa enquanto a reversao deixaria algo sem protecao ou sem dono:
--   - alguma loja autorizada a emitir (a autorizacao precisa ser desligada antes);
--   - confirmacao de lojista ainda valida e nao consumida;
--   - cobranca de lojista em envio ou inconclusiva (so o caminho generalizado consegue reconcilia-la).
-- Depois da reversao os pedidos com boleto Asaas voltam a aceitar edicao, troca da forma de pagamento e cancelamento,
-- e pagamentos confirmados deixam de aprovar o pedido: avaliar antes de executar.
-- Ordem obrigatoria: antes desta reversao, a funcao asaas-webhook tem de voltar a versao anterior (ela depende de
-- resolve_asaas_financial_webhook_scope; sem essa funcao, a versao generalizada recusa todas as notificacoes de cobranca).
-- ============================================================================
DO $$
BEGIN
  LOCK TABLE public.asaas_baas_ui_access, public.asaas_charge_send_authorizations, public.asaas_customer_send_authorizations IN EXCLUSIVE MODE;
  IF to_regprocedure('public._sync_order_from_asaas_charge()') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0104_NOT_APPLIED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled) THEN
    RAISE EXCEPTION 'ASAAS_0104_ROLLBACK_MERCHANT_ISSUE_STILL_ENABLED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_charge_send_authorizations g WHERE g.enabled AND g.consumed_at IS NULL AND NOT public.has_role(g.authorized_by, 'admin'))
     OR EXISTS (SELECT 1 FROM public.asaas_customer_send_authorizations g WHERE g.enabled AND g.consumed_at IS NULL AND NOT public.has_role(g.authorized_by, 'admin')) THEN
    RAISE EXCEPTION 'ASAAS_0104_ROLLBACK_MERCHANT_AUTHORIZATION_PENDING' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.store_charges c WHERE c.reservation_state IN ('sending', 'unknown') AND NOT public.has_role(c.reserved_by, 'admin')) THEN
    RAISE EXCEPTION 'ASAAS_0104_ROLLBACK_MERCHANT_CHARGE_INCONCLUSIVE' USING ERRCODE = '55000';
  END IF;
END $$;

DROP TRIGGER zz_asaas_charge_order_sync ON public.store_charges;
DROP TRIGGER a0_asaas_order_charge_guard ON public.orders;
DROP TRIGGER a0_asaas_order_item_charge_guard ON public.order_items;

CREATE OR REPLACE FUNCTION public._apply_asaas_financial_event(p_event uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE e public.asaas_financial_webhook_events%ROWTYPE; ch public.store_charges%ROWTYPE;
  v_found boolean := false; v_kind text; v_cur text; v_new text; v_decision text; v_at timestamptz; v_verdict text;
  v_payment jsonb; v_provider_status text; v_net numeric; v_paid numeric; v_removal timestamptz;
BEGIN
  -- Leitura sem bloqueio apenas para conhecer o escopo (identidade imutavel do evento).
  SELECT * INTO e FROM public.asaas_financial_webhook_events WHERE id = p_event;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  IF e.payment_id IS NOT NULL THEN
    SELECT * INTO ch FROM public.store_charges
      WHERE asaas_payment_id = e.payment_id AND store_id = e.store_id AND environment = e.environment
        AND store_asaas_account_id = e.store_asaas_account_id
      FOR UPDATE;
    v_found := FOUND;
  END IF;
  SELECT * INTO e FROM public.asaas_financial_webhook_events WHERE id = p_event FOR UPDATE;
  IF e.processing_status IN ('processed', 'ignored') THEN
    RETURN jsonb_build_object('state', 'final', 'status', e.processing_status, 'outcome', e.outcome_code, 'changed', false);
  END IF;
  -- A conta informada no evento nao e a subconta autenticada: nunca produz efeito.
  IF e.outcome_code = 'ACCOUNT_MISMATCH' AND e.processing_status = 'held' THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'ACCOUNT_MISMATCH', NULL, false);
  END IF;
  v_kind := public._asaas_financial_event_kind(e.event_type);
  IF v_kind IS NULL THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'UNSUPPORTED_EVENT', NULL, false);
  END IF;
  v_payment := e.payload_sanitized->'payment';
  IF e.payment_id IS NULL OR v_payment IS NULL OR jsonb_typeof(v_payment) <> 'object' THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'INCOMPLETE_PAYLOAD', NULL, false);
  END IF;

  IF NOT v_found THEN
    -- O pagamento pertence a cobranca de outra loja, ambiente ou subconta: ela nao e bloqueada nem tocada.
    IF EXISTS (SELECT 1 FROM public.store_charges c WHERE c.asaas_payment_id = e.payment_id) THEN
      RETURN public._finish_asaas_financial_event(e.id, 'held', 'CROSS_TENANT_PAYMENT', NULL, false);
    END IF;
    -- Nenhuma cobranca local carrega este pagamento. O evento nao e descartado nem vincula nada: o vinculo exige as
    -- evidencias de envio e de identidade da migration 0098 e nao pertence a esta fase.
    IF EXISTS (SELECT 1 FROM public.store_charges c
               WHERE c.store_id = e.store_id AND c.environment = e.environment
                 AND c.store_asaas_account_id = e.store_asaas_account_id
                 AND c.external_reference = v_payment->>'externalReference'
                 AND c.reservation_state IN ('sending', 'unknown')) THEN
      RETURN public._finish_asaas_financial_event(e.id, 'received', 'CHARGE_NOT_LINKED', NULL, false);
    END IF;
    RETURN public._finish_asaas_financial_event(e.id, 'received', 'CHARGE_UNKNOWN', NULL, false);
  END IF;
  v_verdict := coalesce(public._asaas_charge_payload_verdict(ch.id, v_payment), public._asaas_event_status_verdict(v_kind, v_payment));
  IF v_verdict IS NOT NULL THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', v_verdict, ch.id, false);
  END IF;
  -- O estado oficial aplicado depois do recebimento deste evento e a autoridade: sem a lista oficial desta
  -- tentativa (p_refunds_complete = false), o estorno parcial ainda nao esclarecido pede nova consulta.
  IF ch.provider_state_at IS NOT NULL AND e.received_at <= ch.provider_state_at
     AND v_kind NOT IN ('viewed', 'bank_slip_cancelled') THEN
    RETURN public._settle_asaas_financial_event_by_snapshot(e.id, ch.id, false);
  END IF;

  v_cur := ch.status;
  v_new := v_cur;
  v_at := coalesce(e.event_created_at, e.received_at);
  v_provider_status := v_payment->>'status';
  v_removal := ch.provider_removal_event_at;

  IF v_kind = 'informational' THEN
    v_decision := 'no_effect';
  ELSIF v_kind = 'viewed' THEN
    -- Visualizacao nunca e confirmacao de pagamento.
    v_decision := CASE WHEN v_cur = 'pending' THEN 'apply' WHEN v_cur = 'viewed' THEN 'no_change' ELSE 'stale' END;
    IF v_decision = 'apply' THEN v_new := 'viewed'; END IF;
  ELSIF v_kind = 'overdue' THEN
    v_decision := CASE WHEN v_cur IN ('pending', 'viewed') THEN 'apply' WHEN v_cur = 'overdue' THEN 'no_change' ELSE 'stale' END;
    IF v_decision = 'apply' THEN v_new := 'overdue'; END IF;
  ELSIF v_kind = 'confirmed' THEN
    v_decision := CASE WHEN v_cur IN ('pending', 'viewed', 'overdue', 'cancelled') THEN 'apply'
                       WHEN v_cur = 'confirmed' THEN 'no_change' ELSE 'stale' END;
    IF v_decision = 'apply' THEN v_new := 'confirmed'; END IF;
  ELSIF v_kind = 'received' THEN
    v_decision := CASE WHEN v_cur IN ('pending', 'viewed', 'overdue', 'confirmed', 'cancelled') THEN 'apply'
                       WHEN v_cur = 'settled' THEN 'no_change' ELSE 'stale' END;
    IF v_decision = 'apply' THEN v_new := 'settled'; END IF;
  ELSIF v_kind IN ('deleted', 'restored') THEN
    IF e.event_created_at IS NULL OR (v_removal IS NOT NULL AND e.event_created_at = v_removal) THEN
      -- Data ausente ou igual a da ultima exclusao/restauracao aplicada: a ordem e inconclusiva.
      v_decision := 'reconcile';
    ELSIF v_removal IS NOT NULL AND e.event_created_at < v_removal THEN
      v_decision := 'stale';
    ELSIF v_kind = 'deleted' THEN
      v_decision := CASE WHEN v_cur IN ('pending', 'viewed', 'overdue') THEN 'apply'
                         WHEN v_cur = 'cancelled' THEN 'no_change' ELSE 'reconcile' END;
      IF v_decision = 'apply' THEN v_new := 'cancelled'; END IF;
    ELSIF v_cur = 'cancelled' THEN
      v_new := CASE v_provider_status WHEN 'PENDING' THEN 'pending' WHEN 'OVERDUE' THEN 'overdue' ELSE NULL END;
      v_decision := CASE WHEN v_new IS NULL THEN 'reconcile' ELSE 'apply' END;
    ELSE
      -- Restauracao recebida sem a exclusao correspondente aplicada: nada muda, mas a exclusao atrasada fica vencida.
      v_decision := CASE WHEN v_cur IN ('pending', 'viewed', 'overdue') THEN 'no_change' ELSE 'stale' END;
    END IF;
    IF v_decision IN ('apply', 'no_change') THEN
      v_removal := greatest(coalesce(v_removal, e.event_created_at), e.event_created_at);
    END IF;
  ELSIF v_kind = 'bank_slip_cancelled' THEN
    -- Cancelamento do registro do boleto: nao e exclusao da cobranca e nao muda a situacao.
    v_decision := CASE WHEN ch.bank_slip_cancelled_at IS NULL THEN 'apply' ELSE 'no_change' END;
  ELSIF v_kind = 'refunded' THEN
    v_decision := CASE WHEN v_cur = 'refunded' THEN 'no_change' WHEN v_cur IN ('confirmed', 'settled') THEN 'reconcile' ELSE 'await' END;
  ELSIF v_kind = 'partially_refunded' THEN
    v_decision := CASE WHEN v_cur = 'refunded' THEN 'stale' WHEN v_cur IN ('confirmed', 'settled') THEN 'reconcile' ELSE 'await' END;
  ELSE
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'UNSUPPORTED_EVENT', ch.id, false);
  END IF;

  IF v_decision = 'apply' AND v_kind IN ('confirmed', 'received') THEN
    v_paid := public._asaas_money(v_payment->>'value');
    v_net := public._asaas_money(v_payment->>'netValue');
    -- O valor pago ja comprovado nunca e substituido por outro informado depois.
    IF v_paid IS NULL OR v_paid < 0.01 OR (ch.paid_value IS NOT NULL AND ch.paid_value <> v_paid) THEN
      v_decision := 'reconcile';
    END IF;
  END IF;
  -- Evento criado antes do ultimo estado oficial aplicado nao muda a situacao pela matriz: pede nova consulta.
  IF v_decision = 'apply' AND v_new <> v_cur AND v_kind IN ('overdue', 'confirmed', 'received', 'deleted', 'restored')
     AND ch.provider_state_at IS NOT NULL AND e.event_created_at IS NOT NULL AND e.event_created_at < ch.provider_state_at THEN
    v_decision := 'reconcile';
  END IF;

  IF v_decision = 'stale' THEN
    RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'STALE_EVENT', ch.id, false);
  ELSIF v_decision IN ('reconcile', 'await') THEN
    RETURN public._finish_asaas_financial_event(e.id, 'received',
      CASE v_decision WHEN 'reconcile' THEN 'RECONCILIATION_REQUIRED' ELSE 'AWAITING_PRIOR_EVENT' END, ch.id, false);
  ELSIF v_decision = 'no_effect' THEN
    RETURN public._finish_asaas_financial_event(e.id, 'processed', 'NO_FINANCIAL_EFFECT', ch.id, false);
  ELSIF v_decision = 'no_change' THEN
    IF v_removal IS DISTINCT FROM ch.provider_removal_event_at THEN
      UPDATE public.store_charges SET provider_removal_event_at = v_removal WHERE id = ch.id;
    END IF;
    RETURN public._finish_asaas_financial_event(e.id, 'processed', 'NO_CHANGE', ch.id, false);
  END IF;

  -- v_decision = 'apply'. A matriz da migration 0098 volta a validar a transicao no gatilho da tabela.
  IF v_new <> v_cur AND NOT public._asaas_charge_transition_allowed(v_cur, v_new) THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'INVALID_TRANSITION', ch.id, false);
  END IF;
  UPDATE public.store_charges SET
    status = v_new,
    provider_status = CASE WHEN v_new <> v_cur THEN coalesce(v_provider_status, provider_status) ELSE provider_status END,
    confirmed_at = CASE WHEN v_new IN ('confirmed', 'settled') THEN coalesce(confirmed_at, v_at) ELSE confirmed_at END,
    settled_at = CASE WHEN v_new = 'settled' THEN coalesce(settled_at, v_at) ELSE settled_at END,
    cancelled_at = CASE WHEN v_new = 'cancelled' THEN coalesce(cancelled_at, v_at) ELSE cancelled_at END,
    paid_value = coalesce(paid_value, v_paid),
    net_value = coalesce(net_value, v_net),
    bank_slip_cancelled_at = CASE WHEN v_kind = 'bank_slip_cancelled' THEN coalesce(bank_slip_cancelled_at, v_at) ELSE bank_slip_cancelled_at END,
    provider_removal_event_at = v_removal
  WHERE id = ch.id;
  -- Os eventos deste pagamento que aguardavam esta mudanca voltam a ficar elegiveis imediatamente.
  UPDATE public.asaas_financial_webhook_events SET next_attempt_at = NULL
    WHERE store_asaas_account_id = e.store_asaas_account_id AND payment_id = e.payment_id AND id <> e.id
      AND processing_status IN ('received', 'error') AND next_attempt_at IS NOT NULL;
  RETURN public._finish_asaas_financial_event(e.id, 'processed', 'APPLIED', ch.id, true);
END; $function$;

CREATE OR REPLACE FUNCTION public._settle_asaas_financial_event_by_snapshot(p_event uuid, p_charge uuid, p_refunds_complete boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE e public.asaas_financial_webhook_events%ROWTYPE; ch public.store_charges%ROWTYPE;
  v_kind text; v_payment jsonb; v_verdict text; v_paid boolean; v_declared numeric;
BEGIN
  SELECT * INTO ch FROM public.store_charges WHERE id = p_charge FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  SELECT * INTO e FROM public.asaas_financial_webhook_events WHERE id = p_event FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  IF e.processing_status IN ('processed', 'ignored') THEN
    RETURN jsonb_build_object('state', 'final', 'status', e.processing_status, 'outcome', e.outcome_code, 'changed', false);
  END IF;
  IF e.store_id <> ch.store_id OR e.environment <> ch.environment OR e.store_asaas_account_id <> ch.store_asaas_account_id
     OR e.payment_id IS DISTINCT FROM ch.asaas_payment_id THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'CROSS_TENANT_PAYMENT', NULL, false);
  END IF;
  v_kind := public._asaas_financial_event_kind(e.event_type);
  IF v_kind IS NULL THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'UNSUPPORTED_EVENT', NULL, false);
  END IF;
  v_payment := e.payload_sanitized->'payment';
  IF v_payment IS NULL OR jsonb_typeof(v_payment) <> 'object' THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'INCOMPLETE_PAYLOAD', NULL, false);
  END IF;
  v_verdict := coalesce(public._asaas_charge_payload_verdict(ch.id, v_payment), public._asaas_event_status_verdict(v_kind, v_payment));
  IF v_verdict IS NOT NULL THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', v_verdict, ch.id, false);
  END IF;
  -- Pagamento registrado (confirmado, liquidado ou estornado). Nao significa liquidacao nem estorno.
  v_paid := ch.status IN ('confirmed', 'settled', 'refunded');

  IF v_kind = 'informational' THEN
    RETURN public._finish_asaas_financial_event(e.id, 'processed', 'NO_FINANCIAL_EFFECT', ch.id, false);
  ELSIF v_kind IN ('viewed', 'bank_slip_cancelled') THEN
    -- Nao sao situacoes do provedor e nao podem contradizer o estado oficial.
    RETURN public._apply_asaas_financial_event(e.id);
  ELSIF v_kind IN ('overdue', 'deleted', 'restored') THEN
    -- Vencimento e exclusao fazem parte do estado oficial lido depois do evento: esclarecidos.
    RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'SUPERSEDED_BY_PROVIDER_STATE', ch.id, false);
  ELSIF v_kind IN ('confirmed', 'received') THEN
    -- O estado oficial nao registra pagamento, ou registra outro valor pago: contradicao.
    IF NOT v_paid OR ch.paid_value IS DISTINCT FROM public._asaas_money(v_payment->>'value') THEN
      RETURN public._finish_asaas_financial_event(e.id, 'held', 'CONTRADICTS_PROVIDER_STATE', ch.id, false);
    END IF;
    IF v_kind = 'confirmed' THEN
      RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'SUPERSEDED_BY_PROVIDER_STATE', ch.id, false);
    END IF;
    -- Recebimento: so a liquidacao registrada o esclarece. Uma cobranca estornada so comprova liquidacao quando a
    -- liquidacao foi registrada antes do estorno (confirmado -> estornado nao passa pela liquidacao).
    IF ch.status = 'settled' OR (ch.status = 'refunded' AND ch.settled_at IS NOT NULL) THEN
      RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'SUPERSEDED_BY_PROVIDER_STATE', ch.id, false);
    END IF;
    -- Pagamento apenas confirmado: evidencia insuficiente. O evento continua pendente e recuperavel.
    RETURN public._finish_asaas_financial_event(e.id, 'received', 'RECONCILIATION_REQUIRED', ch.id, false);
  ELSIF v_kind = 'refunded' THEN
    IF ch.status <> 'refunded' THEN
      RETURN public._finish_asaas_financial_event(e.id, 'held', 'CONTRADICTS_PROVIDER_STATE', ch.id, false);
    END IF;
    -- Estorno integral declarado: o total devolvido comprovado precisa ser o valor efetivamente pago.
    IF ch.refunded_value IS NOT NULL AND ch.paid_value IS NOT NULL AND ch.refunded_value = ch.paid_value THEN
      RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'SUPERSEDED_BY_PROVIDER_STATE', ch.id, false);
    END IF;
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'REFUND_EVIDENCE_INCONSISTENT', ch.id, false);
  ELSIF v_kind = 'partially_refunded' THEN
    IF NOT v_paid THEN
      RETURN public._finish_asaas_financial_event(e.id, 'held', 'CONTRADICTS_PROVIDER_STATE', ch.id, false);
    END IF;
    IF ch.status = 'refunded' THEN
      -- Estorno integral posterior: so esclarece o parcial quando o total devolvido comprovado e o valor pago.
      IF ch.refunded_value IS NOT NULL AND ch.paid_value IS NOT NULL AND ch.refunded_value = ch.paid_value THEN
        RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'SUPERSEDED_BY_PROVIDER_STATE', ch.id, false);
      END IF;
      RETURN public._finish_asaas_financial_event(e.id, 'held', 'REFUND_EVIDENCE_INCONSISTENT', ch.id, false);
    END IF;
    -- Sem a lista oficial completa nesta consulta, ou com a lista completa mas nenhum valor devolvido registrado:
    -- evidencia insuficiente.
    IF NOT coalesce(p_refunds_complete, false) OR ch.refunded_value IS NULL OR ch.paid_value IS NULL THEN
      RETURN public._finish_asaas_financial_event(e.id, 'received', 'RECONCILIATION_REQUIRED', ch.id, false);
    END IF;
    -- O que a propria notificacao declara como devolvido serve apenas para comparar: nunca e gravado. Sem total
    -- declarado nao ha evidencia que ligue esta notificacao ao total registrado (que pode ser de outro estorno).
    v_declared := public._asaas_money(v_payment->'embeddedRefunds'->>'doneTotal');
    IF v_declared IS NULL OR v_declared > ch.refunded_value THEN
      RETURN public._finish_asaas_financial_event(e.id, 'received', 'RECONCILIATION_REQUIRED', ch.id, false);
    END IF;
    IF ch.refunded_value < ch.paid_value THEN
      RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'SUPERSEDED_BY_PROVIDER_STATE', ch.id, false);
    END IF;
    -- Tudo devolvido sem que o estado oficial declare o estorno integral: ainda nao esclarecido.
    RETURN public._finish_asaas_financial_event(e.id, 'received', 'RECONCILIATION_REQUIRED', ch.id, false);
  END IF;
  RETURN public._finish_asaas_financial_event(e.id, 'held', 'UNSUPPORTED_EVENT', ch.id, false);
END; $function$;

CREATE OR REPLACE FUNCTION public.apply_asaas_charge_provider_snapshot(p_store_id uuid, p_payment_id text, p_snapshot jsonb, p_expected_revision bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
END; $function$;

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

CREATE OR REPLACE FUNCTION public.claim_asaas_charge_send(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid, p_authorization_id uuid, p_attempt_token uuid, p_external_reference text, p_payload_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
END; $function$;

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

CREATE OR REPLACE FUNCTION public.replace_manual_order_items(p_order_id uuid, p_items jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_owner uuid; v_version smallint; v_items jsonb := p_items;
BEGIN
  SELECT store_owner_id, order_format_version INTO v_owner, v_version FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_owner IS NULL OR v_owner IS DISTINCT FROM public.merchant_request_store_id() THEN RAISE EXCEPTION 'Pedido não encontrado para esta loja'; END IF;
  IF public.is_legacy_stock_order(p_order_id) THEN
    IF public.order_items_unchanged(p_order_id, p_items) THEN RETURN; END IF;
    RAISE EXCEPTION 'Pedido anterior ao novo controle de estoque: os produtos e quantidades não podem ser alterados. Você ainda pode editar cliente, pagamento e observações sem mudar os itens.';
  END IF;
  IF jsonb_typeof(p_items) = 'array' THEN
    SELECT COALESCE(jsonb_agg(CASE WHEN k.keep THEN k.e ELSE k.e - 'item_position' END ORDER BY k.ord), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT s.e, s.ord,
               (v_version >= 2 AND s.pos IS NOT NULL
                AND EXISTS (SELECT 1 FROM public.order_items i WHERE i.order_id = p_order_id AND i.item_position = s.pos)
                AND row_number() OVER (PARTITION BY s.pos ORDER BY s.ord) = 1) AS keep
          FROM (
            SELECT t.e, t.ord,
                   CASE WHEN jsonb_typeof(t.e->'item_position') = 'number' AND (t.e->>'item_position') ~ '^[0-9]{1,9}$'
                        THEN (t.e->>'item_position')::integer END AS pos
              FROM jsonb_array_elements(p_items) WITH ORDINALITY AS t(e, ord)
          ) s
      ) k;
  END IF;
  PERFORM public.restore_order_variant_stock(p_order_id, 'manual_edit');
  DELETE FROM public.order_items WHERE order_id = p_order_id;
  PERFORM public.insert_order_items_secure(p_order_id, v_items);
END $function$;

DROP FUNCTION public.resolve_asaas_financial_webhook_scope(uuid, text);
DROP FUNCTION public.get_my_asaas_order_charge(uuid);
DROP FUNCTION public.admin_set_asaas_merchant_charge_issue(uuid, boolean);
DROP FUNCTION public.admin_list_asaas_order_sync_reviews();
DROP FUNCTION public.merchant_authorize_asaas_charge_send(uuid, uuid, text, uuid, uuid, text, uuid, text, timestamptz);
DROP FUNCTION public.merchant_authorize_asaas_customer_send(uuid, uuid, text, uuid, uuid, text, text, uuid, text, timestamptz);
DROP FUNCTION public.merchant_associate_asaas_order_payer(uuid, uuid, text, uuid, uuid, uuid);
DROP FUNCTION public._sync_order_from_asaas_charge();
DROP FUNCTION public._guard_order_asaas_charge();
DROP FUNCTION public._guard_order_item_asaas_charge();
DROP FUNCTION public._asaas_order_binding_charge(uuid);
DROP FUNCTION public._asaas_send_authorizer_allowed(uuid, uuid, uuid);
DROP FUNCTION public._asaas_merchant_charge_issue_enabled(uuid);
DROP FUNCTION public._lock_asaas_charge_order(uuid, text);

-- A restricao original da associacao so volta se nenhuma loja comercial associou um comprador (linhas imutaveis).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.asaas_order_payer_associations WHERE store_id <> '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid) THEN
    ALTER TABLE public.asaas_order_payer_associations
      DROP CONSTRAINT asaas_order_payer_associations_scope_check,
      ADD CONSTRAINT asaas_order_payer_associations_homologation_check CHECK (((environment = 'sandbox'::text) AND (store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid) AND (store_asaas_customer_id = 'dc04f1b8-e19b-4695-95da-5336f4fb8650'::uuid)));
  END IF;
END $$;

COMMENT ON COLUMN public.store_charges.order_sync_status IS 'DEPRECATED: migration 0104 revertida; historico preservado.';
COMMENT ON COLUMN public.asaas_baas_ui_access.charge_issue_enabled IS 'DEPRECATED: migration 0104 revertida.';

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = '_apply_asaas_financial_event' AND md5(p.prosrc) = '8844429e2ed62cc084e716d977ef1865') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = '_settle_asaas_financial_event_by_snapshot' AND md5(p.prosrc) = 'b1f35d0e763e31393479381bd876688d') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'apply_asaas_charge_provider_snapshot' AND md5(p.prosrc) = 'e3b85e33840229fddaf912da4aa1d320') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = '_lock_asaas_customer_scope' AND md5(p.prosrc) = '67dd7f3a1c627cb4f309139b20bda341') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'claim_asaas_charge_send' AND md5(p.prosrc) = '3bf2cf574b6d71664ec8ae8a5d88c1b1') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'claim_asaas_customer_send' AND md5(p.prosrc) = '667fc3d3cba4621e4aa6468b4c8cae5e') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'replace_manual_order_items' AND md5(p.prosrc) = '1ddf642322575fbed85427d2aca29f60')
     OR EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled) THEN
    RAISE EXCEPTION 'ASAAS_0104_ROLLBACK_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
