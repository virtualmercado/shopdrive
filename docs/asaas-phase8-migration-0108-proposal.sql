-- ============================================================================
-- ASAAS FASE 8 - MIGRATION 0108 - REMUNERACAO DA SHOPDRIVE POR SPLIT DE BOLETOS
-- PROPOSTA. Nao aplicar sem aprovacao expressa do SHA-256 deste arquivo.
-- ============================================================================
-- O que muda:
--   A. Acordo de taxa por loja: tabela nova asaas_split_fee_agreements. Um valor fixo em reais por boleto liquidado,
--      definido somente pelo Master, com o registro do acordo com o lojista. Nenhum valor padrao: sem acordo ativo
--      nao existe taxa. Historico: um acordo nunca e alterado nem apagado, apenas encerrado.
--   B. Regra de Split da cobranca: tabela nova store_charge_splits, uma linha por cobranca, com o acordo, o valor
--      fixo e a impressao digital (SHA-256) da carteira de destino vigentes na emissao. Depois do inicio do envio
--      os termos nunca mudam, mesmo que a taxa da loja mude. A carteira nunca e gravada: vem da configuracao do backend.
--   C. Emissao pelo lojista: a autorizacao de envio (0104) so e criada, e so e consumida, com a regra de Split da
--      cobranca vinculada a um acordo ativo. Sem isso a emissao e recusada; nao existe cobranca alternativa.
--      O caminho de homologacao do Master, ja encerrado, nao e alterado.
--   D. Remuneracao: prevista, liquidada, cancelada, estornada ou em divergencia, somente pela lista oficial de
--      Splits lida do provedor, sob revisao (uma leitura antiga nunca substitui uma mais nova). Nenhuma tarifa e
--      inferida. Pedido, estoque e cobranca nao sao tocados por estas funcoes.
--   E. Notificacoes de Split (PAYMENT_SPLIT_*): passam a ser reconhecidas como informativas (sem efeito financeiro
--      na cobranca). E a unica funcao existente alterada: _asaas_financial_event_kind, texto aplicado mais quatro linhas.
--   F. Leituras: taxa e valores comprovados para o lojista; configuracao e indicadores para o Master.
-- Sandbox apenas. Nenhum dado existente e alterado: nenhuma cobranca, pedido, evento, pagador ou autorizacao.
-- Nenhuma coluna de tabela existente e criada, alterada ou removida. Um gatilho novo em asaas_charge_send_authorizations.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. PRECONDICAO: o estado aprovado, exatamente. Qualquer divergencia aborta sem alterar nada.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF to_regclass('public.asaas_split_fee_agreements') IS NOT NULL OR to_regclass('public.store_charge_splits') IS NOT NULL
     OR to_regprocedure('public.bind_asaas_charge_split(uuid,uuid,text,uuid,uuid,uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0108_ALREADY_APPLIED' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
      ('public._asaas_financial_event_kind(text)', '4181a06fc3e829dad6571a73042a8e6d'),
      ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a'),
      ('public._assert_asaas_admin_executor()', '673a7118ec2e51728ee4a22bc0ae7d31'),
      ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca'),
      ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8')) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND NOT p.prosecdef AND p.proowner = v_owner);
  IF v_owner IS NULL OR v_bad IS NOT NULL
     OR to_regprocedure('public._guard_asaas_core_writer()') IS NULL
     OR to_regprocedure('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)') IS NULL
     OR to_regprocedure('public._asaas_money(text)') IS NULL
     OR to_regprocedure('public.merchant_authorize_asaas_charge_send(uuid,uuid,text,uuid,uuid,text,uuid,text,timestamptz)') IS NULL
     OR to_regprocedure('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)') IS NULL
     OR to_regprocedure('public.get_my_asaas_receivables_access()') IS NULL
     OR to_regprocedure('public.admin_get_asaas_baas_overview()') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0108_DEPENDENCY_NOT_AS_EXPECTED: %', coalesce(v_bad, '0107') USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgname = 'trg_asaas_charge_send_auth_split')
     OR EXISTS (SELECT 1 FROM unnest(ARRAY['public.store_charges', 'public.store_asaas_accounts', 'public.asaas_charge_send_authorizations']) t(n)
                WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity)) THEN
    RAISE EXCEPTION 'ASAAS_0108_STRUCTURE_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  -- Travas operacionais como aprovadas: nenhuma loja autorizada a emitir, nenhuma subconta fora do Sandbox e
  -- nenhuma autorizacao de envio em aberto (uma emissao em andamento nao pode atravessar a mudanca de regra).
  IF EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled)
     OR EXISTS (SELECT 1 FROM public.store_asaas_accounts WHERE environment <> 'sandbox')
     OR EXISTS (SELECT 1 FROM public.asaas_charge_send_authorizations WHERE enabled AND consumed_at IS NULL AND expires_at > clock_timestamp()) THEN
    RAISE EXCEPTION 'ASAAS_0108_LOCKS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 1. Estrutura
