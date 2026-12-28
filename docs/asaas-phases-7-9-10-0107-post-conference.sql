-- ASAAS FASES 7, 9 E 10 - CONFERENCIA POSTERIOR DA MIGRATION 0107 (somente leitura). Cada linha: codigo e descricao, resultado. Exigido: todas true.
SELECT 'A01 cinco funcoes novas presentes' AS id, ((SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
  AND p.proname IN ('_asaas_charge_stage','get_my_asaas_receivables_access','get_my_asaas_receivables','admin_get_asaas_baas_overview','admin_list_asaas_charges')) = 5) AS ok;
SELECT 'A02 visitantes e a credencial do backend nao executam nenhuma; usuarios autenticados executam somente as quatro leituras' AS id, (NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
  AND p.proname IN ('_asaas_charge_stage','get_my_asaas_receivables_access','get_my_asaas_receivables','admin_get_asaas_baas_overview','admin_list_asaas_charges')
  AND (has_function_privilege('anon', p.oid, 'EXECUTE') OR has_function_privilege('service_role', p.oid, 'EXECUTE')
       OR (p.proname = '_asaas_charge_stage') = has_function_privilege('authenticated', p.oid, 'EXECUTE')))) AS ok;
SELECT 'A03 nenhuma funcao nova grava: todas declaradas sem escrita, e as leituras do Master comecam pela assertiva de executor' AS id, (NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
  AND p.proname IN ('_asaas_charge_stage','get_my_asaas_receivables_access','get_my_asaas_receivables','admin_get_asaas_baas_overview','admin_list_asaas_charges') AND p.provolatile = 'v')
  AND (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('admin_get_asaas_baas_overview','admin_list_asaas_charges')
         AND split_part(p.prosrc, 'BEGIN', 2) ~ '^\s+PERFORM public\._assert_asaas_admin_executor\(\);') = 2) AS ok;
SELECT 'A04 as funcoes reutilizadas continuam com o corpo aplicado nas 0104 e 0106' AS id, (
  (SELECT string_agg(p.proname || ':' || md5(p.prosrc), ',' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('get_my_asaas_order_charge','admin_release_asaas_order_charge','_asaas_charge_release_verdict','_asaas_merchant_charge_issue_enabled','admin_set_asaas_merchant_charge_issue'))
  = '_asaas_charge_release_verdict:8fcb9e9017ae36d5fe934dbc84ec428f,_asaas_merchant_charge_issue_enabled:85e1315f68d7d59f3c3d387fcda63952,admin_release_asaas_order_charge:559fcfe73067e47f14d9eebad6323e75,admin_set_asaas_merchant_charge_issue:f4fb8d2e0bea153683bd380d677e579e,get_my_asaas_order_charge:339f13e60b28cb81358e2cd6ec0bce1e') AS ok;
SELECT 'A05 nenhuma loja autorizada a emitir' AS id, (NOT EXISTS (SELECT 1 FROM public.asaas_baas_ui_access WHERE charge_issue_enabled)) AS ok;
SELECT 'A06 nenhuma subconta fora do Sandbox' AS id, (NOT EXISTS (SELECT 1 FROM public.store_asaas_accounts WHERE environment <> 'sandbox')) AS ok;
