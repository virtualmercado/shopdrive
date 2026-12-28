-- ============================================================================
-- ASAAS FASE 6.4.4 - MIGRATION 0106 - CANCELAMENTOS, VENCIMENTOS, ESTORNOS E LIBERACAO DE RESERVAS
-- PROPOSTA. Nao aplicada. Aplicar somente pelo mecanismo oficial, em transacao unica, apos aprovacao por SHA-256.
-- (O numero 0105 pertence a correcao dos indicadores financeiros do painel Master, ja aplicada.)
--
-- O que muda:
--   A. Operacoes da cobranca: tabela nova asaas_charge_operations (historico imutavel) registra cada pedido de
--      cancelamento, cada pedido de estorno e cada liberacao administrativa: quem, quando, a situacao da cobranca
--      naquele instante e o resultado. No maximo uma operacao em aberto por cobranca.
--   B. Cancelamento: somente boleto vinculado e nao pago (aguardando pagamento ou vencido), pelo dono da loja com
--      autorizacao individual, depois de a situacao oficial ter sido lida ha no maximo dois minutos. A cobranca so
--      passa a cancelada pela situacao oficial (webhook ou consulta), nunca por vencimento, tempo esgotado ou falha
--      de comunicacao. Resultado inconclusivo mantem todas as travas e so permite consulta.
--   C. Estorno: somente boleto liquidado e ainda sem estorno. Solicitacao, processamento, conclusao e recusa sao
--      situacoes distintas da operacao; a cobranca so passa a estornada pela lista oficial completa (regra da 0100,
--      inalterada). O pedido e o estoque nao sao tocados.
--   D. Liberacao administrativa: somente o Master, somente reserva vencida nunca enviada, recusa definitiva do
--      provedor, cobranca cancelada com comprovacao oficial e cobranca integralmente estornada. Sob os mesmos
--      bloqueios da emissao e do checkout. A reserva nunca enviada passa a bloqueada, sem envio possivel.
--   E. Exclusividade (0103): o pedido so volta a aceitar outro meio de pagamento quando a cobranca esta encerrada E
--      liberada. Uma cobranca liberada que volte a ficar ativa ou seja paga prende o pedido de novo, guarda a
--      situacao financeira verdadeira e segue para revisao, sem aprovar o pedido.
-- Continua existindo no maximo uma cobranca Asaas por pedido. Cinco funcoes existentes sao reproduzidas do texto
-- aplicado com apenas as alteracoes marcadas "0106". Uma restricao (codigos de erro da cobranca) ganha um codigo.
-- Ordem unica de bloqueios, a mesma da 0103 e da 0104: [subconta] -> bloqueio por pedido -> linha do pedido ->
-- cobranca -> evento -> operacao.
-- Nenhum dado e alterado: nenhuma cobranca, pedido, evento, pagador ou autorizacao existente e modificado.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO: o estado homologado, exatamente. Qualquer divergencia aborta sem alterar nada.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF to_regclass('public.asaas_charge_operations') IS NOT NULL
     OR to_regprocedure('public._asaas_order_gateway_locked(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_ALREADY_APPLIED' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', 'afa0709d56b3ca5c7fe34532ef889e35'),
      ('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)', 'e3384d25028f507c81d4f9d26aa42a20'),
      ('public._asaas_order_binding_charge(uuid)', 'a08c5ecb27cccba78527bf12bbee0114'),
      ('public._sync_order_from_asaas_charge()', '7bba88a922c0bfb963903c372db0ca46'),
      ('public.get_my_asaas_order_charge(uuid)', 'ee0629c9f7212f42bec3b2f5b25e2a39')) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.proowner = v_owner
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
                        AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0));
  IF v_owner IS NULL OR v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_PRECONDITION_FAILED: %', coalesce(v_bad, 'store_charges') USING ERRCODE = '55000';
  END IF;
  -- A 0104 tem de estar aplicada, e as protecoes reutilizadas com o corpo homologado.
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a'),
      ('public._assert_asaas_admin_executor()', '673a7118ec2e51728ee4a22bc0ae7d31'),
      ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca'),
      ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8')) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND NOT p.prosecdef AND p.proowner = v_owner);
  IF v_bad IS NOT NULL
     OR to_regprocedure('public.resolve_asaas_financial_webhook_scope(uuid,text)') IS NULL
     OR to_regprocedure('public._asaas_merchant_charge_issue_enabled(uuid)') IS NULL
     OR to_regprocedure('public._asaas_financial_event_kind(text)') IS NULL
     OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)')
                      AND position('_asaas_merchant_charge_issue_enabled(p_store_id)' in p.prosrc) > 0 AND p.prosecdef AND p.proowner = v_owner) THEN
    RAISE EXCEPTION 'ASAAS_0106_DEPENDENCY_NOT_AS_EXPECTED: %', coalesce(v_bad, '0104') USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = 'public.store_charges'::regclass AND c.conname = 'store_charges_error_check'
                   AND position('PROVIDER_REJECTED' in pg_get_constraintdef(c.oid)) > 0 AND position('RELEASED_BEFORE_SEND' in pg_get_constraintdef(c.oid)) = 0)
     OR EXISTS (SELECT 1 FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgname IN ('zz_asaas_charge_operations_sync', 'zz_asaas_refund_event_tracking')) THEN
    RAISE EXCEPTION 'ASAAS_0106_STRUCTURE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders', 'public.store_charges', 'public.asaas_financial_webhook_events',
                                        'public.asaas_charge_send_authorizations', 'public.checkout_payment_attempts']) t(n)
             WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity)) THEN
    RAISE EXCEPTION 'ASAAS_0106_TABLE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. Estrutura
-- ----------------------------------------------------------------------------
-- Um codigo novo para a reserva nunca enviada que o Master liberou. Todas as linhas existentes satisfazem a regra.
ALTER TABLE public.store_charges
  DROP CONSTRAINT store_charges_error_check,
  ADD CONSTRAINT store_charges_error_check CHECK (last_error_code IS NULL OR last_error_code IN (
    'RESULT_UNKNOWN', 'IDENTITY_CONFLICT', 'MULTIPLE_MATCHES', 'NO_MATCH', 'PERSISTENCE_FAILED', 'PROVIDER_REJECTED', 'RELEASED_BEFORE_SEND'));

