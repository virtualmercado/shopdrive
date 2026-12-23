-- ============================================================================
-- ASAAS FASES 6.4.2 E 6.4.3 - MIGRATION 0104 - SINCRONIZACAO DO PEDIDO, INTEGRIDADE E EMISSAO PELO LOJISTA
-- PROPOSTA. Nao aplicada. Aplicar somente pelo mecanismo oficial, em transacao unica, apos aprovacao por SHA-256.
--
-- O que muda:
--   A. Sincronizacao (6.4.2): quando a cobranca passa a confirmada ou liquidada, pelo webhook ou pela
--      reconciliacao oficial, o pedido recebe payment_status = approved e, se ainda estava pendente, status =
--      confirmed, na mesma transacao. Um unico gatilho em store_charges cobre os dois caminhos. Divergencias
--      (loja, subconta, pagador, valor, pedido encerrado) ficam registradas na cobranca e o pedido nao e tocado.
--      Nenhum movimento de estoque. A cobranca guarda a situacao financeira verdadeira em qualquer caso.
--   B. Integridade (6.4.2): com cobranca Asaas em andamento, itens, valores, frete e cliente do pedido nao mudam,
--      a forma de pagamento so pode passar a boleto (nunca a outro meio nem a "a combinar"), e o pedido nao e
--      cancelado nem excluido. Edicoes que nao tocam esses termos continuam permitidas.
--   C. Emissao pelo lojista (6.4.3): o escopo existente passa a aceitar, alem do Master, o dono da loja com
--      autorizacao individual (asaas_baas_ui_access.charge_issue_enabled, falsa para todas as lojas). Somente
--      Sandbox. Funcoes novas, somente backend, registram a confirmacao do lojista e a associacao do comprador.
--   D. Recebimento financeiro (6.4.2): uma funcao nova, somente backend, diz se a subconta Sandbox de uma loja
--      pode ter notificacoes de cobranca recebidas e conciliadas: a loja de homologacao (presa a sua subconta) e as
--      lojas com autorizacao individual do Master, ou que ja tem cobranca enviada pela propria subconta.
-- Uma restricao e trocada: a associacao comprador-pedido deixa de ser exclusiva da loja de homologacao.
-- Sete funcoes existentes sao reproduzidas do texto aplicado com apenas as alteracoes marcadas "0104".
-- Ordem unica de bloqueios (a mesma da 0103): [subconta] -> bloqueio por pedido -> linha do pedido -> cobranca -> evento.
-- Nenhum dado e alterado: nenhuma cobranca, pedido, evento, pagador ou autorizacao existente e modificado.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO: o estado homologado, exatamente. Qualquer divergencia aborta sem alterar nada.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public._apply_asaas_financial_event(uuid)', '8844429e2ed62cc084e716d977ef1865'),
      ('public._settle_asaas_financial_event_by_snapshot(uuid,uuid,boolean)', 'b1f35d0e763e31393479381bd876688d'),
      ('public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)', 'e3b85e33840229fddaf912da4aa1d320'),
      ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', '67dd7f3a1c627cb4f309139b20bda341'),
      ('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)', '3bf2cf574b6d71664ec8ae8a5d88c1b1'),
      ('public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)', '667fc3d3cba4621e4aa6468b4c8cae5e'),
      ('public.replace_manual_order_items(uuid,jsonb)', '1ddf642322575fbed85427d2aca29f60')) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.proowner = v_owner
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
                        AND (e.sig LIKE 'public.replace_manual_order_items%' OR NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')));
  IF v_owner IS NULL OR v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0104_PRECONDITION_FAILED: %', coalesce(v_bad, 'store_charges') USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.asaas_order_payer_associations'::regclass
                   AND conname = 'asaas_order_payer_associations_homologation_check') THEN
    RAISE EXCEPTION 'ASAAS_0104_ASSOCIATION_CONSTRAINT_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF to_regprocedure('public._sync_order_from_asaas_charge()') IS NOT NULL
     OR EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'store_charges' AND column_name = 'order_sync_status')
     OR EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'asaas_baas_ui_access' AND column_name = 'charge_issue_enabled') THEN
    RAISE EXCEPTION 'ASAAS_0104_ALREADY_APPLIED' USING ERRCODE = '55000';
  END IF;
  -- A 0103 (bloqueio por pedido) tem de estar aplicada, e as assertivas de executor com o corpo homologado.
  IF to_regprocedure('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)') IS NULL
     OR to_regprocedure('public.order_items_unchanged(uuid,jsonb)') IS NULL
     OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public._assert_asaas_financial_executor()')
                      AND md5(p.prosrc) = 'a2247a174d50bbc1588bf4f79d6f582a' AND NOT p.prosecdef AND p.proowner = v_owner) THEN
    RAISE EXCEPTION 'ASAAS_0104_DEPENDENCY_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders','public.order_items','public.store_charges','public.asaas_baas_ui_access',
                                        'public.asaas_charge_send_authorizations','public.asaas_customer_send_authorizations',
                                        'public.asaas_order_payer_associations']) t(n)
             WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity)) THEN
    RAISE EXCEPTION 'ASAAS_0104_TABLE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. Colunas novas (nulas ou com valor padrao; nenhuma linha existente muda de significado).