-- ----------------------------------------------------------------------------
CREATE TABLE public.asaas_split_fee_agreements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  environment text NOT NULL,
  store_asaas_account_id uuid NOT NULL REFERENCES public.store_asaas_accounts(id) ON DELETE RESTRICT,
  fee_value numeric(12,2) NOT NULL,
  agreement_note text NOT NULL,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  revoked_by uuid,
  revoke_reason text,
  CONSTRAINT asaas_split_fee_agreements_environment_check CHECK (environment = 'sandbox'),
  CONSTRAINT asaas_split_fee_agreements_fee_check CHECK (fee_value BETWEEN 0.01 AND 9999.99),
  CONSTRAINT asaas_split_fee_agreements_note_check CHECK (
    agreement_note = btrim(agreement_note) AND char_length(agreement_note) BETWEEN 10 AND 500 AND agreement_note !~ '[[:cntrl:]]'),
  CONSTRAINT asaas_split_fee_agreements_revoke_check CHECK (
    (revoked_at IS NULL AND revoked_by IS NULL AND revoke_reason IS NULL)
    OR (revoked_at IS NOT NULL AND revoked_by IS NOT NULL AND revoke_reason = btrim(revoke_reason)
        AND char_length(revoke_reason) BETWEEN 10 AND 500 AND revoke_reason !~ '[[:cntrl:]]'))
);
COMMENT ON TABLE public.asaas_split_fee_agreements IS 'Taxa tecnologica fixa em reais por boleto Asaas liquidado, acordada com cada loja e definida somente pelo Master. Historico: um acordo nunca e alterado nem apagado, apenas encerrado. Sem acordo ativo nao existe taxa nem emissao pelo lojista.';
COMMENT ON COLUMN public.asaas_split_fee_agreements.agreement_note IS 'Registro do acordo com o lojista (quem, quando, por qual meio), informado pelo Master.';
-- No maximo um acordo ativo por loja e ambiente.
CREATE UNIQUE INDEX idx_asaas_split_fee_agreements_active ON public.asaas_split_fee_agreements (store_id, environment) WHERE revoked_at IS NULL;
CREATE INDEX idx_asaas_split_fee_agreements_store ON public.asaas_split_fee_agreements (store_id, environment, created_at DESC);
CREATE INDEX idx_asaas_split_fee_agreements_account ON public.asaas_split_fee_agreements (store_asaas_account_id);
ALTER TABLE public.asaas_split_fee_agreements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.asaas_split_fee_agreements FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE public.store_charge_splits (
  store_charge_id uuid PRIMARY KEY REFERENCES public.store_charges(id) ON DELETE RESTRICT,
  store_id uuid NOT NULL,
  environment text NOT NULL,
  store_asaas_account_id uuid NOT NULL,
  agreement_id uuid NOT NULL REFERENCES public.asaas_split_fee_agreements(id) ON DELETE RESTRICT,
  fixed_value numeric(12,2) NOT NULL,
  wallet_fingerprint text NOT NULL,
  bound_by uuid NOT NULL,
  bound_at timestamptz NOT NULL DEFAULT now(),
  status text NOT NULL DEFAULT 'expected',
  status_code text,
  provider_split_id text,
  provider_status text,
  provider_total_value numeric(12,2),
  settled_value numeric(12,2),
  refunded_value numeric(12,2),
  read_revision bigint NOT NULL DEFAULT 0,
  read_ticket_at timestamptz,
  evidence_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT store_charge_splits_environment_check CHECK (environment = 'sandbox'),
  CONSTRAINT store_charge_splits_value_check CHECK (fixed_value BETWEEN 0.01 AND 9999.99),
  CONSTRAINT store_charge_splits_wallet_check CHECK (wallet_fingerprint ~ '^[a-f0-9]{64}$'),
  CONSTRAINT store_charge_splits_status_check CHECK (status IN ('expected', 'settled', 'cancelled', 'refunded', 'divergent')),
  CONSTRAINT store_charge_splits_code_check CHECK (status_code IS NULL OR status_code ~ '^[A-Z_]{3,60}$'),
  CONSTRAINT store_charge_splits_divergent_check CHECK (status <> 'divergent' OR status_code IS NOT NULL),
  CONSTRAINT store_charge_splits_provider_id_check CHECK (provider_split_id IS NULL OR provider_split_id ~ '^[\x21-\x7e]{1,100}$'),
  CONSTRAINT store_charge_splits_provider_status_check CHECK (provider_status IS NULL OR provider_status ~ '^[A-Z][A-Z0-9_]{0,59}$'),
  CONSTRAINT store_charge_splits_money_check CHECK (
    (provider_total_value IS NULL OR provider_total_value BETWEEN 0 AND 99999999.99)
    AND (settled_value IS NULL OR settled_value BETWEEN 0.01 AND 9999.99)
    AND (refunded_value IS NULL OR refunded_value BETWEEN 0.01 AND 9999.99)),
  -- Liquidada exige o valor oficial; valor devolvido so existe na estornada.
  CONSTRAINT store_charge_splits_settled_check CHECK (status <> 'settled' OR settled_value IS NOT NULL),
  CONSTRAINT store_charge_splits_refunded_check CHECK (refunded_value IS NULL OR status = 'refunded')
);
COMMENT ON TABLE public.store_charge_splits IS 'Regra de Split de uma cobranca Asaas (remuneracao da ShopDrive): acordo, valor fixo e impressao digital da carteira vigentes na emissao, imutaveis depois do inicio do envio. A situacao so muda pela lista oficial de Splits do provedor.';
COMMENT ON COLUMN public.store_charge_splits.status IS 'expected (prevista), settled (liquidada, com o valor oficial), cancelled (cancelada pelo provedor ou cobranca removida), refunded (estornada), divergent (em divergencia: ver status_code).';
COMMENT ON COLUMN public.store_charge_splits.wallet_fingerprint IS 'SHA-256 da carteira de destino usada na emissao. A carteira em si nunca e gravada.';
CREATE INDEX idx_store_charge_splits_store ON public.store_charge_splits (store_id, environment, status);
CREATE INDEX idx_store_charge_splits_agreement ON public.store_charge_splits (agreement_id);
ALTER TABLE public.store_charge_splits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_charge_splits FROM PUBLIC, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Guardas das duas tabelas
-- ----------------------------------------------------------------------------
CREATE FUNCTION public._guard_asaas_split_fee_agreement() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ASAAS_SPLIT_AGREEMENT_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.revoked_at IS NOT NULL OR NOT EXISTS (SELECT 1 FROM public.store_asaas_accounts a WHERE a.id = NEW.store_asaas_account_id
                                                   AND a.store_id = NEW.store_id AND a.environment = NEW.environment) THEN
      RAISE EXCEPTION 'ASAAS_SPLIT_AGREEMENT_SCOPE_BLOCKED' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  -- A unica alteracao possivel e o encerramento de um acordo ativo.
  IF OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL
     OR ROW(NEW.id, NEW.store_id, NEW.environment, NEW.store_asaas_account_id, NEW.fee_value, NEW.agreement_note, NEW.created_by, NEW.created_at)
        IS DISTINCT FROM ROW(OLD.id, OLD.store_id, OLD.environment, OLD.store_asaas_account_id, OLD.fee_value, OLD.agreement_note, OLD.created_by, OLD.created_at) THEN
    RAISE EXCEPTION 'ASAAS_SPLIT_AGREEMENT_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END; $$;
-- A mesma guarda de escrita das tabelas Asaas administradas pelo Master (0099): somente dentro das funcoes do dono.
CREATE TRIGGER a00_asaas_split_agreement_writer_row BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_split_fee_agreements
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER a00_asaas_split_agreement_writer_stmt BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_split_fee_agreements
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_core_writer();
CREATE TRIGGER trg_asaas_split_fee_agreement_integrity BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_split_fee_agreements
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_split_fee_agreement();
CREATE TRIGGER trg_asaas_split_fee_agreements_no_truncate BEFORE TRUNCATE ON public.asaas_split_fee_agreements
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

