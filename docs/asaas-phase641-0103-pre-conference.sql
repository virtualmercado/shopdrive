-- ASAAS FASE 6.4.1 - MIGRATION 0103 - CONFERENCIA EXTERNA ANTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Resultado exigido: 9 linhas, todas ok = true. Qualquer false: nao aplicar.
WITH owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_charges'::regclass)
SELECT c.id, c.ok FROM (VALUES
  ('P01 as quatro funcoes com o corpo homologado (0072, 0098, 0101, 0073), mesmo dono, SECURITY DEFINER e search_path',
    (SELECT NOT EXISTS (SELECT 1 FROM (VALUES
    ('public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', '818644d27aa7d2f5f648f51c622fe160', '{search_path=public}'),
    ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'f553768beea2b8da801b66ddb745bc81', '{"search_path=pg_catalog, public, pg_temp"}'),
    ('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)', 'd424046dbf1fc9bae2c57e29c87245c9', '{"search_path=pg_catalog, public, pg_temp"}'),
    ('public.expire_abandoned_checkout_attempts(integer)', '96b7534350a62cea36480b20537bc147', '{search_path=public}')) e(sig, src_md5, cfg)
        WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.prosecdef
                            AND p.proconfig::text = e.cfg AND p.proowner = (SELECT oid FROM owner))))),
  ('P02 as quatro funcoes executaveis somente pelo backend (sem PUBLIC, anon ou authenticated)',
    (SELECT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)','public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)','public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)','public.expire_abandoned_checkout_attempts(integer)']) s(sig)
        WHERE to_regprocedure(s.sig) IS NULL OR has_function_privilege('anon', to_regprocedure(s.sig), 'EXECUTE')
           OR has_function_privilege('authenticated', to_regprocedure(s.sig), 'EXECUTE')
           OR NOT has_function_privilege('service_role', to_regprocedure(s.sig), 'EXECUTE')
           OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a WHERE p.oid = to_regprocedure(s.sig) AND a.grantee = 0)))),
  ('P03 a funcao de reivindicacao dos gateways legados ainda nao existe',
    (SELECT to_regprocedure('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)') IS NULL)),
  ('P04 as cinco tabelas envolvidas existem com RLS ativa',
    (SELECT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['public.orders','public.store_charges','public.checkout_payment_attempts','public.pix_payments','public.boleto_payments']) t(n)
        WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = to_regclass(t.n) AND c.relrowsecurity)))),
  ('P05 a fonte aleatoria e a autorizacao do checkout existem (esta, somente backend)',
    (SELECT to_regprocedure('extensions.gen_random_bytes(integer)') IS NOT NULL AND to_regprocedure('public.authorize_checkout_payment(uuid,uuid,text,text)') IS NOT NULL AND NOT has_function_privilege('anon', 'public.authorize_checkout_payment(uuid,uuid,text,text)', 'EXECUTE') AND NOT has_function_privilege('authenticated', 'public.authorize_checkout_payment(uuid,uuid,text,text)', 'EXECUTE'))),
  ('P06 as demais funcoes do esquema public (420) identicas ao estado conferido em 19/12/2026',
    (SELECT count(*) || ':' || md5(string_agg(p.oid::regprocedure::text || md5(p.prosrc) || p.prosecdef::text || coalesce(p.proconfig::text, '') || p.proowner::text, ',' ORDER BY p.oid::regprocedure::text))
       FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
         AND p.proname NOT IN ('claim_checkout_payment','reserve_asaas_charge','claim_asaas_charge_send','expire_abandoned_checkout_attempts','claim_order_legacy_gateway_issue')) = '420:5121f76f03e6f332ce2528a70cc1eabc'),
  ('P07 gatilhos (23) e restricoes (52) das tabelas envolvidas identicos ao estado conferido',
    (SELECT count(*) || ':' || md5(string_agg(pg_get_triggerdef(t.oid) || t.tgenabled::text, ',' ORDER BY t.tgrelid::regclass::text, t.tgname))
       FROM pg_trigger t WHERE NOT t.tgisinternal AND t.tgrelid IN ('public.orders'::regclass,'public.order_items'::regclass,'public.store_charges'::regclass,'public.checkout_payment_attempts'::regclass,'public.pix_payments'::regclass,'public.boleto_payments'::regclass)) = '23:7927245c31ca787c31ffbb4fde22ce64'
    AND (SELECT count(*) || ':' || md5(string_agg(conrelid::regclass::text || conname || pg_get_constraintdef(oid), ',' ORDER BY conrelid::regclass::text, conname))
       FROM pg_constraint WHERE conrelid IN ('public.orders'::regclass,'public.store_charges'::regclass,'public.checkout_payment_attempts'::regclass,'public.pix_payments'::regclass,'public.boleto_payments'::regclass)) = '52:34f11f4d965ded83c3bca55ed0c34ec8'),
  ('P08 nenhum pedido com cobranca Asaas e, ao mesmo tempo, registro de outro gateway',
    (SELECT NOT EXISTS (SELECT 1 FROM public.store_charges c WHERE EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = c.order_id)
        OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = c.order_id) OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = c.order_id)))),
  ('P09 a cobranca liquidada e o pedido sintetico das fases anteriores intactos; eventos financeiros preservados',
    (SELECT count(*) || ':' || md5(string_agg(row_to_json(c)::text, ',' ORDER BY id)) FROM public.store_charges c) = '1:59c177e24dcb76fbd4eb00631de6558e'
    AND (SELECT md5(row_to_json(o)::text) FROM public.orders o WHERE id = '799da4c6-3bb3-4190-a0d2-d2850476d4ad') = '46f2bcc083f1a07cde9dec89f29dc300'
    AND (SELECT count(*) FROM public.asaas_financial_webhook_events) >= 2)) c(id, ok) ORDER BY c.id;