CREATE TABLE public.asaas_charge_operations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  environment text NOT NULL,
  store_asaas_account_id uuid NOT NULL,
  store_charge_id uuid NOT NULL REFERENCES public.store_charges(id) ON DELETE RESTRICT,
  order_id uuid NOT NULL,
  kind text NOT NULL,
  state text NOT NULL,
  actor_id uuid NOT NULL,
  actor_role text NOT NULL,
  attempt_token uuid NOT NULL DEFAULT gen_random_uuid(),
  value numeric,
  reason text,
  outcome_code text,
  payer_action_url text,
  charge_snapshot jsonb NOT NULL,
  send_started_at timestamptz,
  concluded_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT asaas_charge_operations_environment_check CHECK (environment = 'sandbox'),
  CONSTRAINT asaas_charge_operations_kind_state_check CHECK (
    (kind = 'cancel' AND state IN ('claimed', 'unknown', 'done', 'refused', 'not_applied'))
    OR (kind = 'refund' AND state IN ('claimed', 'unknown', 'requested', 'processing', 'done', 'refused', 'not_applied', 'denied'))
    OR (kind = 'release' AND state = 'done')),
  CONSTRAINT asaas_charge_operations_actor_check CHECK ((kind = 'release') = (actor_role = 'admin') AND actor_role IN ('admin', 'merchant')),
  CONSTRAINT asaas_charge_operations_reason_check CHECK (
    (kind <> 'release' AND reason IS NULL)
    OR (kind = 'release' AND reason = btrim(reason) AND char_length(reason) BETWEEN 10 AND 500 AND reason !~ '[[:cntrl:]]')),
  CONSTRAINT asaas_charge_operations_value_check CHECK (
    (kind <> 'refund' AND value IS NULL)
    OR (kind = 'refund' AND value BETWEEN 0.01 AND 99999999.99 AND value = round(value, 2))),
  CONSTRAINT asaas_charge_operations_outcome_check CHECK (outcome_code IS NULL OR outcome_code ~ '^[A-Z_]{3,60}$'),
  CONSTRAINT asaas_charge_operations_payer_url_check CHECK (
    payer_action_url IS NULL OR (kind = 'refund' AND payer_action_url ~ '^https://([a-z0-9-]+\.)*asaas\.com/[\x21-\x7e]{1,400}$')),
  CONSTRAINT asaas_charge_operations_send_check CHECK ((kind = 'release') = (send_started_at IS NULL)),
  CONSTRAINT asaas_charge_operations_concluded_check CHECK (
    (state IN ('done', 'refused', 'not_applied', 'denied')) = (concluded_at IS NOT NULL)),
  CONSTRAINT asaas_charge_operations_snapshot_check CHECK (jsonb_typeof(charge_snapshot) = 'object' AND pg_column_size(charge_snapshot) <= 2048)
);
COMMENT ON TABLE public.asaas_charge_operations IS 'Pedidos de cancelamento e de estorno e liberacoes administrativas de cobrancas Asaas. Historico: nunca apagado, situacoes finais imutaveis. Nao representa dinheiro: a situacao financeira esta em store_charges.';
COMMENT ON COLUMN public.asaas_charge_operations.state IS 'claimed (envio iniciado), unknown (resultado inconclusivo: so consulta), requested e processing (estorno), done, refused (provedor recusou ou cobranca paga), not_applied (a consulta oficial mostrou que nada aconteceu), denied (estorno negado).';
COMMENT ON COLUMN public.asaas_charge_operations.payer_action_url IS 'Estorno de boleto: endereco devolvido pelo provedor para o pagador informar os dados de devolucao.';
-- No maximo uma operacao em aberto por cobranca, e no maximo uma liberacao por cobranca.
CREATE UNIQUE INDEX idx_asaas_charge_operations_open ON public.asaas_charge_operations (store_charge_id)
  WHERE state IN ('claimed', 'unknown', 'requested', 'processing');
CREATE UNIQUE INDEX idx_asaas_charge_operations_release ON public.asaas_charge_operations (store_charge_id) WHERE kind = 'release';
CREATE INDEX idx_asaas_charge_operations_charge ON public.asaas_charge_operations (store_charge_id, created_at DESC);
CREATE INDEX idx_asaas_charge_operations_store ON public.asaas_charge_operations (store_id, environment, order_id);
ALTER TABLE public.asaas_charge_operations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.asaas_charge_operations FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.asaas_charge_operations TO service_role;

CREATE FUNCTION public._guard_asaas_charge_operation() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_final constant text[] := ARRAY['done', 'refused', 'not_applied', 'denied'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_OPERATION_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (SELECT 1 FROM public.store_charges c WHERE c.id = NEW.store_charge_id AND c.store_id = NEW.store_id
                     AND c.environment = NEW.environment AND c.store_asaas_account_id = NEW.store_asaas_account_id AND c.order_id = NEW.order_id) THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_OPERATION_SCOPE_BLOCKED' USING ERRCODE = '42501';
    END IF;
    IF NEW.state IS DISTINCT FROM (CASE WHEN NEW.kind = 'release' THEN 'done' ELSE 'claimed' END) OR NEW.payer_action_url IS NOT NULL THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_OPERATION_INVALID' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.state = ANY (v_final) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_OPERATION_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  IF ROW(NEW.id, NEW.store_id, NEW.environment, NEW.store_asaas_account_id, NEW.store_charge_id, NEW.order_id, NEW.kind, NEW.actor_id,
         NEW.actor_role, NEW.attempt_token, NEW.value, NEW.reason, NEW.charge_snapshot, NEW.send_started_at, NEW.created_at)
     IS DISTINCT FROM
     ROW(OLD.id, OLD.store_id, OLD.environment, OLD.store_asaas_account_id, OLD.store_charge_id, OLD.order_id, OLD.kind, OLD.actor_id,
         OLD.actor_role, OLD.attempt_token, OLD.value, OLD.reason, OLD.charge_snapshot, OLD.send_started_at, OLD.created_at)
     OR (OLD.payer_action_url IS NOT NULL AND NEW.payer_action_url IS DISTINCT FROM OLD.payer_action_url) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_OPERATION_IDENTITY_IMMUTABLE' USING ERRCODE = '22023';
  END IF;
  IF NEW.state <> OLD.state AND NOT (
       (OLD.state = 'claimed'    AND NEW.state IN ('unknown', 'done', 'refused', 'not_applied', 'requested', 'processing', 'denied'))
    OR (OLD.state = 'unknown'    AND NEW.state IN ('done', 'refused', 'not_applied', 'requested', 'processing', 'denied'))
    OR (OLD.state = 'requested'  AND NEW.state IN ('processing', 'done', 'denied'))
    OR (OLD.state = 'processing' AND NEW.state IN ('done', 'denied'))) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_OPERATION_INVALID_TRANSITION' USING ERRCODE = '22023';
  END IF;
  NEW.updated_at := clock_timestamp();
  NEW.concluded_at := CASE WHEN NEW.state = ANY (v_final) THEN clock_timestamp() END;
  RETURN NEW;
