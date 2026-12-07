-- ASAAS HARDENING 0099 - CONFERENCIA EXTERNA POSTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Executar pelo mecanismo de consulta somente leitura imediatamente depois de aplicar a migration.
-- Resultado exigido: 14 linhas, todas ok = true. Qualquer false: manter tudo operacionalmente bloqueado,
-- parar o desenvolvimento financeiro e apresentar a estrategia de correcao antes de qualquer outra acao.
WITH t AS (SELECT unnest(ARRAY['public.store_asaas_accounts','public.store_asaas_customers','public.asaas_subaccount_creation_authorizations','public.asaas_customer_send_authorizations','public.asaas_webhook_events','public.asaas_baas_ui_access']::regclass[]) AS rel),
maint AS (SELECT r.* FROM pg_roles r WHERE r.rolname = ANY (ARRAY['sandbox_exec','sandbox_exec_nkoogfznnqlnragbauez']::name[])),
app AS (SELECT r.* FROM pg_roles r WHERE r.rolname IN ('anon','authenticated','authenticator','service_role')),
owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_asaas_accounts'::regclass),
priv AS (SELECT t.rel, r.rolname, r.oid AS roleid,
           (SELECT coalesce(string_agg(p, ',' ORDER BY p), '') FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p WHERE has_table_privilege(r.oid, t.rel, p)) AS p,
           EXISTS (SELECT 1 FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p WHERE has_table_privilege(r.oid, t.rel, p || ' WITH GRANT OPTION')) AS grantable
         FROM t, pg_roles r WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner)),
fn(sig, src_md5, kind) AS (VALUES
    ('public.admin_set_asaas_homologation_ui_access(uuid,boolean,text)', 'db33d3ed00dfd0460c1239544e7350c7', 'admin'),
    ('public.admin_authorize_asaas_subaccount_creation(uuid,uuid,timestamptz)', 'c5dcf4c25ae700057b7b733f0772db73', 'admin'),
    ('public.admin_authorize_asaas_customer_send(uuid,text,uuid,uuid,uuid,text,text,uuid,text,timestamptz)', '53157dc250e8c8abc267cf4461d31b84', 'admin'),
    ('public.admin_recover_asaas_customer_reservation(uuid,text,uuid,uuid,uuid,text,text,uuid)', 'a46804ee0eaf287635f358909fb2bd2c', 'admin'),
    ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', 'c880a8ca9101661bef5604ca814be1ec', 'admin'),
    ('public.begin_asaas_subaccount_creation(uuid,uuid,text,uuid)', '54ab99152074e845b9a14688889c26c7', 'backend'),
    ('public.capture_asaas_subaccount_credentials(uuid,text,text,text,text,text)', '405ceb5967b336a2417d6c9084304e41', 'backend'),
    ('public.complete_asaas_subaccount_creation(uuid,text,text,text,text,text,text)', 'a7ddf0075966d9a5d71da252d9d9550b', 'backend'),
    ('public.fail_asaas_subaccount_creation(uuid,text,text,text,text)', 'db5c511c082245a816024be28ced1ce4', 'backend'),
    ('public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text)', '873fe0053b9de893808d078fb985ffd2', 'backend'),
    ('public.reconcile_asaas_account_events(uuid,text,text,bigint,timestamptz,text,text,text,text)', '4db4bbfb544f37d1a4365d017372ce21', 'backend'),
    ('public.reserve_asaas_customer(uuid,uuid,text,uuid,text,text,uuid,text,text)', '91c3ea9512eb8b414153759772ca801d', 'backend'),
    ('public.record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid)', '2fd42dd47793afa461212286f2863741', 'backend'),
    ('public.claim_asaas_customer_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text,text)', '63f6709c7d312848b1a3e84740e3812c', 'backend'),
    ('public.complete_asaas_customer_reservation(uuid,uuid,text,uuid,uuid,uuid,text,text,text,integer)', '7be18f28a146a8ec14239413405b6713', 'backend')),
unt(sig, src_md5) AS (VALUES
    ('public.get_my_asaas_homologation_ui_access(uuid)', '94e4b86f24dbaa8d07f9adf7589cd415'),
    ('public.begin_asaas_subaccount_creation(uuid,uuid,text)', '5e3bf58c20683096f056056168fcb5b3'),
    ('public._asaas_derive_account_status(text,text,text,text)', '104fe9d43cce62dcf0025c6b8d3af807'),
    ('public._guard_asaas_customer_identity()', '3416731fa44845c1ca1b8f339ccde92b'),
    ('public._guard_asaas_customer_send_auth()', '31d1b1248bfe226c451cb9a4e77a9eb4'),
    ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8'),
    ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a'),
    ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca'),
    ('public._guard_asaas_order_payer_association()', '8517e18482deafe7acc1c2a1f94d301f'),
    ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'f553768beea2b8da801b66ddb745bc81'),
    ('public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)', 'b3d44e4fa59a3920612f1d6841ba0656')),
