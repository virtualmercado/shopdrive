-- ASAAS FASE 6.2 - REFERENCIA DE REVERSAO DA PROPOSTA 0100. Nunca automatica: exige autorizacao expressa.
-- Executar em uma unica transacao, pelo dono. Recusa a reversao se ela apagaria historico financeiro:
-- qualquer evento registrado ou qualquer projecao financeira ja gravada em store_charges.
-- Nao toca nenhum objeto das migrations 0092 a 0099.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.asaas_financial_webhook_events)
     OR EXISTS (SELECT 1 FROM public.store_charges WHERE refunded_value IS NOT NULL OR refunded_at IS NOT NULL
                  OR bank_slip_cancelled_at IS NOT NULL OR provider_removal_event_at IS NOT NULL) THEN
    RAISE EXCEPTION 'ASAAS_0100_ROLLBACK_WOULD_LOSE_HISTORY' USING ERRCODE = '55000';
  END IF;
END $$;

DROP FUNCTION public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb);
DROP FUNCTION public.recover_asaas_financial_webhook_events(uuid,integer,boolean);
DROP FUNCTION public.process_asaas_financial_webhook_event(uuid,uuid);
DROP FUNCTION public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text);
DROP FUNCTION public._process_asaas_financial_event(uuid,boolean);
DROP FUNCTION public._apply_asaas_financial_event(uuid,boolean);
DROP FUNCTION public._finish_asaas_financial_event(uuid,text,text,uuid,boolean);
DROP FUNCTION public._asaas_charge_payload_verdict(uuid,jsonb);
DROP FUNCTION public._asaas_date(text);
DROP FUNCTION public._asaas_money(text);
DROP FUNCTION public._asaas_charge_transition_allowed(text,text);
DROP FUNCTION public._asaas_financial_event_kind(text);
DROP TABLE public.asaas_financial_webhook_events;
DROP FUNCTION public._guard_asaas_financial_event();
DROP TRIGGER trg_store_charge_financial_projection ON public.store_charges;
DROP FUNCTION public._guard_store_charge_financial_projection();
ALTER TABLE public.store_charges
  DROP CONSTRAINT store_charges_refunded_status_check,
  DROP CONSTRAINT store_charges_refunded_value_check,
  DROP COLUMN provider_removal_event_at,
  DROP COLUMN bank_slip_cancelled_at,
  DROP COLUMN refunded_at,
  DROP COLUMN refunded_value;