END; $$;
-- A mesma guarda de escrita das tabelas financeiras (0098): somente dentro das funcoes do dono, a partir do backend.
CREATE TRIGGER a00_asaas_financial_writer_row BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_charge_operations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER a00_asaas_financial_writer_stmt BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_charge_operations
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER trg_asaas_charge_operation_integrity BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_charge_operations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_charge_operation();
CREATE TRIGGER trg_asaas_charge_operations_no_truncate BEFORE TRUNCATE ON public.asaas_charge_operations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- ----------------------------------------------------------------------------
-- 2. Funcoes auxiliares (somente o dono executa; chamadas por funcoes e gatilhos que ja rodam como o dono).
-- ----------------------------------------------------------------------------
CREATE FUNCTION public._asaas_charge_released(p_charge_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT EXISTS (SELECT 1 FROM public.asaas_charge_operations o WHERE o.store_charge_id = p_charge_id AND o.kind = 'release');
$$;

-- Cobranca encerrada: recusa definitiva do provedor, reserva nunca enviada ja liberada, cancelada ou estornada.
-- Vencida, em envio, inconclusiva ou em revisao nunca e "encerrada".
CREATE FUNCTION public._asaas_charge_closed(p_reservation_state text, p_status text, p_last_error_code text) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT coalesce((p_reservation_state = 'blocked' AND p_last_error_code IN ('PROVIDER_REJECTED', 'RELEASED_BEFORE_SEND'))
               OR (p_reservation_state = 'linked' AND p_status IN ('cancelled', 'refunded')), false);
$$;

-- Exclusividade entre gateways (0103): o pedido continua preso a qualquer cobranca Asaas que nao esteja, ao mesmo
-- tempo, encerrada e liberada pelo Master. A liberacao deixa de valer sozinha se a cobranca voltar a ficar ativa.
CREATE FUNCTION public._asaas_order_gateway_locked(p_order_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT EXISTS (SELECT 1 FROM public.store_charges c WHERE c.order_id = p_order_id
    AND NOT (public._asaas_charge_closed(c.reservation_state, c.status, c.last_error_code) AND public._asaas_charge_released(c.id)));
$$;

-- Notificacoes do pagamento ainda sem conclusao: pendentes de qualquer tipo, e retidas que possam representar
-- pagamento, restauracao, estorno ou um tipo ainda nao suportado.
CREATE FUNCTION public._asaas_charge_has_pending_events(p_charge_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
  SELECT EXISTS (SELECT 1 FROM public.store_charges c JOIN public.asaas_financial_webhook_events e
                   ON e.store_asaas_account_id = c.store_asaas_account_id AND e.payment_id = c.asaas_payment_id
                 WHERE c.id = p_charge_id AND c.asaas_payment_id IS NOT NULL
                   AND (e.processing_status IN ('received', 'error')
                        OR (e.processing_status = 'held' AND coalesce(public._asaas_financial_event_kind(e.event_type), 'unsupported')
                              NOT IN ('informational', 'viewed', 'overdue', 'bank_slip_cancelled', 'deleted'))));
$$;

-- Parecer da liberacao administrativa. Elegiveis: NEVER_SENT, PROVIDER_REJECTED, OFFICIAL_CANCELLED, FULLY_REFUNDED.
-- Qualquer outro codigo e o motivo da recusa.
CREATE FUNCTION public._asaas_charge_release_verdict(p_charge_id uuid) RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE ch public.store_charges%ROWTYPE;
BEGIN
  SELECT * INTO ch FROM public.store_charges WHERE id = p_charge_id;
  IF NOT FOUND THEN RETURN 'NOT_FOUND'; END IF;
  -- A cobranca historica de homologacao nunca e alterada nem liberada.
  IF ch.store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid THEN RETURN 'HOMOLOGATION_PROTECTED'; END IF;
  IF ch.environment IS DISTINCT FROM 'sandbox' THEN RETURN 'ENVIRONMENT_BLOCKED'; END IF;
  IF public._asaas_charge_released(ch.id) THEN RETURN 'ALREADY_RELEASED'; END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_charge_operations o WHERE o.store_charge_id = ch.id
               AND o.state IN ('claimed', 'unknown', 'requested', 'processing')) THEN RETURN 'OPERATION_IN_PROGRESS'; END IF;
  IF public._asaas_charge_has_pending_events(ch.id) THEN RETURN 'PENDING_EVENTS'; END IF;
  IF ch.reservation_state = 'reserved' THEN
    IF ch.send_started_at IS NOT NULL OR ch.asaas_payment_id IS NOT NULL THEN RETURN 'SEND_INCONCLUSIVE'; END IF;
    RETURN CASE WHEN ch.lease_expires_at IS NOT NULL AND ch.lease_expires_at <= clock_timestamp() THEN 'NEVER_SENT' ELSE 'RESERVATION_LEASE_ACTIVE' END;
  ELSIF ch.reservation_state IN ('sending', 'unknown') THEN
    RETURN 'SEND_INCONCLUSIVE';
  ELSIF ch.reservation_state = 'blocked' THEN
    RETURN CASE WHEN ch.last_error_code = 'PROVIDER_REJECTED' AND ch.asaas_payment_id IS NULL THEN 'PROVIDER_REJECTED' ELSE 'UNDER_REVIEW' END;
  ELSIF ch.reservation_state = 'linked' THEN
    IF ch.status = 'cancelled' THEN
      -- Comprovacao oficial: a ultima situacao oficial aplicada e posterior a ultima notificacao de exclusao ou
      -- restauracao aplicada. Um cancelamento conhecido apenas por notificacao pede antes uma consulta oficial.
      RETURN CASE WHEN ch.provider_state_at IS NOT NULL
                       AND (ch.provider_removal_event_at IS NULL OR ch.provider_state_at > ch.provider_removal_event_at)
                  THEN 'OFFICIAL_CANCELLED' ELSE 'OFFICIAL_CHECK_REQUIRED' END;
    ELSIF ch.status = 'refunded' THEN
      RETURN CASE WHEN ch.refunded_value IS NOT NULL AND ch.refunded_value = ch.paid_value THEN 'FULLY_REFUNDED' ELSE 'OFFICIAL_CHECK_REQUIRED' END;
    ELSIF ch.status IN ('confirmed', 'settled') THEN
      RETURN 'CHARGE_PAID';
    END IF;
    RETURN 'CHARGE_ACTIVE';
  END IF;
  RETURN 'UNDER_REVIEW';
END; $$;

-- ----------------------------------------------------------------------------
-- 3. Funcoes existentes: texto aplicado (0103/0104) + somente as linhas marcadas "0106".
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
 -- 0106: uma cobranca encerrada e liberada pelo Master deixa de impedir; qualquer outra continua impedindo.
 IF a.state='ready' AND public._asaas_order_gateway_locked(p_order_id) THEN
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
  -- 0106: uma cobranca encerrada e liberada pelo Master deixa de impedir; qualquer outra continua impedindo.
  IF public._asaas_order_gateway_locked(p_order_id) THEN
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
    -- 0106: a reserva nunca enviada e liberada pelo Master tambem deixa de prender.
    AND NOT ((c.reservation_state = 'blocked' AND c.last_error_code IN ('PROVIDER_REJECTED', 'RELEASED_BEFORE_SEND'))
             OR (c.reservation_state = 'linked' AND c.status IN ('cancelled', 'refunded', 'failed'))));
$$;

CREATE OR REPLACE FUNCTION public._sync_order_from_asaas_charge() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE o public.orders%ROWTYPE; c public.store_asaas_customers%ROWTYPE; v_code text; v_found boolean;
  v_bad_status constant text[] := ARRAY['cancelled','canceled','cancelado','expired','expirado','refused','rejected','recusado','invalid','invalidated','invalido'];
  v_bad_pay constant text[] := ARRAY['cancelled','canceled','expired','refused','rejected','refunded','chargeback','invalid'];
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
  -- 0106: cobranca liberada pelo Master que volta a ficar ativa ou e paga depois. A situacao financeira verdadeira
  -- fica na cobranca; o pedido nao e tocado (pode ja ter sido pago por outro meio) e o caso segue para revisao.
  IF NEW.status NOT IN ('cancelled', 'refunded') AND public._asaas_charge_released(NEW.id) THEN
    NEW.order_sync_status := 'review';
    NEW.order_sync_code := CASE WHEN NEW.status IN ('confirmed', 'settled') THEN 'PAID_AFTER_RELEASE' ELSE 'REACTIVATED_AFTER_RELEASE' END;
    NEW.order_synced_at := clock_timestamp();
    RETURN NEW;
  END IF;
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
  op public.asaas_charge_operations%ROWTYPE; v_op boolean := false; v_open boolean := false; v_released boolean := false; -- 0106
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
  IF v_has_charge THEN
    -- 0106: ultima operacao de cancelamento ou estorno e a liberacao administrativa desta cobranca.
    SELECT * INTO op FROM public.asaas_charge_operations WHERE store_charge_id = ch.id AND kind IN ('cancel', 'refund') ORDER BY created_at DESC, id DESC LIMIT 1;
    v_op := FOUND;
    v_open := v_op AND op.state IN ('claimed', 'unknown', 'requested', 'processing');
    v_released := public._asaas_charge_released(ch.id);
  END IF;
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
                    WHEN ch.reservation_state = 'blocked' AND ch.last_error_code = 'RELEASED_BEFORE_SEND' THEN 'not_issued' -- 0106
                    WHEN ch.reservation_state = 'blocked' THEN 'review_required'
                    ELSE ch.status END,
      'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date,
      'identificationField', ch.identification_field, 'bankSlipUrl', ch.bank_slip_url, 'invoiceUrl', ch.invoice_url,
      'confirmedAt', ch.confirmed_at, 'settledAt', ch.settled_at,
      'orderSync', ch.order_sync_status,
      -- 0106: ciclo de vida. Nenhum identificador do provedor; o link do estorno e o que o proprio Asaas devolve para o pagador.
      'cancelledAt', ch.cancelled_at, 'refundedAt', ch.refunded_at, 'released', v_released,
      'canCancel', ch.reservation_state = 'linked' AND ch.status IN ('pending', 'viewed', 'overdue') AND NOT v_open AND NOT v_released,
      'canRefund', ch.reservation_state = 'linked' AND ch.status = 'settled' AND ch.refunded_value IS NULL AND NOT v_open,
      'operation', CASE WHEN v_op THEN jsonb_build_object('kind', op.kind, 'state', op.state, 'at', op.created_at,
        'payerUrl', CASE WHEN op.state IN ('requested', 'processing') THEN op.payer_action_url END) END) END);
