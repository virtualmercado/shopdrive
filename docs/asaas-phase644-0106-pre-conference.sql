-- ASAAS FASE 6.4.4 - CONFERENCIA PREVIA DA MIGRATION 0106 (somente leitura). Cada linha: codigo e descricao, resultado. Exigido: todas true.
SELECT 'P01 as cinco funcoes a substituir tem o corpo homologado (0103/0104)' AS id, (
  (SELECT string_agg(md5(p.prosrc), ',' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('claim_checkout_payment','claim_order_legacy_gateway_issue','_asaas_order_binding_charge','_sync_order_from_asaas_charge','get_my_asaas_order_charge'))
  = 'a08c5ecb27cccba78527bf12bbee0114,7bba88a922c0bfb963903c372db0ca46,afa0709d56b3ca5c7fe34532ef889e35,e3384d25028f507c81d4f9d26aa42a20,ee0629c9f7212f42bec3b2f5b25e2a39') AS ok;
SELECT 'P02 a migration 0104 esta aplicada' AS id, (to_regprocedure('public.resolve_asaas_financial_webhook_scope(uuid,text)') IS NOT NULL
  AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'zz_asaas_charge_order_sync' AND tgrelid = 'public.store_charges'::regclass)) AS ok;
SELECT 'P03 a migration 0106 ainda nao foi aplicada' AS id, (to_regclass('public.asaas_charge_operations') IS NULL AND to_regprocedure('public._asaas_order_gateway_locked(uuid)') IS NULL
  AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname IN ('zz_asaas_charge_operations_sync','zz_asaas_refund_event_tracking'))) AS ok;
SELECT 'P04 as protecoes reutilizadas tem o corpo homologado' AS id, (
  (SELECT string_agg(md5(p.prosrc), ',' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('_assert_asaas_financial_executor','_assert_asaas_admin_executor','_guard_asaas_financial_writer','_block_asaas_financial_truncate'))
  = '673a7118ec2e51728ee4a22bc0ae7d31,a2247a174d50bbc1588bf4f79d6f582a,5c8d781a22072e8e27f69edc620f17b8,577b298757ad8e20a959ccbb646d12ca') AS ok;
SELECT 'P05 a restricao dos codigos de erro da cobranca e a homologada' AS id, (EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = 'public.store_charges'::regclass
  AND c.conname = 'store_charges_error_check' AND position('PROVIDER_REJECTED' in pg_get_constraintdef(c.oid)) > 0 AND position('RELEASED_BEFORE_SEND' in pg_get_constraintdef(c.oid)) = 0)) AS ok;
SELECT 'P06 tabelas envolvidas com protecao por linha' AS id, (NOT EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders','public.store_charges','public.asaas_financial_webhook_events','public.asaas_charge_send_authorizations','public.checkout_payment_attempts']) t(n)
  WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity))) AS ok;
SELECT 'P07 visitantes nao executam as funcoes a substituir, e as reivindicacoes dos gateways sao somente backend' AS id, (NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
  AND p.proname IN ('claim_checkout_payment','claim_order_legacy_gateway_issue','_asaas_order_binding_charge','_sync_order_from_asaas_charge','get_my_asaas_order_charge')
  AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR (p.proname LIKE 'claim%' AND has_function_privilege('authenticated', p.oid, 'EXECUTE'))))) AS ok;
SELECT 'P08 nenhuma loja autorizada a emitir' AS id, (NOT EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled)) AS ok;
SELECT 'P09 nenhuma subconta fora do Sandbox' AS id, (NOT EXISTS (SELECT 1 FROM public.store_asaas_accounts WHERE environment <> 'sandbox')) AS ok;