CREATE FUNCTION public._guard_store_charge_split() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_unsent boolean;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_SPLIT_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  SELECT c.reservation_state = 'reserved' AND c.send_started_at IS NULL AND c.asaas_payment_id IS NULL INTO v_unsent
    FROM public.store_charges c WHERE c.id = NEW.store_charge_id AND c.store_id = NEW.store_id AND c.environment = NEW.environment
      AND c.store_asaas_account_id = NEW.store_asaas_account_id;
  IF v_unsent IS NULL THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_SPLIT_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' OR ROW(NEW.agreement_id, NEW.fixed_value, NEW.wallet_fingerprint, NEW.bound_by, NEW.bound_at)
                         IS DISTINCT FROM ROW(OLD.agreement_id, OLD.fixed_value, OLD.wallet_fingerprint, OLD.bound_by, OLD.bound_at) THEN
    -- Termos: somente antes do inicio do envio, sempre iguais a um acordo ativo da mesma loja, e sem nenhuma evidencia.
    IF NOT v_unsent OR NEW.status <> 'expected' OR NEW.evidence_at IS NOT NULL OR NEW.provider_split_id IS NOT NULL
       OR NEW.settled_value IS NOT NULL OR NEW.read_revision <> 0
       OR NOT EXISTS (SELECT 1 FROM public.asaas_split_fee_agreements g WHERE g.id = NEW.agreement_id AND g.store_id = NEW.store_id
                        AND g.environment = NEW.environment AND g.store_asaas_account_id = NEW.store_asaas_account_id
                        AND g.revoked_at IS NULL AND g.fee_value = NEW.fixed_value) THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_SPLIT_TERMS_IMMUTABLE' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF TG_OP = 'UPDATE' THEN
    IF ROW(NEW.store_charge_id, NEW.store_id, NEW.environment, NEW.store_asaas_account_id)
       IS DISTINCT FROM ROW(OLD.store_charge_id, OLD.store_id, OLD.environment, OLD.store_asaas_account_id)
       OR NEW.read_revision < OLD.read_revision
       OR (OLD.settled_value IS NOT NULL AND NEW.settled_value IS DISTINCT FROM OLD.settled_value)
       OR (OLD.provider_split_id IS NOT NULL AND NEW.provider_split_id IS DISTINCT FROM OLD.provider_split_id)
       OR (OLD.status = 'refunded' AND ROW(NEW.status, NEW.status_code, NEW.refunded_value, NEW.provider_status, NEW.provider_total_value)
             IS DISTINCT FROM ROW(OLD.status, OLD.status_code, OLD.refunded_value, OLD.provider_status, OLD.provider_total_value))
       OR (OLD.status = 'settled' AND NEW.status IN ('expected', 'cancelled'))
       -- A situacao so muda com evidencia oficial, depois do envio.
       OR (NEW.status <> OLD.status AND (v_unsent OR NEW.evidence_at IS NULL)) THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_SPLIT_INVALID_CHANGE' USING ERRCODE = '22023';
    END IF;
    NEW.updated_at := clock_timestamp();
  END IF;
  RETURN NEW;
END; $$;
CREATE TRIGGER a00_asaas_financial_writer_row BEFORE INSERT OR UPDATE OR DELETE ON public.store_charge_splits
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER a00_asaas_financial_writer_stmt BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.store_charge_splits
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER trg_store_charge_split_integrity BEFORE INSERT OR UPDATE OR DELETE ON public.store_charge_splits
  FOR EACH ROW EXECUTE FUNCTION public._guard_store_charge_split();
CREATE TRIGGER trg_store_charge_splits_no_truncate BEFORE TRUNCATE ON public.store_charge_splits
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- ----------------------------------------------------------------------------
-- 3. Emissao pelo lojista: sem regra de Split vinculada a um acordo ativo, a autorizacao de envio nao nasce nem e consumida.
-- ----------------------------------------------------------------------------
-- Vale para a autorizacao do proprio dono da loja (0104). A autorizacao do Master no caminho de homologacao nao muda.
CREATE FUNCTION public._require_asaas_charge_split() RETURNS trigger
LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
BEGIN
  IF NEW.authorized_by IS DISTINCT FROM NEW.store_id THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND NOT (OLD.consumed_at IS NULL AND NEW.consumed_at IS NOT NULL) THEN RETURN NEW; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.store_charge_splits s JOIN public.asaas_split_fee_agreements g ON g.id = s.agreement_id
                 WHERE s.store_charge_id = NEW.store_charge_id AND s.store_id = NEW.store_id AND s.environment = NEW.environment
                   AND s.store_asaas_account_id = NEW.store_asaas_account_id AND s.status = 'expected' AND s.evidence_at IS NULL
                   AND g.store_id = NEW.store_id AND g.environment = NEW.environment AND g.revoked_at IS NULL
                   AND g.fee_value = s.fixed_value AND s.fixed_value < NEW.value) THEN
    RAISE EXCEPTION 'ASAAS_SPLIT_NOT_CONFIGURED' USING ERRCODE = '55000';
  END IF;
  RETURN NEW;
END; $$;
CREATE TRIGGER trg_asaas_charge_send_auth_split BEFORE INSERT OR UPDATE OF consumed_at ON public.asaas_charge_send_authorizations
  FOR EACH ROW EXECUTE FUNCTION public._require_asaas_charge_split();

-- ----------------------------------------------------------------------------
-- 4. Configuracao pelo Master
-- ----------------------------------------------------------------------------
-- Define a taxa fixa por boleto de uma loja com subconta Sandbox. O acordo ativo anterior e encerrado e fica no historico.
-- Nao altera cobrancas ja emitidas: cada uma guarda a regra vigente na sua emissao.
CREATE FUNCTION public.admin_set_asaas_split_fee(p_store_id uuid, p_fee text, p_agreement_note text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); v_account uuid; v_fee numeric; v_note text; v_cur public.asaas_split_fee_agreements%ROWTYPE; v_id uuid;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  v_note := btrim(coalesce(p_agreement_note, ''));
  -- Valor exato com duas casas decimais; nada e arredondado.
  IF p_store_id IS NULL OR p_fee IS NULL OR p_fee !~ '^[0-9]{1,4}\.[0-9]{2}$' OR p_fee::numeric < 0.01
     OR char_length(v_note) NOT BETWEEN 10 AND 500 OR v_note ~ '[[:cntrl:]]' THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  v_fee := p_fee::numeric;
  SELECT a.id INTO v_account FROM public.store_asaas_accounts a WHERE a.store_id = p_store_id AND a.environment = 'sandbox' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'subaccount_required'); END IF;
  SELECT * INTO v_cur FROM public.asaas_split_fee_agreements WHERE store_id = p_store_id AND environment = 'sandbox' AND revoked_at IS NULL FOR UPDATE;
  IF FOUND AND v_cur.fee_value = v_fee THEN
    RETURN jsonb_build_object('state', 'unchanged', 'agreementId', v_cur.id, 'fee', to_char(v_cur.fee_value, 'FM9990.00'));
  END IF;
  IF FOUND THEN
    UPDATE public.asaas_split_fee_agreements SET revoked_at = clock_timestamp(), revoked_by = v_uid, revoke_reason = 'Substituido por novo acordo de taxa'
      WHERE id = v_cur.id;
  END IF;
  INSERT INTO public.asaas_split_fee_agreements(store_id, environment, store_asaas_account_id, fee_value, agreement_note, created_by)
    VALUES(p_store_id, 'sandbox', v_account, v_fee, v_note, v_uid) RETURNING id INTO v_id;
  RETURN jsonb_build_object('state', 'configured', 'agreementId', v_id, 'fee', to_char(v_fee, 'FM9990.00'), 'replaced', v_cur.id IS NOT NULL);