END; $$;

-- ----------------------------------------------------------------------------
-- 4. Acompanhamento automatico das operacoes pela situacao oficial da cobranca e pelas notificacoes de estorno.
-- ----------------------------------------------------------------------------
-- Depois de a cobranca mudar de situacao (webhook ou consulta oficial): cancelamento concluido quando a cobranca
-- esta cancelada; cancelamento recusado quando a cobranca foi paga; estorno concluido quando a cobranca esta
-- estornada. Nunca o contrario: uma operacao jamais muda a situacao financeira.
CREATE FUNCTION public._sync_asaas_charge_operations() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NULL; END IF;
  IF NEW.status = 'cancelled' THEN
    UPDATE public.asaas_charge_operations SET state = 'done', outcome_code = 'OFFICIAL_CANCELLED'
      WHERE store_charge_id = NEW.id AND kind = 'cancel' AND state IN ('claimed', 'unknown');
  ELSIF NEW.status IN ('confirmed', 'settled') AND OLD.status NOT IN ('confirmed', 'settled') THEN
    UPDATE public.asaas_charge_operations SET state = 'refused', outcome_code = 'CHARGE_PAID'
      WHERE store_charge_id = NEW.id AND kind = 'cancel' AND state IN ('claimed', 'unknown');
  ELSIF NEW.status = 'refunded' THEN
    UPDATE public.asaas_charge_operations SET state = 'done', outcome_code = 'OFFICIAL_REFUNDED'
      WHERE store_charge_id = NEW.id AND kind = 'refund' AND state IN ('claimed', 'unknown', 'requested', 'processing');
  END IF;
  RETURN NULL;
END; $$;
CREATE TRIGGER zz_asaas_charge_operations_sync AFTER UPDATE OF status ON public.store_charges
  FOR EACH ROW EXECUTE FUNCTION public._sync_asaas_charge_operations();

