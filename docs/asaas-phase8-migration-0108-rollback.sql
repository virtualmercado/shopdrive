-- ============================================================================
-- ASAAS FASE 8 - REVERSAO DA MIGRATION 0108 (manual; nunca automatica)
-- Executar somente com autorizacao, depois de retirar as telas e de restaurar as funcoes implantadas antes da Fase 8.
-- Recusada quando existir qualquer acordo de taxa ou regra de Split gravada: esse historico nao e apagado por reversao.
-- ============================================================================
DO $$
BEGIN
  IF to_regclass('public.asaas_split_fee_agreements') IS NULL OR to_regclass('public.store_charge_splits') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0108_NOT_APPLIED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_split_fee_agreements) OR EXISTS (SELECT 1 FROM public.store_charge_splits) THEN
    RAISE EXCEPTION 'ASAAS_0108_ROLLBACK_BLOCKED_BY_HISTORY' USING ERRCODE = '55000';
  END IF;
END $$;

DROP TRIGGER trg_asaas_charge_send_auth_split ON public.asaas_charge_send_authorizations;
DROP FUNCTION public.admin_get_asaas_split_overview();
DROP FUNCTION public.get_my_asaas_receivables_fees(uuid[]);
DROP FUNCTION public.list_asaas_split_reads_due(uuid, integer);
DROP FUNCTION public.apply_asaas_charge_split_evidence(uuid, text, jsonb, bigint);
DROP FUNCTION public.begin_asaas_charge_split_read(uuid, text);
DROP FUNCTION public.bind_asaas_charge_split(uuid, uuid, text, uuid, uuid, uuid, text);
DROP FUNCTION public.admin_revoke_asaas_split_fee(uuid, text);
DROP FUNCTION public.admin_set_asaas_split_fee(uuid, text, text);
DROP FUNCTION public._require_asaas_charge_split();
DROP TABLE public.store_charge_splits;
DROP TABLE public.asaas_split_fee_agreements;
DROP FUNCTION public._guard_store_charge_split();
DROP FUNCTION public._guard_asaas_split_fee_agreement();

-- Classificacao das notificacoes: o texto aplicado antes da 0108 (migration 0100), sem as linhas de Split.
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
    ELSE NULL END;
$function$;

DO $$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public._asaas_financial_event_kind(text)'::regprocedure) <> '4181a06fc3e829dad6571a73042a8e6d'
     OR to_regclass('public.store_charge_splits') IS NOT NULL OR to_regclass('public.asaas_split_fee_agreements') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgname = 'trg_asaas_charge_send_auth_split') THEN
    RAISE EXCEPTION 'ASAAS_0108_ROLLBACK_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
