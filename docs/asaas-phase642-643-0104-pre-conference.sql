-- ASAAS FASES 6.4.2/6.4.3 - CONFERENCIA PREVIA DA MIGRATION 0104 (somente leitura). Cada linha: codigo e descricao, resultado. Exigido: todas true.
SELECT 'P01 as sete funcoes a substituir tem o corpo homologado' AS id, (
  (SELECT string_agg(md5(p.prosrc), ',' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('_apply_asaas_financial_event','_settle_asaas_financial_event_by_snapshot','apply_asaas_charge_provider_snapshot','_lock_asaas_customer_scope','claim_asaas_charge_send','claim_asaas_customer_send','replace_manual_order_items'))
  = '8844429e2ed62cc084e716d977ef1865,67dd7f3a1c627cb4f309139b20bda341,b1f35d0e763e31393479381bd876688d,e3b85e33840229fddaf912da4aa1d320,3bf2cf574b6d71664ec8ae8a5d88c1b1,667fc3d3cba4621e4aa6468b4c8cae5e,1ddf642322575fbed85427d2aca29f60') AS ok;
SELECT 'P02 a migration 0103 esta aplicada' AS id, (to_regprocedure('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)') IS NOT NULL) AS ok;
SELECT 'P03 a migration 0104 ainda nao foi aplicada' AS id, (to_regprocedure('public._sync_order_from_asaas_charge()') IS NULL AND to_regprocedure('public.resolve_asaas_financial_webhook_scope(uuid,text)') IS NULL
  AND NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND column_name IN ('order_sync_status', 'charge_issue_enabled'))) AS ok;
SELECT 'P04 nenhum gatilho com os nomes novos' AS id, (NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname IN ('zz_asaas_charge_order_sync','a0_asaas_order_charge_guard','a0_asaas_order_item_charge_guard'))) AS ok;
SELECT 'P05 a assertiva de executor financeiro tem o corpo homologado' AS id, (EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public._assert_asaas_financial_executor()') AND md5(p.prosrc) = 'a2247a174d50bbc1588bf4f79d6f582a' AND NOT p.prosecdef)) AS ok;
SELECT 'P06 tabelas envolvidas com protecao por linha' AS id, (NOT EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders','public.order_items','public.store_charges','public.asaas_baas_ui_access','public.asaas_charge_send_authorizations','public.asaas_customer_send_authorizations','public.asaas_order_payer_associations']) t(n)
  WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity))) AS ok;
SELECT 'P07 visitantes e usuarios nao executam as funcoes internas a substituir' AS id, (NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
  AND p.proname IN ('_apply_asaas_financial_event','_settle_asaas_financial_event_by_snapshot','apply_asaas_charge_provider_snapshot','_lock_asaas_customer_scope','claim_asaas_charge_send','claim_asaas_customer_send')
  AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR has_function_privilege('authenticated', p.oid, 'EXECUTE')))) AS ok;
SELECT 'P08 a edicao de itens pelo painel depende de order_items_unchanged, presente' AS id, (to_regprocedure('public.order_items_unchanged(uuid,jsonb)') IS NOT NULL) AS ok;
SELECT 'P09 a restricao original da associacao comprador-pedido esta presente' AS id, (EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'asaas_order_payer_associations_homologation_check')) AS ok;