-- Notificacoes autenticas de estorno em processamento e de estorno negado, depois de concluidas pelo processamento
-- existente (sem efeito financeiro): apenas avancam o acompanhamento do pedido de estorno em aberto.
CREATE FUNCTION public._track_asaas_refund_events() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
BEGIN
  IF NEW.processing_status = 'processed' AND OLD.processing_status IS DISTINCT FROM 'processed' AND NEW.charge_id IS NOT NULL THEN
    IF NEW.event_type = 'PAYMENT_REFUND_IN_PROGRESS' THEN
      UPDATE public.asaas_charge_operations SET state = 'processing', outcome_code = 'REFUND_IN_PROGRESS'
        WHERE store_charge_id = NEW.charge_id AND kind = 'refund' AND state IN ('claimed', 'unknown', 'requested') AND created_at <= NEW.received_at;
    ELSIF NEW.event_type = 'PAYMENT_REFUND_DENIED' THEN
      UPDATE public.asaas_charge_operations SET state = 'denied', outcome_code = 'REFUND_DENIED'
        WHERE store_charge_id = NEW.charge_id AND kind = 'refund' AND state IN ('claimed', 'unknown', 'requested', 'processing') AND created_at <= NEW.received_at;
    END IF;
  END IF;
  RETURN NULL;
END; $$;
CREATE TRIGGER zz_asaas_refund_event_tracking AFTER UPDATE OF processing_status ON public.asaas_financial_webhook_events
  FOR EACH ROW EXECUTE FUNCTION public._track_asaas_refund_events();

-- ----------------------------------------------------------------------------
-- 5. Funcoes novas, somente backend (assertiva de executor antes de qualquer leitura, bloqueio ou gravacao).
-- ----------------------------------------------------------------------------
-- 5.1 Inicio de um cancelamento ou de um pedido de estorno pelo dono da loja. Reconfere, sob os bloqueios do pedido
-- e da cobranca, imediatamente antes do envio: loja, pedido, subconta, vinculo, situacao da cobranca, ausencia de
-- outra operacao e de notificacoes pendentes, e que a situacao oficial foi lida ha no maximo dois minutos.
CREATE FUNCTION public.begin_asaas_charge_operation(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_order_id uuid, p_kind text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE ch public.store_charges%ROWTYPE; op public.asaas_charge_operations%ROWTYPE; v_now timestamptz;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_actor IS NULL OR p_actor IS DISTINCT FROM p_store_id OR public.has_role(p_actor, 'admin')
     OR p_store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid
     OR NOT public._asaas_merchant_charge_issue_enabled(p_store_id) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_order_id IS NULL OR p_kind IS NULL OR p_kind NOT IN ('cancel', 'refund') THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_order_id::text, 0));
  PERFORM 1 FROM public.orders WHERE id = p_order_id AND store_owner_id = p_store_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  SELECT * INTO ch FROM public.store_charges
    WHERE store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id AND order_id = p_order_id
    FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'no_charge'); END IF;
  SELECT * INTO op FROM public.asaas_charge_operations
    WHERE store_charge_id = ch.id AND state IN ('claimed', 'unknown', 'requested', 'processing') FOR UPDATE;
  IF FOUND THEN
    RETURN jsonb_build_object('state', 'operation_in_progress', 'operationId', op.id, 'kind', op.kind, 'operationState', op.state,
                              'paymentId', ch.asaas_payment_id);
  END IF;
  IF ch.reservation_state IS DISTINCT FROM 'linked' OR ch.asaas_payment_id IS NULL OR ch.billing_type IS DISTINCT FROM 'BOLETO' THEN
    RETURN jsonb_build_object('state', 'charge_not_linked');
  END IF;
  IF public._asaas_charge_released(ch.id) THEN RETURN jsonb_build_object('state', 'charge_released'); END IF;
  IF p_kind = 'cancel' THEN
    -- Uma cobranca paga nunca e cancelada; cancelada ou estornada nao tem o que cancelar.
    IF ch.status IN ('confirmed', 'settled', 'refunded') THEN RETURN jsonb_build_object('state', 'charge_paid'); END IF;
    IF ch.status NOT IN ('pending', 'viewed', 'overdue') THEN RETURN jsonb_build_object('state', 'not_cancellable'); END IF;
  ELSE
    -- Estorno integral de boleto liquidado. A liquidacao nunca e presumida: confirmado nao basta.
    IF ch.status IS DISTINCT FROM 'settled' OR ch.paid_value IS NULL OR ch.refunded_value IS NOT NULL THEN
      RETURN jsonb_build_object('state', 'not_refundable');
    END IF;
  END IF;
  IF public._asaas_charge_has_pending_events(ch.id) THEN
    RETURN jsonb_build_object('state', 'pending_events', 'paymentId', ch.asaas_payment_id);
  END IF;
  v_now := clock_timestamp();
  IF ch.provider_state_at IS NULL OR ch.provider_state_at < v_now - interval '2 minutes' THEN
    RETURN jsonb_build_object('state', 'official_check_required', 'paymentId', ch.asaas_payment_id);
  END IF;
  INSERT INTO public.asaas_charge_operations(store_id, environment, store_asaas_account_id, store_charge_id, order_id, kind, state,
      actor_id, actor_role, value, charge_snapshot, send_started_at)
    VALUES(ch.store_id, ch.environment, ch.store_asaas_account_id, ch.id, ch.order_id, p_kind, 'claimed', p_actor, 'merchant',
      CASE WHEN p_kind = 'refund' THEN ch.paid_value END,
      jsonb_build_object('reservationState', ch.reservation_state, 'status', ch.status, 'providerStatus', ch.provider_status,
                         'revision', ch.provider_state_revision, 'officialStateAt', ch.provider_state_at),
      v_now)
    RETURNING * INTO op;
  RETURN jsonb_build_object('state', 'claimed', 'operationId', op.id, 'attemptToken', op.attempt_token, 'kind', op.kind,
                            'paymentId', ch.asaas_payment_id, 'value', to_char(op.value, 'FM99999990.00'));
END; $$;

