-- ASAAS FASE 6.3 - MIGRATION 0102 - CONFERENCIA EXTERNA ANTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Resultado exigido: 9 linhas, todas ok = true. Qualquer false: nao aplicar.
WITH owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_charges'::regclass)
SELECT c.id, c.ok FROM (VALUES
  ('P01 as quatro funcoes com o corpo homologado (padrao anterior) e o mesmo dono',
    (SELECT NOT EXISTS (SELECT 1 FROM (VALUES
    ('public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text)', '488098a895c6b3b5dd298b2cf84cd479'),
    ('public.begin_asaas_charge_reconciliation(uuid,text)', '5fe2cf6dc8bd2f2b60f730f40af4b585'),
    ('public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)', '10935c8251a83b9a044909ad1587b3cb'),
    ('public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb)', '354883f6dba860635fe2dc0dc40404a8')) e(sig, src_md5)
        WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.proowner = (SELECT oid FROM owner))))),
  ('P02 as duas restricoes com a definicao homologada (padrao anterior), validadas',
    (SELECT NOT EXISTS (SELECT 1 FROM (VALUES
    ('public.store_charges', 'store_charges_payment_id_format_check', $d$CHECK (((asaas_payment_id IS NULL) OR (asaas_payment_id ~ '^pay_[A-Za-z0-9]{6,64}$'::text)))$d$),
    ('public.asaas_financial_webhook_events', 'asaas_financial_webhook_events_payment_id_check', $d$CHECK (((payment_id IS NULL) OR (payment_id ~ '^pay_[A-Za-z0-9]{6,64}$'::text)))$d$)) e(tbl, name, def)
        WHERE NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = to_regclass(e.tbl) AND c.conname = e.name AND c.convalidated AND pg_get_constraintdef(c.oid) = e.def)))),
  ('P03 a regra de formato existe somente nesses seis objetos (nenhuma visao, politica ou indice)',
    (SELECT (SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prosrc ~ 'pay_\[') = 4
        AND (SELECT count(*) FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND pg_get_constraintdef(oid) ~ 'pay_\[') = 2
        AND (SELECT count(*) FROM pg_views WHERE schemaname = 'public' AND definition ~ 'pay_\[') = 0
        AND (SELECT count(*) FROM pg_policies WHERE schemaname = 'public' AND (coalesce(qual, '') || coalesce(with_check, '')) ~ 'pay_\[') = 0
        AND (SELECT count(*) FROM pg_indexes WHERE schemaname = 'public' AND indexdef ~ 'pay_\[') = 0)),
  ('P04 as demais funcoes Asaas e de cobranca (54) identicas ao estado homologado',
    (SELECT count(*) || ':' || md5(string_agg(md5(p.prosrc), ',' ORDER BY p.oid::regprocedure::text)) FROM pg_proc p
       WHERE p.pronamespace = 'public'::regnamespace AND p.proname ~ 'asaas|store_charge' AND p.proname NOT IN ('record_asaas_financial_webhook_event','begin_asaas_charge_reconciliation','apply_asaas_charge_provider_snapshot','complete_asaas_charge_send')) = '54:86d59ff8ae037915ca001e0ad518c296'),
  ('P05 as demais restricoes das duas tabelas (49) identicas ao estado homologado',
    (SELECT md5(string_agg(conname || pg_get_constraintdef(oid), ',' ORDER BY conname)) || ':' || count(*) FROM pg_constraint
       WHERE conrelid IN ('public.store_charges'::regclass, 'public.asaas_financial_webhook_events'::regclass)
         AND conname NOT IN ('store_charges_payment_id_format_check', 'asaas_financial_webhook_events_payment_id_check')) = '6913ef3afb5222e4a5a61d307e26f954:49'),
  ('P06 gatilhos ativos na quantidade homologada (7 em cobrancas, 4 em eventos financeiros)',
    (SELECT (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.store_charges'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 7
        AND (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_financial_webhook_events'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 4)),
  ('P07 privilegios das quatro funcoes: somente o papel de servico entre os papeis de aplicacao, sem PUBLIC',
    (SELECT count(*) = 4 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('record_asaas_financial_webhook_event','begin_asaas_charge_reconciliation','apply_asaas_charge_provider_snapshot','complete_asaas_charge_send')
        AND p.prosecdef AND p.proowner = (SELECT oid FROM owner) AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp']
        AND has_function_privilege('service_role', p.oid, 'EXECUTE') AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
        AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE') AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0))),
  ('P08 cobranca existente preservada: inconclusiva, sem identificador, R$ 10,00, vencimento 23/12/2026, sem alteracao desde 03:29:39 UTC',
    (SELECT count(*) = 1 FROM public.store_charges WHERE id = 'a598ee35-8502-4e5c-bbf8-3de97cc09072' AND reservation_state = 'unknown'
        AND status = 'creating' AND asaas_payment_id IS NULL AND last_error_code = 'RESULT_UNKNOWN' AND original_value = 10.00
        AND original_due_date = DATE '2026-12-23' AND send_started_at IS NOT NULL
        AND to_char(updated_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US') = '2026-12-18 03:29:39.129900')),
  ('P09 uma unica cobranca e um unico envio iniciado; nenhuma autorizacao de emissao disponivel',
    (SELECT (SELECT count(*) FROM public.store_charges) = 1 AND (SELECT count(*) FROM public.store_charges WHERE send_started_at IS NOT NULL) = 1
        AND (SELECT count(*) FROM public.asaas_charge_send_authorizations WHERE enabled AND consumed_at IS NULL) = 0))
) c(id, ok) ORDER BY c.id;
