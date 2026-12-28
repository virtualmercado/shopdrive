-- ============================================================================
-- ASAAS FASES 7, 9 E 10 - MIGRATION 0107 - CONTAS A RECEBER DO LOJISTA E GERENCIAMENTO PELO MASTER
-- PROPOSTA. Nao aplicar sem aprovacao expressa do SHA-256 deste arquivo.
-- ============================================================================
-- Somente leitura: cinco funcoes novas. Nenhuma tabela, coluna, gatilho, restricao, politica, privilegio padrao,
-- funcao existente ou registro e criado, alterado ou removido. Nenhuma escrita em nenhuma tabela.
--   _asaas_charge_stage                 situacao apresentada de uma cobranca (mesma regra do painel do pedido, 0106)
--   get_my_asaas_receivables_access     o lojista tem a secao Contas a Receber? (autorizacao individual da 0104 ou cobrancas Asaas anteriores)
--   get_my_asaas_receivables            cobrancas Asaas dos pedidos da propria loja: indicadores, busca, filtros, 50 por pagina
--   admin_get_asaas_baas_overview       Master: subcontas, autorizacoes, notificacoes financeiras por subconta e saude
--   admin_list_asaas_charges            Master: cobrancas com parecer de liberacao, 50 por pagina
-- A liberacao administrativa continua sendo a funcao da 0106 (admin_release_asaas_order_charge), sem alteracao.
-- Sandbox apenas. Production nao e consultada como origem de cobranca; apenas contada para o aviso de saude.

-- ----------------------------------------------------------------------------
-- 1. CONFERENCIA INICIAL
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_asaas_charge_stage',
       'get_my_asaas_receivables_access', 'get_my_asaas_receivables', 'admin_get_asaas_baas_overview', 'admin_list_asaas_charges')) THEN
    RAISE EXCEPTION 'ASAAS_0107_ALREADY_APPLIED' USING ERRCODE = '55000';
  END IF;
  IF to_regclass('public.asaas_charge_operations') IS NULL
     OR to_regprocedure('public._asaas_charge_release_verdict(uuid)') IS NULL
     OR to_regprocedure('public._asaas_charge_released(uuid)') IS NULL
     OR to_regprocedure('public._asaas_merchant_charge_issue_enabled(uuid)') IS NULL
     OR to_regprocedure('public._assert_asaas_admin_executor()') IS NULL
     OR to_regprocedure('public.admin_release_asaas_order_charge(uuid,uuid,text)') IS NULL
     OR to_regprocedure('public.get_my_asaas_order_charge(uuid)') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0107_DEPENDENCY_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 2. Situacao apresentada da cobranca: exatamente a regra de get_my_asaas_order_charge (0106).
