-- ASAAS FASE 6.4.1 - MIGRATION 0103 - CONFERENCIA EXTERNA POSTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Resultado exigido: 8 linhas, todas ok = true. Qualquer false: nao implantar funcoes; avaliar reversao manual.
WITH owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_charges'::regclass)
SELECT c.id, c.ok FROM (VALUES
  ('A01 as quatro funcoes com o corpo da 0103, mesmo dono, SECURITY DEFINER e search_path',
    (SELECT NOT EXISTS (SELECT 1 FROM (VALUES
    ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', 'afa0709d56b3ca5c7fe34532ef889e35', '{search_path=public}'),
    ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'da2d30e540e0757bd993f23d96c28419', '{"search_path=pg_catalog, public, pg_temp"}'),
    ('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)', '3bf2cf574b6d71664ec8ae8a5d88c1b1', '{"search_path=pg_catalog, public, pg_temp"}'),
    ('public.expire_abandoned_checkout_attempts(integer)', 'dd8080a106c7eed3ee6004b30faf4b3b', '{search_path=public}')) e(sig, src_md5, cfg)
        WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.prosecdef
                            AND p.proconfig::text = e.cfg AND p.proowner = (SELECT oid FROM owner))))),
  ('A02 as cinco funcoes executaveis somente pelo backend (sem PUBLIC, anon ou authenticated)',
    (SELECT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)','public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)','public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)','public.expire_abandoned_checkout_attempts(integer)','public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)']) s(sig)
        WHERE to_regprocedure(s.sig) IS NULL OR has_function_privilege('anon', to_regprocedure(s.sig), 'EXECUTE')
           OR has_function_privilege('authenticated', to_regprocedure(s.sig), 'EXECUTE')
           OR NOT has_function_privilege('service_role', to_regprocedure(s.sig), 'EXECUTE')
           OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a WHERE p.oid = to_regprocedure(s.sig) AND a.grantee = 0)))),
  ('A03 a funcao de reivindicacao existe (com a identidade de quem solicita), SECURITY DEFINER, search_path fixo, mesmo dono, retorno jsonb',
    (SELECT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)') AND p.prosecdef AND p.proowner = (SELECT oid FROM owner)
        AND p.proconfig::text = '{"search_path=pg_catalog, public, pg_temp"}' AND pg_get_function_result(p.oid) = 'jsonb'))),
  ('A04 as cinco tabelas envolvidas existem com RLS ativa',
    (SELECT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders','public.store_charges','public.checkout_payment_attempts','public.pix_payments','public.boleto_payments']) t(n)
        WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity)))),
  ('A05 as demais funcoes do esquema public (420) identicas ao estado anterior',
    (SELECT count(*) || ':' || md5(string_agg(p.oid::regprocedure::text || md5(p.prosrc) || p.prosecdef::text || coalesce(p.proconfig::text, '') || p.proowner::text, ',' ORDER BY p.oid::regprocedure::text))
       FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
         AND p.proname NOT IN ('claim_checkout_payment','reserve_asaas_charge','claim_asaas_charge_send','expire_abandoned_checkout_attempts','claim_order_legacy_gateway_issue')) = '420:5121f76f03e6f332ce2528a70cc1eabc'),
  ('A06 gatilhos (23) e restricoes (52) das tabelas envolvidas identicos ao estado anterior',
    (SELECT count(*) || ':' || md5(string_agg(pg_get_triggerdef(t.oid) || t.tgenabled::text, ',' ORDER BY t.tgrelid::regclass::text, t.tgname))
       FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgrelid IN ('public.orders'::regclass,'public.order_items'::regclass,'public.store_charges'::regclass,'public.checkout_payment_attempts'::regclass,'public.pix_payments'::regclass,'public.boleto_payments'::regclass)) = '23:7927245c31ca787c31ffbb4fde22ce64'
    AND (SELECT count(*) || ':' || md5(string_agg(conrelid::regclass::text || conname || pg_get_constraintdef(oid), ',' ORDER BY conrelid::regclass::text, conname))
       FROM pg_constraint WHERE conrelid IN ('public.orders'::regclass,'public.store_charges'::regclass,'public.checkout_payment_attempts'::regclass,'public.pix_payments'::regclass,'public.boleto_payments'::regclass)) = '52:34f11f4d965ded83c3bca55ed0c34ec8'),
  ('A07 nenhum pedido com cobranca Asaas e, ao mesmo tempo, registro de outro gateway',
    (SELECT NOT EXISTS (SELECT 1 FROM public.store_charges c WHERE EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = c.order_id)
        OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = c.order_id) OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = c.order_id)))),
  ('A08 a cobranca liquidada e o pedido sintetico das fases anteriores intactos; eventos financeiros preservados',
    (SELECT count(*) || ':' || md5(string_agg(row_to_json(c)::text, ',' ORDER BY id)) FROM public.store_charges c) = '1:59c177e24dcb76fbd4eb00631de6558e'
    AND (SELECT md5(row_to_json(o)::text) FROM public.orders o WHERE id = '799da4c6-3bb3-4190-a0d2-d2850476d4ad') = '46f2bcc083f1a07cde9dec89f29dc300'
    AND (SELECT count(*) FROM public.asaas_financial_webhook_events) >= 2)) c(id, ok) ORDER BY c.id;
