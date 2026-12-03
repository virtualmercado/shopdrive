-- ShopDrive + Asaas, Phase 6.1 - Control C2, part 1: read-only conference AFTER migration 0098 is applied.
-- One single SELECT. It writes nothing, locks nothing beyond ordinary reads, calls no function of the phase and
-- uses no order, customer or financial row (the only table reads are two row counts).
-- Every line must return ok = true. Any false line means the protection is not as approved: stop and report.
WITH maint AS (SELECT r.* FROM pg_roles r WHERE r.rolname IN ('sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez')),
tbl(rel) AS (VALUES ('public.store_charges'::regclass), ('public.asaas_order_payer_associations'::regclass)),
fn(f, definer) AS (VALUES
  ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'::regprocedure, true),
  ('public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)'::regprocedure, true),
  ('public._guard_asaas_financial_writer()'::regprocedure, false),
  ('public._assert_asaas_financial_executor()'::regprocedure, false),
  ('public._guard_asaas_order_payer_association()'::regprocedure, false),
  ('public._block_asaas_financial_truncate()'::regprocedure, false),
  ('public._guard_store_charge_integrity()'::regprocedure, false)),
trg(rel, name, f, typ) AS (VALUES
  ('public.store_charges'::regclass, 'a00_asaas_financial_writer_row', 'public._guard_asaas_financial_writer()'::regprocedure, 31),
  ('public.store_charges'::regclass, 'a00_asaas_financial_writer_stmt', 'public._guard_asaas_financial_writer()'::regprocedure, 46),
  ('public.asaas_order_payer_associations'::regclass, 'a00_asaas_financial_writer_row', 'public._guard_asaas_financial_writer()'::regprocedure, 31),
  ('public.asaas_order_payer_associations'::regclass, 'a00_asaas_financial_writer_stmt', 'public._guard_asaas_financial_writer()'::regprocedure, 62),
  ('public.store_charges'::regclass, 'trg_store_charge_integrity', 'public._guard_store_charge_integrity()'::regprocedure, 31),
  ('public.store_charges'::regclass, 'trg_store_charges_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure, 34),
  ('public.asaas_order_payer_associations'::regclass, 'trg_asaas_order_payer_association', 'public._guard_asaas_order_payer_association()'::regprocedure, 31),
  ('public.asaas_order_payer_associations'::regclass, 'trg_asaas_order_payer_association_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure, 34)),
own AS (SELECT relowner AS o FROM pg_class WHERE oid = 'public.store_charges'::regclass)
SELECT '01 both tables and the seven functions share one owner, not a maintenance role' AS conference,
  (SELECT count(*) FROM tbl JOIN pg_class c ON c.oid = tbl.rel, own WHERE c.relowner = own.o) = 2
  AND (SELECT count(*) FROM fn JOIN pg_proc p ON p.oid = fn.f, own WHERE p.proowner = own.o) = 7
  AND NOT EXISTS (SELECT 1 FROM maint, own WHERE maint.oid = own.o) AS ok,
  (SELECT o::regrole::text FROM own) AS detail
UNION ALL SELECT '02 seven functions: PL/pgSQL, safe search_path only, guards as invoker, RPCs as owner',
  (SELECT count(*) FROM fn JOIN pg_proc p ON p.oid = fn.f
     WHERE p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
       AND p.proconfig = ARRAY['search_path=pg_catalog, public, pg_temp'] AND p.prosecdef = fn.definer) = 7, NULL
UNION ALL SELECT '03 both RPCs call the executor check before anything else; both guards keep their refusal',
  (SELECT count(*) FROM fn JOIN pg_proc p ON p.oid = fn.f WHERE fn.definer
     AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '') ~ '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_financial_executor\(\);') = 2
  AND (SELECT prosrc LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED''%' FROM pg_proc WHERE oid = 'public._guard_asaas_financial_writer()'::regprocedure)
  AND (SELECT prosrc LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED''%' FROM pg_proc WHERE oid = 'public._assert_asaas_financial_executor()'::regprocedure), NULL
UNION ALL SELECT '04 row-level security enabled on both tables, no policy',
  (SELECT count(*) FROM tbl JOIN pg_class c ON c.oid = tbl.rel WHERE c.relrowsecurity) = 2
  AND NOT EXISTS (SELECT 1 FROM pg_policy WHERE polrelid IN (SELECT rel FROM tbl)), NULL
UNION ALL SELECT '05 eight protection triggers exactly as created and enabled',
  (SELECT count(*) FROM trg JOIN pg_trigger g ON g.tgrelid = trg.rel AND g.tgname = trg.name
     WHERE g.tgfoid = trg.f AND g.tgtype = trg.typ AND g.tgenabled = 'O' AND NOT g.tgisinternal
       AND g.tgqual IS NULL AND g.tgattr::text = '' AND g.tgconstraint = 0 AND g.tgparentid = 0) = 8, NULL
UNION ALL SELECT '06 no trigger of the two tables is switched off; the guard sorts first',
  NOT EXISTS (SELECT 1 FROM pg_trigger g WHERE g.tgrelid IN (SELECT rel FROM tbl) AND NOT g.tgisinternal
     AND (g.tgenabled NOT IN ('O', 'A')
          OR (g.tgname NOT IN ('a00_asaas_financial_writer_row', 'a00_asaas_financial_writer_stmt')
              AND g.tgname::text COLLATE "C" < 'a00_asaas_financial_writer_stmt' COLLATE "C"))), NULL
UNION ALL SELECT '07 maintenance roles: both exist, not superuser, no CREATEROLE, no replication',
  (SELECT count(*) FROM maint WHERE NOT rolsuper AND NOT rolcreaterole AND NOT rolreplication) = 2,
  (SELECT string_agg(rolname, ', ' ORDER BY rolname) FROM maint)
UNION ALL SELECT '08 maintenance roles: member of no role, can use or assume no other role',
  NOT EXISTS (SELECT 1 FROM pg_auth_members m JOIN maint ON maint.oid = m.member)
  AND NOT EXISTS (SELECT 1 FROM maint, pg_roles x WHERE x.oid <> maint.oid
     AND (pg_has_role(maint.oid, x.oid, 'MEMBER') OR pg_has_role(maint.oid, x.oid, 'USAGE') OR pg_has_role(maint.oid, x.oid, 'SET'))), NULL
UNION ALL SELECT '09 maintenance roles: cannot switch triggers off, own neither schema nor database, cannot create in public, no TRIGGER privilege',
  NOT EXISTS (SELECT 1 FROM maint WHERE has_parameter_privilege(maint.oid, 'session_replication_role', 'SET')
     OR has_schema_privilege(maint.oid, 'public', 'CREATE')
     OR EXISTS (SELECT 1 FROM pg_namespace n WHERE n.nspname = 'public' AND n.nspowner = maint.oid)
     OR EXISTS (SELECT 1 FROM pg_database d WHERE d.datname = current_database() AND d.datdba = maint.oid)
     OR EXISTS (SELECT 1 FROM tbl WHERE has_table_privilege(maint.oid, tbl.rel, 'TRIGGER'))), NULL
UNION ALL SELECT '10 maintenance roles: formal table privileges are SELECT and the default INSERT only',
  NOT EXISTS (SELECT 1 FROM maint, tbl, unnest(ARRAY['UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES']) p
     WHERE has_table_privilege(maint.oid, tbl.rel, p)), NULL
UNION ALL SELECT '11 service_role: reads both tables, executes the two RPCs only, no direct write',
  (SELECT bool_and(has_table_privilege('service_role', tbl.rel, 'SELECT')) FROM tbl)
  AND NOT EXISTS (SELECT 1 FROM tbl, unnest(ARRAY['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p WHERE has_table_privilege('service_role', tbl.rel, p))
  AND (SELECT bool_and(has_function_privilege('service_role', fn.f, 'EXECUTE') = fn.definer) FROM fn), NULL
UNION ALL SELECT '12 anon, authenticated and authenticator (no role selected): no table or function access',
  NOT EXISTS (SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'authenticator']) r, tbl,
     unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p WHERE has_table_privilege(r, tbl.rel, p))
  AND NOT EXISTS (SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'authenticator']) r, fn WHERE has_function_privilege(r, fn.f, 'EXECUTE')), NULL
UNION ALL SELECT '13 API path as expected: authenticator logs in and may switch to service_role; neither is superuser',
  EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
  AND EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper)
  AND pg_has_role('authenticator', 'service_role', 'SET'), NULL
UNION ALL SELECT '14 no operational record: both tables empty',
  (SELECT count(*) FROM public.store_charges) = 0 AND (SELECT count(*) FROM public.asaas_order_payer_associations) = 0,
  (SELECT count(*) FROM public.store_charges)::text || ' / ' || (SELECT count(*) FROM public.asaas_order_payer_associations)::text
ORDER BY 1;
