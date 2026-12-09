-- ============================================================================
-- MIGRATION 0100 (PROPOSTA REFINADA - NAO APLICADA): ASAAS BAAS - FASE 6.2 - WEBHOOKS FINANCEIROS
-- Persistencia duravel, idempotencia, processamento, recuperacao com progresso e reconciliacao com o estado
-- oficial do provedor para eventos de cobranca (PAYMENT_*). Escopo: boletos, somente Sandbox.
-- Reutiliza os Controles A e B da migration 0098 (guarda de escrita e assertiva de executor) e o padrao C1.
-- Nenhum papel administrado pela plataforma e citado. Nenhum papel, vinculo, atributo, dono ou privilegio
-- padrao e alterado. Nenhuma funcao, gatilho ou tabela das migrations anteriores e recriada ou alterada,
-- exceto oito colunas novas em store_charges (tabela vazia, conferida sob bloqueio). Nenhuma linha e criada.
-- Nao altera pedidos, payment_status, estoque, checkout nem os Webhooks cadastrais (asaas_webhook_events).
-- Qualquer desvio estrutural recusa a migration inteira, na mesma transacao.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO (atomica: store_charges fica bloqueada ate o fim da transacao, entao a conferencia de tabela
-- vazia vale para todas as instrucoes seguintes; nenhuma gravacao concorrente pode entrar no intervalo).
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regprocedure('public._assert_asaas_financial_executor()') IS NULL
     OR to_regprocedure('public._guard_asaas_financial_writer()') IS NULL
     OR to_regprocedure('public._block_asaas_financial_truncate()') IS NULL
     OR to_regprocedure('public._guard_store_charge_integrity()') IS NULL
     OR to_regprocedure('public._guard_asaas_core_writer()') IS NULL
     OR to_regprocedure('public._assert_asaas_backend_executor()') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_PREVIOUS_PHASES_MISSING' USING ERRCODE = '55000';
  END IF;
  LOCK TABLE public.store_charges IN ACCESS EXCLUSIVE MODE;
  IF to_regclass('public.asaas_financial_webhook_events') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.store_charges'::regclass AND NOT attisdropped
                  AND attname IN ('paid_value', 'refunded_value', 'refunded_at', 'bank_slip_cancelled_at', 'provider_removal_event_at',
                                  'provider_state_revision', 'reconciliation_ticket_at', 'provider_state_at'))
     OR EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN (
                  '_guard_store_charge_financial_projection', '_guard_asaas_financial_event', '_asaas_financial_event_kind',
                  '_asaas_charge_transition_allowed', '_asaas_money', '_asaas_date', '_asaas_charge_payload_verdict',
                  '_asaas_event_status_verdict', '_finish_asaas_financial_event', '_apply_asaas_financial_event',
                  '_settle_asaas_financial_event_by_snapshot', '_process_asaas_financial_event',
                  'record_asaas_financial_webhook_event', 'process_asaas_financial_webhook_event',
                  'recover_asaas_financial_webhook_events', 'list_asaas_financial_recovery_stores',
                  'begin_asaas_charge_reconciliation', 'apply_asaas_charge_provider_snapshot')) THEN
    RAISE EXCEPTION 'ASAAS_0100_PRESTATE_OBJECT_EXISTS' USING ERRCODE = '55000';
  END IF;
  -- As regras novas de store_charges foram desenhadas para a tabela ainda vazia (como na migration 0098).
  IF EXISTS (SELECT 1 FROM public.store_charges) THEN
    RAISE EXCEPTION 'ASAAS_0100_REQUIRES_EMPTY_STORE_CHARGES' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. PROJECAO FINANCEIRA EM store_charges. original_value, original_due_date, value, due_date, moeda, pagador,
-- referencia externa e vinculos continuam imutaveis pelas regras da migration 0098, que nao sao alteradas.
-- Valores distintos, nunca confundidos:
--   original_value  valor autorizado na emissao (0098, imutavel);
--   paid_value      valor efetivamente pago, informado pelo provedor (com juros, multa ou desconto);
--   net_value       valor liquido informado pelo provedor (coluna existente; so e preenchida, nunca calculada);
--   fee_amount      taxa (coluna existente): esta fase nao a preenche, porque o provedor nao informa a taxa em
--                   campo proprio e a diferenca entre valores nao a representa de forma inequivoca;
--   refunded_value  total efetivamente estornado, comprovado pela lista oficial e completa de estornos.
-- ----------------------------------------------------------------------------
ALTER TABLE public.store_charges
  ADD COLUMN paid_value numeric,
  ADD COLUMN refunded_value numeric,
  ADD COLUMN refunded_at timestamptz,
  ADD COLUMN bank_slip_cancelled_at timestamptz,
  ADD COLUMN provider_removal_event_at timestamptz,
  ADD COLUMN provider_state_revision bigint NOT NULL DEFAULT 0,
  ADD COLUMN reconciliation_ticket_at timestamptz,
  ADD COLUMN provider_state_at timestamptz;