END; $$;

-- Encerra o acordo ativo. A loja deixa de poder emitir ate um novo acordo; cobrancas ja emitidas nao mudam.
CREATE FUNCTION public.admin_revoke_asaas_split_fee(p_store_id uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); v_reason text; v_id uuid;
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  v_reason := btrim(coalesce(p_reason, ''));
  IF p_store_id IS NULL OR char_length(v_reason) NOT BETWEEN 10 AND 500 OR v_reason ~ '[[:cntrl:]]' THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  UPDATE public.asaas_split_fee_agreements SET revoked_at = clock_timestamp(), revoked_by = v_uid, revoke_reason = v_reason
    WHERE store_id = p_store_id AND environment = 'sandbox' AND revoked_at IS NULL RETURNING id INTO v_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_configured'); END IF;
  RETURN jsonb_build_object('state', 'revoked', 'agreementId', v_id);
END; $$;

-- ----------------------------------------------------------------------------
-- 5. Regra de Split da cobranca (backend, antes da autorizacao de envio)
-- ----------------------------------------------------------------------------
-- Grava, para uma reserva ainda nao enviada, o acordo ativo da loja, o valor fixo e a impressao digital da carteira
-- de destino informada pelo backend. Enquanto o envio nao comecou a regra acompanha o acordo ativo; depois do
-- inicio do envio a resposta e a regra ja gravada, sem alteracao.
CREATE FUNCTION public.bind_asaas_charge_split(p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_charge_id uuid,
  p_attempt_token uuid, p_wallet_fingerprint text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE ch public.store_charges%ROWTYPE; s public.store_charge_splits%ROWTYPE; g public.asaas_split_fee_agreements%ROWTYPE; v_has boolean; v_wallet text;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  IF p_charge_id IS NULL OR p_attempt_token IS NULL OR p_wallet_fingerprint IS NULL OR p_wallet_fingerprint !~ '^[a-f0-9]{64}$' THEN
    RETURN jsonb_build_object('state', 'invalid_input');
  END IF;
  SELECT * INTO ch FROM public.store_charges
    WHERE id = p_charge_id AND store_id = p_store_id AND environment = p_environment AND store_asaas_account_id = p_account_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'not_found'); END IF;
  SELECT * INTO s FROM public.store_charge_splits WHERE store_charge_id = ch.id FOR UPDATE;
  v_has := FOUND;
  IF ch.reservation_state IS DISTINCT FROM 'reserved' OR ch.send_started_at IS NOT NULL OR ch.asaas_payment_id IS NOT NULL THEN
    -- Envio ja iniciado: a regra gravada e a unica valida. Sem regra gravada, nada e criado depois do envio.
    IF NOT v_has THEN RETURN jsonb_build_object('state', 'split_not_bound', 'chargeId', ch.id); END IF;
    RETURN jsonb_build_object('state', 'bound', 'frozen', true, 'chargeId', ch.id, 'agreementId', s.agreement_id,
      'fixedValue', to_char(s.fixed_value, 'FM9990.00'), 'walletMatches', s.wallet_fingerprint = p_wallet_fingerprint);
  END IF;
  IF ch.attempt_token IS DISTINCT FROM p_attempt_token THEN RETURN jsonb_build_object('state', 'stale_attempt', 'chargeId', ch.id); END IF;
  IF ch.billing_type IS DISTINCT FROM 'BOLETO' THEN RETURN jsonb_build_object('state', 'unsupported_billing_type', 'chargeId', ch.id); END IF;
  -- A carteira de destino nunca pode ser a da propria subconta emissora.
  SELECT a.wallet_id INTO v_wallet FROM public.store_asaas_accounts a WHERE a.id = ch.store_asaas_account_id;
  IF nullif(btrim(v_wallet), '') IS NOT NULL AND encode(sha256(convert_to(btrim(v_wallet), 'UTF8')), 'hex') = p_wallet_fingerprint THEN
    RETURN jsonb_build_object('state', 'split_wallet_is_issuer', 'chargeId', ch.id);
  END IF;
  SELECT * INTO g FROM public.asaas_split_fee_agreements
    WHERE store_id = ch.store_id AND environment = ch.environment AND store_asaas_account_id = ch.store_asaas_account_id AND revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'split_not_configured', 'chargeId', ch.id); END IF;
  -- O repasse fixo tem de caber no valor do boleto; o limite pelo valor liquido e aplicado pelo provedor.
  IF g.fee_value >= ch.original_value THEN RETURN jsonb_build_object('state', 'split_exceeds_charge', 'chargeId', ch.id); END IF;
  IF v_has THEN
    UPDATE public.store_charge_splits SET agreement_id = g.id, fixed_value = g.fee_value, wallet_fingerprint = p_wallet_fingerprint,
        bound_by = p_actor, bound_at = clock_timestamp()
      WHERE store_charge_id = ch.id
        AND ROW(agreement_id, fixed_value, wallet_fingerprint) IS DISTINCT FROM ROW(g.id, g.fee_value, p_wallet_fingerprint);
  ELSE
    INSERT INTO public.store_charge_splits(store_charge_id, store_id, environment, store_asaas_account_id, agreement_id, fixed_value, wallet_fingerprint, bound_by)
      VALUES(ch.id, ch.store_id, ch.environment, ch.store_asaas_account_id, g.id, g.fee_value, p_wallet_fingerprint, p_actor);
  END IF;
  RETURN jsonb_build_object('state', 'bound', 'frozen', false, 'chargeId', ch.id, 'agreementId', g.id,
    'fixedValue', to_char(g.fee_value, 'FM9990.00'), 'walletMatches', true);
END; $$;

