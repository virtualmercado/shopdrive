-- ============================================================================
-- MIGRATION 0100 (PROPOSTA - NAO APLICADA): ASAAS BAAS - FASE 6.2 - WEBHOOKS FINANCEIROS
-- Persistencia duravel, idempotencia, processamento e reconciliacao de eventos de cobranca (PAYMENT_*).
-- Reutiliza os Controles A e B da migration 0098 (guarda de escrita e assertiva de executor) e o padrao C1.
-- Nenhum papel administrado pela plataforma e citado. Nenhum papel, vinculo, atributo, dono ou privilegio
-- padrao e alterado. Nenhuma funcao, gatilho ou tabela das migrations anteriores e recriada ou alterada,
-- exceto quatro colunas novas e anulaveis em store_charges (tabela vazia). Nenhuma linha de dados e criada.
-- Nao altera pedidos, payment_status, estoque, checkout nem os Webhooks cadastrais (asaas_webhook_events).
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
     OR to_regprocedure('public._guard_asaas_core_writer()') IS NULL
     OR to_regprocedure('public._assert_asaas_backend_executor()') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_PREVIOUS_PHASES_MISSING' USING ERRCODE = '55000';
  END IF;
  IF to_regclass('public.asaas_financial_webhook_events') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.store_charges'::regclass AND NOT attisdropped
                  AND attname IN ('refunded_value', 'refunded_at', 'bank_slip_cancelled_at', 'provider_removal_event_at'))
     OR EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN (
                  '_guard_store_charge_financial_projection', '_guard_asaas_financial_event', '_asaas_financial_event_kind',
                  '_asaas_charge_transition_allowed', '_asaas_money', '_asaas_date', '_asaas_charge_payload_verdict',
                  '_finish_asaas_financial_event', '_apply_asaas_financial_event', '_process_asaas_financial_event',
                  'record_asaas_financial_webhook_event', 'process_asaas_financial_webhook_event',
                  'recover_asaas_financial_webhook_events', 'apply_asaas_charge_provider_snapshot')) THEN
    RAISE EXCEPTION 'ASAAS_0100_PRESTATE_OBJECT_EXISTS' USING ERRCODE = '55000';
  END IF;
  -- As regras novas de store_charges foram desenhadas para a tabela ainda vazia (como na migration 0098).
  IF EXISTS (SELECT 1 FROM public.store_charges) THEN
    RAISE EXCEPTION 'ASAAS_0100_REQUIRES_EMPTY_STORE_CHARGES' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. PROJECAO FINANCEIRA EM store_charges: quatro colunas novas, anulaveis. original_value, original_due_date,
-- moeda, pagador, referencia externa e vinculos continuam imutaveis pelas regras da migration 0098.
-- ----------------------------------------------------------------------------
ALTER TABLE public.store_charges
  ADD COLUMN refunded_value numeric,
  ADD COLUMN refunded_at timestamptz,
  ADD COLUMN bank_slip_cancelled_at timestamptz,
  ADD COLUMN provider_removal_event_at timestamptz;

COMMENT ON COLUMN public.store_charges.refunded_value IS 'Total estornado confirmado pelo provedor (estornos concluidos). Parcial: menor que original_value, sem mudar a situacao. Integral: igual a original_value, situacao refunded. Nunca diminui.';
COMMENT ON COLUMN public.store_charges.bank_slip_cancelled_at IS 'Cancelamento automatico do registro do boleto apos o vencimento. Nao e exclusao da cobranca nem altera a situacao.';
COMMENT ON COLUMN public.store_charges.provider_removal_event_at IS 'Instante do ultimo evento de exclusao ou restauracao aplicado; eventos de exclusao/restauracao mais antigos sao atrasados.';

ALTER TABLE public.store_charges
  ADD CONSTRAINT store_charges_refunded_value_check CHECK (
    refunded_value IS NULL OR (refunded_value BETWEEN 0.01 AND original_value AND refunded_value = round(refunded_value, 2)
                               AND status IN ('confirmed', 'settled', 'refunded'))),
  ADD CONSTRAINT store_charges_refunded_status_check CHECK (
    (status <> 'refunded' OR (refunded_value IS NOT NULL AND refunded_value = original_value AND refunded_at IS NOT NULL))
    AND ((refunded_value IS NULL) = (refunded_at IS NULL)));

CREATE FUNCTION public._guard_store_charge_financial_projection()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.refunded_value IS NOT NULL OR NEW.refunded_at IS NOT NULL OR NEW.bank_slip_cancelled_at IS NOT NULL
       OR NEW.provider_removal_event_at IS NOT NULL THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_RESERVATION' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;
  IF (OLD.refunded_value IS NOT NULL AND (NEW.refunded_value IS NULL OR NEW.refunded_value < OLD.refunded_value))
     OR (OLD.refunded_at IS NOT NULL AND NEW.refunded_at IS DISTINCT FROM OLD.refunded_at)
     OR (OLD.bank_slip_cancelled_at IS NOT NULL AND NEW.bank_slip_cancelled_at IS DISTINCT FROM OLD.bank_slip_cancelled_at)
     OR (OLD.provider_removal_event_at IS NOT NULL
         AND (NEW.provider_removal_event_at IS NULL OR NEW.provider_removal_event_at < OLD.provider_removal_event_at)) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FINANCIAL_HISTORY_IMMUTABLE' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_store_charge_financial_projection() FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER trg_store_charge_financial_projection
  BEFORE INSERT OR UPDATE ON public.store_charges
  FOR EACH ROW EXECUTE FUNCTION public._guard_store_charge_financial_projection();