COMMENT ON COLUMN public.store_charges.paid_value IS 'Valor efetivamente pago informado pelo provedor. Pode diferir de original_value (juros, multa, desconto). Preenchido uma vez; nunca reescrito.';
COMMENT ON COLUMN public.store_charges.refunded_value IS 'Total estornado comprovado pela lista oficial completa de estornos concluidos. Nunca maior que paid_value, nunca diminui, nunca presumido.';
COMMENT ON COLUMN public.store_charges.bank_slip_cancelled_at IS 'Cancelamento automatico do registro do boleto apos o vencimento. Nao e exclusao da cobranca nem altera a situacao.';
COMMENT ON COLUMN public.store_charges.provider_removal_event_at IS 'Instante do ultimo evento de exclusao ou restauracao aplicado; eventos de exclusao/restauracao mais antigos sao atrasados.';
COMMENT ON COLUMN public.store_charges.provider_state_revision IS 'Revisao da projecao financeira. Aumenta a cada mudanca e a cada inicio de reconciliacao; um estado oficial lido sob outra revisao e recusado.';
COMMENT ON COLUMN public.store_charges.reconciliation_ticket_at IS 'Instante em que a ultima consulta ao estado oficial foi iniciada.';
COMMENT ON COLUMN public.store_charges.provider_state_at IS 'Instante de inicio da consulta do ultimo estado oficial aplicado. Evento criado antes disso nao muda a situacao sem nova consulta.';

ALTER TABLE public.store_charges
  ADD CONSTRAINT store_charges_paid_value_check CHECK (
    paid_value IS NULL OR (paid_value BETWEEN 0.01 AND 99999999.99 AND paid_value = round(paid_value, 2)
                           AND status IN ('confirmed', 'settled', 'refunded'))),
  -- Nenhuma situacao paga sem o valor pago comprovado.
  ADD CONSTRAINT store_charges_paid_status_check CHECK (status NOT IN ('confirmed', 'settled', 'refunded') OR paid_value IS NOT NULL),
  -- O estorno e limitado pelo valor efetivamente pago e comprovado, nao pelo valor original.
  ADD CONSTRAINT store_charges_refunded_value_check CHECK (
    refunded_value IS NULL OR (refunded_value >= 0.01 AND refunded_value = round(refunded_value, 2)
                               AND paid_value IS NOT NULL AND refunded_value <= paid_value
                               AND status IN ('confirmed', 'settled', 'refunded'))),
  ADD CONSTRAINT store_charges_refunded_status_check CHECK (
    (status <> 'refunded' OR refunded_value IS NOT NULL) AND ((refunded_value IS NULL) = (refunded_at IS NULL))),
  ADD CONSTRAINT store_charges_provider_state_revision_check CHECK (provider_state_revision >= 0);

CREATE FUNCTION public._guard_store_charge_financial_projection()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.paid_value IS NOT NULL OR NEW.refunded_value IS NOT NULL OR NEW.refunded_at IS NOT NULL
       OR NEW.bank_slip_cancelled_at IS NOT NULL OR NEW.provider_removal_event_at IS NOT NULL
       OR NEW.provider_state_revision <> 0 OR NEW.reconciliation_ticket_at IS NOT NULL OR NEW.provider_state_at IS NOT NULL THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_RESERVATION' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;
  IF (OLD.paid_value IS NOT NULL AND NEW.paid_value IS DISTINCT FROM OLD.paid_value)
     OR (OLD.refunded_value IS NOT NULL AND (NEW.refunded_value IS NULL OR NEW.refunded_value < OLD.refunded_value))
     OR (OLD.refunded_at IS NOT NULL AND NEW.refunded_at IS DISTINCT FROM OLD.refunded_at)
     OR (OLD.bank_slip_cancelled_at IS NOT NULL AND NEW.bank_slip_cancelled_at IS DISTINCT FROM OLD.bank_slip_cancelled_at)
     OR (OLD.provider_removal_event_at IS NOT NULL
         AND (NEW.provider_removal_event_at IS NULL OR NEW.provider_removal_event_at < OLD.provider_removal_event_at))
     OR (OLD.reconciliation_ticket_at IS NOT NULL
         AND (NEW.reconciliation_ticket_at IS NULL OR NEW.reconciliation_ticket_at < OLD.reconciliation_ticket_at))
     OR (OLD.provider_state_at IS NOT NULL AND (NEW.provider_state_at IS NULL OR NEW.provider_state_at < OLD.provider_state_at)) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_FINANCIAL_HISTORY_IMMUTABLE' USING ERRCODE = '22023';
  END IF;
  -- A revisao nunca regride nem salta, e toda mudanca da projecao financeira a aumenta, quem quer que a faca.
  IF NEW.provider_state_revision NOT IN (OLD.provider_state_revision, OLD.provider_state_revision + 1) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_REVISION_INVALID' USING ERRCODE = '22023';
  END IF;
  IF NEW.provider_state_revision = OLD.provider_state_revision
     AND ROW(NEW.status, NEW.provider_status, NEW.paid_value, NEW.net_value, NEW.refunded_value, NEW.refunded_at,
             NEW.bank_slip_cancelled_at, NEW.provider_removal_event_at, NEW.reconciliation_ticket_at, NEW.provider_state_at)
         IS DISTINCT FROM
         ROW(OLD.status, OLD.provider_status, OLD.paid_value, OLD.net_value, OLD.refunded_value, OLD.refunded_at,
             OLD.bank_slip_cancelled_at, OLD.provider_removal_event_at, OLD.reconciliation_ticket_at, OLD.provider_state_at) THEN
    NEW.provider_state_revision := OLD.provider_state_revision + 1;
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
  next_attempt_at timestamptz,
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
  -- So um evento pendente tem nova tentativa agendada.
  CONSTRAINT asaas_financial_webhook_events_schedule_check CHECK (next_attempt_at IS NULL OR processing_status IN ('received', 'error')),
  CONSTRAINT asaas_financial_webhook_events_counters_check CHECK (attempts >= 0 AND conflict_count >= 0)
);

COMMENT ON TABLE public.asaas_financial_webhook_events IS 'Eventos financeiros Asaas autenticados. received/error: pendentes e recuperaveis, com nova tentativa agendada; held: retidos para revisao, sem efeito financeiro, reprocessaveis; processed/ignored: finais.';

