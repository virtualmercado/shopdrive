-- ASAAS FASE 6.4.4 - CONFERENCIA POSTERIOR DA MIGRATION 0106 (somente leitura). Cada linha: codigo e descricao, resultado. Exigido: todas true.
SELECT 'A01 as cinco funcoes substituidas tem exatamente o texto aprovado' AS id, (
  (SELECT string_agg(md5(p.prosrc), ',' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('claim_checkout_payment','claim_order_legacy_gateway_issue','_asaas_order_binding_charge','_sync_order_from_asaas_charge','get_my_asaas_order_charge'))
  = '4af6f194a4d4f7a0a2c73a0cc1a5a8c5,484187a6b35ca0bb0c686a39110896c8,738ef2f0491c457415e110f354193631,35461077fbf274b48a3858e8d27a39fb,339f13e60b28cb81358e2cd6ec0bce1e') AS ok;
SELECT 'A02 treze funcoes novas presentes' AS id, ((SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_guard_asaas_charge_operation','_asaas_charge_released','_asaas_charge_closed','_asaas_order_gateway_locked',
  '_asaas_charge_has_pending_events','_asaas_charge_release_verdict','_sync_asaas_charge_operations','_track_asaas_refund_events','begin_asaas_charge_operation','record_asaas_charge_operation_result',
  'settle_asaas_charge_operation','admin_release_asaas_order_charge','admin_list_asaas_charge_lifecycle')) = 13) AS ok;
SELECT 'A03 visitantes nao executam nenhuma funcao nova; lojistas so alcancam a leitura do Master, que exige o papel' AS id, (NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
  AND p.proname IN ('_guard_asaas_charge_operation','_asaas_charge_released','_asaas_charge_closed','_asaas_order_gateway_locked','_asaas_charge_has_pending_events','_asaas_charge_release_verdict',
    '_sync_asaas_charge_operations','_track_asaas_refund_events','begin_asaas_charge_operation','record_asaas_charge_operation_result','settle_asaas_charge_operation','admin_release_asaas_order_charge','admin_list_asaas_charge_lifecycle')
  AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR (has_function_privilege('authenticated', p.oid, 'EXECUTE') AND p.proname <> 'admin_list_asaas_charge_lifecycle')))) AS ok;
SELECT 'A04 as quatro funcoes de backend sao executaveis somente pelo backend e comecam pela assertiva de executor' AS id, ((SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
  AND p.proname IN ('begin_asaas_charge_operation','record_asaas_charge_operation_result','settle_asaas_charge_operation','admin_release_asaas_order_charge')
  AND p.prosecdef AND has_function_privilege('service_role', p.oid, 'EXECUTE') AND split_part(p.prosrc, 'BEGIN', 2) ~ '^\s+PERFORM public\._assert_asaas_financial_executor\(\);') = 4) AS ok;
SELECT 'A05 tabela de operacoes protegida: por linha, sem politica, backend apenas le' AS id, (EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass('public.asaas_charge_operations') AND c.relrowsecurity)
  AND NOT EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = to_regclass('public.asaas_charge_operations'))
  AND NOT has_table_privilege('anon', 'public.asaas_charge_operations', 'SELECT') AND NOT has_table_privilege('authenticated', 'public.asaas_charge_operations', 'SELECT')
  AND has_table_privilege('service_role', 'public.asaas_charge_operations', 'SELECT') AND NOT has_table_privilege('service_role', 'public.asaas_charge_operations', 'INSERT')
  AND NOT has_table_privilege('service_role', 'public.asaas_charge_operations', 'UPDATE') AND NOT has_table_privilege('service_role', 'public.asaas_charge_operations', 'DELETE')) AS ok;
SELECT 'A06 sete gatilhos presentes e habilitados' AS id, ((SELECT count(*) FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgenabled = 'O' AND (
  (t.tgrelid = to_regclass('public.asaas_charge_operations') AND t.tgname IN ('a00_asaas_financial_writer_row','a00_asaas_financial_writer_stmt','trg_asaas_charge_operation_integrity','trg_asaas_charge_operations_no_truncate'))
  OR (t.tgrelid = 'public.store_charges'::regclass AND t.tgname IN ('zz_asaas_charge_operations_sync','zz_asaas_charge_order_sync'))
  OR (t.tgrelid = 'public.asaas_financial_webhook_events'::regclass AND t.tgname = 'zz_asaas_refund_event_tracking'))) = 7) AS ok;
SELECT 'A07 a restricao dos codigos de erro aceita a reserva liberada e esta validada' AS id, (EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = 'public.store_charges'::regclass
  AND c.conname = 'store_charges_error_check' AND c.convalidated AND position('RELEASED_BEFORE_SEND' in pg_get_constraintdef(c.oid)) > 0)) AS ok;
SELECT 'A08 nenhuma operacao, liberacao ou reserva liberada registrada' AS id, (NOT EXISTS (SELECT 1 FROM public.asaas_charge_operations)
  AND NOT EXISTS (SELECT 1 FROM public.store_charges WHERE last_error_code = 'RELEASED_BEFORE_SEND')) AS ok;
SELECT 'A09 nenhuma loja autorizada a emitir' AS id, (NOT EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled)) AS ok;
SELECT 'A10 nenhuma subconta fora do Sandbox e nenhuma funcao nova menciona Production' AS id, (NOT EXISTS (SELECT 1 FROM public.store_asaas_accounts WHERE environment <> 'sandbox')
  AND NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND (p.proname LIKE '%asaas\_charge\_operation%' OR p.proname IN ('admin_release_asaas_order_charge','_asaas_charge_release_verdict'))
                    AND position('production' in lower(p.prosrc)) > 0)) AS ok;
SELECT 'A11 nenhuma cobranca existente recebeu marca de sincronizacao por esta migration (cobranca de homologacao sem marca)' AS id, (NOT EXISTS (SELECT 1 FROM public.store_charges
  WHERE store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0' AND (order_sync_status IS NOT NULL OR last_error_code IS NOT NULL))) AS ok;
SELECT 'A12 a liberacao recusa a loja de homologacao, cobranca paga, envio inconclusivo e notificacoes pendentes' AS id, (EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public._asaas_charge_release_verdict(uuid)')
  AND position('HOMOLOGATION_PROTECTED' in p.prosrc) > 0 AND position('CHARGE_PAID' in p.prosrc) > 0 AND position('SEND_INCONCLUSIVE' in p.prosrc) > 0 AND position('PENDING_EVENTS' in p.prosrc) > 0)) AS ok;