-- ----------------------------------------------------------------------------
CREATE FUNCTION public._asaas_charge_stage(p_reservation_state text, p_status text, p_last_error_code text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT CASE WHEN p_reservation_state = 'reserved' THEN 'issuing'
              WHEN p_reservation_state IN ('sending', 'unknown') THEN 'verification_required'
              WHEN p_reservation_state = 'blocked' AND p_last_error_code = 'PROVIDER_REJECTED' THEN 'rejected'
              WHEN p_reservation_state = 'blocked' AND p_last_error_code = 'RELEASED_BEFORE_SEND' THEN 'not_issued'
              WHEN p_reservation_state = 'blocked' THEN 'review_required'
              ELSE p_status END;
$$;

-- ----------------------------------------------------------------------------
-- 3. FASE 7 - Contas a Receber do lojista
-- ----------------------------------------------------------------------------
-- A secao existe para a loja com a autorizacao individual do Master (0104) OU com cobrancas Asaas anteriores em
-- pedidos proprios. Retirar a autorizacao de emissao nao oculta o historico financeiro e nao libera emissao: a
-- emissao, o painel do pedido, o cancelamento e o estorno continuam decididos pelas funcoes das 0104 e 0106, sem
-- alteracao. Sem sessao, ou sem autorizacao e sem cobranca: falso.
CREATE FUNCTION public.get_my_asaas_receivables_access() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT auth.uid() IS NOT NULL AND (coalesce(public._asaas_merchant_charge_issue_enabled(auth.uid()), false)
    OR EXISTS (SELECT 1 FROM public.store_charges c JOIN public.orders o ON o.id = c.order_id AND o.store_owner_id = auth.uid()
               WHERE c.store_id = auth.uid() AND c.environment = 'sandbox'));
$$;

-- Cobrancas Asaas dos pedidos de venda da propria loja. A loja e sempre a sessao: nenhum identificador de loja e
-- aceito. Cada cobranca entra em exatamente um indicador. Faturas de assinatura da ShopDrive nao sao lidas aqui.
--   p_status: pending | overdue | confirmed | settled | cancelled | refunded | in_progress | NULL (todas)
--   p_from, p_to: periodo pelo vencimento do boleto. p_search: numero do pedido ou nome do comprador.
-- Valores: pendente, vencido e cancelado pelo valor emitido; confirmado e liquidado pelo valor pago; estornado
-- pelo valor devolvido. O total geral e a soma do valor emitido das cobrancas filtradas.
-- mode: 'full' para a loja autorizada; 'history' para a loja sem autorizacao de emissao que possui cobrancas
-- anteriores: somente consulta, com canCancel, canRefund e canShare sempre falsos (o painel do pedido da 0106
-- permanece fechado para ela).
CREATE FUNCTION public.get_my_asaas_receivables(p_search text, p_status text, p_from date, p_to date, p_page integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); v_search text; v_page integer; v_result jsonb; v_full boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('available', false); END IF;
  v_full := coalesce(public._asaas_merchant_charge_issue_enabled(v_uid), false);
  IF NOT v_full AND NOT EXISTS (SELECT 1 FROM public.store_charges c JOIN public.orders o ON o.id = c.order_id AND o.store_owner_id = v_uid
                                WHERE c.store_id = v_uid AND c.environment = 'sandbox') THEN
    RETURN jsonb_build_object('available', false);
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('pending', 'overdue', 'confirmed', 'settled', 'cancelled', 'refunded', 'in_progress') THEN
    RETURN jsonb_build_object('available', true, 'state', 'invalid_filter');
  END IF;
  IF p_from IS NOT NULL AND p_to IS NOT NULL AND p_from > p_to THEN
    RETURN jsonb_build_object('available', true, 'state', 'invalid_filter');
  END IF;
  v_search := nullif(btrim(left(coalesce(p_search, ''), 80)), '');
  IF v_search IS NOT NULL THEN
    v_search := '%' || replace(replace(replace(v_search, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;
  v_page := least(greatest(coalesce(p_page, 1), 1), 100000);
  WITH base AS (
    SELECT c.id, c.order_id, c.created_at, c.reservation_state, c.status, c.original_value, c.original_due_date,
           c.paid_value, c.refunded_value, c.confirmed_at, c.settled_at, c.cancelled_at, c.refunded_at,
           c.identification_field, c.bank_slip_url, c.invoice_url, c.order_sync_status,
           o.order_number, o.customer_name,
           public._asaas_charge_stage(c.reservation_state, c.status, c.last_error_code) AS stage
    FROM public.store_charges c JOIN public.orders o ON o.id = c.order_id AND o.store_owner_id = v_uid
    WHERE c.store_id = v_uid AND c.environment = 'sandbox'
      AND (p_from IS NULL OR c.original_due_date >= p_from) AND (p_to IS NULL OR c.original_due_date <= p_to)
      AND (v_search IS NULL OR o.order_number ILIKE v_search OR o.customer_name ILIKE v_search)
  ), classified AS (
    SELECT b.*, CASE WHEN b.stage IN ('pending', 'viewed') THEN 'pending'
                     WHEN b.stage IN ('overdue', 'confirmed', 'settled', 'cancelled', 'refunded') THEN b.stage
                     ELSE 'in_progress' END AS bucket
    FROM base b
  ), valued AS (
    SELECT k.*, CASE WHEN k.bucket IN ('confirmed', 'settled') THEN coalesce(k.paid_value, k.original_value)
                     WHEN k.bucket = 'refunded' THEN coalesce(k.refunded_value, k.paid_value, k.original_value)
                     ELSE k.original_value END AS amount
    FROM classified k
  ), filtered AS (
    SELECT * FROM valued v WHERE p_status IS NULL OR v.bucket = p_status
  ), page AS (
    SELECT f.*,
           EXISTS (SELECT 1 FROM public.asaas_charge_operations x WHERE x.store_charge_id = f.id
                     AND x.state IN ('claimed', 'unknown', 'requested', 'processing')) AS op_open,
           public._asaas_charge_released(f.id) AS released
    FROM filtered f ORDER BY f.original_due_date DESC, f.created_at DESC, f.id LIMIT 50 OFFSET (v_page - 1) * 50
  )
  SELECT jsonb_build_object('available', true, 'state', 'listed', 'mode', CASE WHEN v_full THEN 'full' ELSE 'history' END, 'page', v_page, 'pageSize', 50,
    'indicators', (SELECT jsonb_object_agg(s.bucket, jsonb_build_object('count', coalesce(a.n, 0), 'amount', to_char(coalesce(a.total, 0), 'FM99999999990.00')))
                   FROM unnest(ARRAY['pending', 'overdue', 'confirmed', 'settled', 'cancelled', 'refunded', 'in_progress']) s(bucket)
                   LEFT JOIN (SELECT bucket, count(*) AS n, sum(amount) AS total FROM valued GROUP BY bucket) a ON a.bucket = s.bucket),
    'total', (SELECT jsonb_build_object('count', count(*), 'amount', to_char(coalesce(sum(original_value), 0), 'FM99999999990.00')) FROM filtered),
    'rows', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'orderId', p.order_id, 'orderNumber', p.order_number, 'customerName', p.customer_name,
        'stage', p.stage, 'bucket', p.bucket, 'value', to_char(p.original_value, 'FM99999990.00'), 'dueDate', p.original_due_date,
        'paidValue', CASE WHEN p.paid_value IS NOT NULL THEN to_char(p.paid_value, 'FM99999990.00') END,
        'confirmedAt', p.confirmed_at, 'settledAt', p.settled_at, 'cancelledAt', p.cancelled_at, 'refundedAt', p.refunded_at,
        'orderSync', p.order_sync_status, 'released', p.released, 'operationOpen', p.op_open,
        'canCancel', v_full AND p.reservation_state = 'linked' AND p.status IN ('pending', 'viewed', 'overdue') AND NOT p.op_open AND NOT p.released,
        'canRefund', v_full AND p.reservation_state = 'linked' AND p.status = 'settled' AND p.refunded_value IS NULL AND NOT p.op_open,
        -- Compartilhamento: somente boleto vinculado, nao pago, nao cancelado e nao estornado, com link e linha digitavel.
        'canShare', v_full AND p.reservation_state = 'linked' AND p.status IN ('pending', 'viewed', 'overdue')
                    AND coalesce(p.bank_slip_url, p.invoice_url) IS NOT NULL AND p.identification_field IS NOT NULL)
        ORDER BY p.original_due_date DESC, p.created_at DESC, p.id) FROM page p), '[]'::jsonb))
  INTO v_result;
  RETURN v_result;
