-- ASAAS FASE 6.3 - REFERENCIA DE REVERSAO DA PROPOSTA 0101. Nunca automatica: exige autorizacao expressa e execucao
-- deliberada, em uma unica transacao, pelo dono. Nao toca nenhum objeto das migrations 0092 a 0100, nenhum pedido,
-- nenhuma cobranca e nenhuma associacao pedido-pagador (historico preservado).
-- A tabela e bloqueada ANTES da conferencia de historico; fora de uma transacao o bloqueio falha e nada e removido.
LOCK TABLE public.asaas_charge_send_authorizations, public.store_charges IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
  -- Recusa a reversao se ela apagaria historico (qualquer autorizacao registrada) ou deixaria um envio sem
  -- funcao de conclusao (cobranca em envio ou inconclusiva).
  IF EXISTS (SELECT 1 FROM public.asaas_charge_send_authorizations)
     OR EXISTS (SELECT 1 FROM public.store_charges WHERE reservation_state IN ('sending', 'unknown')) THEN
    RAISE EXCEPTION 'ASAAS_0101_ROLLBACK_WOULD_LOSE_HISTORY' USING ERRCODE = '55000';
  END IF;
END $$;
DROP FUNCTION public.record_asaas_charge_bank_slip(uuid,uuid,text,uuid,uuid,text,text,text,text,text);
DROP FUNCTION public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb);
DROP FUNCTION public.record_asaas_charge_rejected(uuid,uuid,text,uuid,uuid,uuid,integer);
DROP FUNCTION public.record_asaas_charge_unknown(uuid,uuid,text,uuid,uuid,uuid);
DROP FUNCTION public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text);
DROP FUNCTION public.recover_asaas_charge_reservation(uuid,uuid,text,uuid,uuid,uuid);
DROP FUNCTION public.prepare_asaas_homologation_order(uuid,uuid,text,uuid,uuid,numeric);
DROP FUNCTION public.admin_authorize_asaas_charge_send(uuid,text,uuid,uuid,uuid,text,uuid,text,timestamptz);
DROP TABLE public.asaas_charge_send_authorizations;
DROP FUNCTION public._guard_asaas_charge_send_auth();