-- ----------------------------------------------------------------------------
ALTER TABLE public.store_charges
  ADD COLUMN order_sync_status text,
  ADD COLUMN order_sync_code text,
  ADD COLUMN order_synced_at timestamptz,
  ADD CONSTRAINT store_charges_order_sync_check CHECK (
    (order_sync_status IS NULL AND order_sync_code IS NULL AND order_synced_at IS NULL)
    OR (order_sync_status = 'applied' AND order_sync_code IS NULL AND order_synced_at IS NOT NULL)
    OR (order_sync_status IN ('divergent', 'review') AND order_sync_code ~ '^[A-Z_]{3,60}$' AND order_synced_at IS NOT NULL));
COMMENT ON COLUMN public.store_charges.order_sync_status IS 'Resultado da sincronizacao com o pedido: applied, divergent (pedido nao alterado) ou review (revisao administrativa).';
ALTER TABLE public.asaas_baas_ui_access ADD COLUMN charge_issue_enabled boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.asaas_baas_ui_access.charge_issue_enabled IS 'Autorizacao individual do lojista para emitir boleto Asaas pelo painel. Somente o Master altera.';
-- Associacao comprador-pedido: a loja de homologacao continua presa ao seu unico pagador; as demais lojas passam a
-- poder associar (somente Sandbox, somente pela funcao nova da secao 7). Todas as linhas existentes satisfazem a regra.
ALTER TABLE public.asaas_order_payer_associations
  DROP CONSTRAINT asaas_order_payer_associations_homologation_check,
  ADD CONSTRAINT asaas_order_payer_associations_scope_check CHECK (environment = 'sandbox'
    AND (store_id <> '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid OR store_asaas_customer_id = 'dc04f1b8-e19b-4695-95da-5336f4fb8650'::uuid));

-- ----------------------------------------------------------------------------
-- 2. Funcoes auxiliares (somente o dono executa; chamadas por funcoes e gatilhos que ja rodam como o dono).
-- ----------------------------------------------------------------------------
CREATE FUNCTION public._lock_asaas_charge_order(p_charge_id uuid, p_payment_id text) RETURNS void
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_order uuid;
BEGIN
  -- Leitura sem bloqueio apenas para conhecer o pedido (identidade imutavel da cobranca).
  SELECT order_id INTO v_order FROM public.store_charges
    WHERE (p_charge_id IS NOT NULL AND id = p_charge_id) OR (p_charge_id IS NULL AND p_payment_id IS NOT NULL AND asaas_payment_id = p_payment_id);
  IF FOUND THEN PERFORM pg_advisory_xact_lock(hashtextextended(v_order::text, 0)); END IF;
END; $$;

CREATE FUNCTION public._asaas_merchant_charge_issue_enabled(p_store_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT EXISTS (SELECT 1 FROM public.asaas_baas_ui_access a JOIN public.profiles p ON p.id = a.store_id
                 WHERE a.store_id = p_store_id AND a.enabled AND a.charge_issue_enabled
                   AND p.deleted_at IS NULL AND p.account_status = 'active');
$$;

CREATE FUNCTION public._asaas_send_authorizer_allowed(p_authorized_by uuid, p_actor uuid, p_store_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT p_authorized_by IS NOT NULL AND (public.has_role(p_authorized_by, 'admin')
    OR (p_authorized_by = p_store_id AND p_actor = p_store_id AND public._asaas_merchant_charge_issue_enabled(p_store_id)));
$$;

-- Cobranca que prende o pedido: reservada, em envio, inconclusiva, em revisao, ativa ou paga. Somente a recusa
-- comprovada do provedor e a cobranca cancelada ou integralmente estornada deixam de prender (liberacao: Fase 6.4.4).
CREATE FUNCTION public._asaas_order_binding_charge(p_order_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT EXISTS (SELECT 1 FROM public.store_charges c WHERE c.order_id = p_order_id
    AND NOT ((c.reservation_state = 'blocked' AND c.last_error_code = 'PROVIDER_REJECTED')
             OR (c.reservation_state = 'linked' AND c.status IN ('cancelled', 'refunded', 'failed'))));
$$;

-- ----------------------------------------------------------------------------
-- 3. Processamento financeiro: texto aplicado (0100/0102) + bloqueio por pedido antes da linha da cobranca.
-- ----------------------------------------------------------------------------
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
    -- 0104: bloqueio por pedido (o mesmo do checkout e da emissao), sempre antes da linha da cobranca.
    PERFORM public._lock_asaas_charge_order(NULL, e.payment_id);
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
  -- 0104: bloqueio por pedido, sempre antes da linha da cobranca.
  PERFORM public._lock_asaas_charge_order(p_charge, NULL);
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
  -- 0104: bloqueio por pedido, depois da subconta e sempre antes da linha da cobranca.
  PERFORM public._lock_asaas_charge_order(NULL, p_payment_id);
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

-- ----------------------------------------------------------------------------
-- 4. Sincronizacao do pedido: um gatilho, os dois caminhos (webhook e reconciliacao oficial).
-- ----------------------------------------------------------------------------
CREATE FUNCTION public._sync_order_from_asaas_charge() RETURNS trigger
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
-- Ultimo gatilho BEFORE da tabela (ordem alfabetica): so roda depois de todas as protecoes existentes aceitarem a mudanca.
CREATE TRIGGER zz_asaas_charge_order_sync BEFORE UPDATE OF status ON public.store_charges
  FOR EACH ROW EXECUTE FUNCTION public._sync_order_from_asaas_charge();

-- ----------------------------------------------------------------------------
-- 5. Integridade do pedido enquanto houver cobranca Asaas em andamento.
-- ----------------------------------------------------------------------------
CREATE FUNCTION public._guard_order_asaas_charge() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE
  v_bad_status constant text[] := ARRAY['cancelled','canceled','cancelado','expired','expirado','refused','rejected','recusado','invalid','invalidated','invalido'];
  v_bad_pay constant text[] := ARRAY['cancelled','canceled','expired','refused','rejected','refunded','chargeback','invalid'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    -- Qualquer cobranca: o historico financeiro referencia o pedido (a chave estrangeira ja o impedia; aqui a recusa e clara e anterior ao estoque).
    IF EXISTS (SELECT 1 FROM public.store_charges c WHERE c.order_id = OLD.id) THEN
      RAISE EXCEPTION 'Este pedido tem um boleto Asaas registrado e não pode ser excluído.' USING ERRCODE = 'P0001', DETAIL = 'ASAAS_ORDER_DELETE_BLOCKED';
    END IF;
    RETURN OLD;
  END IF;
  IF ROW(NEW.total_amount, NEW.subtotal, NEW.delivery_fee, NEW.customer_id) IS DISTINCT FROM ROW(OLD.total_amount, OLD.subtotal, OLD.delivery_fee, OLD.customer_id) THEN
    IF public._asaas_order_binding_charge(OLD.id) THEN
      RAISE EXCEPTION 'Este pedido tem um boleto Asaas em andamento. Itens, quantidades, valores, frete e cliente não podem ser alterados.'
        USING ERRCODE = 'P0001', DETAIL = 'ASAAS_ORDER_FINANCIAL_TERMS_LOCKED';
    END IF;
  END IF;
  -- Forma de pagamento: com boleto Asaas em andamento, so e aceita a troca para boleto (a forma da propria cobranca).
  -- Outro meio de pagamento e o pagamento "a combinar" sao recusados; as regras de exclusividade da 0103 nao mudam.
  IF (NEW.payment_method IS DISTINCT FROM OLD.payment_method AND NEW.payment_method IS DISTINCT FROM 'boleto')
     OR (lower(coalesce(NEW.payment_status, '')) = 'aguardando_combinar' AND lower(coalesce(OLD.payment_status, '')) <> 'aguardando_combinar') THEN
    IF public._asaas_order_binding_charge(OLD.id) THEN
      RAISE EXCEPTION 'Este pedido tem um boleto Asaas em andamento. A forma de pagamento não pode ser alterada.'
        USING ERRCODE = 'P0001', DETAIL = 'ASAAS_ORDER_PAYMENT_METHOD_LOCKED';
    END IF;
  END IF;
  IF (lower(coalesce(NEW.status, '')) = ANY (v_bad_status) AND lower(coalesce(OLD.status, '')) IS DISTINCT FROM lower(coalesce(NEW.status, '')))
     OR (lower(coalesce(NEW.payment_status, '')) = ANY (v_bad_pay) AND lower(coalesce(OLD.payment_status, '')) IS DISTINCT FROM lower(coalesce(NEW.payment_status, ''))) THEN
    IF public._asaas_order_binding_charge(OLD.id) THEN
      RAISE EXCEPTION 'Este pedido tem um boleto Asaas em andamento e ainda não pode ser cancelado.' USING ERRCODE = 'P0001', DETAIL = 'ASAAS_ORDER_CANCEL_BLOCKED';
    END IF;
  END IF;
  RETURN NEW;
END; $$;
CREATE TRIGGER a0_asaas_order_charge_guard BEFORE UPDATE OR DELETE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._guard_order_asaas_charge();

CREATE FUNCTION public._guard_order_item_asaas_charge() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND ROW(NEW.order_id, NEW.product_id, NEW.variant_id, NEW.product_price, NEW.quantity, NEW.subtotal)
       IS NOT DISTINCT FROM ROW(OLD.order_id, OLD.product_id, OLD.variant_id, OLD.product_price, OLD.quantity, OLD.subtotal) THEN
    RETURN NEW;
  END IF;
  IF (TG_OP <> 'INSERT' AND public._asaas_order_binding_charge(OLD.order_id))
     OR (TG_OP <> 'DELETE' AND public._asaas_order_binding_charge(NEW.order_id)) THEN
    RAISE EXCEPTION 'Este pedido tem um boleto Asaas em andamento. Itens, quantidades, valores, frete e cliente não podem ser alterados.'
      USING ERRCODE = 'P0001', DETAIL = 'ASAAS_ORDER_FINANCIAL_TERMS_LOCKED';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END; $$;
CREATE TRIGGER a0_asaas_order_item_charge_guard BEFORE INSERT OR UPDATE OR DELETE ON public.order_items
  FOR EACH ROW EXECUTE FUNCTION public._guard_order_item_asaas_charge();

-- Edicao pelo painel (texto aplicado + 0104): itens inalterados seguem permitidos com boleto em andamento.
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
  -- 0104: com boleto Asaas em andamento os itens nao mudam; uma edicao que nao os altera continua permitida.
  IF public._asaas_order_binding_charge(p_order_id) THEN
    IF public.order_items_unchanged(p_order_id, p_items) THEN RETURN; END IF;
    RAISE EXCEPTION 'Este pedido tem um boleto Asaas em andamento. Itens, quantidades, valores, frete e cliente não podem ser alterados.'
      USING ERRCODE = 'P0001', DETAIL = 'ASAAS_ORDER_FINANCIAL_TERMS_LOCKED';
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

-- ----------------------------------------------------------------------------
-- 6. Escopo e autorizacao: texto aplicado + o dono da loja com autorizacao individual (somente Sandbox).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._lock_asaas_customer_scope(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE a public.store_asaas_accounts%ROWTYPE; v_merchant boolean;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  -- 0104: alem do Master (caminho de homologacao, inalterado), o proprio dono da loja com autorizacao individual
  -- de emissao. Somente Sandbox: Production continua bloqueada para todos.
  v_merchant := p_actor IS NOT NULL AND p_actor = p_store_id AND NOT public.has_role(p_actor, 'admin')
                AND public._asaas_merchant_charge_issue_enabled(p_store_id);
  IF p_actor IS NULL OR NOT (public.has_role(p_actor, 'admin') OR v_merchant) THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  IF p_environment IS DISTINCT FROM 'sandbox'
     OR (NOT v_merchant AND p_store_id IS DISTINCT FROM '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid) THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO a FROM public.store_asaas_accounts
    WHERE id = p_account_id AND store_id = p_store_id AND environment = p_environment FOR UPDATE;
  IF NOT FOUND OR nullif(btrim(a.asaas_account_id), '') IS NULL
    OR (p_store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid AND a.asaas_account_id IS DISTINCT FROM '111ce0e7-8dd0-4348-97bd-4b25add64fb0')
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
     OR g.actor_id IS DISTINCT FROM p_actor OR NOT public._asaas_send_authorizer_allowed(g.authorized_by, g.actor_id, g.store_id)   -- 0104: Master ou o dono autorizado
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
     OR NOT public._asaas_send_authorizer_allowed(g.authorized_by, g.actor_id, g.store_id)   -- 0104: Master ou o dono autorizado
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

-- ----------------------------------------------------------------------------
-- 7. Funcoes novas da emissao pelo lojista (somente backend) e de administracao.
-- ----------------------------------------------------------------------------
-- Confirmacao do lojista para o envio de uma cobranca: mesmas regras da autorizacao do Master (0101).
CREATE FUNCTION public.merchant_authorize_asaas_charge_send(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_charge_id uuid, p_external_reference text, p_attempt_token uuid, p_payload_hash text, p_expires_at timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE ch public.store_charges%ROWTYPE; v_id uuid; v_now timestamptz;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_actor IS NULL OR p_actor IS DISTINCT FROM p_store_id OR public.has_role(p_actor, 'admin')
     OR NOT public._asaas_merchant_charge_issue_enabled(p_store_id) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$' OR p_charge_id IS NULL OR p_attempt_token IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO ch FROM public.store_charges
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR SHARE;
  v_now := clock_timestamp();
  IF NOT FOUND OR p_expires_at IS NULL OR p_expires_at <= v_now OR p_expires_at > v_now + interval '15 minutes'
     OR ch.reservation_state IS DISTINCT FROM 'reserved' OR ch.send_started_at IS NOT NULL OR ch.asaas_payment_id IS NOT NULL
     OR ch.billing_type IS DISTINCT FROM 'BOLETO' OR ch.reserved_by IS DISTINCT FROM p_actor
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
  VALUES(p_store_id, p_environment, p_account_id, ch.id, p_actor, p_actor, ch.external_reference, ch.attempt_token,
    p_payload_hash, ch.original_value, ch.original_due_date, true, p_expires_at)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('authorizationId', v_id, 'chargeId', ch.id,
    'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date, 'expiresAt', p_expires_at);
END; $$;

-- Confirmacao do lojista para o cadastro do comprador como pagador: mesmas regras da autorizacao do Master (0097).
CREATE FUNCTION public.merchant_authorize_asaas_customer_send(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_document text, p_external_reference text, p_attempt_token uuid, p_payload_hash text, p_expires_at timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE c public.store_asaas_customers%ROWTYPE; v_id uuid; v_now timestamptz;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_actor IS NULL OR p_actor IS DISTINCT FROM p_store_id OR public.has_role(p_actor, 'admin')
     OR NOT public._asaas_merchant_charge_issue_enabled(p_store_id) THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_payload_hash IS NULL OR p_payload_hash !~ '^[a-f0-9]{64}$' OR p_customer_id IS NULL OR p_attempt_token IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers
    WHERE id = p_customer_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
    FOR UPDATE;
  v_now := clock_timestamp();
  IF NOT FOUND OR p_expires_at IS NULL OR p_expires_at <= v_now OR p_expires_at > v_now + interval '15 minutes'
     OR c.reservation_state IS DISTINCT FROM 'reserved' OR c.send_started_at IS NOT NULL OR c.asaas_customer_id IS NOT NULL
     OR c.lease_expires_at IS NULL OR c.lease_expires_at <= v_now
     OR c.cpf_cnpj_normalized IS DISTINCT FROM p_document
     OR c.external_reference IS DISTINCT FROM p_external_reference
     OR c.attempt_token IS DISTINCT FROM p_attempt_token THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION' USING ERRCODE = '22023';
  END IF;
  UPDATE public.asaas_customer_send_authorizations SET enabled = false
    WHERE store_asaas_customer_id = c.id AND enabled AND consumed_at IS NULL AND expires_at <= v_now;
  IF EXISTS (SELECT 1 FROM public.asaas_customer_send_authorizations
             WHERE store_asaas_customer_id = c.id AND enabled AND consumed_at IS NULL AND expires_at > v_now) THEN
    RAISE EXCEPTION 'ASAAS_CUSTOMER_AUTHORIZATION_EXISTS' USING ERRCODE = '22023';
  END IF;
  UPDATE public.store_asaas_customers SET lease_expires_at = p_expires_at WHERE id = c.id;
  INSERT INTO public.asaas_customer_send_authorizations(store_id, environment, store_asaas_account_id, store_asaas_customer_id,
    authorized_by, actor_id, cpf_cnpj_normalized, external_reference, attempt_token, payload_hash, enabled, expires_at)
  VALUES(p_store_id, p_environment, p_account_id, c.id, p_actor, p_actor, c.cpf_cnpj_normalized, c.external_reference,
    c.attempt_token, p_payload_hash, true, p_expires_at)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('authorizationId', v_id, 'customerId', c.id, 'expiresAt', p_expires_at);
END; $$;

-- Associacao do comprador de um pedido sem cadastro ao pagador informado pelo lojista (uma por pedido, imutavel).
CREATE FUNCTION public.merchant_associate_asaas_order_payer(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE o public.orders%ROWTYPE; s public.asaas_order_payer_associations%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_actor IS NULL OR p_actor IS DISTINCT FROM p_store_id OR public.has_role(p_actor, 'admin')
     OR NOT public._asaas_merchant_charge_issue_enabled(p_store_id) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_order_id IS NULL OR p_customer_id IS NULL THEN RETURN jsonb_build_object('state', 'invalid_input'); END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_order_id::text, 0));
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.store_owner_id IS DISTINCT FROM p_store_id THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  IF o.customer_id IS NOT NULL THEN RETURN jsonb_build_object('state', 'not_guest_order'); END IF;
  SELECT * INTO s FROM public.asaas_order_payer_associations
    WHERE store_id = p_store_id AND environment = p_environment AND order_id = p_order_id;
  IF FOUND THEN
    RETURN jsonb_build_object('state', CASE WHEN s.store_asaas_customer_id = p_customer_id AND s.store_asaas_account_id = p_account_id
                                            THEN 'existing' ELSE 'identity_conflict' END);
  END IF;
  IF o.status IS DISTINCT FROM 'pending' OR o.payment_status IS DISTINCT FROM 'pending'
     OR o.payment_method IS NOT DISTINCT FROM 'whatsapp' THEN
    RETURN jsonb_build_object('state', 'order_not_eligible');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.store_asaas_customers c WHERE c.id = p_customer_id AND c.store_id = p_store_id
                   AND c.environment = p_environment AND c.store_asaas_account_id = p_account_id
                   AND c.customer_profile_id IS NULL AND c.reservation_state = 'linked') THEN
    RETURN jsonb_build_object('state', 'payer_not_eligible');
  END IF;
  INSERT INTO public.asaas_order_payer_associations(store_id, environment, store_asaas_account_id, store_asaas_customer_id, order_id, authorized_by)
  VALUES(p_store_id, p_environment, p_account_id, p_customer_id, p_order_id, p_actor);
  RETURN jsonb_build_object('state', 'associated');
END; $$;

-- Leitura do painel: somente o dono da loja, somente o proprio pedido, sem identificadores do provedor nem credenciais.
CREATE FUNCTION public.get_my_asaas_order_charge(p_order_id uuid)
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

-- Autorizacao individual de emissao: somente o Master, somente para loja que ja tem o acesso visual habilitado.
CREATE FUNCTION public.admin_set_asaas_merchant_charge_issue(p_store_id uuid, p_enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.asaas_baas_ui_access SET charge_issue_enabled = coalesce(p_enabled, false), updated_by = v_uid, updated_at = now()
    WHERE store_id = p_store_id AND (enabled OR NOT coalesce(p_enabled, false));
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ASAAS_MERCHANT_ISSUE_UI_ACCESS_REQUIRED' USING ERRCODE = '55000';
  END IF;
  RETURN jsonb_build_object('ok', true, 'storeId', p_store_id, 'chargeIssueEnabled', coalesce(p_enabled, false));
END; $$;

-- Divergencias da sincronizacao para revisao administrativa (somente o Master).
CREATE FUNCTION public.admin_list_asaas_order_sync_reviews()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('chargeId', c.id, 'storeId', c.store_id, 'orderId', c.order_id, 'environment', c.environment,
      'chargeStatus', c.status, 'syncStatus', c.order_sync_status, 'code', c.order_sync_code, 'at', c.order_synced_at,
      'value', to_char(c.original_value, 'FM99999990.00'), 'paidValue', to_char(c.paid_value, 'FM99999990.00')) ORDER BY c.order_synced_at DESC)
    FROM (SELECT * FROM public.store_charges WHERE order_sync_status IN ('divergent', 'review') ORDER BY order_synced_at DESC LIMIT 200) c), '[]'::jsonb);
END; $$;

-- Recebimento financeiro: a subconta Sandbox de uma loja, identificada pela loja ou pelo hash do token do webhook
-- (exatamente um dos dois). Aceita: a loja de homologacao com a sua subconta; e, para as demais lojas, a autorizacao
-- individual do Master ou uma cobranca ja enviada por essa mesma subconta (retirar a autorizacao impede novas
-- emissoes, mas nunca deixa sem registro o pagamento de um boleto ja emitido). Production nao e consultada.
CREATE FUNCTION public.resolve_asaas_financial_webhook_scope(p_store_id uuid, p_webhook_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF (p_store_id IS NULL) = (p_webhook_token_hash IS NULL)
     OR (p_webhook_token_hash IS NOT NULL AND p_webhook_token_hash !~ '^[0-9a-f]{64}$') THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;
  IF p_store_id IS NOT NULL THEN
    SELECT * INTO a FROM public.store_asaas_accounts WHERE store_id = p_store_id AND environment = 'sandbox';
  ELSE
    SELECT * INTO a FROM public.store_asaas_accounts WHERE webhook_token_hash = p_webhook_token_hash AND environment = 'sandbox';
  END IF;
  IF NOT FOUND OR nullif(btrim(a.asaas_account_id), '') IS NULL THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;
  IF a.store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid THEN
    IF a.asaas_account_id IS DISTINCT FROM '111ce0e7-8dd0-4348-97bd-4b25add64fb0' THEN
      RETURN jsonb_build_object('state', 'forbidden');
    END IF;
  ELSIF a.asaas_account_id = '111ce0e7-8dd0-4348-97bd-4b25add64fb0'
     OR NOT (public._asaas_merchant_charge_issue_enabled(a.store_id)
             OR EXISTS (SELECT 1 FROM public.store_charges c WHERE c.store_id = a.store_id AND c.environment = a.environment
                          AND c.store_asaas_account_id = a.id AND c.reservation_state IN ('sending', 'unknown', 'linked'))) THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;
  RETURN jsonb_build_object('state', 'allowed', 'storeId', a.store_id, 'environment', a.environment,
                            'asaasAccountId', a.asaas_account_id, 'webhookTokenHash', a.webhook_token_hash);
END; $$;

-- ----------------------------------------------------------------------------
-- 8. Privilegios: somente revogacoes e concessoes pontuais nas funcoes novas. Nenhum privilegio padrao e alterado.
-- ----------------------------------------------------------------------------
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT p.oid::regprocedure AS sig, p.proname FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
           AND p.proname IN ('_lock_asaas_charge_order', '_asaas_merchant_charge_issue_enabled', '_asaas_send_authorizer_allowed',
             '_asaas_order_binding_charge', '_sync_order_from_asaas_charge', '_guard_order_asaas_charge', '_guard_order_item_asaas_charge',
             'merchant_authorize_asaas_charge_send', 'merchant_authorize_asaas_customer_send', 'merchant_associate_asaas_order_payer',
             'get_my_asaas_order_charge', 'admin_set_asaas_merchant_charge_issue', 'admin_list_asaas_order_sync_reviews',
             'resolve_asaas_financial_webhook_scope') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', r.sig);
    IF r.proname LIKE 'merchant\_%' OR r.proname = 'resolve_asaas_financial_webhook_scope' THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.sig); END IF;
    IF r.proname IN ('get_my_asaas_order_charge', 'admin_set_asaas_merchant_charge_issue', 'admin_list_asaas_order_sync_reviews') THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.sig);
    END IF;
  END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 9. CONFERENCIA FINAL, na mesma transacao: qualquer desvio desfaz tudo.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  -- Funcoes substituidas: mesmo dono, mesma seguranca, com a alteracao presente.
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public._apply_asaas_financial_event(uuid)', '_lock_asaas_charge_order(NULL, e.payment_id)'),
      ('public._settle_asaas_financial_event_by_snapshot(uuid,uuid,boolean)', '_lock_asaas_charge_order(p_charge, NULL)'),
      ('public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)', '_lock_asaas_charge_order(NULL, p_payment_id)'),
      ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', '_asaas_merchant_charge_issue_enabled(p_store_id)'),
      ('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)', '_asaas_send_authorizer_allowed('),
      ('public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)', '_asaas_send_authorizer_allowed('),
      ('public.replace_manual_order_items(uuid,jsonb)', '_asaas_order_binding_charge(p_order_id)')) e(sig, mark)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND position(e.mark in p.prosrc) > 0 AND p.proowner = v_owner
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE'));
  IF v_bad IS NOT NULL THEN RAISE EXCEPTION 'ASAAS_0104_REPLACED_FUNCTION_NOT_AS_EXPECTED: %', v_bad USING ERRCODE = '55000'; END IF;
  -- O escopo continua somente Sandbox e a loja de homologacao continua presa a sua subconta.
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = 'public._lock_asaas_customer_scope(uuid,uuid,text,uuid)'::regprocedure
                   AND position('p_environment IS DISTINCT FROM ''sandbox''' in p.prosrc) > 0
                   AND position('111ce0e7-8dd0-4348-97bd-4b25add64fb0' in p.prosrc) > 0 AND p.prosecdef) THEN
    RAISE EXCEPTION 'ASAAS_0104_SCOPE_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
  -- Funcoes novas: dono, executor como primeira instrucao nas de backend, e nenhuma execucao por visitantes.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
    AND p.proname IN ('_lock_asaas_charge_order', '_asaas_merchant_charge_issue_enabled', '_asaas_send_authorizer_allowed',
      '_asaas_order_binding_charge', '_sync_order_from_asaas_charge', '_guard_order_asaas_charge', '_guard_order_item_asaas_charge',
      'merchant_authorize_asaas_charge_send', 'merchant_authorize_asaas_customer_send', 'merchant_associate_asaas_order_payer',
      'get_my_asaas_order_charge', 'admin_set_asaas_merchant_charge_issue', 'admin_list_asaas_order_sync_reviews',
      'resolve_asaas_financial_webhook_scope')
    AND (p.proowner <> v_owner OR has_function_privilege('anon', p.oid, 'EXECUTE')
         OR EXISTS (SELECT 1 FROM aclexplode(p.proacl) x WHERE x.grantee = 0)
         OR (has_function_privilege('authenticated', p.oid, 'EXECUTE')
             AND p.proname NOT IN ('get_my_asaas_order_charge', 'admin_set_asaas_merchant_charge_issue', 'admin_list_asaas_order_sync_reviews'))
         OR (has_function_privilege('service_role', p.oid, 'EXECUTE') AND p.proname NOT LIKE 'merchant\_%' AND p.proname <> 'resolve_asaas_financial_webhook_scope')
         OR ((p.proname LIKE 'merchant\_%' OR p.proname = 'resolve_asaas_financial_webhook_scope') AND split_part(p.prosrc, 'BEGIN', 2) !~ '^\s+PERFORM public\._assert_asaas_financial_executor\(\);'));
  IF v_bad IS NOT NULL OR (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
       AND p.proname IN ('_lock_asaas_charge_order', '_asaas_merchant_charge_issue_enabled', '_asaas_send_authorizer_allowed',
      '_asaas_order_binding_charge', '_sync_order_from_asaas_charge', '_guard_order_asaas_charge', '_guard_order_item_asaas_charge',
      'merchant_authorize_asaas_charge_send', 'merchant_authorize_asaas_customer_send', 'merchant_associate_asaas_order_payer',
      'get_my_asaas_order_charge', 'admin_set_asaas_merchant_charge_issue', 'admin_list_asaas_order_sync_reviews',
      'resolve_asaas_financial_webhook_scope')) <> 14 THEN
    RAISE EXCEPTION 'ASAAS_0104_NEW_FUNCTION_NOT_SAFE: %', coalesce(v_bad, 'count') USING ERRCODE = '55000';
  END IF;
  -- Recebimento financeiro: somente Sandbox, loja de homologacao presa a sua subconta; trava da forma de pagamento presente.
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = 'public.resolve_asaas_financial_webhook_scope(uuid,text)'::regprocedure AND p.prosecdef
                   AND position('production' in lower(p.prosrc)) = 0 AND position('environment = ''sandbox''' in p.prosrc) > 0
                   AND position('111ce0e7-8dd0-4348-97bd-4b25add64fb0' in p.prosrc) > 0)
     OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = 'public._guard_order_asaas_charge()'::regprocedure
                      AND position('ASAAS_ORDER_PAYMENT_METHOD_LOCKED' in p.prosrc) > 0) THEN
    RAISE EXCEPTION 'ASAAS_0104_WEBHOOK_SCOPE_OR_PAYMENT_LOCK_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
  -- Gatilhos presentes, habilitados e na posicao esperada.
  IF (SELECT count(*) FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgenabled = 'O' AND (
        (t.tgrelid = 'public.store_charges'::regclass AND t.tgname = 'zz_asaas_charge_order_sync')
        OR (t.tgrelid = 'public.orders'::regclass AND t.tgname = 'a0_asaas_order_charge_guard')
        OR (t.tgrelid = 'public.order_items'::regclass AND t.tgname = 'a0_asaas_order_item_charge_guard'))) <> 3
     OR EXISTS (SELECT 1 FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgrelid = 'public.store_charges'::regclass
                  AND t.tgtype & 2 = 2 AND t.tgname > 'zz_asaas_charge_order_sync') THEN
    RAISE EXCEPTION 'ASAAS_0104_TRIGGERS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.asaas_order_payer_associations'::regclass
                   AND conname = 'asaas_order_payer_associations_scope_check' AND convalidated)
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.store_charges'::regclass AND conname = 'store_charges_order_sync_check' AND convalidated) THEN
    RAISE EXCEPTION 'ASAAS_0104_CONSTRAINTS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  -- Nenhuma loja sai desta migration autorizada a emitir, e nenhuma cobranca existente foi marcada.
  IF EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled)
     OR EXISTS (SELECT 1 FROM public.store_charges WHERE order_sync_status IS NOT NULL OR order_sync_code IS NOT NULL OR order_synced_at IS NOT NULL) THEN
    RAISE EXCEPTION 'ASAAS_0104_DATA_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
