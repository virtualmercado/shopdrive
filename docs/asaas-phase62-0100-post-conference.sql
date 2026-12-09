-- ASAAS FASE 6.2 - MIGRATION 0100 REFINADA - CONFERENCIA EXTERNA POSTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Executar pelo mecanismo de consulta somente leitura imediatamente depois de aplicar a migration.
-- Resultado exigido: 17 linhas, todas ok = true. Qualquer false: manter tudo operacionalmente bloqueado, nao ligar o
-- roteamento financeiro e apresentar a estrategia de correcao. Nenhuma reversao e automatica.
WITH owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_charges'::regclass),
t AS (SELECT unnest(ARRAY['public.store_charges','public.asaas_financial_webhook_events']::regclass[]) AS rel),
maint AS (SELECT r.* FROM pg_roles r WHERE r.rolname = ANY (ARRAY['sandbox_exec','sandbox_exec_nkoogfznnqlnragbauez']::name[])),
priv AS (SELECT t.rel, r.rolname, r.oid AS roleid,
           (SELECT coalesce(string_agg(p, ',' ORDER BY p), '') FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p WHERE has_table_privilege(r.oid, t.rel, p)) AS p,
           EXISTS (SELECT 1 FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p WHERE has_table_privilege(r.oid, t.rel, p || ' WITH GRANT OPTION')) AS grantable
         FROM t, pg_roles r WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner)),
rpc(sig, vol) AS (VALUES
    ('public.record_asaas_financial_webhook_event(uuid,text,text,text,text,text,jsonb,text,text)', 'v'),
    ('public.process_asaas_financial_webhook_event(uuid,uuid)', 'v'),
    ('public.recover_asaas_financial_webhook_events(uuid,integer,boolean,boolean)', 'v'),
    ('public.list_asaas_financial_recovery_stores(integer)', 's'),
    ('public.begin_asaas_charge_reconciliation(uuid,text)', 'v'),
    ('public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)', 'v')),
internal(sig) AS (VALUES
    ('public._guard_store_charge_financial_projection()'), ('public._guard_asaas_financial_event()'), ('public._asaas_financial_event_kind(text)'),
    ('public._asaas_charge_transition_allowed(text,text)'), ('public._asaas_money(text)'), ('public._asaas_date(text)'),
    ('public._asaas_charge_payload_verdict(uuid,jsonb)'), ('public._asaas_event_status_verdict(text,jsonb)'),
    ('public._finish_asaas_financial_event(uuid,text,text,uuid,boolean)'), ('public._apply_asaas_financial_event(uuid)'),
    ('public._settle_asaas_financial_event_by_snapshot(uuid,uuid,boolean)'), ('public._process_asaas_financial_event(uuid,uuid,boolean)')),
shared(sig, src_md5) AS (VALUES
    ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca'),
    ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a'),
    ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8'),
    ('public._guard_store_charge_integrity()', '19f52adb1e76675558281b5911bb1a6a')),
trg(rel, name, fn, typ) AS (VALUES
    ('public.asaas_financial_webhook_events', 'a00_asaas_financial_writer_row', 'public._guard_asaas_financial_writer()', 31),
    ('public.asaas_financial_webhook_events', 'a00_asaas_financial_writer_stmt', 'public._guard_asaas_financial_writer()', 62),
    ('public.asaas_financial_webhook_events', 'trg_asaas_financial_event_integrity', 'public._guard_asaas_financial_event()', 31),
    ('public.asaas_financial_webhook_events', 'trg_asaas_financial_webhook_events_no_truncate', 'public._block_asaas_financial_truncate()', 34),
    ('public.store_charges', 'a00_asaas_financial_writer_row', 'public._guard_asaas_financial_writer()', 31),
    ('public.store_charges', 'a00_asaas_financial_writer_stmt', 'public._guard_asaas_financial_writer()', 46),
    ('public.store_charges', 'trg_store_charge_financial_projection', 'public._guard_store_charge_financial_projection()', 23),
    ('public.store_charges', 'trg_store_charge_integrity', 'public._guard_store_charge_integrity()', 31),
    ('public.store_charges', 'trg_store_charges_no_truncate', 'public._block_asaas_financial_truncate()', 34),
    ('public.store_charges', 'trg_store_charges_external_reference', 'public._store_charges_enforce_external_reference()', 23),
    ('public.store_charges', 'trg_store_charges_updated_at', 'public.update_updated_at_column()', 19))
