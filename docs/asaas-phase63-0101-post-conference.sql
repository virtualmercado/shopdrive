-- ASAAS FASE 6.3 - MIGRATION 0101 - CONFERENCIA EXTERNA POSTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Executar pelo mecanismo de consulta somente leitura imediatamente depois de aplicar a migration.
-- Resultado exigido: 12 linhas, todas ok = true. Qualquer false: manter a emissao bloqueada e apresentar a
-- estrategia de correcao. Nenhuma reversao e automatica.
WITH owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_charges'::regclass),
tbl AS (SELECT 'public.asaas_charge_send_authorizations'::regclass AS rel),
maint AS (SELECT r.* FROM pg_roles r WHERE r.rolname = ANY (ARRAY['sandbox_exec','sandbox_exec_nkoogfznnqlnragbauez']::name[])),
priv AS (SELECT r.rolname, r.oid AS roleid,
           (SELECT coalesce(string_agg(p, ',' ORDER BY p), '') FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p WHERE has_table_privilege(r.oid, (SELECT rel FROM tbl), p)) AS p
         FROM pg_roles r WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner)),
rpc(sig, admin) AS (VALUES
    ('public.admin_authorize_asaas_charge_send(uuid,text,uuid,uuid,uuid,text,uuid,text,timestamptz)', true),
    ('public.prepare_asaas_homologation_order(uuid,uuid,text,uuid,uuid,numeric)', false),
    ('public.recover_asaas_charge_reservation(uuid,uuid,text,uuid,uuid,uuid)', false),
    ('public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text)', false),
    ('public.record_asaas_charge_unknown(uuid,uuid,text,uuid,uuid,uuid)', false),
    ('public.record_asaas_charge_rejected(uuid,uuid,text,uuid,uuid,uuid,integer)', false),
    ('public.complete_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,text,integer,jsonb)', false),
    ('public.record_asaas_charge_bank_slip(uuid,uuid,text,uuid,uuid,text,text,text,text,text)', false)),
shared(sig, src_md5) AS (VALUES
    ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca'),
    ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a'),
    ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8'),
    ('public._guard_store_charge_integrity()', '19f52adb1e76675558281b5911bb1a6a'),
    ('public._guard_asaas_core_writer()', '75dfe4ee16d228e014b5f431a876dd0b'),
    ('public._assert_asaas_admin_executor()', '673a7118ec2e51728ee4a22bc0ae7d31'),
    ('public._guard_store_charge_financial_projection()', 'c6a99c0c4ecd780847007bd7eafe1446'),
    ('public._guard_asaas_order_payer_association()', '8517e18482deafe7acc1c2a1f94d301f'),
    ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', '67dd7f3a1c627cb4f309139b20bda341'),
    ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'f553768beea2b8da801b66ddb745bc81')),
trg(name, fn, typ) AS (VALUES
    ('a00_asaas_charge_auth_writer_row', 'public._guard_asaas_core_writer()', 31),
    ('a00_asaas_charge_auth_writer_stmt', 'public._guard_asaas_core_writer()', 62),
    ('trg_asaas_charge_send_auth_integrity', 'public._guard_asaas_charge_send_auth()', 31),
    ('trg_asaas_charge_send_auth_no_truncate', 'public._block_asaas_financial_truncate()', 34))