-- ----------------------------------------------------------------------------
-- 2. EVENTOS FINANCEIROS: tabela propria, separada dos eventos cadastrais.
-- Motivo: reconcile_asaas_account_events encerra como 'ignored' todo evento pendente da loja em asaas_webhook_events
-- e a reconciliacao cadastral e disparada por qualquer pendencia nessa tabela; um evento financeiro ainda sem
-- cobranca vinculada seria perdido e provocaria consulta cadastral. A identidade do evento tambem passa a incluir
-- provedor, ambiente e subconta (em asaas_webhook_events a chave e apenas o identificador do evento).
-- ----------------------------------------------------------------------------
CREATE TABLE public.asaas_financial_webhook_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider text NOT NULL DEFAULT 'asaas',
  environment text NOT NULL,
  store_id uuid NOT NULL,
  store_asaas_account_id uuid NOT NULL,
  asaas_account_id text NOT NULL,
  event_id text NOT NULL,
  event_type text NOT NULL,
  payment_id text,
  payload_hash text NOT NULL,
  payload_sanitized jsonb NOT NULL,
  event_created_at timestamptz,
  charge_id uuid REFERENCES public.store_charges (id) ON DELETE RESTRICT,
  processing_status text NOT NULL DEFAULT 'received',
  outcome_code text,
  attempts integer NOT NULL DEFAULT 0,
  conflict_count integer NOT NULL DEFAULT 0,
  last_conflict_at timestamptz,
  received_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  CONSTRAINT asaas_financial_webhook_events_identity_key UNIQUE (provider, environment, store_asaas_account_id, event_id),
  CONSTRAINT asaas_financial_webhook_events_account_tenant_fkey
    FOREIGN KEY (store_asaas_account_id, store_id, environment)
    REFERENCES public.store_asaas_accounts (id, store_id, environment) ON DELETE RESTRICT,
  CONSTRAINT asaas_financial_webhook_events_provider_check CHECK (provider = 'asaas'),
  -- Production permanece bloqueado nesta fase.
  CONSTRAINT asaas_financial_webhook_events_environment_check CHECK (environment = 'sandbox'),
  CONSTRAINT asaas_financial_webhook_events_account_check CHECK (asaas_account_id ~ '^[\x21-\x7e]{1,200}$'),
  CONSTRAINT asaas_financial_webhook_events_event_id_check CHECK (event_id ~ '^[\x21-\x7e]{1,200}$'),
  CONSTRAINT asaas_financial_webhook_events_event_type_check CHECK (event_type ~ '^PAYMENT_[A-Z0-9_]{1,110}$'),
  CONSTRAINT asaas_financial_webhook_events_payment_id_check CHECK (payment_id IS NULL OR payment_id ~ '^pay_[A-Za-z0-9]{6,64}$'),
  CONSTRAINT asaas_financial_webhook_events_hash_check CHECK (payload_hash ~ '^[a-f0-9]{64}$'),
  CONSTRAINT asaas_financial_webhook_events_payload_check CHECK (jsonb_typeof(payload_sanitized) = 'object'),
  CONSTRAINT asaas_financial_webhook_events_status_check CHECK (processing_status IN ('received', 'processed', 'ignored', 'held', 'error')),
  CONSTRAINT asaas_financial_webhook_events_outcome_check CHECK (outcome_code IS NULL OR outcome_code ~ '^[A-Z_]{1,60}$'),
  CONSTRAINT asaas_financial_webhook_events_final_check CHECK ((processing_status IN ('processed', 'ignored')) = (processed_at IS NOT NULL)),
  CONSTRAINT asaas_financial_webhook_events_counters_check CHECK (attempts >= 0 AND conflict_count >= 0)
);

COMMENT ON TABLE public.asaas_financial_webhook_events IS 'Eventos financeiros Asaas autenticados. received/error: pendentes e recuperaveis; held: retidos para revisao, sem efeito financeiro; processed/ignored: finais.';

CREATE INDEX idx_asaas_financial_events_pending
  ON public.asaas_financial_webhook_events (store_id, event_created_at, received_at)
  WHERE processing_status IN ('received', 'error', 'held');
CREATE INDEX idx_asaas_financial_events_payment
  ON public.asaas_financial_webhook_events (store_asaas_account_id, payment_id) WHERE payment_id IS NOT NULL;
CREATE INDEX idx_asaas_financial_events_charge
  ON public.asaas_financial_webhook_events (charge_id) WHERE charge_id IS NOT NULL;
CREATE INDEX idx_asaas_financial_events_account_tenant
  ON public.asaas_financial_webhook_events (store_asaas_account_id, store_id, environment);

ALTER TABLE public.asaas_financial_webhook_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.asaas_financial_webhook_events FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.asaas_financial_webhook_events TO service_role;