-- 5.2 Resultado imediato do envio. Inconclusivo nunca devolve a operacao a um estado que permita novo envio.
-- Recusa: somente a resposta de validacao (HTTP 400). Aceite: no estorno, registra a solicitacao e o endereco
-- devolvido para o pagador; no cancelamento, nada muda aqui, porque so a situacao oficial da cobranca conclui.
CREATE FUNCTION public.record_asaas_charge_operation_result(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_operation_id uuid, p_attempt_token uuid, p_result text, p_http_status integer, p_payer_action_url text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE op public.asaas_charge_operations%ROWTYPE; v_url text;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_actor IS NULL OR p_actor IS DISTINCT FROM p_store_id OR public.has_role(p_actor, 'admin')
     OR NOT public._asaas_merchant_charge_issue_enabled(p_store_id) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  SELECT * INTO op FROM public.asaas_charge_operations
    WHERE id = p_operation_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
      AND attempt_token = p_attempt_token AND kind IN ('cancel', 'refund')
    FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  IF op.state IN ('done', 'refused', 'not_applied', 'denied') THEN
    RETURN jsonb_build_object('state', op.state, 'final', true);
  END IF;
  IF p_result = 'unknown' THEN
    IF op.state = 'claimed' THEN
      UPDATE public.asaas_charge_operations SET state = 'unknown', outcome_code = 'RESULT_UNKNOWN' WHERE id = op.id;
    END IF;
    RETURN jsonb_build_object('state', 'verification_required');
  ELSIF p_result = 'refused' THEN
    IF op.state <> 'claimed' OR p_http_status IS DISTINCT FROM 400 THEN RETURN jsonb_build_object('state', 'not_applicable'); END IF;
    UPDATE public.asaas_charge_operations SET state = 'refused', outcome_code = 'PROVIDER_REFUSED' WHERE id = op.id;
    RETURN jsonb_build_object('state', 'refused');
  ELSIF p_result = 'accepted' THEN
    IF op.kind = 'cancel' THEN
      IF op.state = 'claimed' THEN
        UPDATE public.asaas_charge_operations SET outcome_code = 'PROVIDER_ACCEPTED' WHERE id = op.id;
      END IF;
      RETURN jsonb_build_object('state', 'awaiting_official_state');
    END IF;
    IF op.state NOT IN ('claimed', 'unknown') THEN RETURN jsonb_build_object('state', op.state); END IF;
    v_url := CASE WHEN p_payer_action_url ~ '^https://([a-z0-9-]+\.)*asaas\.com/[\x21-\x7e]{1,400}$' THEN p_payer_action_url END;
    UPDATE public.asaas_charge_operations SET state = 'requested', outcome_code = 'REFUND_REQUESTED', payer_action_url = v_url WHERE id = op.id;
    RETURN jsonb_build_object('state', 'requested');
  END IF;
  RETURN jsonb_build_object('state', 'invalid_input');
END; $$;

-- 5.3 Conclusao de uma operacao em aberto pela situacao oficial. A cobranca decide (ja atualizada pelo webhook ou
-- pela consulta oficial); p_official traz apenas o acompanhamento do estorno lido na mesma consulta (situacao do
-- pagamento e resumo da lista oficial de estornos) e nunca altera dinheiro. "Nada aconteceu" exige uma situacao
-- oficial lida pelo menos um minuto depois do envio.
CREATE FUNCTION public.settle_asaas_charge_operation(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_operation_id uuid, p_official jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE ch public.store_charges%ROWTYPE; op public.asaas_charge_operations%ROWTYPE; v_order uuid; v_late boolean;
  v_status text; v_refs jsonb; v_complete boolean := false; v_count integer; v_open integer; v_new text; v_code text;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_actor IS NULL OR p_actor IS DISTINCT FROM p_store_id OR public.has_role(p_actor, 'admin')
     OR NOT public._asaas_merchant_charge_issue_enabled(p_store_id) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  -- Leitura sem bloqueio apenas para conhecer o pedido (identidade imutavel da operacao).
  SELECT order_id INTO v_order FROM public.asaas_charge_operations
    WHERE id = p_operation_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id
      AND kind IN ('cancel', 'refund');
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_order::text, 0));
  PERFORM 1 FROM public.orders WHERE id = v_order FOR UPDATE;
  SELECT * INTO op FROM public.asaas_charge_operations WHERE id = p_operation_id;
  SELECT * INTO ch FROM public.store_charges WHERE id = op.store_charge_id FOR UPDATE;
  SELECT * INTO op FROM public.asaas_charge_operations WHERE id = p_operation_id FOR UPDATE;
  IF op.state IN ('done', 'refused', 'not_applied', 'denied') THEN
    RETURN jsonb_build_object('state', op.state, 'kind', op.kind, 'outcome', op.outcome_code, 'final', true);
  END IF;
  v_late := ch.provider_state_at IS NOT NULL AND ch.provider_state_at >= op.send_started_at + interval '1 minute';
  IF op.kind = 'cancel' THEN
    IF ch.status = 'cancelled' THEN v_new := 'done'; v_code := 'OFFICIAL_CANCELLED';
    ELSIF ch.status IN ('confirmed', 'settled', 'refunded') THEN v_new := 'refused'; v_code := 'CHARGE_PAID';
    ELSIF v_late AND ch.status IN ('pending', 'viewed', 'overdue') THEN v_new := 'not_applied'; v_code := 'OFFICIAL_NOT_CANCELLED';
    END IF;
  ELSE
    IF ch.status = 'refunded' THEN v_new := 'done'; v_code := 'OFFICIAL_REFUNDED';
    ELSIF p_official IS NOT NULL AND jsonb_typeof(p_official) = 'object' AND pg_column_size(p_official) <= 2048
          AND p_official->>'status' ~ '^[A-Z_]{1,60}$' THEN
      v_status := p_official->>'status';
      v_refs := p_official->'refunds';
      IF jsonb_typeof(v_refs) = 'object' AND v_refs->>'complete' = 'true' AND v_refs->>'count' ~ '^[0-9]{1,6}$'
         AND v_refs->>'openCount' ~ '^[0-9]{1,6}$' THEN
        v_complete := true; v_count := (v_refs->>'count')::integer; v_open := (v_refs->>'openCount')::integer;
      END IF;
      IF v_status = 'REFUND_IN_PROGRESS' AND op.state <> 'processing' THEN v_new := 'processing'; v_code := 'REFUND_IN_PROGRESS';
      ELSIF v_status = 'REFUND_REQUESTED' AND op.state IN ('claimed', 'unknown') THEN v_new := 'requested'; v_code := 'REFUND_REQUESTED';
      ELSIF v_status IN ('RECEIVED', 'CONFIRMED') AND v_complete AND v_late THEN
        -- O pagamento voltou a situacao de recebido e a lista oficial completa nao tem estorno em andamento.
        IF op.state IN ('requested', 'processing') AND v_open = 0 THEN v_new := 'denied'; v_code := 'REFUND_DENIED';
        ELSIF op.state IN ('claimed', 'unknown') AND v_count = 0 THEN v_new := 'not_applied'; v_code := 'OFFICIAL_NO_REFUND';
        END IF;
      END IF;
    END IF;
  END IF;
  IF v_new IS NULL THEN
    RETURN jsonb_build_object('state', op.state, 'kind', op.kind, 'final', false);
  END IF;
  UPDATE public.asaas_charge_operations SET state = v_new, outcome_code = v_code WHERE id = op.id;
  RETURN jsonb_build_object('state', v_new, 'kind', op.kind, 'outcome', v_code, 'final', v_new IN ('done', 'refused', 'not_applied', 'denied'));
END; $$;

