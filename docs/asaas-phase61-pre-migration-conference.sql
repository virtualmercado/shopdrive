-- ShopDrive + Asaas, Phase 6.1 - external conference BEFORE migration 0098 (docs/asaas-phase61-migration-0098.sql).
-- Not a migration and not part of its transaction. One single SELECT over the catalogs: it writes nothing, calls no
-- function of the phase and reads no order, customer or financial row (the only table read is one row count).
-- It confers what the migration may not name: the two platform-managed roles Controls A and B depend on.
-- Every line must return ok = true. Any false line: do NOT apply the migration; stop and report.
WITH plat AS (SELECT r.* FROM pg_roles r WHERE r.rolname IN ('sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez')),
own AS (SELECT relowner AS o FROM pg_class WHERE oid = 'public.store_charges'::regclass),
dacl AS (SELECT d.defaclrole, d.defaclobjtype::text AS objtype, a.grantee, a.privilege_type, a.is_grantable
         FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) a
         WHERE d.defaclnamespace IN (0, 'public'::regnamespace) AND d.defaclobjtype::text IN ('r', 'f'))
SELECT 'P01 platform roles: both exist, not superuser, no CREATEROLE, no replication' AS conference,
  (SELECT count(*) FROM plat WHERE NOT rolsuper AND NOT rolcreaterole AND NOT rolreplication) = 2 AS ok,
  (SELECT string_agg(rolname || '[login=' || rolcanlogin || ',bypassrls=' || rolbypassrls || ',inherit=' || rolinherit || ']', ' ' ORDER BY rolname) FROM plat) AS detail
UNION ALL SELECT 'P02 platform roles: member of no role, can use or assume no other role',
  NOT EXISTS (SELECT 1 FROM pg_auth_members m JOIN plat ON plat.oid = m.member)
  AND NOT EXISTS (SELECT 1 FROM plat, pg_roles x WHERE x.oid <> plat.oid
     AND (pg_has_role(plat.oid, x.oid, 'MEMBER') OR pg_has_role(plat.oid, x.oid, 'USAGE') OR pg_has_role(plat.oid, x.oid, 'SET'))), NULL
UNION ALL SELECT 'P03 platform roles: cannot switch triggers off, own neither schema nor database, cannot create in public',
  NOT EXISTS (SELECT 1 FROM plat WHERE has_parameter_privilege(plat.oid, 'session_replication_role', 'SET')
     OR has_schema_privilege(plat.oid, 'public', 'CREATE')
     OR EXISTS (SELECT 1 FROM pg_namespace n WHERE n.nspname = 'public' AND n.nspowner = plat.oid)
     OR EXISTS (SELECT 1 FROM pg_database d WHERE d.datname = current_database() AND d.datdba = plat.oid)), NULL
UNION ALL SELECT 'P04 charges table today: not owned by a platform role; platform roles hold SELECT and INSERT only, nothing grantable',
  NOT EXISTS (SELECT 1 FROM plat, own WHERE plat.oid = own.o)
  AND NOT EXISTS (SELECT 1 FROM plat, unnest(ARRAY['UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
     WHERE has_table_privilege(plat.oid, 'public.store_charges'::regclass, p))
  AND (SELECT count(*) FROM plat WHERE has_table_privilege(plat.oid, 'public.store_charges'::regclass, 'SELECT')) = 2
  AND NOT EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a, plat
     WHERE c.oid = 'public.store_charges'::regclass AND a.grantee = plat.oid AND a.is_grantable),
  (SELECT o::regrole::text FROM own)
UNION ALL SELECT 'P05 default privileges for new objects: platform roles receive SELECT and INSERT on tables, EXECUTE on functions, nothing grantable',
  NOT EXISTS (SELECT 1 FROM dacl JOIN plat ON plat.oid = dacl.grantee
     WHERE dacl.is_grantable OR (dacl.objtype = 'r' AND dacl.privilege_type NOT IN ('SELECT', 'INSERT'))
        OR (dacl.objtype = 'f' AND dacl.privilege_type <> 'EXECUTE')),
  (SELECT string_agg(DISTINCT plat.rolname || ':' || dacl.objtype || ':' || dacl.privilege_type, ' ') FROM dacl JOIN plat ON plat.oid = dacl.grantee)
UNION ALL SELECT 'P06 default privileges for new objects: no grantee beyond the owner, the three application roles the migration resets and the platform roles',
  NOT EXISTS (SELECT 1 FROM dacl, own WHERE dacl.grantee <> dacl.defaclrole AND dacl.grantee <> own.o
     AND dacl.grantee NOT IN (SELECT oid FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role'))
     AND dacl.grantee NOT IN (SELECT oid FROM plat)), NULL
UNION ALL SELECT 'P07 charges table today: no other role holds any privilege (global read-only holders: SELECT only)',
  NOT EXISTS (SELECT 1 FROM pg_roles r, own
     WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> own.o
       AND r.rolname NOT IN ('anon', 'authenticated', 'service_role') AND r.oid NOT IN (SELECT oid FROM plat)
       AND (EXISTS (SELECT 1 FROM unnest(ARRAY['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
                    WHERE has_table_privilege(r.oid, 'public.store_charges'::regclass, p))
            OR (has_table_privilege(r.oid, 'public.store_charges'::regclass, 'SELECT')
                AND NOT pg_has_role(r.oid, 'pg_read_all_data', 'USAGE')))), NULL
UNION ALL SELECT 'P08 roles the migration names exist; API path: authenticator logs in and may switch to service_role, neither is superuser',
  (SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'authenticator', 'service_role') AND NOT rolsuper) = 4
  AND EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin)
  AND pg_has_role('authenticator', 'service_role', 'SET'), NULL
UNION ALL SELECT 'P09 starting point: charges table empty and nothing of the phase exists yet',
  (SELECT count(*) FROM public.store_charges) = 0
  AND to_regclass('public.asaas_order_payer_associations') IS NULL
  AND NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN (
     'reserve_asaas_charge', 'get_asaas_charge_reservation', '_guard_asaas_financial_writer', '_assert_asaas_financial_executor',
     '_guard_asaas_order_payer_association', '_block_asaas_financial_truncate', '_guard_store_charge_integrity')),
  (SELECT count(*) FROM public.store_charges)::text
ORDER BY 1;