SELECT c.id, c.ok FROM (VALUES
  ('Q01 tabela de autorizacoes criada, mesmo dono, RLS ativo, nenhuma politica, vazia',
    (SELECT EXISTS (SELECT 1 FROM pg_class k WHERE k.oid = (SELECT rel FROM tbl) AND k.relowner = (SELECT oid FROM owner) AND k.relrowsecurity)
        AND NOT EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = (SELECT rel FROM tbl))
        AND NOT EXISTS (SELECT 1 FROM public.asaas_charge_send_authorizations))),
  ('Q02 papeis da aplicacao: anon, authenticated e authenticator sem acesso; service_role apenas SELECT',
    (SELECT NOT EXISTS (SELECT 1 FROM priv WHERE rolname IN ('anon','authenticated','authenticator') AND p <> '')
        AND (SELECT p FROM priv WHERE rolname = 'service_role') = 'SELECT')),
  ('Q03 nenhum papel alem do dono com UPDATE, DELETE, TRUNCATE, REFERENCES ou TRIGGER na tabela nova',
    (SELECT NOT EXISTS (SELECT 1 FROM priv WHERE p ~ 'UPDATE|DELETE|TRUNCATE|REFERENCES|TRIGGER'))),
  ('Q04 papeis de manutencao da plataforma como homologados; na tabela nova apenas SELECT e INSERT (escrita direta recusada pelo Controle A)',
    (SELECT (SELECT count(*) = 2 AND bool_and(NOT rolsuper AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication) FROM maint)
        AND (SELECT count(*) = 2 AND bool_and(p = 'INSERT,SELECT') FROM priv WHERE roleid IN (SELECT oid FROM maint)))),
  ('Q05 oito RPCs: mesmo dono, SECURITY DEFINER, search_path seguro, jsonb, assertiva de executor primeiro',
    (SELECT count(*) = 8 FROM rpc r JOIN pg_proc p ON p.oid = to_regprocedure(r.sig)
        WHERE p.proowner = (SELECT oid FROM owner) AND p.prosecdef AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp']
          AND p.prorettype = 'jsonb'::regtype AND p.provolatile = 'v'
          AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ CASE WHEN r.admin
                THEN '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_admin_executor\(\);'
                ELSE '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_financial_executor\(\);' END)),
  ('Q06 EXECUTE: anon e authenticator em nenhuma; authenticated so na autorizacao; service_role nas oito',
    (SELECT NOT EXISTS (SELECT 1 FROM rpc r WHERE has_function_privilege('anon', r.sig, 'EXECUTE') OR has_function_privilege('authenticator', r.sig, 'EXECUTE')
          OR has_function_privilege('authenticated', r.sig, 'EXECUTE') <> r.admin OR NOT has_function_privilege('service_role', r.sig, 'EXECUTE')))),
  ('Q07 funcao interna da tabela nova: nao SECURITY DEFINER e sem EXECUTE para os papeis da aplicacao',
    (SELECT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure('public._guard_asaas_charge_send_auth()') AND NOT p.prosecdef
          AND p.proowner = (SELECT oid FROM owner) AND p.prorettype = 'trigger'::regtype)
        AND NOT EXISTS (SELECT 1 FROM unnest(ARRAY['anon','authenticated','authenticator','service_role']) x
                        WHERE has_function_privilege(x, 'public._guard_asaas_charge_send_auth()', 'EXECUTE')))),
  ('Q08 quatro gatilhos da tabela nova exatamente como criados, ativos, e a guarda dispara primeiro',
    (SELECT (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = (SELECT rel FROM tbl) AND NOT g.tgisinternal) = 4
        AND NOT EXISTS (SELECT 1 FROM trg e WHERE NOT EXISTS (SELECT 1 FROM pg_trigger g WHERE g.tgrelid = (SELECT rel FROM tbl)
              AND g.tgname = e.name AND g.tgfoid = to_regprocedure(e.fn) AND g.tgtype = e.typ AND g.tgenabled = 'O' AND g.tgqual IS NULL)))),
  ('Q09 protecoes das migrations 0098, 0099 e 0100 com o corpo homologado (nenhuma recriada)',
    (SELECT NOT EXISTS (SELECT 1 FROM shared e WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5)))),
  ('Q10 gatilhos das fases anteriores ativos e na quantidade homologada (7, 4 e 4)',
    (SELECT (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.store_charges'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 7
        AND (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_order_payer_associations'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 4
        AND (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_financial_webhook_events'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 4)),
  ('Q11 Sandbox obrigatorio e uma unica autorizacao disponivel por cobranca',
    (SELECT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = (SELECT rel FROM tbl) AND conname = 'asaas_charge_send_auth_environment_check'
          AND pg_get_constraintdef(oid) = 'CHECK ((environment = ''sandbox''::text))')
        AND EXISTS (SELECT 1 FROM pg_index i JOIN pg_class k ON k.oid = i.indexrelid WHERE i.indrelid = (SELECT rel FROM tbl)
          AND k.relname = 'idx_asaas_charge_send_auth_active' AND i.indisunique AND i.indisvalid AND i.indpred IS NOT NULL))),
  ('Q12 nenhuma linha criada pela migration: 0 cobrancas, 0 associacoes, 0 autorizacoes de emissao',
    (SELECT (SELECT count(*) FROM public.store_charges) = 0 AND (SELECT count(*) FROM public.asaas_order_payer_associations) = 0
        AND (SELECT count(*) FROM public.asaas_charge_send_authorizations) = 0))
) c(id, ok) ORDER BY c.id;