-- Historico: nunca apagado; identidade imutavel; evento final nao e reaberto; vinculo so com a cobranca do mesmo
-- inquilino e do mesmo pagamento.
CREATE FUNCTION public._guard_asaas_financial_event()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_EVENT_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.processing_status NOT IN ('received', 'held') OR NEW.charge_id IS NOT NULL OR NEW.attempts <> 0
       OR NEW.conflict_count <> 0 OR NEW.processed_at IS NOT NULL OR NEW.last_conflict_at IS NOT NULL
       OR (NEW.processing_status = 'held') <> (NEW.outcome_code IS NOT NULL) THEN
      RAISE EXCEPTION 'ASAAS_FINANCIAL_EVENT_INVALID_RECEPTION' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;
  IF ROW(NEW.id, NEW.provider, NEW.environment, NEW.store_id, NEW.store_asaas_account_id, NEW.asaas_account_id, NEW.event_id,
         NEW.event_type, NEW.payment_id, NEW.payload_hash, NEW.payload_sanitized, NEW.event_created_at, NEW.received_at)
     IS DISTINCT FROM
     ROW(OLD.id, OLD.provider, OLD.environment, OLD.store_id, OLD.store_asaas_account_id, OLD.asaas_account_id, OLD.event_id,
         OLD.event_type, OLD.payment_id, OLD.payload_hash, OLD.payload_sanitized, OLD.event_created_at, OLD.received_at)
     OR NEW.attempts < OLD.attempts OR NEW.conflict_count < OLD.conflict_count
     OR (OLD.charge_id IS NOT NULL AND NEW.charge_id IS DISTINCT FROM OLD.charge_id) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_EVENT_IDENTITY_IMMUTABLE' USING ERRCODE = '22023';
  END IF;
  IF OLD.processing_status IN ('processed', 'ignored')
     AND ROW(NEW.processing_status, NEW.outcome_code, NEW.charge_id, NEW.attempts, NEW.processed_at)
         IS DISTINCT FROM ROW(OLD.processing_status, OLD.outcome_code, OLD.charge_id, OLD.attempts, OLD.processed_at) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_EVENT_FINAL' USING ERRCODE = '22023';
  END IF;
  IF NEW.charge_id IS NOT NULL AND OLD.charge_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.store_charges c
       WHERE c.id = NEW.charge_id AND c.store_id = NEW.store_id AND c.environment = NEW.environment
         AND c.store_asaas_account_id = NEW.store_asaas_account_id AND c.asaas_payment_id = NEW.payment_id) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_EVENT_CHARGE_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_asaas_financial_event() FROM PUBLIC, anon, authenticated, service_role;

-- Controle A (funcao da migration 0098): o nome a00_ faz a guarda disparar antes de qualquer outro gatilho.
CREATE TRIGGER a00_asaas_financial_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_financial_webhook_events
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER a00_asaas_financial_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_financial_webhook_events
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER trg_asaas_financial_event_integrity
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_financial_webhook_events
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_event();
CREATE TRIGGER trg_asaas_financial_webhook_events_no_truncate
  BEFORE TRUNCATE ON public.asaas_financial_webhook_events
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- ----------------------------------------------------------------------------
-- 3. FUNCOES PURAS
-- ----------------------------------------------------------------------------

