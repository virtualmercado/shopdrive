-- ASAAS FASE 6.2 - MIGRATION 0100 REFINADA - CONFERENCIA EXTERNA ANTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Executar pelo mecanismo de consulta somente leitura imediatamente antes de aplicar a migration.
-- Resultado exigido: 12 linhas, todas ok = true. Qualquer false: nao aplicar.
WITH owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_charges'::regclass),
maint AS (SELECT r.* FROM pg_roles r WHERE r.rolname = ANY (ARRAY['sandbox_exec','sandbox_exec_nkoogfznnqlnragbauez']::name[])),
priv AS (SELECT r.rolname, r.oid AS roleid,
           (SELECT coalesce(string_agg(p, ',' ORDER BY p), '') FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p WHERE has_table_privilege(r.oid, 'public.store_charges', p)) AS p
         FROM pg_roles r WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> (SELECT oid FROM owner)),
shared(sig, src_md5) AS (VALUES
    ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca'),
    ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a'),
    ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8'),
    ('public._guard_store_charge_integrity()', '19f52adb1e76675558281b5911bb1a6a')),
trg(name, fn, typ) AS (VALUES
    ('a00_asaas_financial_writer_row', 'public._guard_asaas_financial_writer()', 31),
    ('a00_asaas_financial_writer_stmt', 'public._guard_asaas_financial_writer()', 46),
    ('trg_store_charge_integrity', 'public._guard_store_charge_integrity()', 31),
    ('trg_store_charges_no_truncate', 'public._block_asaas_financial_truncate()', 34),
    ('trg_store_charges_external_reference', 'public._store_charges_enforce_external_reference()', 23),
    ('trg_store_charges_updated_at', 'public.update_updated_at_column()', 19))
SELECT c.id, c.ok FROM (VALUES
  ('P01 fases anteriores presentes (Controles A e B da 0098, controles da 0099)',
    (SELECT to_regprocedure('public._assert_asaas_financial_executor()') IS NOT NULL AND to_regprocedure('public._guard_asaas_financial_writer()') IS NOT NULL
        AND to_regprocedure('public._block_asaas_financial_truncate()') IS NOT NULL AND to_regprocedure('public._guard_store_charge_integrity()') IS NOT NULL
        AND to_regprocedure('public._guard_asaas_core_writer()') IS NOT NULL AND to_regprocedure('public._assert_asaas_backend_executor()') IS NOT NULL)),
  ('P02 nenhum objeto da migration 0100 existe (tabela, oito colunas, dezoito funcoes)',
    (SELECT to_regclass('public.asaas_financial_webhook_events') IS NULL
        AND NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.store_charges'::regclass AND NOT attisdropped
              AND attname IN ('paid_value','refunded_value','refunded_at','bank_slip_cancelled_at','provider_removal_event_at','provider_state_revision','reconciliation_ticket_at','provider_state_at'))
        AND NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN (
              '_guard_store_charge_financial_projection','_guard_asaas_financial_event','_asaas_financial_event_kind','_asaas_charge_transition_allowed','_asaas_money','_asaas_date',
              '_asaas_charge_payload_verdict','_asaas_event_status_verdict','_finish_asaas_financial_event','_apply_asaas_financial_event','_settle_asaas_financial_event_by_snapshot',
              '_process_asaas_financial_event','record_asaas_financial_webhook_event','process_asaas_financial_webhook_event','recover_asaas_financial_webhook_events',
              'list_asaas_financial_recovery_stores','begin_asaas_charge_reconciliation','apply_asaas_charge_provider_snapshot')))),
  ('P03 store_charges vazia',
    (SELECT NOT EXISTS (SELECT 1 FROM public.store_charges))),
  ('P04 um unico dono: store_charges, associacoes de pagador e as quatro protecoes compartilhadas',
    (SELECT (SELECT relowner FROM pg_class WHERE oid = 'public.asaas_order_payer_associations'::regclass) = (SELECT oid FROM owner)
        AND (SELECT count(*) = 4 AND bool_and(p.proowner = (SELECT oid FROM owner)) FROM shared JOIN pg_proc p ON p.oid = to_regprocedure(shared.sig)))),
  ('P05 protecoes compartilhadas com o corpo homologado, PL/pgSQL, sem SECURITY DEFINER, search_path seguro',
    (SELECT count(*) = 4 AND bool_and(md5(p.prosrc) = shared.src_md5 AND NOT p.prosecdef AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp']
              AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')) FROM shared JOIN pg_proc p ON p.oid = to_regprocedure(shared.sig))),
  ('P06 store_charges: exatamente os seis gatilhos atuais, ativos, sem condicao nem lista de colunas',
    (SELECT (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.store_charges'::regclass AND NOT g.tgisinternal) = 6
        AND (SELECT count(*) = 6 FROM trg JOIN pg_trigger g ON g.tgrelid = 'public.store_charges'::regclass AND g.tgname = trg.name AND g.tgfoid = to_regprocedure(trg.fn)
               AND g.tgtype = trg.typ AND g.tgenabled = 'O' AND NOT g.tgisinternal AND g.tgqual IS NULL AND g.tgattr::text = '' AND g.tgconstraint = 0 AND g.tgparentid = 0))),
  ('P07 store_charges: RLS ativo, nenhuma politica',
    (SELECT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.store_charges'::regclass) AND NOT EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = 'public.store_charges'::regclass))),
  ('P08 store_charges: service_role so SELECT; anon, authenticated e authenticator nada; nenhuma concessao por coluna',
    (SELECT bool_and(CASE WHEN rolname = 'service_role' THEN p = 'SELECT' ELSE p = '' END) FROM priv WHERE rolname IN ('anon','authenticated','authenticator','service_role'))
      AND NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.store_charges'::regclass AND attacl IS NOT NULL)),
  ('P09 store_charges: nenhum papel alem do dono e de superusuarios tem UPDATE, DELETE, TRUNCATE, REFERENCES ou TRIGGER',
    (SELECT NOT EXISTS (SELECT 1 FROM priv WHERE p ~ '(UPDATE|DELETE|TRUNCATE|REFERENCES|TRIGGER)'))),
  ('P10 papeis internos: atributos inalterados, so SELECT e INSERT em store_charges (INSERT recusado pelo Controle A), sem objetos nem CREATE em public',
    (SELECT (SELECT count(*) = 2 AND bool_and(rolcanlogin AND rolbypassrls AND NOT rolsuper AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication) FROM maint)
        AND (SELECT count(*) = 2 AND bool_and(p = 'INSERT,SELECT') FROM priv WHERE roleid IN (SELECT oid FROM maint))
        AND NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relowner IN (SELECT oid FROM maint))
        AND NOT EXISTS (SELECT 1 FROM maint WHERE has_schema_privilege(maint.oid, 'public', 'CREATE')))),
  ('P11 caminho operacional: authenticator (login, nao superusuario) pode assumir service_role (nao superusuario)',
    (SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
        AND EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper) AND pg_has_role('authenticator', 'service_role', 'SET'))),
  ('P12 regras da 0098 presentes e validadas em store_charges (termos autorizados, valores exatos, moeda, ciclo de vida)',
    (SELECT count(*) = 7 FROM pg_constraint WHERE conrelid = 'public.store_charges'::regclass AND contype = 'c' AND convalidated
        AND conname IN ('store_charges_authorized_terms_check','store_charges_original_value_exact_check','store_charges_value_exact_check','store_charges_net_value_exact_check',
                        'store_charges_fee_amount_exact_check','store_charges_currency_check','store_charges_lifecycle_check')))
) c(id, ok) ORDER BY c.id;