END; $$;

-- ----------------------------------------------------------------------------
-- 4. FASE 10 - Gerenciamento Asaas pelo Master (somente leitura)
-- ----------------------------------------------------------------------------
-- Visao geral: uma linha por loja com registro Asaas (acesso visual, subconta ou cobranca), a situacao das
-- notificacoes financeiras por subconta, os eventos pendentes e os totais de saude. Sem credenciais, sem
-- identificadores do provedor, sem conteudo de notificacoes e sem dados do comprador.
CREATE FUNCTION public.admin_get_asaas_baas_overview()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); v_schedules integer := NULL;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  -- Agendamentos da recuperacao de notificacoes: somente contagem; ausencia do agendador ou falta de leitura = desconhecido.
  BEGIN
    IF to_regclass('cron.job') IS NOT NULL THEN
      EXECUTE $q$SELECT count(*)::integer FROM cron.job WHERE active AND command ILIKE '%asaas-financial-recovery%'$q$ INTO v_schedules;
    ELSE v_schedules := 0; END IF;
  EXCEPTION WHEN OTHERS THEN v_schedules := NULL;
  END;
  RETURN jsonb_build_object(
    'summary', jsonb_build_object(
      'subaccounts', (SELECT count(*) FROM public.store_asaas_accounts WHERE environment = 'sandbox'),
      'activeSubaccounts', (SELECT count(*) FROM public.store_asaas_accounts WHERE environment = 'sandbox' AND status = 'active'),
      'productionSubaccounts', (SELECT count(*) FROM public.store_asaas_accounts WHERE environment <> 'sandbox'),
      'visualAccessStores', (SELECT count(*) FROM public.asaas_baas_ui_access WHERE enabled),
      'authorizedStores', (SELECT count(*) FROM public.asaas_baas_ui_access WHERE charge_issue_enabled),
      'charges', (SELECT count(*) FROM public.store_charges WHERE environment = 'sandbox'),
      'divergences', (SELECT count(*) FROM public.store_charges WHERE environment = 'sandbox' AND order_sync_status IN ('divergent', 'review')),
      'pendingEvents', (SELECT count(*) FROM public.asaas_financial_webhook_events WHERE environment = 'sandbox' AND processing_status IN ('received', 'error')),
      'heldEvents', (SELECT count(*) FROM public.asaas_financial_webhook_events WHERE environment = 'sandbox' AND processing_status = 'held'),
      'openOperations', (SELECT count(*) FROM public.asaas_charge_operations WHERE state IN ('claimed', 'unknown', 'requested', 'processing')),
      'releases', (SELECT count(*) FROM public.asaas_charge_operations WHERE kind = 'release'),
      'recoverySchedules', v_schedules),
    'stores', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'storeId', s.store_id, 'storeName', coalesce(nullif(btrim(pr.store_name), ''), 'Loja sem nome'),
        'homologation', s.store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid,
        'visualAccess', coalesce(u.enabled, false), 'chargeIssueEnabled', coalesce(u.charge_issue_enabled, false), 'accessUpdatedAt', u.updated_at,
        'account', CASE WHEN a.id IS NOT NULL THEN jsonb_build_object('status', a.status, 'commercial', a.commercial_status,
            'bankAccount', a.bank_account_status, 'documents', a.document_status, 'general', a.general_approval_status,
            'credentialStored', nullif(btrim(a.encrypted_api_key), '') IS NOT NULL, 'creationPending', a.creation_attempt_token IS NOT NULL,
            'lastSyncAt', a.last_sync_at, 'lastErrorCode', a.last_error_code, 'createdAt', a.created_at) END,
        'webhook', CASE WHEN a.id IS NOT NULL THEN (SELECT jsonb_build_object(
            'tokenConfigured', a.webhook_token_hash IS NOT NULL,
            'events', count(e.id), 'lastEventAt', max(e.received_at), 'lastProcessedAt', max(e.processed_at),
            'pending', count(e.id) FILTER (WHERE e.processing_status = 'received'),
            'errors', count(e.id) FILTER (WHERE e.processing_status = 'error'),
            'held', count(e.id) FILTER (WHERE e.processing_status = 'held'),
            'conflicts', coalesce(sum(e.conflict_count), 0),
            'nextAttemptAt', min(e.next_attempt_at) FILTER (WHERE e.processing_status IN ('received', 'error')))
          FROM public.asaas_financial_webhook_events e WHERE e.store_asaas_account_id = a.id AND e.environment = 'sandbox') END,
        'charges', (SELECT jsonb_build_object('total', count(*),
            'open', count(*) FILTER (WHERE c.reservation_state = 'linked' AND c.status IN ('pending', 'viewed', 'overdue')),
            'paid', count(*) FILTER (WHERE c.reservation_state = 'linked' AND c.status IN ('confirmed', 'settled')),
            'inProgress', count(*) FILTER (WHERE c.reservation_state IN ('reserved', 'sending', 'unknown')),
            'review', count(*) FILTER (WHERE c.order_sync_status IN ('divergent', 'review')))
          FROM public.store_charges c WHERE c.store_id = s.store_id AND c.environment = 'sandbox'))
        ORDER BY coalesce(nullif(btrim(pr.store_name), ''), 'Loja sem nome'), s.store_id)
      FROM (SELECT store_id FROM public.asaas_baas_ui_access
            UNION SELECT store_id FROM public.store_asaas_accounts WHERE environment = 'sandbox'
            UNION SELECT store_id FROM public.store_charges WHERE environment = 'sandbox') s
      LEFT JOIN public.profiles pr ON pr.id = s.store_id
      LEFT JOIN public.asaas_baas_ui_access u ON u.store_id = s.store_id
      LEFT JOIN public.store_asaas_accounts a ON a.store_id = s.store_id AND a.environment = 'sandbox'), '[]'::jsonb),
    'pendingEvents', coalesce((SELECT jsonb_agg(jsonb_build_object('eventRowId', q.id, 'storeId', q.store_id,
        'storeName', coalesce(nullif(btrim(q.store_name), ''), 'Loja sem nome'), 'eventType', q.event_type, 'status', q.processing_status,
        'outcomeCode', q.outcome_code, 'attempts', q.attempts, 'nextAttemptAt', q.next_attempt_at, 'receivedAt', q.received_at,
        'linkedToCharge', q.charge_id IS NOT NULL) ORDER BY q.received_at, q.id)
      FROM (SELECT e.id, e.store_id, pr.store_name, e.event_type, e.processing_status, e.outcome_code, e.attempts, e.next_attempt_at, e.received_at, e.charge_id
            FROM public.asaas_financial_webhook_events e LEFT JOIN public.profiles pr ON pr.id = e.store_id
            WHERE e.environment = 'sandbox' AND e.processing_status IN ('received', 'error', 'held')
            ORDER BY e.received_at, e.id LIMIT 200) q), '[]'::jsonb));