-- Matriz de eventos suportados. NULL = ainda nao suportado: o evento fica retido, sem efeito financeiro.
CREATE FUNCTION public._asaas_financial_event_kind(p_event_type text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT CASE p_event_type
    WHEN 'PAYMENT_CREATED' THEN 'informational'
    WHEN 'PAYMENT_UPDATED' THEN 'informational'
    WHEN 'PAYMENT_BANK_SLIP_VIEWED' THEN 'viewed'
    WHEN 'PAYMENT_CHECKOUT_VIEWED' THEN 'viewed'
    WHEN 'PAYMENT_OVERDUE' THEN 'overdue'
    WHEN 'PAYMENT_CONFIRMED' THEN 'confirmed'
    WHEN 'PAYMENT_RECEIVED' THEN 'received'
    WHEN 'PAYMENT_DELETED' THEN 'deleted'
    WHEN 'PAYMENT_RESTORED' THEN 'restored'
    WHEN 'PAYMENT_BANK_SLIP_CANCELLED' THEN 'bank_slip_cancelled'
    WHEN 'PAYMENT_REFUNDED' THEN 'refunded'
    WHEN 'PAYMENT_PARTIALLY_REFUNDED' THEN 'partially_refunded'
    WHEN 'PAYMENT_REFUND_IN_PROGRESS' THEN 'informational'
    WHEN 'PAYMENT_REFUND_DENIED' THEN 'informational'
    ELSE NULL END;
$$;
REVOKE ALL ON FUNCTION public._asaas_financial_event_kind(text) FROM PUBLIC, anon, authenticated, service_role;

-- Mesma matriz de situacoes de _guard_store_charge_integrity (migration 0098), que continua sendo a autoridade.
CREATE FUNCTION public._asaas_charge_transition_allowed(p_old text, p_new text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT coalesce(
       (p_old = 'pending'   AND p_new IN ('viewed', 'overdue', 'confirmed', 'settled', 'cancelled'))
    OR (p_old = 'viewed'    AND p_new IN ('overdue', 'confirmed', 'settled', 'cancelled'))
    OR (p_old = 'overdue'   AND p_new IN ('confirmed', 'settled', 'cancelled'))
    OR (p_old = 'confirmed' AND p_new IN ('settled', 'refunded'))
    OR (p_old = 'settled'   AND p_new = 'refunded')
    OR (p_old = 'cancelled' AND p_new IN ('pending', 'overdue', 'confirmed', 'settled')), false);
$$;
REVOKE ALL ON FUNCTION public._asaas_charge_transition_allowed(text, text) FROM PUBLIC, anon, authenticated, service_role;

-- Valor monetario exato com duas casas, enviado como texto pelo backend. Nunca arredonda.
CREATE FUNCTION public._asaas_money(p_value text)
RETURNS numeric LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT CASE WHEN p_value ~ '^[0-9]{1,8}\.[0-9]{2}$' THEN p_value::numeric ELSE NULL END;
$$;
REVOKE ALL ON FUNCTION public._asaas_money(text) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public._asaas_date(p_value text)
RETURNS date LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  IF p_value IS NULL OR p_value !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN NULL; END IF;
  RETURN to_date(p_value, 'YYYY-MM-DD');
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END; $$;
REVOKE ALL ON FUNCTION public._asaas_date(text) FROM PUBLIC, anon, authenticated, service_role;

-- Correspondencia entre a cobranca local e os dados do pagamento informados pelo provedor. NULL = corresponde.
-- Os termos autorizados (original_value, original_due_date) nunca sao alterados: divergencia retem o evento.
-- Valor cobrado no provedor: originalValue quando presente (pagamento com juros, multa ou desconto), senao value.
CREATE FUNCTION public._asaas_charge_payload_verdict(p_charge_id uuid, p_payment jsonb)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE ch public.store_charges%ROWTYPE; v_customer text; v_value numeric; v_due date; v_original_due date;
BEGIN
  SELECT * INTO ch FROM public.store_charges WHERE id = p_charge_id;
  IF NOT FOUND OR p_payment IS NULL OR jsonb_typeof(p_payment) <> 'object' THEN RETURN 'INCOMPLETE_PAYLOAD'; END IF;
  SELECT c.asaas_customer_id INTO v_customer FROM public.store_asaas_customers c WHERE c.id = ch.store_asaas_customer_id;
  IF p_payment->>'id' IS DISTINCT FROM ch.asaas_payment_id
     OR p_payment->>'externalReference' IS DISTINCT FROM ch.external_reference
     OR v_customer IS NULL OR p_payment->>'customer' IS DISTINCT FROM v_customer
     OR (p_payment->>'billingType' IS NOT NULL AND p_payment->>'billingType' <> ch.billing_type) THEN
    RETURN 'IDENTITY_MISMATCH';
  END IF;
  v_value := public._asaas_money(coalesce(p_payment->>'originalValue', p_payment->>'value'));
  v_due := public._asaas_date(p_payment->>'dueDate');
  v_original_due := public._asaas_date(p_payment->>'originalDueDate');
  IF v_value IS NULL OR v_due IS NULL OR (p_payment->>'originalDueDate' IS NOT NULL AND v_original_due IS NULL) THEN
    RETURN 'INCOMPLETE_PAYLOAD';
  END IF;
  IF v_value <> ch.original_value OR v_due <> ch.original_due_date
     OR (v_original_due IS NOT NULL AND v_original_due <> ch.original_due_date) THEN
    RETURN 'TERMS_DIVERGENCE';
  END IF;
  RETURN NULL;
END; $$;
REVOKE ALL ON FUNCTION public._asaas_charge_payload_verdict(uuid, jsonb) FROM PUBLIC, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. PROCESSAMENTO (funcoes internas, executadas apenas pelo dono dentro das RPCs)
-- ----------------------------------------------------------------------------

CREATE FUNCTION public._finish_asaas_financial_event(p_event uuid, p_status text, p_outcome text, p_charge uuid, p_changed boolean)
RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_payment text;
BEGIN
  UPDATE public.asaas_financial_webhook_events
    SET processing_status = p_status, outcome_code = p_outcome, charge_id = coalesce(charge_id, p_charge),
        attempts = attempts + 1,
        processed_at = CASE WHEN p_status IN ('processed', 'ignored') THEN clock_timestamp() ELSE NULL END
    WHERE id = p_event
    RETURNING payment_id INTO v_payment;
  RETURN jsonb_build_object(
    'state', CASE p_status WHEN 'received' THEN CASE WHEN p_outcome = 'RECONCILIATION_REQUIRED' THEN 'reconciliation_required' ELSE 'deferred' END
                           ELSE p_status END,
    'outcome', p_outcome, 'changed', coalesce(p_changed, false), 'paymentId', v_payment);
END; $$;
REVOKE ALL ON FUNCTION public._finish_asaas_financial_event(uuid, text, text, uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;

-- Um evento por vez. Ordem de bloqueio: cobranca, depois evento. A atualizacao da cobranca e a conclusao do evento
-- acontecem juntas ou nao acontecem. p_official = verdadeiro apenas depois de aplicado o estado oficial do provedor.
CREATE FUNCTION public._apply_asaas_financial_event(p_event uuid, p_official boolean)
RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE e public.asaas_financial_webhook_events%ROWTYPE; ch public.store_charges%ROWTYPE;
  v_found boolean := false; v_kind text; v_cur text; v_new text; v_decision text; v_at timestamptz; v_verdict text;
  v_payment jsonb; v_provider_status text; v_refund numeric; v_net numeric; v_paid numeric; v_removal timestamptz;
BEGIN
  SELECT * INTO e FROM public.asaas_financial_webhook_events WHERE id = p_event;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  IF e.payment_id IS NOT NULL THEN
    SELECT * INTO ch FROM public.store_charges WHERE asaas_payment_id = e.payment_id FOR UPDATE;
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
  IF ch.store_id <> e.store_id OR ch.environment <> e.environment OR ch.store_asaas_account_id <> e.store_asaas_account_id THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'CROSS_TENANT_PAYMENT', NULL, false);
  END IF;
  v_verdict := public._asaas_charge_payload_verdict(ch.id, v_payment);
  IF v_verdict IS NOT NULL THEN
    RETURN public._finish_asaas_financial_event(e.id, 'held', v_verdict, ch.id, false);
  END IF;

  v_cur := ch.status;
  v_new := v_cur;
  v_at := coalesce(e.event_created_at, e.received_at);
  v_provider_status := v_payment->>'status';
  v_refund := ch.refunded_value;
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
    IF e.event_created_at IS NOT NULL AND v_removal IS NOT NULL AND e.event_created_at < v_removal THEN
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
    IF v_decision IN ('apply', 'no_change') AND e.event_created_at IS NOT NULL THEN
      v_removal := greatest(coalesce(v_removal, e.event_created_at), e.event_created_at);
    END IF;
  ELSIF v_kind = 'bank_slip_cancelled' THEN
    -- Cancelamento do registro do boleto: nao e exclusao da cobranca e nao muda a situacao.
    v_decision := CASE WHEN ch.bank_slip_cancelled_at IS NULL THEN 'apply' ELSE 'no_change' END;
  ELSIF v_kind = 'refunded' THEN
    v_decision := CASE WHEN v_cur IN ('confirmed', 'settled') THEN 'apply' WHEN v_cur = 'refunded' THEN 'no_change' ELSE 'await' END;
    IF v_decision = 'apply' THEN v_new := 'refunded'; v_refund := ch.original_value; END IF;
  ELSIF v_kind = 'partially_refunded' THEN
    v_refund := public._asaas_money(v_payment->>'refundedValue');
    IF v_cur = 'refunded' THEN v_decision := 'stale';
    ELSIF v_cur NOT IN ('confirmed', 'settled') THEN v_decision := 'await';
    ELSIF v_refund IS NULL OR v_refund <= 0 OR v_refund >= ch.original_value THEN v_decision := 'reconcile';
    ELSIF v_refund <= coalesce(ch.refunded_value, 0) THEN v_decision := 'no_change';
    ELSE v_decision := 'apply';
    END IF;
  ELSE
    RETURN public._finish_asaas_financial_event(e.id, 'held', 'UNSUPPORTED_EVENT', ch.id, false);
  END IF;

  IF v_decision = 'stale' THEN
    RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'STALE_EVENT', ch.id, false);
  ELSIF v_decision IN ('reconcile', 'await') THEN
    IF p_official THEN
      RETURN public._finish_asaas_financial_event(e.id, 'ignored', 'SUPERSEDED_BY_PROVIDER_STATE', ch.id, false);
    END IF;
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
  IF v_kind IN ('confirmed', 'received') THEN
    v_net := public._asaas_money(v_payment->>'netValue');
    v_paid := public._asaas_money(v_payment->>'value');
  END IF;
  UPDATE public.store_charges SET
    status = v_new,
    provider_status = coalesce(v_provider_status, provider_status),
    confirmed_at = CASE WHEN v_new IN ('confirmed', 'settled') THEN coalesce(confirmed_at, v_at) ELSE confirmed_at END,
    settled_at = CASE WHEN v_new = 'settled' THEN coalesce(settled_at, v_at) ELSE settled_at END,
    cancelled_at = CASE WHEN v_new = 'cancelled' THEN coalesce(cancelled_at, v_at) ELSE cancelled_at END,
    net_value = coalesce(v_net, net_value),
    fee_amount = CASE WHEN v_net IS NOT NULL AND v_paid IS NOT NULL AND v_paid >= v_net THEN v_paid - v_net ELSE fee_amount END,
    refunded_value = v_refund,
    refunded_at = CASE WHEN v_refund IS NOT NULL THEN coalesce(refunded_at, v_at) ELSE refunded_at END,
    bank_slip_cancelled_at = CASE WHEN v_kind = 'bank_slip_cancelled' THEN coalesce(bank_slip_cancelled_at, v_at) ELSE bank_slip_cancelled_at END,
    provider_removal_event_at = v_removal
  WHERE id = ch.id;
  RETURN public._finish_asaas_financial_event(e.id, 'processed', 'APPLIED', ch.id, true);
END; $$;
REVOKE ALL ON FUNCTION public._apply_asaas_financial_event(uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;

-- Falha de processamento nao perde o evento: tudo o que o processamento fez e desfeito e o evento fica em erro,
-- recuperavel. A persistencia inicial (outra transacao) nao e afetada.
CREATE FUNCTION public._process_asaas_financial_event(p_event uuid, p_official boolean)
RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  BEGIN
    RETURN public._apply_asaas_financial_event(p_event, p_official);
  EXCEPTION WHEN OTHERS THEN
    UPDATE public.asaas_financial_webhook_events
      SET processing_status = 'error', outcome_code = 'PROCESSING_FAILED', attempts = attempts + 1
      WHERE id = p_event AND processing_status NOT IN ('processed', 'ignored');
    RETURN jsonb_build_object('state', 'error', 'outcome', 'PROCESSING_FAILED', 'changed', false);
  END;
END; $$;
REVOKE ALL ON FUNCTION public._process_asaas_financial_event(uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. RPCs (SECURITY DEFINER, exclusivas do backend). Controle B da migration 0098 como primeira instrucao.
-- Loja, ambiente e subconta vem do vinculo persistido da subconta autenticada, nunca do conteudo do evento.
-- ----------------------------------------------------------------------------

-- 5.1 Persistencia duravel e idempotente do evento autenticado. Nao processa nada.
CREATE FUNCTION public.record_asaas_financial_webhook_event(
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
     OR (p_payment_id IS NOT NULL AND p_payment_id !~ '^pay_[A-Za-z0-9]{6,64}$')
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
REVOKE ALL ON FUNCTION public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text) TO service_role;

-- 5.2 Processamento de um evento ja persistido da loja.
CREATE FUNCTION public.process_asaas_financial_webhook_event(p_store_id uuid, p_event_row_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL OR p_event_row_id IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.asaas_financial_webhook_events
       WHERE id = p_event_row_id AND store_id = p_store_id AND environment = 'sandbox') THEN
    RETURN jsonb_build_object('state', 'not_found');
  END IF;
  RETURN public._process_asaas_financial_event(p_event_row_id, false);
END; $$;
REVOKE ALL ON FUNCTION public.process_asaas_financial_webhook_event(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_asaas_financial_webhook_event(uuid,uuid) TO service_role;

-- 5.3 Recuperacao dos eventos pendentes da loja, na ordem em que o provedor os criou.
CREATE FUNCTION public.recover_asaas_financial_webhook_events(p_store_id uuid, p_limit integer, p_include_held boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE r record; v_result jsonb; v_examined integer := 0; v_final integer := 0; v_changed integer := 0;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  FOR r IN SELECT id FROM public.asaas_financial_webhook_events
           WHERE store_id = p_store_id AND environment = 'sandbox'
             AND (processing_status IN ('received', 'error') OR (coalesce(p_include_held, false) AND processing_status = 'held'))
           ORDER BY event_created_at NULLS LAST, received_at, id
           LIMIT least(greatest(coalesce(p_limit, 50), 1), 200) LOOP
    v_result := public._process_asaas_financial_event(r.id, false);
    v_examined := v_examined + 1;
    IF v_result->>'state' IN ('processed', 'ignored', 'final') THEN v_final := v_final + 1; END IF;
    IF coalesce((v_result->>'changed')::boolean, false) THEN v_changed := v_changed + 1; END IF;
  END LOOP;
  RETURN jsonb_build_object('state', 'recovered', 'examined', v_examined, 'finished', v_final, 'changed', v_changed);
END; $$;
REVOKE ALL ON FUNCTION public.recover_asaas_financial_webhook_events(uuid,integer,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.recover_asaas_financial_webhook_events(uuid,integer,boolean) TO service_role;

-- 5.4 Reconciliacao com o estado oficial do pagamento, obtido pelo backend com a credencial da subconta.
-- So projeta a situacao quando identidade e termos correspondem e a transicao e permitida; nunca regride.
CREATE FUNCTION public.apply_asaas_charge_provider_snapshot(p_store_id uuid, p_payment_id text, p_snapshot jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; ch public.store_charges%ROWTYPE; r record;
  v_verdict text; v_cur text; v_new text; v_status text; v_refund numeric; v_now timestamptz; v_changed boolean := false;
  v_events integer := 0; v_net numeric; v_paid numeric;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL OR p_payment_id IS NULL OR p_payment_id !~ '^pay_[A-Za-z0-9]{6,64}$'
     OR p_snapshot IS NULL OR jsonb_typeof(p_snapshot) <> 'object' OR pg_column_size(p_snapshot) > 16384
     OR p_snapshot->>'id' IS DISTINCT FROM p_payment_id THEN
    RETURN jsonb_build_object('state', 'invalid_snapshot');
  END IF;
  SELECT * INTO a FROM public.store_asaas_accounts
    WHERE store_id = p_store_id AND environment = 'sandbox' FOR KEY SHARE;
  IF NOT FOUND OR a.asaas_account_id IS NULL OR a.encrypted_api_key IS NULL THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;
  SELECT * INTO ch FROM public.store_charges WHERE asaas_payment_id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'charge_not_linked'); END IF;
  IF ch.store_id <> a.store_id OR ch.environment <> a.environment OR ch.store_asaas_account_id <> a.id THEN
    RETURN jsonb_build_object('state', 'forbidden');
  END IF;
  v_verdict := public._asaas_charge_payload_verdict(ch.id, p_snapshot);
  IF v_verdict IS NOT NULL THEN
    RETURN jsonb_build_object('state', 'held', 'outcome', v_verdict);
  END IF;

  v_cur := ch.status;
  v_status := p_snapshot->>'status';
  v_new := CASE WHEN p_snapshot->>'deleted' = 'true' THEN 'cancelled'
                WHEN v_status = 'PENDING' THEN 'pending'
                WHEN v_status = 'OVERDUE' THEN 'overdue'
                WHEN v_status = 'CONFIRMED' THEN 'confirmed'
                WHEN v_status IN ('RECEIVED', 'RECEIVED_IN_CASH') THEN 'settled'
                WHEN v_status = 'REFUNDED' THEN 'refunded'
                ELSE NULL END;
  IF v_new IS NULL THEN
    RETURN jsonb_build_object('state', 'unsupported_provider_status');
  END IF;
  v_now := clock_timestamp();
  v_refund := ch.refunded_value;
  IF v_new = 'pending' AND v_cur = 'viewed' THEN v_new := 'viewed'; END IF;
  IF v_new <> v_cur AND NOT public._asaas_charge_transition_allowed(v_cur, v_new) THEN
    RETURN jsonb_build_object('state', 'regression_blocked', 'status', v_cur);
  END IF;
  IF v_new = 'refunded' THEN
    v_refund := ch.original_value;
  ELSIF v_new IN ('confirmed', 'settled') THEN
    v_refund := public._asaas_money(p_snapshot->>'refundedValue');
    IF v_refund IS NULL OR v_refund <= coalesce(ch.refunded_value, 0) OR v_refund >= ch.original_value THEN
      v_refund := ch.refunded_value;
    END IF;
    v_net := public._asaas_money(p_snapshot->>'netValue');
    v_paid := public._asaas_money(p_snapshot->>'value');
  END IF;
  IF v_new <> v_cur OR v_refund IS DISTINCT FROM ch.refunded_value THEN
    UPDATE public.store_charges SET
      status = v_new,
      provider_status = coalesce(v_status, provider_status),
      confirmed_at = CASE WHEN v_new IN ('confirmed', 'settled') THEN coalesce(confirmed_at, v_now) ELSE confirmed_at END,
      settled_at = CASE WHEN v_new = 'settled' THEN coalesce(settled_at, v_now) ELSE settled_at END,
      cancelled_at = CASE WHEN v_new = 'cancelled' THEN coalesce(cancelled_at, v_now) ELSE cancelled_at END,
      net_value = coalesce(v_net, net_value),
      fee_amount = CASE WHEN v_net IS NOT NULL AND v_paid IS NOT NULL AND v_paid >= v_net THEN v_paid - v_net ELSE fee_amount END,
      refunded_value = v_refund,
      refunded_at = CASE WHEN v_refund IS NOT NULL THEN coalesce(refunded_at, v_now) ELSE refunded_at END
    WHERE id = ch.id;
    v_changed := true;
  END IF;
  -- Os eventos pendentes deste pagamento sao reavaliados contra a situacao ja reconciliada.
  FOR r IN SELECT id FROM public.asaas_financial_webhook_events
           WHERE store_asaas_account_id = ch.store_asaas_account_id AND payment_id = p_payment_id
             AND processing_status IN ('received', 'error')
           ORDER BY event_created_at NULLS LAST, received_at, id LOOP
    PERFORM public._process_asaas_financial_event(r.id, true);
    v_events := v_events + 1;
  END LOOP;
  RETURN jsonb_build_object('state', 'reconciled', 'changed', v_changed, 'status', v_new, 'events', v_events);
END; $$;
REVOKE ALL ON FUNCTION public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 6. FAIL CLOSED: privilegios e estrutura exatamente os pretendidos, na mesma transacao (padrao das migrations
-- 0098 e 0099). Nenhum papel e assumido. As condicoes sobre os papeis administrados pela plataforma sao conferidas,
-- somente leitura, fora desta transacao, antes e depois da aplicacao. Esta secao prova estrutura, nao comportamento.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_priv text; v_role text; v_fn oid; v_bad text;
  v_table constant regclass := 'public.asaas_financial_webhook_events'::regclass;
  v_none constant name[] := ARRAY['anon', 'authenticated', 'authenticator'];
  v_app constant name[] := ARRAY['anon', 'authenticated', 'authenticator', 'service_role'];
  v_safe constant text[] := ARRAY['search_path=pg_catalog, public, pg_temp'];
  v_rpcs constant oid[] := ARRAY[
    'public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text)'::regprocedure::oid,
    'public.process_asaas_financial_webhook_event(uuid,uuid)'::regprocedure::oid,
    'public.recover_asaas_financial_webhook_events(uuid,integer,boolean)'::regprocedure::oid,
    'public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb)'::regprocedure::oid
  ];
  v_internal constant oid[] := ARRAY[
    'public._guard_store_charge_financial_projection()'::regprocedure::oid,
    'public._guard_asaas_financial_event()'::regprocedure::oid,
    'public._asaas_financial_event_kind(text)'::regprocedure::oid,
    'public._asaas_charge_transition_allowed(text,text)'::regprocedure::oid,
    'public._asaas_money(text)'::regprocedure::oid,
    'public._asaas_date(text)'::regprocedure::oid,
    'public._asaas_charge_payload_verdict(uuid,jsonb)'::regprocedure::oid,
    'public._finish_asaas_financial_event(uuid,text,text,uuid,boolean)'::regprocedure::oid,
    'public._apply_asaas_financial_event(uuid,boolean)'::regprocedure::oid,
    'public._process_asaas_financial_event(uuid,boolean)'::regprocedure::oid
  ];
BEGIN
  -- 6.1 Um unico dono: os Controles A e B comparam o executor com o dono das tabelas financeiras.
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF v_owner IS NULL OR EXISTS (SELECT 1 FROM pg_class WHERE oid = v_table AND relowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_rpcs || v_internal) AND proowner <> v_owner) THEN
    RAISE EXCEPTION 'ASAAS_0100_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;

  -- 6.2 Tabela de eventos: o dono le e grava; concessoes diretas alem das do dono nunca repassaveis, nunca para
  -- PUBLIC, nunca por coluna, nunca diferentes de SELECT ou INSERT; anon, authenticated e authenticator nada;
  -- service_role apenas SELECT. Privilegios efetivos: nenhum papel alem do dono e de superusuarios tem UPDATE,
  -- DELETE, TRUNCATE, REFERENCES ou TRIGGER; nenhum papel da aplicacao tem INSERT.
  FOREACH v_priv IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE'] LOOP
    IF NOT has_table_privilege(v_owner, v_table, v_priv) THEN
      RAISE EXCEPTION 'ASAAS_0100_OWNER_PRIVILEGES_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;
  IF (SELECT relacl IS NULL FROM pg_class WHERE oid = v_table)
     OR EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
                WHERE c.oid = v_table AND a.grantee <> v_owner
                  AND (a.is_grantable OR a.privilege_type NOT IN ('SELECT', 'INSERT') OR a.grantee = 0
                       OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none))
                       OR (a.grantee = 'service_role'::regrole AND a.privilege_type <> 'SELECT')))
     OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = v_table AND attacl IS NOT NULL)
     OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none) AND has_table_privilege(r.oid, v_table, 'SELECT')) THEN
    RAISE EXCEPTION 'ASAAS_0100_UNEXPECTED_TABLE_PRIVILEGE' USING ERRCODE = '42501';
  END IF;
  FOR v_role IN SELECT r.rolname FROM pg_roles r WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> v_owner LOOP
    FOREACH v_priv IN ARRAY ARRAY['UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] LOOP
      IF has_table_privilege(v_role, v_table, v_priv) THEN
        RAISE EXCEPTION 'ASAAS_0100_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
  FOREACH v_role IN ARRAY v_app LOOP
    IF has_table_privilege(v_role, v_table, 'INSERT') THEN
      RAISE EXCEPTION 'ASAAS_0100_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', v_table, 'SELECT') THEN
    RAISE EXCEPTION 'ASAAS_0100_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
  END IF;
  -- store_charges continua como a migration 0098 deixou: service_role apenas SELECT.
  IF has_table_privilege('service_role', 'public.store_charges', 'INSERT') OR has_table_privilege('service_role', 'public.store_charges', 'UPDATE')
     OR has_table_privilege('service_role', 'public.store_charges', 'DELETE') OR NOT has_table_privilege('service_role', 'public.store_charges', 'SELECT') THEN
    RAISE EXCEPTION 'ASAAS_0100_PHASE61_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 6.3 EXECUTE, direto e efetivo: nada repassavel, nada para PUBLIC, anon, authenticated ou authenticator;
  -- service_role apenas nas quatro RPCs e em nenhuma funcao interna.
  FOREACH v_fn IN ARRAY v_rpcs || v_internal LOOP
    IF (SELECT proacl IS NULL FROM pg_proc WHERE oid = v_fn)
       OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a
                  WHERE p.oid = v_fn AND a.grantee <> v_owner
                    AND (a.is_grantable OR a.grantee = 0
                         OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none))
                         OR (a.grantee = 'service_role'::regrole AND v_fn = ANY (v_internal))))
       OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none) AND has_function_privilege(r.oid, v_fn, 'EXECUTE'))
       OR has_function_privilege('service_role', v_fn, 'EXECUTE') = (v_fn = ANY (v_internal)) THEN
      RAISE EXCEPTION 'ASAAS_0100_UNEXPECTED_FUNCTION_PRIVILEGE' USING ERRCODE = '42501', DETAIL = v_fn::regprocedure::text;
    END IF;
  END LOOP;

  -- 6.4 As quatro RPCs executam como o dono, com o search_path seguro como unica configuracao, e chamam a
  -- assertiva de executor antes de qualquer outra instrucao. As funcoes internas nunca sao SECURITY DEFINER.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p
    WHERE (p.oid = ANY (v_rpcs) AND NOT (p.prosecdef AND p.proconfig = v_safe
             AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ '^\s*PERFORM public\._assert_asaas_financial_executor\(\);'))
       OR (p.oid = ANY (v_internal) AND (p.prosecdef OR p.proconfig IS DISTINCT FROM v_safe));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_FUNCTION_NOT_SAFE' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 6.5 RLS ativo e nenhuma politica na tabela de eventos.
  IF EXISTS (SELECT 1 FROM pg_class WHERE oid = v_table AND NOT relrowsecurity)
     OR EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = v_table) THEN
    RAISE EXCEPTION 'ASAAS_0100_RLS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 6.6 Gatilhos exatamente como criados (bits de tgtype: 1 linha, 2 before, 4 insert, 8 delete, 16 update,
  -- 32 truncate), todos ativos, e a guarda de escrita dispara primeiro.
  SELECT string_agg(e.rel::text || '.' || e.name, ', ') INTO v_bad
    FROM (VALUES
      (v_table, 'a00_asaas_financial_writer_row', 'public._guard_asaas_financial_writer()'::regprocedure::oid, 31),
      (v_table, 'a00_asaas_financial_writer_stmt', 'public._guard_asaas_financial_writer()'::regprocedure::oid, 62),
      (v_table, 'trg_asaas_financial_event_integrity', 'public._guard_asaas_financial_event()'::regprocedure::oid, 31),
      (v_table, 'trg_asaas_financial_webhook_events_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure::oid, 34),
      ('public.store_charges'::regclass, 'trg_store_charge_financial_projection', 'public._guard_store_charge_financial_projection()'::regprocedure::oid, 23),
      ('public.store_charges'::regclass, 'a00_asaas_financial_writer_row', 'public._guard_asaas_financial_writer()'::regprocedure::oid, 31),
      ('public.store_charges'::regclass, 'trg_store_charge_integrity', 'public._guard_store_charge_integrity()'::regprocedure::oid, 31)
    ) e(rel, name, fn, typ)
    WHERE NOT EXISTS (SELECT 1 FROM pg_trigger g
      WHERE g.tgrelid = e.rel AND g.tgname = e.name AND g.tgfoid = e.fn AND g.tgtype = e.typ
        AND g.tgenabled = 'O' AND NOT g.tgisinternal AND g.tgqual IS NULL AND g.tgattr::text = '');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_PROTECTION_TRIGGER_NOT_AS_EXPECTED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  IF (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = v_table AND NOT g.tgisinternal) <> 4 THEN
    RAISE EXCEPTION 'ASAAS_0100_UNEXPECTED_TRIGGER' USING ERRCODE = '55000';
  END IF;

  -- 6.7 A unica origem operacional aceita: papel de login authenticator trocado para service_role.
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper)
     OR NOT pg_has_role('authenticator', 'service_role', 'SET') THEN
    RAISE EXCEPTION 'ASAAS_0100_API_PATH_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