CREATE INDEX idx_asaas_financial_events_pending
  ON public.asaas_financial_webhook_events (store_id, attempts, next_attempt_at, received_at)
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
       OR NEW.next_attempt_at IS NOT NULL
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
     AND ROW(NEW.processing_status, NEW.outcome_code, NEW.charge_id, NEW.attempts, NEW.processed_at, NEW.next_attempt_at)
         IS DISTINCT FROM ROW(OLD.processing_status, OLD.outcome_code, OLD.charge_id, OLD.attempts, OLD.processed_at, OLD.next_attempt_at) THEN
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

-- Matriz de eventos suportados. NULL = ainda nao suportado: o evento fica retido, sem efeito financeiro
-- (chargeback, negativacao, Split, antecipacao, cartao, recebimento em dinheiro desfeito e tipos desconhecidos).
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
-- Campo monetario ausente e diferente de campo presente e invalido: o backend lista os invalidos em invalidFields.
CREATE FUNCTION public._asaas_charge_payload_verdict(p_charge_id uuid, p_payment jsonb)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE ch public.store_charges%ROWTYPE; v_customer text; v_value numeric; v_due date; v_original_due date;
BEGIN
  SELECT * INTO ch FROM public.store_charges WHERE id = p_charge_id;
  IF NOT FOUND OR p_payment IS NULL OR jsonb_typeof(p_payment) <> 'object' THEN RETURN 'INCOMPLETE_PAYLOAD'; END IF;
  -- Escopo desta fase: somente boletos.
  IF ch.billing_type <> 'BOLETO' THEN RETURN 'UNSUPPORTED_BILLING_TYPE'; END IF;
  SELECT c.asaas_customer_id INTO v_customer FROM public.store_asaas_customers c WHERE c.id = ch.store_asaas_customer_id;
  IF p_payment->>'id' IS DISTINCT FROM ch.asaas_payment_id
     OR p_payment->>'externalReference' IS DISTINCT FROM ch.external_reference
     OR v_customer IS NULL OR p_payment->>'customer' IS DISTINCT FROM v_customer
     OR (p_payment->>'billingType' IS NOT NULL AND p_payment->>'billingType' <> ch.billing_type) THEN
    RETURN 'IDENTITY_MISMATCH';
  END IF;
  IF p_payment->>'billingType' IS NULL OR p_payment->>'status' IS NULL
     OR jsonb_typeof(p_payment->'deleted') IS DISTINCT FROM 'boolean'
     OR jsonb_typeof(p_payment->'invalidFields') IS DISTINCT FROM 'array' THEN
    RETURN 'INCOMPLETE_PAYLOAD';
  END IF;
  IF jsonb_array_length(p_payment->'invalidFields') > 0 THEN RETURN 'INVALID_MONETARY_FIELD'; END IF;
  v_value := public._asaas_money(coalesce(p_payment->>'originalValue', p_payment->>'value'));
  v_due := public._asaas_date(p_payment->>'dueDate');
  v_original_due := public._asaas_date(p_payment->>'originalDueDate');
  IF v_value IS NULL OR public._asaas_money(p_payment->>'value') IS NULL OR v_due IS NULL
     OR (p_payment->>'originalDueDate' IS NOT NULL AND v_original_due IS NULL) THEN
    RETURN 'INCOMPLETE_PAYLOAD';
  END IF;
  IF v_value <> ch.original_value OR v_due <> ch.original_due_date
     OR (v_original_due IS NOT NULL AND v_original_due <> ch.original_due_date) THEN
    RETURN 'TERMS_DIVERGENCE';
  END IF;
  RETURN NULL;
END; $$;
REVOKE ALL ON FUNCTION public._asaas_charge_payload_verdict(uuid, jsonb) FROM PUBLIC, anon, authenticated, service_role;

-- Coerencia entre o tipo do evento, a situacao do pagamento e o indicador de exclusao. NULL = coerente.
-- Recebimento em dinheiro (fora do processamento bancario) nunca e tratado como liquidacao: fica retido.
CREATE FUNCTION public._asaas_event_status_verdict(p_kind text, p_payment jsonb)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT CASE
    WHEN p_kind = 'informational' THEN NULL
    WHEN p_payment->>'status' = 'RECEIVED_IN_CASH' THEN 'CASH_RECEIPT_NOT_SUPPORTED'
    WHEN p_kind IN ('viewed', 'bank_slip_cancelled') THEN NULL
    WHEN p_kind = 'overdue' AND p_payment->>'status' = 'OVERDUE' AND p_payment->>'deleted' = 'false' THEN NULL
    WHEN p_kind = 'confirmed' AND p_payment->>'status' = 'CONFIRMED' AND p_payment->>'deleted' = 'false' THEN NULL
    WHEN p_kind = 'received' AND p_payment->>'status' = 'RECEIVED' AND p_payment->>'deleted' = 'false' THEN NULL
    WHEN p_kind = 'deleted' AND p_payment->>'deleted' = 'true' THEN NULL
    WHEN p_kind = 'restored' AND p_payment->>'deleted' = 'false' THEN NULL
    WHEN p_kind = 'refunded' AND p_payment->>'status' = 'REFUNDED' THEN NULL
    WHEN p_kind = 'partially_refunded' AND p_payment->>'status' IN ('CONFIRMED', 'RECEIVED') THEN NULL
    ELSE 'EVENT_STATUS_MISMATCH' END;