-- ----------------------------------------------------------------------------
-- 6. Evidencia oficial do Split (backend)
-- ----------------------------------------------------------------------------
-- Inicio de uma leitura oficial: devolve a revisao sob a qual o resultado pode ser aplicado.
CREATE FUNCTION public.begin_asaas_charge_split_read(p_store_id uuid, p_payment_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_charge uuid; s public.store_charge_splits%ROWTYPE; v_revision bigint;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL OR p_payment_id IS NULL OR p_payment_id !~ '^pay_[A-Za-z0-9_]{6,64}$' THEN
    RETURN jsonb_build_object('state', 'invalid_request');
  END IF;
  SELECT c.id INTO v_charge FROM public.store_charges c
    WHERE c.asaas_payment_id = p_payment_id AND c.store_id = p_store_id AND c.environment = 'sandbox';
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'charge_not_linked'); END IF;
  SELECT * INTO s FROM public.store_charge_splits WHERE store_charge_id = v_charge FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'no_split'); END IF;
  IF s.status = 'refunded' THEN RETURN jsonb_build_object('state', 'final', 'status', s.status); END IF;
  UPDATE public.store_charge_splits SET read_revision = read_revision + 1, read_ticket_at = clock_timestamp()
    WHERE store_charge_id = v_charge RETURNING read_revision INTO v_revision;
  RETURN jsonb_build_object('state', 'ready', 'revision', v_revision, 'status', s.status);
END; $$;

-- Aplica a lista oficial de Splits lida do provedor. Formato de p_evidence:
--   { paymentId, deleted (boolean), complete (true), splits: [{ id, walletFingerprint, fixedValue, hasPercentual, totalValue, status }],
--     refundedSplits: null | { complete (boolean), items: [{ id, value, done }] } }
-- Valores em texto com duas casas. Lista incompleta ou ilegivel nao muda nada. Nunca toca a cobranca, o pedido ou o estoque.
CREATE FUNCTION public.apply_asaas_charge_split_evidence(p_store_id uuid, p_payment_id text, p_evidence jsonb, p_expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_charge uuid; s public.store_charge_splits%ROWTYPE; v_items jsonb; m jsonb; v_match integer; v_other integer;
  v_new text; v_code text; v_total numeric; v_pstatus text; v_pid text; v_refunded numeric; v_changed boolean;
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL OR p_payment_id IS NULL OR p_payment_id !~ '^pay_[A-Za-z0-9_]{6,64}$' OR p_expected_revision IS NULL
     OR p_evidence IS NULL OR jsonb_typeof(p_evidence) <> 'object' OR pg_column_size(p_evidence) > 16384 THEN
    RETURN jsonb_build_object('state', 'invalid_request');
  END IF;
  SELECT c.id INTO v_charge FROM public.store_charges c
    WHERE c.asaas_payment_id = p_payment_id AND c.store_id = p_store_id AND c.environment = 'sandbox';
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'charge_not_linked'); END IF;
  SELECT * INTO s FROM public.store_charge_splits WHERE store_charge_id = v_charge FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'no_split'); END IF;
  -- Uma leitura mais nova ja foi iniciada: este resultado e antigo e nao e aplicado.
  IF s.read_revision <> p_expected_revision THEN RETURN jsonb_build_object('state', 'stale_revision'); END IF;
  IF s.status = 'refunded' THEN RETURN jsonb_build_object('state', 'final', 'status', s.status); END IF;
  v_items := p_evidence->'splits';
  IF p_evidence->>'paymentId' IS DISTINCT FROM p_payment_id OR jsonb_typeof(p_evidence->'deleted') IS DISTINCT FROM 'boolean'
     OR p_evidence->'complete' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(v_items) IS DISTINCT FROM 'array' OR jsonb_array_length(v_items) > 20
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_items) i(x) WHERE jsonb_typeof(i.x) <> 'object'
                  OR coalesce(i.x->>'walletFingerprint', '') !~ '^[a-f0-9]{64}$' OR coalesce(i.x->>'status', '') !~ '^[A-Z][A-Z0-9_]{0,59}$'
                  OR coalesce(i.x->>'id', '') !~ '^[\x21-\x7e]{1,100}$' OR jsonb_typeof(i.x->'hasPercentual') IS DISTINCT FROM 'boolean') THEN
    RETURN jsonb_build_object('state', 'incomplete_evidence');
  END IF;
  SELECT count(*) FILTER (WHERE i.x->>'walletFingerprint' = s.wallet_fingerprint), count(*) FILTER (WHERE i.x->>'walletFingerprint' <> s.wallet_fingerprint)
    INTO v_match, v_other FROM jsonb_array_elements(v_items) i(x);
  IF v_match = 1 THEN
    SELECT i.x INTO m FROM jsonb_array_elements(v_items) i(x) WHERE i.x->>'walletFingerprint' = s.wallet_fingerprint;
    v_pid := m->>'id'; v_pstatus := m->>'status'; v_total := public._asaas_money(m->>'totalValue');
  END IF;
  IF v_match = 0 AND v_other = 0 AND (p_evidence->'deleted') = 'true'::jsonb AND s.status IN ('expected', 'cancelled') THEN
    -- Cobranca removida no provedor antes do pagamento, ja sem lista de Splits: a remuneracao prevista deixa de existir.
    v_new := 'cancelled'; v_code := 'CHARGE_CANCELLED';
  ELSIF v_match = 0 THEN
    v_new := 'divergent'; v_code := 'SPLIT_MISSING';
  ELSIF v_match > 1 THEN
    v_new := 'divergent'; v_code := 'SPLIT_DUPLICATED';
  ELSIF v_other > 0 THEN
    v_new := 'divergent'; v_code := 'SPLIT_UNEXPECTED_RECIPIENT';
  ELSIF s.provider_split_id IS NOT NULL AND s.provider_split_id <> v_pid THEN
    v_new := 'divergent'; v_code := 'SPLIT_IDENTITY_CHANGED'; v_pid := NULL;
  ELSIF (m->'hasPercentual') = 'true'::jsonb OR public._asaas_money(m->>'fixedValue') IS DISTINCT FROM s.fixed_value THEN
    v_new := 'divergent'; v_code := 'SPLIT_TERMS_MISMATCH';
  ELSIF v_pstatus = 'REFUNDED' THEN
    v_new := 'refunded';
    -- Valor devolvido: somente a soma comprovada dos estornos concluidos deste Split, na lista oficial completa.
    IF (p_evidence->'refundedSplits'->'complete') = 'true'::jsonb AND jsonb_typeof(p_evidence->'refundedSplits'->'items') = 'array' THEN
      SELECT sum(public._asaas_money(r.x->>'value')) INTO v_refunded FROM jsonb_array_elements(p_evidence->'refundedSplits'->'items') r(x)
        WHERE r.x->>'id' = v_pid AND (r.x->'done') = 'true'::jsonb;
      IF v_refunded IS NOT NULL AND (v_refunded < 0.01 OR v_refunded > s.fixed_value) THEN v_refunded := NULL; END IF;
    END IF;
  ELSIF v_pstatus = 'BLOCKED_BY_VALUE_DIVERGENCE' THEN
    v_new := 'divergent'; v_code := 'SPLIT_BLOCKED_BY_VALUE_DIVERGENCE';
  ELSIF v_pstatus = 'CANCELLED' THEN
    v_new := 'cancelled'; v_code := 'SPLIT_CANCELLED';
  ELSIF v_pstatus = 'DONE' THEN
    IF v_total IS NULL THEN v_new := 'divergent'; v_code := 'SPLIT_VALUE_UNREADABLE';
    ELSIF v_total <> s.fixed_value THEN v_new := 'divergent'; v_code := 'SPLIT_VALUE_MISMATCH';
    ELSIF s.settled_value IS NOT NULL AND s.settled_value <> v_total THEN v_new := 'divergent'; v_code := 'SETTLED_VALUE_CHANGED';
    ELSE v_new := 'settled'; END IF;
  ELSIF v_pstatus IN ('PENDING', 'AWAITING_CREDIT') THEN
    -- Cobranca removida no provedor antes do pagamento: a remuneracao prevista deixa de existir.
    IF (p_evidence->'deleted') = 'true'::jsonb THEN v_new := 'cancelled'; v_code := 'CHARGE_CANCELLED'; ELSE v_new := 'expected'; END IF;
  ELSE
    v_new := 'divergent'; v_code := 'SPLIT_STATUS_UNKNOWN';
  END IF;
  -- Uma remuneracao liquidada nunca volta a prevista ou cancelada: o provedor mostrar isso e uma divergencia.
  IF s.status = 'settled' AND v_new IN ('expected', 'cancelled') THEN
    v_new := 'divergent'; v_code := 'SPLIT_STATE_REGRESSION';
  END IF;
  v_changed := ROW(s.status, s.status_code, s.provider_status, s.provider_total_value, s.refunded_value)
               IS DISTINCT FROM ROW(v_new, v_code, coalesce(v_pstatus, s.provider_status), coalesce(v_total, s.provider_total_value), v_refunded)
               OR (s.provider_split_id IS NULL AND v_pid IS NOT NULL) OR (v_new = 'settled' AND s.settled_value IS NULL);
  UPDATE public.store_charge_splits SET status = v_new, status_code = v_code,
      provider_split_id = coalesce(provider_split_id, v_pid),
      provider_status = coalesce(v_pstatus, provider_status),
      provider_total_value = coalesce(v_total, provider_total_value),
      settled_value = CASE WHEN v_new = 'settled' THEN coalesce(settled_value, v_total) ELSE settled_value END,
      refunded_value = CASE WHEN v_new = 'refunded' THEN v_refunded END,
      evidence_at = clock_timestamp()
    WHERE store_charge_id = v_charge;
  RETURN jsonb_build_object('state', 'applied', 'status', v_new, 'code', v_code, 'changed', v_changed);