writers AS (SELECT p.oid FROM pg_proc p WHERE p.prosrc ~* '\m(insert\s+into|update|delete\s+from|truncate)\s+(only\s+)?(public\.)?(store_asaas_accounts|store_asaas_customers|asaas_subaccount_creation_authorizations|asaas_customer_send_authorizations|asaas_webhook_events|asaas_baas_ui_access)\M')

SELECT c.id, c.ok FROM (VALUES
  ('Q01 papeis internos: atributos inalterados',
    (SELECT count(*) = 2 AND bool_and(rolcanlogin AND rolbypassrls AND NOT rolsuper AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication) FROM maint)),
  ('Q02 papeis internos: vinculos inalterados',
    (SELECT NOT EXISTS (SELECT 1 FROM pg_auth_members m WHERE m.member IN (SELECT oid FROM maint))
        AND NOT EXISTS (SELECT 1 FROM pg_auth_members m WHERE m.roleid IN (SELECT oid FROM maint)
                          AND NOT (m.member = (SELECT oid FROM owner) AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)))),
  ('Q03 papeis internos: nao desligam gatilhos (nao sao donos de nada em public) nem criam objetos em public',
    (SELECT NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relowner IN (SELECT oid FROM maint))
        AND NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proowner IN (SELECT oid FROM maint))
        AND NOT EXISTS (SELECT 1 FROM maint WHERE has_schema_privilege(maint.oid, 'public', 'CREATE')))),
  ('Q04 papeis internos nas seis tabelas: so SELECT e INSERT (o INSERT e recusado pelo Controle A), nada repassavel',
    (SELECT count(*) = 12 AND bool_and(p = 'INSERT,SELECT' AND NOT grantable) FROM priv WHERE rolname = ANY (ARRAY['sandbox_exec','sandbox_exec_nkoogfznnqlnragbauez']::name[]))),
  ('Q05 papeis da aplicacao: service_role so SELECT nas seis; authenticated so SELECT em asaas_baas_ui_access; anon e authenticator nada',
    (SELECT bool_and(CASE WHEN rolname = 'service_role' THEN p = 'SELECT'
                          WHEN rolname = 'authenticated' AND rel = 'public.asaas_baas_ui_access'::regclass THEN p = 'SELECT'
                          ELSE p = '' END AND NOT grantable) FROM priv WHERE rolname IN ('anon','authenticated','authenticator','service_role'))),
  ('Q06 nenhum outro papel tem privilegio nas seis tabelas, alem da leitura dos detentores da leitura global',
    (SELECT NOT EXISTS (SELECT 1 FROM priv WHERE rolname <> ALL (ARRAY['sandbox_exec','sandbox_exec_nkoogfznnqlnragbauez']::name[] || ARRAY['anon','authenticated','authenticator','service_role']::name[])
                          AND p <> '' AND NOT (p = 'SELECT' AND NOT grantable AND pg_has_role(roleid, 'pg_read_all_data', 'USAGE'))))),
  ('Q07 matriz exata das concessoes diretas nas seis tabelas (dono, service_role, authenticated so na de visibilidade, papeis internos)',
    (SELECT bool_and((SELECT coalesce(string_agg(pg_get_userbyid(a.grantee) || ':' || a.privilege_type, ',' ORDER BY (pg_get_userbyid(a.grantee) || ':' || a.privilege_type) COLLATE "C"), '') FROM pg_class c, aclexplode(c.relacl) a
                       WHERE c.oid = t.rel AND a.grantee <> c.relowner AND NOT a.is_grantable)
             = CASE WHEN t.rel = 'public.asaas_baas_ui_access'::regclass THEN 'authenticated:SELECT,' ELSE '' END
               || 'sandbox_exec:INSERT,sandbox_exec:SELECT,sandbox_exec_nkoogfznnqlnragbauez:INSERT,sandbox_exec_nkoogfznnqlnragbauez:SELECT,service_role:SELECT')
        AND NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid IN (SELECT rel FROM t) AND a.attacl IS NOT NULL) FROM t)),
  ('Q08 as 15 funcoes: corpo anterior mais a unica linha da assertiva, primeira instrucao, search_path seguro, SECURITY DEFINER',
    (SELECT count(*) = 15 AND bool_and(EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(fn.sig) AND p.prosecdef
               AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp']
               AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ ('^\s*PERFORM public\._assert_asaas_' || fn.kind || '_executor\(\);')
               AND md5(replace(p.prosrc, E'\n  PERFORM public._assert_asaas_' || fn.kind || '_executor();', '')) = fn.src_md5)) FROM fn)),
  ('Q09 as 11 funcoes nao tocadas continuam com o corpo revisado',
    (SELECT count(*) = 11 AND bool_and(EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(unt.sig) AND md5(p.prosrc) = unt.src_md5)) FROM unt)),
  ('Q10 EXECUTE efetivo nas 15 funcoes: so service_role, authenticated (4 administrativas) e o papel interno do projeto (recusado pelo Controle B)',
    (SELECT bool_and((SELECT coalesce(string_agg(r.rolname, ',' ORDER BY r.rolname COLLATE "C"), '') FROM pg_roles r
                       WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner) AND has_function_privilege(r.oid, to_regprocedure(fn.sig), 'EXECUTE'))
             = CASE WHEN fn.sig LIKE 'public.admin\_%' THEN 'authenticated,' ELSE '' END || 'sandbox_exec_nkoogfznnqlnragbauez,service_role') FROM fn)),
  ('Q11 EXECUTE efetivo nas 3 funcoes novas e na guarda de TRUNCATE: so o dono e o papel interno do projeto (recusado: nao e o dono)',
    (SELECT bool_and((SELECT coalesce(string_agg(r.rolname, ',' ORDER BY r.rolname COLLATE "C"), '') FROM pg_roles r
                       WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner) AND has_function_privilege(r.oid, f.oid, 'EXECUTE'))
             = 'sandbox_exec_nkoogfznnqlnragbauez')
       FROM (SELECT unnest(ARRAY['public._guard_asaas_core_writer()','public._assert_asaas_backend_executor()','public._assert_asaas_admin_executor()','public._block_asaas_financial_truncate()']::regprocedure[]) AS oid) f)),
  ('Q12 22 gatilhos nas seis tabelas (18 novos + 4 anteriores), todos ativos, guarda em primeiro em cada tabela',
    (SELECT (SELECT count(*) FROM pg_trigger g WHERE NOT g.tgisinternal AND g.tgrelid IN (SELECT rel FROM t) AND g.tgenabled = 'O') = 22
        AND (SELECT count(*) FROM pg_trigger g WHERE NOT g.tgisinternal AND g.tgrelid IN (SELECT rel FROM t) AND g.tgfoid = 'public._guard_asaas_core_writer()'::regprocedure) = 12
        AND (SELECT count(*) FROM pg_trigger g WHERE NOT g.tgisinternal AND g.tgrelid IN (SELECT rel FROM t) AND g.tgfoid = 'public._block_asaas_financial_truncate()'::regprocedure AND g.tgtype = 34) = 6
        AND NOT EXISTS (SELECT 1 FROM pg_trigger g WHERE NOT g.tgisinternal AND g.tgrelid IN (SELECT rel FROM t) AND g.tgfoid <> 'public._guard_asaas_core_writer()'::regprocedure
              AND g.tgname::text COLLATE "C" < (SELECT max(x.tgname::text COLLATE "C") FROM pg_trigger x WHERE x.tgrelid = g.tgrelid AND x.tgfoid = 'public._guard_asaas_core_writer()'::regprocedure)))),
  ('Q13 escritores das seis tabelas: as mesmas 14 RPCs, todas iniciando pela assertiva; nenhuma regra de reescrita',
    (SELECT (SELECT count(*) FROM writers) = 14
        AND NOT EXISTS (SELECT 1 FROM writers w JOIN pg_proc p ON p.oid = w.oid WHERE p.oid NOT IN (SELECT to_regprocedure(fn.sig) FROM fn) OR NOT p.prosecdef
              OR regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') !~ '^\s*PERFORM public\._assert_asaas_(admin|backend)_executor\(\);')
        AND NOT EXISTS (SELECT 1 FROM pg_rewrite w WHERE w.ev_class IN (SELECT rel FROM t)))),
  ('Q14 RLS ativo nas seis tabelas; unica politica: consulta administrativa de asaas_baas_ui_access',
    (SELECT NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid IN (SELECT rel FROM t) AND NOT c.relrowsecurity)
        AND (SELECT count(*) FROM pg_policy o WHERE o.polrelid IN (SELECT rel FROM t)) = 1
        AND EXISTS (SELECT 1 FROM pg_policy o WHERE o.polrelid = 'public.asaas_baas_ui_access'::regclass AND o.polcmd = 'r' AND o.polroles = ARRAY['authenticated'::regrole::oid])))
) c(id, ok) ORDER BY 1;