$$;
REVOKE ALL ON FUNCTION public._asaas_event_status_verdict(text, jsonb) FROM PUBLIC, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. PROCESSAMENTO (funcoes internas, executadas apenas pelo dono dentro das RPCs)
-- Ordem de bloqueio, sempre a mesma: subconta (compartilhado) -> cobranca -> evento. A cobranca so e bloqueada
-- depois de aplicado o escopo completo de loja, ambiente e subconta: a cobranca de outra loja nunca e bloqueada.
-- ----------------------------------------------------------------------------

-- Conclusao de uma tentativa. Evento pendente recebe nova tentativa agendada com espera crescente (1 minuto a
-- 6 horas); na trigesima tentativa sem conclusao ele e retido para revisao (continua reprocessavel).
CREATE FUNCTION public._finish_asaas_financial_event(p_event uuid, p_status text, p_outcome text, p_charge uuid, p_changed boolean)
RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_payment text; v_status text; v_outcome text;
BEGIN
  UPDATE public.asaas_financial_webhook_events SET
      processing_status = CASE WHEN p_status IN ('received', 'error') AND attempts + 1 >= 30 THEN 'held' ELSE p_status END,
      outcome_code = CASE WHEN p_status IN ('received', 'error') AND attempts + 1 >= 30 THEN 'ATTEMPTS_EXHAUSTED' ELSE p_outcome END,
      charge_id = coalesce(charge_id, p_charge),
      attempts = attempts + 1,
      next_attempt_at = CASE WHEN p_status IN ('received', 'error') AND attempts + 1 < 30
                             THEN clock_timestamp() + least(interval '1 minute' * power(2, least(attempts, 9)), interval '6 hours') END,
      processed_at = CASE WHEN p_status IN ('processed', 'ignored') THEN clock_timestamp() END
    WHERE id = p_event AND processing_status NOT IN ('processed', 'ignored')
    RETURNING payment_id, processing_status, outcome_code INTO v_payment, v_status, v_outcome;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('state', 'final', 'changed', false);
  END IF;
  RETURN jsonb_build_object(
    'state', CASE WHEN v_status = 'received' THEN CASE WHEN v_outcome = 'RECONCILIATION_REQUIRED' THEN 'reconciliation_required' ELSE 'deferred' END
                  ELSE v_status END,
    'outcome', v_outcome, 'changed', coalesce(p_changed, false), 'paymentId', v_payment);