END; $$;

-- Pagamentos da loja cuja remuneracao ainda precisa de leitura oficial: cobranca ja liquidada, estornada ou cancelada
-- com a remuneracao ainda prevista, liquidada com a cobranca estornada, ou em divergencia. No maximo uma leitura a
-- cada 30 minutos por cobranca.
CREATE FUNCTION public.list_asaas_split_reads_due(p_store_id uuid, p_limit integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  IF p_store_id IS NULL THEN RETURN jsonb_build_object('state', 'invalid_request'); END IF;
  RETURN jsonb_build_object('state', 'listed', 'payments', coalesce((SELECT jsonb_agg(q.asaas_payment_id ORDER BY q.at NULLS FIRST, q.asaas_payment_id)
    FROM (SELECT c.asaas_payment_id, s.read_ticket_at AS at FROM public.store_charge_splits s JOIN public.store_charges c ON c.id = s.store_charge_id
          WHERE s.store_id = p_store_id AND s.environment = 'sandbox' AND c.asaas_payment_id IS NOT NULL
            AND ((s.status = 'expected' AND c.status IN ('settled', 'refunded', 'cancelled'))
                 OR (s.status = 'settled' AND c.status = 'refunded') OR s.status = 'divergent')
            AND (s.read_ticket_at IS NULL OR s.read_ticket_at < clock_timestamp() - interval '30 minutes')
          ORDER BY s.read_ticket_at NULLS FIRST, c.asaas_payment_id LIMIT least(greatest(coalesce(p_limit, 5), 1), 20)) q), '[]'::jsonb));
END; $$;

-- ----------------------------------------------------------------------------
-- 7. Notificacoes de Split: reconhecidas, sem efeito financeiro na cobranca.
-- ----------------------------------------------------------------------------
-- Texto aplicado (0100) mais as quatro linhas marcadas 0108. A remuneracao so muda pela lista oficial (secao 6).
CREATE OR REPLACE FUNCTION public._asaas_financial_event_kind(p_event_type text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    WHEN 'PAYMENT_SPLIT_DONE' THEN 'informational'   -- 0108
    WHEN 'PAYMENT_SPLIT_CANCELLED' THEN 'informational'   -- 0108
    WHEN 'PAYMENT_SPLIT_DIVERGENCE_BLOCK' THEN 'informational'   -- 0108
    WHEN 'PAYMENT_SPLIT_DIVERGENCE_BLOCK_FINISHED' THEN 'informational'   -- 0108
    ELSE NULL END;
$function$;

-- ----------------------------------------------------------------------------
-- 8. Leituras
-- ----------------------------------------------------------------------------
-- Lojista: taxa acordada e valores comprovados dos boletos Asaas dos proprios pedidos (no maximo 50 pedidos por chamada).
-- A loja e sempre a sessao. Cada valor so aparece quando comprovado pela situacao oficial:
--   asaasFee      tarifa do Asaas = valor pago - valor liquido informado pelo provedor
--   shopdriveFee  remuneracao da ShopDrive efetivamente liquidada
--   netValue      valor liquido da loja = valor liquido informado - remuneracao liquidada (cobranca liquidada)
CREATE FUNCTION public.get_my_asaas_receivables_fees(p_order_ids uuid[])
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT coalesce(public.get_my_asaas_receivables_access(), false) THEN RETURN jsonb_build_object('available', false); END IF;
  IF coalesce(cardinality(p_order_ids), 0) > 50 THEN RETURN jsonb_build_object('available', true, 'state', 'invalid_filter'); END IF;
  RETURN jsonb_build_object('available', true, 'state', 'listed',
    'agreedFee', (SELECT to_char(g.fee_value, 'FM9990.00') FROM public.asaas_split_fee_agreements g
                  WHERE g.store_id = v_uid AND g.environment = 'sandbox' AND g.revoked_at IS NULL),
    'rows', coalesce((SELECT jsonb_agg(jsonb_build_object('orderId', c.order_id,
        'agreedFee', CASE WHEN s.store_charge_id IS NOT NULL THEN to_char(s.fixed_value, 'FM9990.00') END,
        'remuneration', s.status,
        'asaasFee', CASE WHEN c.status IN ('confirmed', 'settled', 'refunded') AND c.paid_value IS NOT NULL AND c.net_value IS NOT NULL
                              AND c.paid_value >= c.net_value THEN to_char(c.paid_value - c.net_value, 'FM99999990.00') END,
        'shopdriveFee', CASE WHEN s.status = 'settled' THEN to_char(s.settled_value, 'FM9990.00') END,
        'netValue', CASE WHEN c.status = 'settled' AND c.net_value IS NOT NULL AND (s.store_charge_id IS NULL OR s.status = 'settled')
                              AND c.net_value >= coalesce(s.settled_value, 0)
                         THEN to_char(c.net_value - coalesce(s.settled_value, 0), 'FM99999990.00') END) ORDER BY c.order_id)
      FROM public.store_charges c JOIN public.orders o ON o.id = c.order_id AND o.store_owner_id = v_uid
      LEFT JOIN public.store_charge_splits s ON s.store_charge_id = c.id
      WHERE c.store_id = v_uid AND c.environment = 'sandbox' AND c.order_id = ANY (coalesce(p_order_ids, ARRAY[]::uuid[]))), '[]'::jsonb));
END; $$;

-- Master: taxa por loja, indicadores da remuneracao, divergencias e historico dos acordos. Sem carteira, credenciais,
-- identificadores do provedor ou dados do comprador.
CREATE FUNCTION public.admin_get_asaas_split_overview()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  PERFORM public._assert_asaas_admin_executor();
  IF v_uid IS NULL OR NOT public.has_role(v_uid, 'admin') THEN
    RAISE EXCEPTION 'Acesso negado.' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'summary', (SELECT jsonb_build_object(
        'storesWithFee', (SELECT count(*) FROM public.asaas_split_fee_agreements WHERE environment = 'sandbox' AND revoked_at IS NULL),
        'expected', jsonb_build_object('count', count(*) FILTER (WHERE s.status = 'expected'),
                                       'amount', to_char(coalesce(sum(s.fixed_value) FILTER (WHERE s.status = 'expected'), 0), 'FM99999999990.00')),
        'settled', jsonb_build_object('count', count(*) FILTER (WHERE s.status = 'settled'),
                                      'amount', to_char(coalesce(sum(s.settled_value) FILTER (WHERE s.status = 'settled'), 0), 'FM99999999990.00')),
        'cancelled', jsonb_build_object('count', count(*) FILTER (WHERE s.status = 'cancelled'),
                                        'amount', to_char(coalesce(sum(s.fixed_value) FILTER (WHERE s.status = 'cancelled'), 0), 'FM99999999990.00')),
        'refunded', jsonb_build_object('count', count(*) FILTER (WHERE s.status = 'refunded'),
                                       'amount', to_char(coalesce(sum(s.refunded_value) FILTER (WHERE s.status = 'refunded'), 0), 'FM99999999990.00'),
                                       'unproven', count(*) FILTER (WHERE s.status = 'refunded' AND s.refunded_value IS NULL)),
        'divergent', jsonb_build_object('count', count(*) FILTER (WHERE s.status = 'divergent')))
      FROM public.store_charge_splits s WHERE s.environment = 'sandbox'),
    'stores', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'storeId', a.store_id, 'storeName', coalesce(nullif(btrim(pr.store_name), ''), 'Loja sem nome'),
        'homologation', a.store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid,
        'accountStatus', a.status, 'chargeIssueEnabled', coalesce(u.charge_issue_enabled, false),
        'fee', CASE WHEN g.id IS NOT NULL THEN to_char(g.fee_value, 'FM9990.00') END, 'agreementNote', g.agreement_note, 'agreedAt', g.created_at,
        'splits', (SELECT jsonb_build_object('expected', count(*) FILTER (WHERE s.status = 'expected'),
            'settled', count(*) FILTER (WHERE s.status = 'settled'),
            'settledAmount', to_char(coalesce(sum(s.settled_value) FILTER (WHERE s.status = 'settled'), 0), 'FM99999999990.00'),
            'cancelled', count(*) FILTER (WHERE s.status = 'cancelled'), 'refunded', count(*) FILTER (WHERE s.status = 'refunded'),
            'divergent', count(*) FILTER (WHERE s.status = 'divergent'))
          FROM public.store_charge_splits s WHERE s.store_id = a.store_id AND s.environment = 'sandbox'))
        ORDER BY coalesce(nullif(btrim(pr.store_name), ''), 'Loja sem nome'), a.store_id)
      FROM public.store_asaas_accounts a LEFT JOIN public.profiles pr ON pr.id = a.store_id
      LEFT JOIN public.asaas_baas_ui_access u ON u.store_id = a.store_id
      LEFT JOIN public.asaas_split_fee_agreements g ON g.store_id = a.store_id AND g.environment = 'sandbox' AND g.revoked_at IS NULL
      WHERE a.environment = 'sandbox'), '[]'::jsonb),
    'divergences', coalesce((SELECT jsonb_agg(jsonb_build_object('chargeId', q.store_charge_id, 'storeId', q.store_id,
        'storeName', coalesce(nullif(btrim(q.store_name), ''), 'Loja sem nome'), 'orderNumber', q.order_number, 'code', q.status_code,
        'fee', to_char(q.fixed_value, 'FM9990.00'),
        'providerValue', CASE WHEN q.provider_total_value IS NOT NULL THEN to_char(q.provider_total_value, 'FM99999990.00') END,
        'evidenceAt', q.evidence_at) ORDER BY q.evidence_at DESC, q.store_charge_id)
      FROM (SELECT s.store_charge_id, s.store_id, pr.store_name, o.order_number, s.status_code, s.fixed_value, s.provider_total_value, s.evidence_at
            FROM public.store_charge_splits s JOIN public.store_charges c ON c.id = s.store_charge_id
            LEFT JOIN public.orders o ON o.id = c.order_id LEFT JOIN public.profiles pr ON pr.id = s.store_id
            WHERE s.environment = 'sandbox' AND s.status = 'divergent' ORDER BY s.evidence_at DESC, s.store_charge_id LIMIT 100) q), '[]'::jsonb),
    'history', coalesce((SELECT jsonb_agg(jsonb_build_object('storeId', q.store_id, 'storeName', coalesce(nullif(btrim(q.store_name), ''), 'Loja sem nome'),
        'fee', to_char(q.fee_value, 'FM9990.00'), 'agreementNote', q.agreement_note, 'createdAt', q.created_at,
        'revokedAt', q.revoked_at, 'revokeReason', q.revoke_reason) ORDER BY q.created_at DESC, q.id)
      FROM (SELECT g.id, g.store_id, pr.store_name, g.fee_value, g.agreement_note, g.created_at, g.revoked_at, g.revoke_reason
            FROM public.asaas_split_fee_agreements g LEFT JOIN public.profiles pr ON pr.id = g.store_id
            WHERE g.environment = 'sandbox' ORDER BY g.created_at DESC, g.id LIMIT 50) q), '[]'::jsonb));
