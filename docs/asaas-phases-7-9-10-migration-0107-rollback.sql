-- ASAAS FASES 7, 9 E 10 - REVERSAO DE REFERENCIA DA MIGRATION 0107. Somente manual e com aprovacao.
-- Remove apenas as cinco funcoes de leitura criadas pela 0107. Nenhum dado e alterado: a 0107 nao grava nada.
-- Ordem da reversao completa: primeiro as telas (Contas a Receber e Asaas BaaS), depois este arquivo.
DO $$
BEGIN
  IF to_regprocedure('public.get_my_asaas_receivables(text,text,date,date,integer)') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0107_NOT_APPLIED' USING ERRCODE = '55000';
  END IF;
END $$;
DROP FUNCTION public.admin_list_asaas_charges(text, text, integer);
DROP FUNCTION public.admin_get_asaas_baas_overview();
DROP FUNCTION public.get_my_asaas_receivables(text, text, date, date, integer);
DROP FUNCTION public.get_my_asaas_receivables_access();
DROP FUNCTION public._asaas_charge_stage(text, text, text);