END; $$;
REVOKE ALL ON FUNCTION public._finish_asaas_financial_event(uuid, text, text, uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;

-- Matriz normal: um evento por vez. A atualizacao da cobranca e a conclusao do evento acontecem juntas ou nao
-- acontecem. Estorno nunca e aplicado a partir do evento: exige a lista oficial completa (reconciliacao).
-- Evento recebido ate o inicio da ultima consulta oficial aplicada (pendente ou retido, inclusive no
-- reprocessamento manual) nao e avaliado pela matriz: segue as mesmas exigencias de evidencia da reconciliacao e
-- nunca altera a cobranca. Visualizacao e cancelamento do registro do boleto nao sao situacoes do provedor e
-- continuam na matriz, como na reconciliacao.
CREATE FUNCTION public._apply_asaas_financial_event(p_event uuid)
RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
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
END; $$;
REVOKE ALL ON FUNCTION public._apply_asaas_financial_event(uuid) FROM PUBLIC, anon, authenticated, service_role;

-- Evento pendente recebido antes da consulta oficial que acabou de ser aplicada (cobranca ja bloqueada pela RPC).
-- A matriz normal NAO e reaplicada e esta funcao nunca escreve valor nem situacao na cobranca. O evento so e
-- concluido quando o estado oficial projetado comprova a situacao que ele declara:
--   confirmacao: pagamento registrado com o mesmo valor pago;
--   recebimento: liquidacao registrada (pagamento apenas confirmado NAO esclarece o recebimento);
--   estorno integral: cobranca estornada e total devolvido igual ao valor efetivamente pago;
--   estorno parcial: lista oficial completa nesta consulta E total devolvido registrado, menor que o valor pago,
--                    E total declarado pela propria notificacao coberto por esse total registrado. A lista completa
--                    sozinha nao esclarece, e o total de um estorno anterior nao comprova a notificacao que nao
--                    declara total algum: ela continua pendente. Devolucao integral comprovada (cobranca estornada
--                    e total devolvido igual ao valor pago) esclarece qualquer estorno parcial.
-- Evidencia insuficiente: o evento continua pendente e recuperavel. Evidencia contraditoria: o evento fica retido
-- para analise (continua reprocessavel). Nenhum valor e presumido: so se comparam valores ja comprovados.
CREATE FUNCTION public._settle_asaas_financial_event_by_snapshot(p_event uuid, p_charge uuid, p_refunds_complete boolean)
RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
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
END; $$;
REVOKE ALL ON FUNCTION public._settle_asaas_financial_event_by_snapshot(uuid, uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;

-- Falha de processamento nao perde o evento: tudo o que o processamento fez e desfeito e o evento fica em erro,
-- recuperavel, com nova tentativa agendada. A persistencia inicial (outra transacao) nao e afetada.
CREATE FUNCTION public._process_asaas_financial_event(p_event uuid, p_charge uuid, p_refunds_complete boolean)
RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  BEGIN
    IF p_charge IS NULL THEN
      RETURN public._apply_asaas_financial_event(p_event);
    END IF;
    RETURN public._settle_asaas_financial_event_by_snapshot(p_event, p_charge, p_refunds_complete);
  EXCEPTION WHEN OTHERS THEN
    RETURN public._finish_asaas_financial_event(p_event, 'error', 'PROCESSING_FAILED', NULL, false);
  END;
END; $$;
REVOKE ALL ON FUNCTION public._process_asaas_financial_event(uuid, uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;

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
  RETURN public._process_asaas_financial_event(p_event_row_id, NULL, false);
END; $$;
REVOKE ALL ON FUNCTION public.process_asaas_financial_webhook_event(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_asaas_financial_webhook_event(uuid,uuid) TO service_role;

-- 5.3 Recuperacao dos eventos pendentes da loja, em lotes limitados (no maximo 50) e com progresso: entram no
-- lote primeiro os eventos com menos tentativas e ja vencidos na agenda, de modo que um evento permanentemente
-- pendente nunca impede o exame dos seguintes; dentro do lote vale a ordem em que o provedor criou os eventos.
-- Uma recuperacao por loja de cada vez (as demais respondem 'busy' sem esperar). p_ignore_schedule e o caminho
-- administrativo: examina tambem os eventos ainda em espera. Devolve os pagamentos que pedem o estado oficial.
CREATE FUNCTION public.recover_asaas_financial_webhook_events(p_store_id uuid, p_limit integer, p_include_held boolean, p_ignore_schedule boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE r record; v_result jsonb; v_examined integer := 0; v_final integer := 0; v_changed integer := 0;
  v_now timestamptz := clock_timestamp(); v_reconcile text[] := ARRAY[]::text[]; v_remaining integer;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  IF NOT pg_try_advisory_xact_lock(hashtextextended('asaas_financial_recovery:' || p_store_id::text, 0)) THEN
    RETURN jsonb_build_object('state', 'busy');
  END IF;
  FOR r IN SELECT q.id FROM (
             SELECT id, event_created_at, received_at FROM public.asaas_financial_webhook_events
             WHERE store_id = p_store_id AND environment = 'sandbox'
               AND ((processing_status IN ('received', 'error')
                     AND (coalesce(p_ignore_schedule, false) OR next_attempt_at IS NULL OR next_attempt_at <= v_now))
                    OR (coalesce(p_include_held, false) AND processing_status = 'held'))
             ORDER BY attempts, next_attempt_at NULLS FIRST, received_at, id
             LIMIT least(greatest(coalesce(p_limit, 25), 1), 50)) q
           ORDER BY q.event_created_at NULLS LAST, q.received_at, q.id LOOP
    v_result := public._process_asaas_financial_event(r.id, NULL, false);
    v_examined := v_examined + 1;
    IF v_result->>'state' IN ('processed', 'ignored', 'final') THEN v_final := v_final + 1; END IF;
    IF coalesce((v_result->>'changed')::boolean, false) THEN v_changed := v_changed + 1; END IF;
    IF v_result->>'state' = 'reconciliation_required' AND v_result->>'paymentId' IS NOT NULL
       AND NOT (v_result->>'paymentId' = ANY (v_reconcile)) THEN
      v_reconcile := v_reconcile || (v_result->>'paymentId');
    END IF;
  END LOOP;
  SELECT count(*) INTO v_remaining FROM public.asaas_financial_webhook_events
    WHERE store_id = p_store_id AND environment = 'sandbox' AND processing_status IN ('received', 'error')
      AND (next_attempt_at IS NULL OR next_attempt_at <= clock_timestamp());
  RETURN jsonb_build_object('state', 'recovered', 'examined', v_examined, 'finished', v_final, 'changed', v_changed,
                            'reconcile', to_jsonb(v_reconcile), 'remaining', v_remaining);
END; $$;
REVOKE ALL ON FUNCTION public.recover_asaas_financial_webhook_events(uuid,integer,boolean,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.recover_asaas_financial_webhook_events(uuid,integer,boolean,boolean) TO service_role;

-- 5.4 Lojas Sandbox com eventos pendentes ja vencidos na agenda, para a recuperacao interna que nao depende da
-- chegada de novos Webhooks. Somente leitura. Nenhum agendamento e criado por esta migration.
CREATE FUNCTION public.list_asaas_financial_recovery_stores(p_limit integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  RETURN jsonb_build_object('state', 'listed', 'stores', (
    SELECT coalesce(jsonb_agg(q.store_id ORDER BY q.first_due, q.store_id), '[]'::jsonb) FROM (
      SELECT store_id, min(coalesce(next_attempt_at, received_at)) AS first_due
      FROM public.asaas_financial_webhook_events
      WHERE environment = 'sandbox' AND processing_status IN ('received', 'error')
        AND (next_attempt_at IS NULL OR next_attempt_at <= clock_timestamp())
      GROUP BY store_id ORDER BY 2, 1
      LIMIT least(greatest(coalesce(p_limit, 20), 1), 100)) q));
END; $$;
REVOKE ALL ON FUNCTION public.list_asaas_financial_recovery_stores(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.list_asaas_financial_recovery_stores(integer) TO service_role;

-- 5.5 Inicio de uma consulta ao estado oficial: marca o instante e devolve a revisao sob a qual o estado lido
-- podera ser aplicado. Qualquer mudanca posterior da cobranca, ou outro inicio de consulta, invalida esta revisao.
CREATE FUNCTION public.begin_asaas_charge_reconciliation(p_store_id uuid, p_payment_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; ch public.store_charges%ROWTYPE; v_revision bigint;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL OR p_payment_id IS NULL OR p_payment_id !~ '^pay_[A-Za-z0-9]{6,64}$' THEN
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
REVOKE ALL ON FUNCTION public.begin_asaas_charge_reconciliation(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.begin_asaas_charge_reconciliation(uuid,text) TO service_role;

-- 5.6 Aplicacao do estado oficial do pagamento, lido pelo backend com a credencial da subconta depois de 5.5.
-- Recusa o estado lido sob outra revisao (operacao concorrente). So projeta a situacao quando identidade, termos
-- e coerencia correspondem e a transicao e permitida; nunca regride. Valor pago: o informado pelo provedor.
-- Estorno: somente o total da lista oficial completa de estornos concluidos (officialRefunds.complete), nunca o
-- valor original, nunca uma lista parcial. A cobranca so e classificada como estornada quando esse total e
-- exatamente o valor efetivamente pago; total menor nao altera nada e a consulta pode ser repetida. O estorno de
-- pagamento ainda nao registrado localmente projeta antes apenas o registro do pagamento (confirmacao): a
-- liquidacao bancaria nunca e presumida. Completa informacoes ausentes mesmo sem mudanca de situacao.
CREATE FUNCTION public.apply_asaas_charge_provider_snapshot(p_store_id uuid, p_payment_id text, p_snapshot jsonb, p_expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE a public.store_asaas_accounts%ROWTYPE; ch public.store_charges%ROWTYPE; r record;
  v_verdict text; v_cur text; v_new text; v_status text; v_refund numeric; v_now timestamptz; v_changed boolean;
  v_events integer := 0; v_later integer; v_net numeric; v_paid numeric; v_refs jsonb; v_complete boolean := false; v_done numeric; v_via_confirmed boolean;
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
REVOKE ALL ON FUNCTION public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint) TO service_role;

-- ----------------------------------------------------------------------------
-- 6. FAIL CLOSED E CONTROLE C1: privilegios e estrutura exatamente os pretendidos, na mesma transacao (padrao das
-- secoes 10, 10b e 11 da migration 0098 e 4 e 5 da migration 0099). Nenhum papel e assumido e nenhum papel,
-- vinculo, atributo ou privilegio protegido e alterado. As condicoes sobre os papeis administrados pela plataforma
-- nao podem ser escritas aqui (uma migration nao pode cita-los): sao conferidas, somente leitura, fora desta
-- transacao, antes e depois da aplicacao (docs/asaas-phase62-0100-pre-conference.sql e -post-conference.sql).
-- Esta secao prova estrutura, nao comportamento.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_priv text; v_role text; v_fn oid; v_bad text; v_rel regclass;
  v_table constant regclass := 'public.asaas_financial_webhook_events'::regclass;
  v_charges constant regclass := 'public.store_charges'::regclass;
  v_tables constant regclass[] := ARRAY['public.asaas_financial_webhook_events'::regclass, 'public.store_charges'::regclass];
  v_none constant name[] := ARRAY['anon', 'authenticated', 'authenticator'];
  v_app constant name[] := ARRAY['anon', 'authenticated', 'authenticator', 'service_role'];
  v_safe constant text[] := ARRAY['search_path=pg_catalog, public, pg_temp'];
  v_first constant text := 'a00_asaas_financial_writer_';
  v_guard constant regprocedure := 'public._guard_asaas_financial_writer()'::regprocedure;
  v_assert constant regprocedure := 'public._assert_asaas_financial_executor()'::regprocedure;
  v_rpcs constant oid[] := ARRAY[
    'public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text)'::regprocedure::oid,
    'public.process_asaas_financial_webhook_event(uuid,uuid)'::regprocedure::oid,
    'public.recover_asaas_financial_webhook_events(uuid,integer,boolean,boolean)'::regprocedure::oid,
    'public.list_asaas_financial_recovery_stores(integer)'::regprocedure::oid,
    'public.begin_asaas_charge_reconciliation(uuid,text)'::regprocedure::oid,
    'public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)'::regprocedure::oid
  ];
  v_internal constant oid[] := ARRAY[
    'public._guard_store_charge_financial_projection()'::regprocedure::oid,
    'public._guard_asaas_financial_event()'::regprocedure::oid,
    'public._asaas_financial_event_kind(text)'::regprocedure::oid,
    'public._asaas_charge_transition_allowed(text,text)'::regprocedure::oid,
    'public._asaas_money(text)'::regprocedure::oid,
    'public._asaas_date(text)'::regprocedure::oid,
    'public._asaas_charge_payload_verdict(uuid,jsonb)'::regprocedure::oid,
    'public._asaas_event_status_verdict(text,jsonb)'::regprocedure::oid,
    'public._finish_asaas_financial_event(uuid,text,text,uuid,boolean)'::regprocedure::oid,
    'public._apply_asaas_financial_event(uuid)'::regprocedure::oid,
    'public._settle_asaas_financial_event_by_snapshot(uuid,uuid,boolean)'::regprocedure::oid,
    'public._process_asaas_financial_event(uuid,uuid,boolean)'::regprocedure::oid
  ];
  -- Protecoes compartilhadas das migrations 0098/0099 das quais esta fase depende, com o corpo que foi homologado.
  v_shared constant oid[] := ARRAY[v_guard::oid, v_assert::oid,
    'public._block_asaas_financial_truncate()'::regprocedure::oid,
    'public._guard_store_charge_integrity()'::regprocedure::oid];
BEGIN
  -- 6.1 Um unico dono: os Controles A e B comparam o executor com o dono das tabelas financeiras.
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = v_charges;
  IF v_owner IS NULL OR EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND relowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_rpcs || v_internal || v_shared) AND proowner <> v_owner) THEN
    RAISE EXCEPTION 'ASAAS_0100_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;

  -- 6.2 Tabelas. Concessoes diretas alem das do dono: nunca repassaveis, nunca para PUBLIC, nunca por coluna
  -- (inclusive nas colunas novas de store_charges), nunca diferentes de SELECT ou INSERT; anon, authenticated e
  -- authenticator nada; service_role apenas SELECT. Privilegios efetivos (diretos ou herdados por qualquer
  -- vinculo): nenhum papel alem do dono e de superusuarios tem UPDATE, DELETE, TRUNCATE, REFERENCES ou TRIGGER;
  -- nenhum papel da aplicacao tem INSERT.
  FOREACH v_rel IN ARRAY v_tables LOOP
    FOREACH v_priv IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE'] LOOP
      IF NOT has_table_privilege(v_owner, v_rel, v_priv) THEN
        RAISE EXCEPTION 'ASAAS_0100_OWNER_PRIVILEGES_MISSING' USING ERRCODE = '42501';
      END IF;
    END LOOP;
    IF (SELECT relacl IS NULL FROM pg_class WHERE oid = v_rel)
       OR EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
                  WHERE c.oid = v_rel AND a.grantee <> v_owner
                    AND (a.is_grantable OR a.privilege_type NOT IN ('SELECT', 'INSERT') OR a.grantee = 0
                         OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none))
                         OR (a.grantee = 'service_role'::regrole AND a.privilege_type <> 'SELECT')))
       OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = v_rel AND attacl IS NOT NULL)
       OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none) AND has_table_privilege(r.oid, v_rel, 'SELECT')) THEN
      RAISE EXCEPTION 'ASAAS_0100_UNEXPECTED_TABLE_PRIVILEGE' USING ERRCODE = '42501', DETAIL = v_rel::text;
    END IF;
    FOR v_role IN SELECT r.rolname FROM pg_roles r WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> v_owner LOOP
      FOREACH v_priv IN ARRAY ARRAY['UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] LOOP
        IF has_table_privilege(v_role, v_rel, v_priv) THEN
          RAISE EXCEPTION 'ASAAS_0100_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501', DETAIL = v_rel::text;
        END IF;
      END LOOP;
    END LOOP;
    FOREACH v_role IN ARRAY v_app LOOP
      IF has_table_privilege(v_role, v_rel, 'INSERT') THEN
        RAISE EXCEPTION 'ASAAS_0100_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501', DETAIL = v_rel::text;
      END IF;
    END LOOP;
    IF NOT has_table_privilege('service_role', v_rel, 'SELECT') THEN
      RAISE EXCEPTION 'ASAAS_0100_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;

  -- 6.3 EXECUTE, direto e efetivo: nada repassavel, nada para PUBLIC, anon, authenticated ou authenticator;
  -- service_role apenas nas seis RPCs e em nenhuma funcao interna ou protecao compartilhada.
  FOREACH v_fn IN ARRAY v_rpcs || v_internal || v_shared LOOP
    IF (SELECT proacl IS NULL FROM pg_proc WHERE oid = v_fn)
       OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a
                  WHERE p.oid = v_fn AND a.grantee <> v_owner
                    AND (a.is_grantable OR a.grantee = 0
                         OR a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_none))
                         OR (a.grantee = 'service_role'::regrole AND v_fn <> ALL (v_rpcs))))
       OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_none) AND has_function_privilege(r.oid, v_fn, 'EXECUTE'))
       OR has_function_privilege('service_role', v_fn, 'EXECUTE') <> (v_fn = ANY (v_rpcs)) THEN
      RAISE EXCEPTION 'ASAAS_0100_UNEXPECTED_FUNCTION_PRIVILEGE' USING ERRCODE = '42501', DETAIL = v_fn::regprocedure::text;
    END IF;
  END LOOP;

  -- 6.4 Atributos das funcoes. As seis RPCs: SECURITY DEFINER, PL/pgSQL, search_path seguro como unica
  -- configuracao, retorno jsonb unico, nao leakproof, e a assertiva de executor antes de qualquer outra instrucao;
  -- so a listagem (somente leitura) e STABLE, as demais VOLATILE. As funcoes internas nunca sao SECURITY DEFINER,
  -- tem o search_path seguro e nenhuma e leakproof. Gatilhos devolvem trigger.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p
    WHERE (p.oid = ANY (v_rpcs) AND NOT (p.prosecdef AND p.proconfig = v_safe AND p.prokind = 'f' AND NOT p.proretset
             AND NOT p.proleakproof AND p.prorettype = 'jsonb'::regtype
             AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
             AND p.provolatile = CASE WHEN p.oid = 'public.list_asaas_financial_recovery_stores(integer)'::regprocedure THEN 's' ELSE 'v' END
             AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_financial_executor\(\);'))
       OR (p.oid = ANY (v_internal) AND (p.prosecdef OR p.proconfig IS DISTINCT FROM v_safe OR p.proleakproof OR p.prokind <> 'f'
             OR p.prolang NOT IN (SELECT oid FROM pg_language WHERE lanname IN ('plpgsql', 'sql'))
             OR (p.proname LIKE '\_guard\_%') <> (p.prorettype = 'trigger'::regtype)));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_FUNCTION_NOT_SAFE' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 6.5 Protecoes compartilhadas: existem como homologadas (mesmo corpo), executam com os privilegios do executor
  -- real (nunca SECURITY DEFINER), PL/pgSQL, search_path seguro, e ainda contem a recusa.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p
    WHERE p.oid = ANY (v_shared)
      AND (p.prosecdef OR p.proconfig IS DISTINCT FROM v_safe
           OR p.prolang <> (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
           OR md5(p.prosrc) <> CASE p.oid
                WHEN v_guard::oid THEN '577b298757ad8e20a959ccbb646d12ca'
                WHEN v_assert::oid THEN 'a2247a174d50bbc1588bf4f79d6f582a'
                WHEN 'public._block_asaas_financial_truncate()'::regprocedure::oid THEN '5c8d781a22072e8e27f69edc620f17b8'
                ELSE '19f52adb1e76675558281b5911bb1a6a' END
           OR (p.oid = v_guard AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED''%')
           OR (p.oid = v_assert AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED''%'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_SHARED_PROTECTION_NOT_AS_EXPECTED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 6.6 RLS ativo nas duas tabelas e nenhuma politica.
  IF EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND NOT relrowsecurity)
     OR EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = ANY (v_tables)) THEN
    RAISE EXCEPTION 'ASAAS_0100_RLS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 6.7 Gatilhos exatamente como criados: tabela, funcao, nivel, momento, eventos, ativos, sem condicao, sem lista
  -- de colunas, sem restricao associada e sem heranca (bits de tgtype: 1 linha, 2 before, 4 insert, 8 delete,
  -- 16 update, 32 truncate). O conjunto de cada tabela e exatamente o esperado.
  SELECT string_agg(e.rel::text || '.' || e.name, ', ') INTO v_bad
    FROM (VALUES
      (v_table, v_first || 'row', v_guard::oid, 31),
      (v_table, v_first || 'stmt', v_guard::oid, 62),
      (v_table, 'trg_asaas_financial_event_integrity', 'public._guard_asaas_financial_event()'::regprocedure::oid, 31),
      (v_table, 'trg_asaas_financial_webhook_events_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure::oid, 34),
      (v_charges, v_first || 'row', v_guard::oid, 31),
      (v_charges, v_first || 'stmt', v_guard::oid, 46),
      (v_charges, 'trg_store_charge_financial_projection', 'public._guard_store_charge_financial_projection()'::regprocedure::oid, 23),
      (v_charges, 'trg_store_charge_integrity', 'public._guard_store_charge_integrity()'::regprocedure::oid, 31),
      (v_charges, 'trg_store_charges_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure::oid, 34)
    ) e(rel, name, fn, typ)
    WHERE NOT EXISTS (SELECT 1 FROM pg_trigger g
      WHERE g.tgrelid = e.rel AND g.tgname = e.name AND g.tgfoid = e.fn AND g.tgtype = e.typ
        AND g.tgenabled = 'O' AND NOT g.tgisinternal AND g.tgqual IS NULL AND g.tgattr::text = ''
        AND g.tgconstraint = 0 AND g.tgparentid = 0);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_PROTECTION_TRIGGER_NOT_AS_EXPECTED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  IF (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = v_table AND NOT g.tgisinternal) <> 4
     OR (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = v_charges AND NOT g.tgisinternal) <> 7
     OR (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = v_charges AND NOT g.tgisinternal
           AND g.tgname IN ('trg_store_charges_external_reference', 'trg_store_charges_updated_at')) <> 2 THEN
    RAISE EXCEPTION 'ASAAS_0100_UNEXPECTED_TRIGGER' USING ERRCODE = '55000';
  END IF;
  -- Nenhum gatilho das duas tabelas esta desligado ou limitado ao modo replica.
  SELECT string_agg(g.tgrelid::regclass::text || '.' || g.tgname, ', ') INTO v_bad FROM pg_trigger g
    WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal AND g.tgenabled NOT IN ('O', 'A');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_TRIGGER_DISABLED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  -- A guarda dispara primeiro: todo outro gatilho das duas tabelas ordena depois dos dois gatilhos da guarda.
  SELECT string_agg(g.tgrelid::regclass::text || '.' || g.tgname, ', ') INTO v_bad FROM pg_trigger g
    WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal
      AND g.tgname NOT IN (v_first || 'row', v_first || 'stmt')
      AND g.tgname::text COLLATE "C" < (v_first || 'stmt') COLLATE "C";
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0100_GUARD_NOT_FIRST' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 6.8 Estrutura criada: as oito colunas, as cinco regras novas e as regras da migration 0098 preservadas.
  IF (SELECT count(*) FROM pg_attribute WHERE attrelid = v_charges AND NOT attisdropped
        AND attname IN ('paid_value', 'refunded_value', 'refunded_at', 'bank_slip_cancelled_at', 'provider_removal_event_at',
                        'provider_state_revision', 'reconciliation_ticket_at', 'provider_state_at')) <> 8
     OR (SELECT count(*) FROM pg_constraint WHERE conrelid = v_charges AND contype = 'c' AND convalidated
           AND conname IN ('store_charges_paid_value_check', 'store_charges_paid_status_check', 'store_charges_refunded_value_check',
                           'store_charges_refunded_status_check', 'store_charges_provider_state_revision_check',
                           'store_charges_authorized_terms_check', 'store_charges_original_value_exact_check',
                           'store_charges_value_exact_check', 'store_charges_net_value_exact_check',
                           'store_charges_fee_amount_exact_check', 'store_charges_currency_check', 'store_charges_lifecycle_check')) <> 12
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = v_table AND conname = 'asaas_financial_webhook_events_environment_check'
                      AND pg_get_constraintdef(oid) = 'CHECK ((environment = ''sandbox''::text))') THEN
    RAISE EXCEPTION 'ASAAS_0100_STRUCTURE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 6.9 A unica origem operacional aceita: papel de login authenticator trocado para service_role.
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper)
     OR NOT pg_has_role('authenticator', 'service_role', 'SET') THEN
    RAISE EXCEPTION 'ASAAS_0100_API_PATH_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