END; $$;

-- ----------------------------------------------------------------------------
-- 9. Privilegios: somente nas funcoes novas. Nenhum privilegio padrao e alterado.
-- ----------------------------------------------------------------------------
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT p.oid::regprocedure AS sig, p.proname FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
           AND p.proname IN ('_guard_asaas_split_fee_agreement', '_guard_store_charge_split', '_require_asaas_charge_split',
                             'admin_set_asaas_split_fee', 'admin_revoke_asaas_split_fee', 'bind_asaas_charge_split', 'begin_asaas_charge_split_read',
                             'apply_asaas_charge_split_evidence', 'list_asaas_split_reads_due', 'get_my_asaas_receivables_fees', 'admin_get_asaas_split_overview') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', r.sig);
    IF r.proname IN ('admin_set_asaas_split_fee', 'admin_revoke_asaas_split_fee', 'get_my_asaas_receivables_fees', 'admin_get_asaas_split_overview') THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.sig);
    ELSIF r.proname IN ('bind_asaas_charge_split', 'begin_asaas_charge_split_read', 'apply_asaas_charge_split_evidence', 'list_asaas_split_reads_due') THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.sig);
    END IF;
  END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 10. CONFERENCIA FINAL, na mesma transacao: qualquer desvio desfaz tudo.