-- 5.4 Liberacao administrativa. A identidade do Master e conferida pelo backend na sessao e reconferida aqui. Atomica:
-- sob o bloqueio do pedido (o mesmo da emissao e do checkout), com a linha do pedido e a da cobranca bloqueadas, o
-- parecer e recalculado e a liberacao registrada. A reserva nunca enviada passa a bloqueada na mesma transacao e as
-- suas autorizacoes ainda nao usadas sao desligadas: depois disso nenhum envio e possivel.
CREATE FUNCTION public.admin_release_asaas_order_charge(p_actor uuid, p_charge_id uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE ch public.store_charges%ROWTYPE; v_order uuid; v_account uuid; v_verdict text; v_reason text; v_id uuid;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_actor IS NULL OR NOT public.has_role(p_actor, 'admin') THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  v_reason := btrim(coalesce(p_reason, ''));
  IF p_charge_id IS NULL OR char_length(v_reason) NOT BETWEEN 10 AND 500 OR v_reason ~ '[[:cntrl:]]' THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  -- Leitura sem bloqueio apenas para conhecer a subconta e o pedido (identidade imutavel da cobranca).
  SELECT store_asaas_account_id, order_id INTO v_account, v_order FROM public.store_charges WHERE id = p_charge_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  PERFORM 1 FROM public.store_asaas_accounts WHERE id = v_account FOR UPDATE;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_order::text, 0));
  PERFORM 1 FROM public.orders WHERE id = v_order FOR UPDATE;
  SELECT * INTO ch FROM public.store_charges WHERE id = p_charge_id FOR UPDATE;
  v_verdict := public._asaas_charge_release_verdict(ch.id);
  IF v_verdict NOT IN ('NEVER_SENT', 'PROVIDER_REJECTED', 'OFFICIAL_CANCELLED', 'FULLY_REFUNDED') THEN
    RETURN jsonb_build_object('state', CASE WHEN v_verdict = 'ALREADY_RELEASED' THEN 'already_released' ELSE 'not_eligible' END, 'code', v_verdict);
  END IF;
  IF v_verdict = 'NEVER_SENT' THEN
    UPDATE public.asaas_charge_send_authorizations SET enabled = false
      WHERE store_charge_id = ch.id AND enabled AND consumed_at IS NULL;
    UPDATE public.store_charges SET reservation_state = 'blocked', last_error_code = 'RELEASED_BEFORE_SEND'
      WHERE id = ch.id AND reservation_state = 'reserved' AND send_started_at IS NULL AND asaas_payment_id IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION 'ASAAS_CHARGE_RELEASE_STATE_CHANGED' USING ERRCODE = '40001'; END IF;
  END IF;
  INSERT INTO public.asaas_charge_operations(store_id, environment, store_asaas_account_id, store_charge_id, order_id, kind, state,
      actor_id, actor_role, reason, outcome_code, charge_snapshot, concluded_at)
    VALUES(ch.store_id, ch.environment, ch.store_asaas_account_id, ch.id, ch.order_id, 'release', 'done', p_actor, 'admin', v_reason, v_verdict,
      jsonb_build_object('reservationState', ch.reservation_state, 'status', ch.status, 'lastErrorCode', ch.last_error_code,
                         'providerStatus', ch.provider_status, 'revision', ch.provider_state_revision, 'officialStateAt', ch.provider_state_at,
                         'paidValue', ch.paid_value, 'refundedValue', ch.refunded_value),
      clock_timestamp())
    RETURNING id INTO v_id;
  RETURN jsonb_build_object('state', 'released', 'code', v_verdict, 'operationId', v_id, 'chargeId', ch.id, 'orderId', ch.order_id, 'storeId', ch.store_id);
END; $$;

-- 5.5 Leitura do Master (somente leitura): cobrancas Sandbox das lojas comerciais com o parecer da liberacao, a
-- operacao em aberto e a liberacao registrada. Sem identificadores do provedor nem credenciais.
CREATE FUNCTION public.admin_list_asaas_charge_lifecycle()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('chargeId', c.id, 'storeId', c.store_id, 'orderId', c.order_id,
      'reservationState', c.reservation_state, 'status', c.status, 'lastErrorCode', c.last_error_code,
      'value', to_char(c.original_value, 'FM99999990.00'), 'dueDate', c.original_due_date, 'updatedAt', c.updated_at,
      'syncStatus', c.order_sync_status, 'syncCode', c.order_sync_code,
      'releaseVerdict', public._asaas_charge_release_verdict(c.id),
      'openOperation', (SELECT jsonb_build_object('kind', o.kind, 'state', o.state, 'at', o.created_at) FROM public.asaas_charge_operations o
                        WHERE o.store_charge_id = c.id AND o.state IN ('claimed', 'unknown', 'requested', 'processing')),
      'release', (SELECT jsonb_build_object('at', o.created_at, 'by', o.actor_id, 'code', o.outcome_code, 'reason', o.reason)
                  FROM public.asaas_charge_operations o WHERE o.store_charge_id = c.id AND o.kind = 'release')) ORDER BY c.updated_at DESC)
    FROM (SELECT * FROM public.store_charges WHERE environment = 'sandbox' ORDER BY updated_at DESC LIMIT 200) c), '[]'::jsonb);
END; $$;