SELECT c.id, c.ok FROM (VALUES
  ('Q01 papeis internos: atributos inalterados, sem objetos nem CREATE em public',
    (SELECT (SELECT count(*) = 2 AND bool_and(rolcanlogin AND rolbypassrls AND NOT rolsuper AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication) FROM maint)
        AND NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relowner IN (SELECT oid FROM maint))
        AND NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proowner IN (SELECT oid FROM maint))
        AND NOT EXISTS (SELECT 1 FROM maint WHERE has_schema_privilege(maint.oid, 'public', 'CREATE')))),
  ('Q02 papeis internos nas duas tabelas: so SELECT e INSERT (o INSERT e recusado pelo Controle A), nada repassavel',
    (SELECT count(*) = 4 AND bool_and(p = 'INSERT,SELECT' AND NOT grantable) FROM priv WHERE roleid IN (SELECT oid FROM maint))),
  ('Q03 papeis da aplicacao nas duas tabelas: service_role so SELECT; anon, authenticated e authenticator nada',
    (SELECT count(*) = 8 AND bool_and(CASE WHEN rolname = 'service_role' THEN p = 'SELECT' ELSE p = '' END AND NOT grantable) FROM priv WHERE rolname IN ('anon','authenticated','authenticator','service_role'))),
  ('Q04 nenhum outro papel tem privilegio nas duas tabelas, alem da leitura dos detentores da leitura global; nenhuma concessao por coluna',
    (SELECT NOT EXISTS (SELECT 1 FROM priv WHERE roleid NOT IN (SELECT oid FROM maint) AND rolname NOT IN ('anon','authenticated','authenticator','service_role')
                          AND p <> '' AND NOT (p = 'SELECT' AND NOT grantable AND pg_has_role(roleid, 'pg_read_all_data', 'USAGE')))
        AND NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid IN (SELECT rel FROM t) AND a.attacl IS NOT NULL))),
  ('Q05 um unico dono: as duas tabelas, as seis RPCs, as doze funcoes internas e as quatro protecoes compartilhadas',
    (SELECT (SELECT bool_and(c.relowner = (SELECT oid FROM owner)) FROM pg_class c WHERE c.oid IN (SELECT rel FROM t))
        AND (SELECT count(*) = 22 AND bool_and(p.proowner = (SELECT oid FROM owner)) FROM (SELECT sig FROM rpc UNION ALL SELECT sig FROM internal UNION ALL SELECT sig FROM shared) f
               JOIN pg_proc p ON p.oid = to_regprocedure(f.sig)))),
  ('Q06 as seis RPCs: SECURITY DEFINER, PL/pgSQL, search_path seguro, retorno jsonb, volatilidade esperada, assertiva de executor como primeira instrucao',
    (SELECT count(*) = 6 AND bool_and(p.prosecdef AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp'] AND p.provolatile::text = rpc.vol
              AND NOT p.proleakproof AND NOT p.proretset AND p.prorettype = 'jsonb'::regtype AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
              AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_financial_executor\(\);')
       FROM rpc JOIN pg_proc p ON p.oid = to_regprocedure(rpc.sig))),
  ('Q07 EXECUTE efetivo nas seis RPCs: so service_role e o papel interno do projeto (recusado pelo Controle B)',
    (SELECT bool_and((SELECT coalesce(string_agg(r.rolname, ',' ORDER BY r.rolname COLLATE "C"), '') FROM pg_roles r
                       WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner) AND has_function_privilege(r.oid, to_regprocedure(rpc.sig), 'EXECUTE'))
             = 'sandbox_exec_nkoogfznnqlnragbauez,service_role') FROM rpc)),
  ('Q08 as doze funcoes internas: nunca SECURITY DEFINER, search_path seguro; EXECUTE efetivo so do dono e do papel interno do projeto (sem privilegio de escrita nas tabelas)',
    (SELECT count(*) = 12 AND bool_and(NOT p.prosecdef AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp'] AND NOT p.proleakproof
              AND (SELECT coalesce(string_agg(r.rolname, ',' ORDER BY r.rolname COLLATE "C"), '') FROM pg_roles r
                    WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner) AND has_function_privilege(r.oid, p.oid, 'EXECUTE')) = 'sandbox_exec_nkoogfznnqlnragbauez')
       FROM internal JOIN pg_proc p ON p.oid = to_regprocedure(internal.sig))),
  ('Q09 nada repassavel e nada para PUBLIC nas dezoito funcoes novas',
    (SELECT NOT EXISTS (SELECT 1 FROM (SELECT sig FROM rpc UNION ALL SELECT sig FROM internal) f JOIN pg_proc p ON p.oid = to_regprocedure(f.sig), aclexplode(p.proacl) a
                         WHERE a.grantee <> p.proowner AND (a.is_grantable OR a.grantee = 0))
        AND NOT EXISTS (SELECT 1 FROM (SELECT sig FROM rpc UNION ALL SELECT sig FROM internal) f JOIN pg_proc p ON p.oid = to_regprocedure(f.sig) WHERE p.proacl IS NULL))),
  ('Q10 protecoes compartilhadas (0098) com o corpo homologado, sem SECURITY DEFINER, search_path seguro',
    (SELECT count(*) = 4 AND bool_and(md5(p.prosrc) = shared.src_md5 AND NOT p.prosecdef AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp'])
       FROM shared JOIN pg_proc p ON p.oid = to_regprocedure(shared.sig))),
  ('Q11 gatilhos: exatamente 4 na tabela de eventos e 7 em store_charges, com funcao, nivel, momento e eventos esperados, ativos, sem condicao',
    (SELECT (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_financial_webhook_events'::regclass AND NOT g.tgisinternal) = 4
        AND (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.store_charges'::regclass AND NOT g.tgisinternal) = 7
        AND (SELECT count(*) = 11 FROM trg JOIN pg_trigger g ON g.tgrelid = trg.rel::regclass AND g.tgname = trg.name AND g.tgfoid = to_regprocedure(trg.fn)
               AND g.tgtype = trg.typ AND g.tgenabled = 'O' AND NOT g.tgisinternal AND g.tgqual IS NULL AND g.tgattr::text = '' AND g.tgconstraint = 0 AND g.tgparentid = 0))),
  ('Q12 a guarda de escrita dispara primeiro nas duas tabelas',
    (SELECT NOT EXISTS (SELECT 1 FROM pg_trigger g WHERE g.tgrelid IN (SELECT rel FROM t) AND NOT g.tgisinternal
                          AND g.tgname NOT IN ('a00_asaas_financial_writer_row', 'a00_asaas_financial_writer_stmt')
                          AND g.tgname::text COLLATE "C" < 'a00_asaas_financial_writer_stmt' COLLATE "C"))),
  ('Q13 RLS ativo nas duas tabelas, nenhuma politica',
    (SELECT (SELECT bool_and(c.relrowsecurity) FROM pg_class c WHERE c.oid IN (SELECT rel FROM t)) AND NOT EXISTS (SELECT 1 FROM pg_policy WHERE polrelid IN (SELECT rel FROM t)))),
  ('Q14 store_charges: oito colunas novas com tipo e obrigatoriedade esperados; cinco regras novas e sete regras da 0098 validadas',
    (SELECT (SELECT coalesce(string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod) || ':' || a.attnotnull, ',' ORDER BY a.attname), '') FROM pg_attribute a
               WHERE a.attrelid = 'public.store_charges'::regclass AND NOT a.attisdropped
                 AND a.attname IN ('paid_value','refunded_value','refunded_at','bank_slip_cancelled_at','provider_removal_event_at','provider_state_revision','reconciliation_ticket_at','provider_state_at'))
             = 'bank_slip_cancelled_at:timestamp with time zone:false,paid_value:numeric:false,provider_removal_event_at:timestamp with time zone:false,provider_state_at:timestamp with time zone:false,provider_state_revision:bigint:true,reconciliation_ticket_at:timestamp with time zone:false,refunded_at:timestamp with time zone:false,refunded_value:numeric:false'
        AND (SELECT count(*) = 12 FROM pg_constraint WHERE conrelid = 'public.store_charges'::regclass AND contype = 'c' AND convalidated
               AND conname IN ('store_charges_paid_value_check','store_charges_paid_status_check','store_charges_refunded_value_check','store_charges_refunded_status_check',
                               'store_charges_provider_state_revision_check','store_charges_authorized_terms_check','store_charges_original_value_exact_check','store_charges_value_exact_check',
                               'store_charges_net_value_exact_check','store_charges_fee_amount_exact_check','store_charges_currency_check','store_charges_lifecycle_check')))),
  ('Q15 Production bloqueado: a tabela de eventos so aceita sandbox e nao contem evento de outro ambiente',
    (SELECT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.asaas_financial_webhook_events'::regclass AND conname = 'asaas_financial_webhook_events_environment_check'
                      AND convalidated AND pg_get_constraintdef(oid) = 'CHECK ((environment = ''sandbox''::text))')
        AND NOT EXISTS (SELECT 1 FROM public.asaas_financial_webhook_events WHERE environment <> 'sandbox'))),
  ('Q16 caminho operacional: authenticator (login, nao superusuario) pode assumir service_role (nao superusuario)',
    (SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
        AND EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper) AND pg_has_role('authenticator', 'service_role', 'SET'))),
  ('Q17 a funcao de encerramento por estado oficial tem o corpo definitivo (recebimento exige liquidacao; estorno exige valor devolvido coerente)',
    (SELECT md5(p.prosrc) = 'b1f35d0e763e31393479381bd876688d' FROM pg_proc p WHERE p.oid = to_regprocedure('public._settle_asaas_financial_event_by_snapshot(uuid,uuid,boolean)'))),
  ('Q18 a aplicacao do estado oficial tem o corpo definitivo (estorno integral exige devolucao integral do valor pago; liquidacao nunca presumida)',
    (SELECT md5(p.prosrc) = '10935c8251a83b9a044909ad1587b3cb' FROM pg_proc p WHERE p.oid = to_regprocedure('public.apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)'))),
  ('Q19 a matriz de eventos tem o corpo definitivo (evento ja coberto por consulta oficial segue as exigencias da reconciliacao, inclusive no reprocessamento manual)',
    (SELECT md5(p.prosrc) = '8844429e2ed62cc084e716d977ef1865' FROM pg_proc p WHERE p.oid = to_regprocedure('public._apply_asaas_financial_event(uuid)')))
) c(id, ok) ORDER BY c.id;