-- ----------------------------------------------------------------------------
DO $$
DECLARE v_owner oid;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proowner = v_owner
        AND p.proname IN ('_guard_asaas_split_fee_agreement', '_guard_store_charge_split', '_require_asaas_charge_split',
                          'admin_set_asaas_split_fee', 'admin_revoke_asaas_split_fee', 'bind_asaas_charge_split', 'begin_asaas_charge_split_read',
                          'apply_asaas_charge_split_evidence', 'list_asaas_split_reads_due', 'get_my_asaas_receivables_fees', 'admin_get_asaas_split_overview')) <> 11 THEN
    RAISE EXCEPTION 'ASAAS_0108_FUNCTIONS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
        AND p.proname IN ('_guard_asaas_split_fee_agreement', '_guard_store_charge_split', '_require_asaas_charge_split',
                          'admin_set_asaas_split_fee', 'admin_revoke_asaas_split_fee', 'bind_asaas_charge_split', 'begin_asaas_charge_split_read',
                          'apply_asaas_charge_split_evidence', 'list_asaas_split_reads_due', 'get_my_asaas_receivables_fees', 'admin_get_asaas_split_overview')
        AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0)
             OR has_function_privilege('authenticated', p.oid, 'EXECUTE')
                <> (p.proname IN ('admin_set_asaas_split_fee', 'admin_revoke_asaas_split_fee', 'get_my_asaas_receivables_fees', 'admin_get_asaas_split_overview'))
             OR has_function_privilege('service_role', p.oid, 'EXECUTE')
                <> (p.proname IN ('bind_asaas_charge_split', 'begin_asaas_charge_split_read', 'apply_asaas_charge_split_evidence', 'list_asaas_split_reads_due')))) THEN
    RAISE EXCEPTION 'ASAAS_0108_PRIVILEGES_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(ARRAY['public.asaas_split_fee_agreements', 'public.store_charge_splits']::regclass[]) t(c)
             WHERE NOT (SELECT relrowsecurity FROM pg_class WHERE oid = t.c)
                OR has_table_privilege('anon', t.c, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
                OR has_table_privilege('authenticated', t.c, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
                OR has_table_privilege('service_role', t.c, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
                OR EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = t.c)) THEN
    RAISE EXCEPTION 'ASAAS_0108_TABLES_NOT_SAFE' USING ERRCODE = '55000';
  END IF;
  IF (SELECT count(*) FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgenabled = 'O' AND (
        (t.tgrelid = 'public.asaas_split_fee_agreements'::regclass AND t.tgname IN ('a00_asaas_split_agreement_writer_row', 'a00_asaas_split_agreement_writer_stmt',
            'trg_asaas_split_fee_agreement_integrity', 'trg_asaas_split_fee_agreements_no_truncate'))
        OR (t.tgrelid = 'public.store_charge_splits'::regclass AND t.tgname IN ('a00_asaas_financial_writer_row', 'a00_asaas_financial_writer_stmt',
            'trg_store_charge_split_integrity', 'trg_store_charge_splits_no_truncate'))
        OR (t.tgrelid = 'public.asaas_charge_send_authorizations'::regclass AND t.tgname = 'trg_asaas_charge_send_auth_split'))) <> 9 THEN
    RAISE EXCEPTION 'ASAAS_0108_TRIGGERS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  -- Os catorze tipos de notificacao ja reconhecidos continuam com exatamente a mesma classificacao.
  IF (SELECT string_agg(coalesce(public._asaas_financial_event_kind(t), '-'), ',' ORDER BY n) FROM unnest(ARRAY['PAYMENT_CREATED', 'PAYMENT_UPDATED',
        'PAYMENT_BANK_SLIP_VIEWED', 'PAYMENT_CHECKOUT_VIEWED', 'PAYMENT_OVERDUE', 'PAYMENT_CONFIRMED', 'PAYMENT_RECEIVED', 'PAYMENT_DELETED', 'PAYMENT_RESTORED',
        'PAYMENT_BANK_SLIP_CANCELLED', 'PAYMENT_REFUNDED', 'PAYMENT_PARTIALLY_REFUNDED', 'PAYMENT_REFUND_IN_PROGRESS', 'PAYMENT_REFUND_DENIED',
        'PAYMENT_ANTICIPATED', 'PAYMENT_SPLIT_DONE']) WITH ORDINALITY x(t, n))
     <> 'informational,informational,viewed,viewed,overdue,confirmed,received,deleted,restored,bank_slip_cancelled,refunded,partially_refunded,informational,informational,-,informational'
     OR EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = 'public._asaas_financial_event_kind(text)'::regprocedure
                  AND (p.prosecdef OR p.proowner <> v_owner OR p.provolatile <> 'i')) THEN
    RAISE EXCEPTION 'ASAAS_0108_EVENT_KINDS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_split_fee_agreements) OR EXISTS (SELECT 1 FROM public.store_charge_splits)
     OR EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled)
     OR EXISTS (SELECT 1 FROM public.store_asaas_accounts WHERE environment <> 'sandbox') THEN
    RAISE EXCEPTION 'ASAAS_0108_LOCKS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