-- ----------------------------------------------------------------------------
-- 6. Privilegios: somente revogacoes e concessoes pontuais nas funcoes novas. Nenhum privilegio padrao e alterado.
-- ----------------------------------------------------------------------------
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT p.oid::regprocedure AS sig, p.proname FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
           AND p.proname IN ('_guard_asaas_charge_operation', '_asaas_charge_released', '_asaas_charge_closed', '_asaas_order_gateway_locked',
             '_asaas_charge_has_pending_events', '_asaas_charge_release_verdict', '_sync_asaas_charge_operations', '_track_asaas_refund_events',
             'begin_asaas_charge_operation', 'record_asaas_charge_operation_result', 'settle_asaas_charge_operation',
             'admin_release_asaas_order_charge', 'admin_list_asaas_charge_lifecycle') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', r.sig);
    IF r.proname IN ('begin_asaas_charge_operation', 'record_asaas_charge_operation_result', 'settle_asaas_charge_operation',
                     'admin_release_asaas_order_charge') THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.sig);
    END IF;
    IF r.proname = 'admin_list_asaas_charge_lifecycle' THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.sig); END IF;
  END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 7. CONFERENCIA FINAL, na mesma transacao: qualquer desvio desfaz tudo.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
  v_new constant text[] := ARRAY['_guard_asaas_charge_operation', '_asaas_charge_released', '_asaas_charge_closed', '_asaas_order_gateway_locked',
    '_asaas_charge_has_pending_events', '_asaas_charge_release_verdict', '_sync_asaas_charge_operations', '_track_asaas_refund_events',
    'begin_asaas_charge_operation', 'record_asaas_charge_operation_result', 'settle_asaas_charge_operation',
    'admin_release_asaas_order_charge', 'admin_list_asaas_charge_lifecycle'];
  v_backend constant text[] := ARRAY['begin_asaas_charge_operation', 'record_asaas_charge_operation_result', 'settle_asaas_charge_operation',
    'admin_release_asaas_order_charge'];
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  -- Funcoes substituidas: exatamente o texto desta migration, mesmo dono, sem execucao por visitantes.
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', '738ef2f0491c457415e110f354193631'),
      ('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)', '35461077fbf274b48a3858e8d27a39fb'),
      ('public._asaas_order_binding_charge(uuid)', '4af6f194a4d4f7a0a2c73a0cc1a5a8c5'),
      ('public._sync_order_from_asaas_charge()', '484187a6b35ca0bb0c686a39110896c8'),
      ('public.get_my_asaas_order_charge(uuid)', '339f13e60b28cb81358e2cd6ec0bce1e')) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.proowner = v_owner
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
                        AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0));
  IF v_bad IS NOT NULL THEN RAISE EXCEPTION 'ASAAS_0106_REPLACED_FUNCTION_NOT_AS_EXPECTED: %', v_bad USING ERRCODE = '55000'; END IF;
  -- As duas reivindicacoes dos gateways existentes continuam somente backend.
  IF has_function_privilege('authenticated', 'public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.get_my_asaas_order_charge(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ASAAS_0106_EXISTING_PRIVILEGES_CHANGED' USING ERRCODE = '55000';
  END IF;
  -- Funcoes novas: dono, executor como primeira instrucao nas de backend, e nenhuma execucao por visitantes ou lojistas.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
    AND p.proname = ANY (v_new)
    AND (p.proowner <> v_owner OR has_function_privilege('anon', p.oid, 'EXECUTE')
         OR EXISTS (SELECT 1 FROM aclexplode(p.proacl) x WHERE x.grantee = 0)
         OR (has_function_privilege('authenticated', p.oid, 'EXECUTE') AND p.proname <> 'admin_list_asaas_charge_lifecycle')
         OR (has_function_privilege('service_role', p.oid, 'EXECUTE') <> (p.proname = ANY (v_backend)))
         OR (p.proname = ANY (v_backend) AND (NOT p.prosecdef OR split_part(p.prosrc, 'BEGIN', 2) !~ '^\s+PERFORM public\._assert_asaas_financial_executor\(\);')));
  IF v_bad IS NOT NULL OR (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = ANY (v_new)) <> 13 THEN
    RAISE EXCEPTION 'ASAAS_0106_NEW_FUNCTION_NOT_SAFE: %', coalesce(v_bad, 'count') USING ERRCODE = '55000';
  END IF;
  -- Somente Sandbox, loja de homologacao protegida, pago nunca cancelado nem liberado.
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = 'public._asaas_charge_release_verdict(uuid)'::regprocedure
                   AND position('HOMOLOGATION_PROTECTED' in p.prosrc) > 0 AND position('CHARGE_PAID' in p.prosrc) > 0
                   AND position('SEND_INCONCLUSIVE' in p.prosrc) > 0 AND position('PENDING_EVENTS' in p.prosrc) > 0)
     OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = 'public.begin_asaas_charge_operation(uuid,uuid,text,uuid,uuid,text)'::regprocedure
                      AND position('charge_paid' in p.prosrc) > 0 AND position('official_check_required' in p.prosrc) > 0
                      AND position('323c7e89-7d28-492f-b3bc-be9f7f014bf0' in p.prosrc) > 0 AND position('_lock_asaas_customer_scope(' in p.prosrc) > 0)
     OR EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = ANY (v_new) AND position('production' in lower(p.prosrc)) > 0) THEN
    RAISE EXCEPTION 'ASAAS_0106_RULES_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
  -- Tabela nova: protegida, sem politica, sem escrita direta; gatilhos presentes e habilitados.
  IF NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = 'public.asaas_charge_operations'::regclass AND c.relrowsecurity AND c.relowner = v_owner)
     OR EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = 'public.asaas_charge_operations'::regclass)
     OR has_table_privilege('anon', 'public.asaas_charge_operations', 'SELECT')
     OR has_table_privilege('authenticated', 'public.asaas_charge_operations', 'SELECT')
     OR has_table_privilege('service_role', 'public.asaas_charge_operations', 'INSERT')
     OR has_table_privilege('service_role', 'public.asaas_charge_operations', 'UPDATE')
     OR has_table_privilege('service_role', 'public.asaas_charge_operations', 'DELETE')
     OR has_table_privilege('service_role', 'public.asaas_charge_operations', 'TRUNCATE')
     OR NOT has_table_privilege('service_role', 'public.asaas_charge_operations', 'SELECT') THEN
    RAISE EXCEPTION 'ASAAS_0106_TABLE_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
  IF (SELECT count(*) FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgenabled = 'O' AND (
        (t.tgrelid = 'public.asaas_charge_operations'::regclass AND t.tgname IN ('a00_asaas_financial_writer_row', 'a00_asaas_financial_writer_stmt',
            'trg_asaas_charge_operation_integrity', 'trg_asaas_charge_operations_no_truncate'))
        OR (t.tgrelid = 'public.store_charges'::regclass AND t.tgname IN ('zz_asaas_charge_operations_sync', 'zz_asaas_charge_order_sync'))
        OR (t.tgrelid = 'public.asaas_financial_webhook_events'::regclass AND t.tgname = 'zz_asaas_refund_event_tracking'))) <> 7
     OR EXISTS (SELECT 1 FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgrelid = 'public.store_charges'::regclass
                  AND t.tgtype & 2 = 2 AND t.tgname > 'zz_asaas_charge_order_sync') THEN
    RAISE EXCEPTION 'ASAAS_0106_TRIGGERS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = 'public.store_charges'::regclass AND c.conname = 'store_charges_error_check'
                   AND c.convalidated AND position('RELEASED_BEFORE_SEND' in pg_get_constraintdef(c.oid)) > 0) THEN
    RAISE EXCEPTION 'ASAAS_0106_CONSTRAINT_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  -- Nenhuma operacao, nenhuma liberacao e nenhuma cobranca marcada saem desta migration.
  IF EXISTS (SELECT 1 FROM public.asaas_charge_operations)
     OR EXISTS (SELECT 1 FROM public.store_charges WHERE last_error_code = 'RELEASED_BEFORE_SEND')
     OR EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled) THEN
    RAISE EXCEPTION 'ASAAS_0106_DATA_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