END; $$;

-- Cobrancas para o Master, 50 por pagina, com o parecer da liberacao (regra da 0106, sem alteracao).
--   p_view: all | open | paid | closed | review | releasable | released | operation
--   p_search: nome da loja ou numero do pedido.
CREATE FUNCTION public.admin_list_asaas_charges(p_search text, p_view text, p_page integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); v_search text; v_page integer; v_view text := coalesce(p_view, 'all'); v_result jsonb;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  IF v_view NOT IN ('all', 'open', 'paid', 'closed', 'review', 'releasable', 'released', 'operation') THEN
    RETURN jsonb_build_object('state', 'invalid_filter');
  END IF;
  v_search := nullif(btrim(left(coalesce(p_search, ''), 80)), '');
  IF v_search IS NOT NULL THEN
    v_search := '%' || replace(replace(replace(v_search, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;
  v_page := least(greatest(coalesce(p_page, 1), 1), 100000);
  WITH base AS (
    SELECT c.id, c.store_id, c.order_id, c.reservation_state, c.status, c.last_error_code, c.original_value, c.paid_value, c.refunded_value,
           c.original_due_date, c.updated_at, c.order_sync_status, c.order_sync_code,
           coalesce(nullif(btrim(pr.store_name), ''), 'Loja sem nome') AS store_name, o.order_number,
           public._asaas_charge_stage(c.reservation_state, c.status, c.last_error_code) AS stage,
           public._asaas_charge_released(c.id) AS released,
           EXISTS (SELECT 1 FROM public.asaas_charge_operations x WHERE x.store_charge_id = c.id
                     AND x.state IN ('claimed', 'unknown', 'requested', 'processing')) AS op_open
    FROM public.store_charges c LEFT JOIN public.profiles pr ON pr.id = c.store_id LEFT JOIN public.orders o ON o.id = c.order_id
    WHERE c.environment = 'sandbox'
      AND (v_search IS NULL OR pr.store_name ILIKE v_search OR o.order_number ILIKE v_search)
  ), filtered AS (
    SELECT b.* FROM base b WHERE CASE v_view
      WHEN 'all' THEN true
      WHEN 'open' THEN b.stage IN ('pending', 'viewed', 'overdue')
      WHEN 'paid' THEN b.stage IN ('confirmed', 'settled')
      WHEN 'closed' THEN b.stage IN ('cancelled', 'refunded', 'rejected', 'not_issued')
      WHEN 'review' THEN b.order_sync_status IN ('divergent', 'review') OR b.stage IN ('review_required', 'verification_required')
      WHEN 'released' THEN b.released
      WHEN 'operation' THEN b.op_open
      -- O parecer so e calculado para o que pode ser elegivel: reserva, recusa, cancelada ou estornada.
      WHEN 'releasable' THEN NOT b.released AND (b.reservation_state IN ('reserved', 'blocked') OR b.status IN ('cancelled', 'refunded'))
                             AND public._asaas_charge_release_verdict(b.id) IN ('NEVER_SENT', 'PROVIDER_REJECTED', 'OFFICIAL_CANCELLED', 'FULLY_REFUNDED')
      END
  ), page AS (
    SELECT f.*, public._asaas_charge_release_verdict(f.id) AS verdict
    FROM filtered f ORDER BY f.updated_at DESC, f.id LIMIT 50 OFFSET (v_page - 1) * 50
  )
  SELECT jsonb_build_object('state', 'listed', 'page', v_page, 'pageSize', 50,
    'total', (SELECT count(*) FROM filtered),
    'rows', coalesce((SELECT jsonb_agg(jsonb_build_object('chargeId', p.id, 'storeId', p.store_id, 'storeName', p.store_name,
        'homologation', p.store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid,
        'orderId', p.order_id, 'orderNumber', p.order_number, 'stage', p.stage,
        'value', to_char(p.original_value, 'FM99999990.00'),
        'paidValue', CASE WHEN p.paid_value IS NOT NULL THEN to_char(p.paid_value, 'FM99999990.00') END,
        'refundedValue', CASE WHEN p.refunded_value IS NOT NULL THEN to_char(p.refunded_value, 'FM99999990.00') END,
        'dueDate', p.original_due_date, 'updatedAt', p.updated_at, 'syncStatus', p.order_sync_status, 'syncCode', p.order_sync_code,
        'releaseVerdict', p.verdict,
        'canRelease', p.verdict IN ('NEVER_SENT', 'PROVIDER_REJECTED', 'OFFICIAL_CANCELLED', 'FULLY_REFUNDED'),
        'openOperation', (SELECT jsonb_build_object('kind', x.kind, 'state', x.state, 'at', x.created_at) FROM public.asaas_charge_operations x
                          WHERE x.store_charge_id = p.id AND x.state IN ('claimed', 'unknown', 'requested', 'processing')),
        'release', (SELECT jsonb_build_object('at', x.created_at, 'code', x.outcome_code, 'reason', x.reason) FROM public.asaas_charge_operations x
                    WHERE x.store_charge_id = p.id AND x.kind = 'release'))
        ORDER BY p.updated_at DESC, p.id) FROM page p), '[]'::jsonb))
  INTO v_result;
  RETURN v_result;
END; $$;

-- ----------------------------------------------------------------------------
-- 5. Privilegios: somente nas cinco funcoes novas. Nenhum privilegio padrao e alterado.
-- ----------------------------------------------------------------------------
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT p.oid::regprocedure AS sig, p.proname FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
           AND p.proname IN ('_asaas_charge_stage', 'get_my_asaas_receivables_access', 'get_my_asaas_receivables',
                             'admin_get_asaas_baas_overview', 'admin_list_asaas_charges') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', r.sig);
    IF r.proname <> '_asaas_charge_stage' THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.sig); END IF;
  END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 6. CONFERENCIA FINAL, na mesma transacao: qualquer desvio desfaz tudo.
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_asaas_charge_stage',
        'get_my_asaas_receivables_access', 'get_my_asaas_receivables', 'admin_get_asaas_baas_overview', 'admin_list_asaas_charges')) <> 5 THEN
    RAISE EXCEPTION 'ASAAS_0107_FUNCTIONS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_asaas_charge_stage',
        'get_my_asaas_receivables_access', 'get_my_asaas_receivables', 'admin_get_asaas_baas_overview', 'admin_list_asaas_charges')
      AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR has_function_privilege('service_role', p.oid, 'EXECUTE')
           OR (p.proname = '_asaas_charge_stage') = has_function_privilege('authenticated', p.oid, 'EXECUTE')
           OR p.provolatile = 'v')) THEN
    RAISE EXCEPTION 'ASAAS_0107_PRIVILEGES_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled)
     OR EXISTS (SELECT 1 FROM public.store_asaas_accounts WHERE environment <> 'sandbox') THEN
    RAISE EXCEPTION 'ASAAS_0107_LOCKS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
