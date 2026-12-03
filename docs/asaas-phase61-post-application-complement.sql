-- ShopDrive + Asaas, Phase 6.1 - Control C2, part 1, COMPLEMENT: the conferences that left migration 0098 because
-- a migration may not name the platform-managed roles. To be run right after
-- docs/asaas-phase61-post-application-validation.sql (lines 01 to 14, which already cover the attributes,
-- memberships and capabilities of those roles in lines 07 to 10). Not part of the migration's transaction.
-- One single SELECT over the catalogs: it writes nothing and calls no function of the phase.
-- Every line must return ok = true. Any false line: keep the infrastructure blocked, stop and report.
WITH plat AS (SELECT r.* FROM pg_roles r WHERE r.rolname IN ('sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez')),
tbl(rel) AS (VALUES ('public.store_charges'::regclass), ('public.asaas_order_payer_associations'::regclass)),
fn(f, rpc) AS (VALUES
  ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'::regprocedure, true),
  ('public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)'::regprocedure, true),
  ('public._guard_asaas_financial_writer()'::regprocedure, false),
  ('public._assert_asaas_financial_executor()'::regprocedure, false),
  ('public._guard_asaas_order_payer_association()'::regprocedure, false),
  ('public._block_asaas_financial_truncate()'::regprocedure, false),
  ('public._guard_store_charge_integrity()'::regprocedure, false))
SELECT '15 no role besides owner and superusers holds a direct write on the two tables; only exception, formal: INSERT of the two platform roles' AS conference,
  NOT EXISTS (SELECT 1 FROM pg_roles r, tbl JOIN pg_class c ON c.oid = tbl.rel, unnest(ARRAY['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
     WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> c.relowner
       AND has_table_privilege(r.oid, tbl.rel, p)
       AND NOT (p = 'INSERT' AND r.oid IN (SELECT oid FROM plat))) AS ok,
  NULL::text AS detail
UNION ALL SELECT '16 the two platform roles keep the reading they already had on both tables',
  (SELECT count(*) FROM plat, tbl WHERE has_table_privilege(plat.oid, tbl.rel, 'SELECT')) = 4, NULL
UNION ALL SELECT '17 direct table grants are exactly: owner; SELECT for service_role and the two platform roles; INSERT for the two platform roles; nothing grantable, no column grant',
  NOT EXISTS (SELECT 1 FROM tbl JOIN pg_class c ON c.oid = tbl.rel WHERE c.relacl IS NULL)
  AND NOT EXISTS (SELECT 1 FROM tbl JOIN pg_class c ON c.oid = tbl.rel, aclexplode(c.relacl) a
     WHERE a.grantee <> c.relowner
       AND NOT (a.privilege_type = 'SELECT' AND NOT a.is_grantable
                AND (a.grantee = 'service_role'::regrole OR a.grantee IN (SELECT oid FROM plat)))
       AND NOT (a.privilege_type = 'INSERT' AND NOT a.is_grantable AND a.grantee IN (SELECT oid FROM plat)))
  AND NOT EXISTS (SELECT 1 FROM pg_attribute t JOIN tbl ON tbl.rel = t.attrelid WHERE t.attacl IS NOT NULL),
  (SELECT string_agg(c.relname || '=' || c.relacl::text, ' ' ORDER BY c.relname) FROM tbl JOIN pg_class c ON c.oid = tbl.rel)
UNION ALL SELECT '18 effective table privileges of every role: no REFERENCES or TRIGGER; reading only by service_role, the two platform roles and global read-only holders',
  NOT EXISTS (SELECT 1 FROM pg_roles r, tbl JOIN pg_class c ON c.oid = tbl.rel
     WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> c.relowner
       AND (has_table_privilege(r.oid, tbl.rel, 'REFERENCES') OR has_table_privilege(r.oid, tbl.rel, 'TRIGGER')
            OR (has_table_privilege(r.oid, tbl.rel, 'SELECT') AND r.rolname <> 'service_role'
                AND r.oid NOT IN (SELECT oid FROM plat) AND NOT pg_has_role(r.oid, 'pg_read_all_data', 'USAGE')))),
  (SELECT string_agg(DISTINCT r.rolname, ' ') FROM pg_roles r, tbl WHERE r.rolname !~ '^pg_' AND NOT r.rolsuper AND has_table_privilege(r.oid, tbl.rel, 'SELECT'))
UNION ALL SELECT '19 direct function grants are exactly: owner; service_role on the two RPCs; default EXECUTE of the platform roles; nothing grantable, nothing for PUBLIC',
  NOT EXISTS (SELECT 1 FROM fn JOIN pg_proc p ON p.oid = fn.f WHERE p.proacl IS NULL)
  AND NOT EXISTS (SELECT 1 FROM fn JOIN pg_proc p ON p.oid = fn.f, aclexplode(p.proacl) a
     WHERE a.grantee <> p.proowner
       AND NOT (fn.rpc AND NOT a.is_grantable AND a.grantee = 'service_role'::regrole)
       AND NOT (NOT a.is_grantable AND a.grantee IN (SELECT oid FROM plat))), NULL
UNION ALL SELECT '20 effective EXECUTE of every role: only service_role on the two RPCs and the platform roles (refused by Control B)',
  NOT EXISTS (SELECT 1 FROM pg_roles r, fn JOIN pg_proc p ON p.oid = fn.f
     WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> p.proowner
       AND has_function_privilege(r.oid, fn.f, 'EXECUTE')
       AND NOT (fn.rpc AND r.rolname = 'service_role')
       AND r.oid NOT IN (SELECT oid FROM plat)),
  (SELECT string_agg(DISTINCT r.rolname, ' ') FROM pg_roles r, fn WHERE r.rolname !~ '^pg_' AND NOT r.rolsuper AND has_function_privilege(r.oid, fn.f, 'EXECUTE'))
ORDER BY 1;
