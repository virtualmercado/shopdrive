"""Phase 6.1, Control C1 (structural, same transaction) and the read-only part of Control C2.
Disposable localhost PostgreSQL only, faithful replica of the hosted roles: non-superuser owner "postgres" that
administers the two maintenance roles and can neither inherit nor assume them. Tampered states must refuse the
whole migration and leave nothing behind. No hosted database, credentials or external calls.
"""
import hashlib
import importlib.util
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
os.environ['ASAAS_PHASE61_OWNER'] = 'postgres'
ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('charge', ROOT / 'scripts/test-asaas-charge-reservation-db.py')
m = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(m)
base = m.base
base.DATA = Path('/tmp/asaas-charge-c1-db')
base.PORT = '55463'
m.DB = 'asaas_c1_test'
m.APPLY = False
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
SQL = ROOT / 'docs/asaas-phase61-charge-reservation-c1.sql'
HIST = ROOT / 'docs/asaas-phase61-charge-reservation-final.sql'
REVIEW = ROOT / 'docs/asaas-phase61-charge-reservation-review.sql'
C2 = ROOT / 'docs/asaas-phase61-post-application-validation.sql'
SX, SX2 = m.MAINT
T, A_T = m.TABLES
PG = 'postgres'
MARK = '-- 11. Control C1'
RESULTS = []
GROUP = {}
CAP = 'ASAAS_PHASE61_UNEXPECTED_MAINTENANCE_CAPABILITY'
UNTOUCHED = ("SELECT (to_regclass('public.asaas_order_payer_associations') IS NULL AND NOT EXISTS(SELECT 1 FROM pg_proc WHERE proname IN "
             "('reserve_asaas_charge','get_asaas_charge_reservation','_guard_asaas_financial_writer','_assert_asaas_financial_executor','_guard_store_charge_integrity',"
             "'_guard_asaas_order_payer_association','_block_asaas_financial_truncate')) AND NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_name='store_charges' AND column_name='reservation_state')"
             " AND NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname IN ('a00_asaas_financial_writer_row','a00_asaas_financial_writer_stmt','trg_store_charge_integrity','trg_store_charges_no_truncate'))"
             " AND EXISTS(SELECT 1 FROM pg_indexes WHERE indexname='idx_store_charges_one_active_per_order'))::text;")


def run(role, query):
    return subprocess.run(['psql', f'postgresql://{role}@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable', '-X', '-q',
                           '-v', 'ON_ERROR_STOP=1', '-At', '-c', query], env=base.ENV, capture_output=True, text=True, input='')


def record(good, name, detail=''):
    RESULTS.append((good, name, detail))
    GROUP[name[0]] = GROUP.get(name[0], 0) + 1
    assert good, (name, detail)


def ok(name, role, query, expect=None):
    p = run(role, query)
    record(p.returncode == 0 and (expect is None or expect in p.stdout), name, (p.stdout or p.stderr).strip()[:300])
    return p.stdout.strip()


def denied(name, role, query, *expect):
    p = run(role, query)
    record(p.returncode != 0 and all(e in p.stderr for e in expect), name, p.stderr.strip().replace('\n', ' ')[:300])


def su(query):
    p = run('nobody', query)
    assert p.returncode == 0, p.stderr
    return p.stdout.strip()


def apply(text=None):
    """The whole migration, one transaction, by the non-superuser owner: exactly how it would be applied."""
    path = SQL
    if text is not None:
        path = Path('/tmp/asaas-c1-variant.sql')
        path.write_text(text)
    p = subprocess.run(['psql', f'postgresql://{PG}@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable', '-X', '-q', '-1',
                        '-v', 'ON_ERROR_STOP=1', '-f', str(path)], env=base.ENV, capture_output=True, text=True)
    return p.returncode, p.stderr


def refused(name, text, *expect):
    rc, err = apply(text)
    record(rc != 0 and all(e in err for e in expect), name, err.strip().replace('\n', ' ')[:300])
    record(su(UNTOUCHED) == 'true', name + ' -> full rollback, nothing of the phase exists')


def code(text):
    return re.sub(r'--[^\n]*', '', text)


def touches_maintenance_roles(text):
    for line in code(text).splitlines():
        if re.search(r'\b(GRANT|REVOKE|ALTER|DROP)\b', line, re.I) and re.search(r'sandbox_exec|%I|format\(', line, re.I):
            return True
    return bool(re.search(r"EXECUTE\s+format\(\s*'(GRANT|REVOKE|ALTER|DROP)", code(text), re.I))


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    shutil.rmtree(base.DATA, ignore_errors=True)
    m.setup()   # replica built, earlier phases applied, Phase 6.1 NOT applied
    new, old = SQL.read_text(), HIST.read_text()
    c1 = new[new.index(MARK):]
    block = c1[c1.index('DO $$'):]
    with_before = lambda extra: new.replace(MARK, extra + '\n' + MARK)

    # --- A. Scope of the substitution (static). ---
    record(sha(HIST) == '7fea80b6abb1ae7cd24934d3e30ac9b191212bb3b95b09306222819e2c6acc0b', 'A1 base SQL preserved byte for byte (7fea80b6)')
    record(sha(REVIEW) == 'b28e0102623717dc38b70421b0888e1f5843a44364b30d54bd5b752025be449c', 'A2 earlier reference SQL preserved byte for byte (b28e0102)')
    record(code(new[:new.index(MARK)]) == code(old[:old.index('-- 11. Control C.')]),
           'A3 sections 0 to 10b: every statement identical to the base SQL (Controls A and B, constraints, indexes, RPCs, grants, formal checks)')
    diff = [(a, b) for a, b in zip(old[:old.index('-- 11. Control C.')].splitlines(), new[:new.index(MARK)].splitlines()) if a != b]
    record(len(diff) == 2 and all(a.startswith('--') and b.startswith('--') for a, b in diff), 'A4 the only difference before section 11 is two comment lines', str(diff)[:200])
    record(not re.search(r"SET\s+(LOCAL\s+)?ROLE\s+\w|set_config\(\s*'role'|SESSION\s+AUTHORIZATION", code(new), re.I), 'A5 the new SQL never installs or assumes a role')
    record(bool(re.search(r"set_config\(\s*'role'", code(old))), 'A6 the same scan does flag the base SQL (the scan is not blind)')
    record(not touches_maintenance_roles(new), 'A7 no GRANT/REVOKE/ALTER/DROP reaches the maintenance roles')
    record(touches_maintenance_roles(REVIEW.read_text()), 'A8 the same scan does flag the earlier reference SQL')
    record(not re.search(r'\b(INSERT\s+INTO|UPDATE\s+public|DELETE\s+FROM|TRUNCATE|EXECUTE|PERFORM|CREATE|ALTER|DROP|GRANT|REVOKE)\b', code(re.sub(r"'[^']*'", "''", block)), re.I),
           'A9 Control C1 only reads catalogs: no write, no dynamic SQL, no DDL, no privilege change, no function call of the phase')

    # --- B. Faithful replica, before the application. ---
    ok('B1 owner as on the hosted database: not superuser, CREATEROLE, REPLICATION, RLS bypass', 'nobody',
       f"SELECT rolsuper::text||rolcreaterole||rolreplication||rolbypassrls||rolcanlogin FROM pg_roles WHERE rolname='{PG}'", 'falsetruetruetruetrue')
    ok('B2 owner administers the maintenance roles, cannot inherit or assume them', 'nobody',
       f"SELECT string_agg(admin_option::text||inherit_option||set_option||pg_has_role('{PG}', roleid, 'SET'), ',') FROM pg_auth_members WHERE member='{PG}'::regrole AND roleid IN ('{SX}'::regrole,'{SX2}'::regrole)",
       'truefalsefalsefalse,truefalsefalsefalse')
    denied('B3 the owner really cannot assume them', PG, f'SET ROLE {SX}', 'permission denied to set role')
    denied('B3 a maintenance role cannot be made a member of the owner: PostgreSQL refuses the circular membership', 'nobody', f'GRANT {PG} TO {SX}', 'is a member of role')
    for r in (SX, SX2):
        ok(f'B4 {r} as on the hosted database: login, RLS bypass, nothing else, member of no role, no CREATE in public', 'nobody',
           f"SELECT rolcanlogin::text||rolbypassrls||rolsuper||rolcreaterole||rolcreatedb||rolreplication||(SELECT count(*) FROM pg_auth_members WHERE member=r.oid)"
           f"||has_schema_privilege(r.oid,'public','CREATE')||has_parameter_privilege(r.oid,'session_replication_role','SET') FROM pg_roles r WHERE rolname='{r}'",
           'truetruefalsefalsefalsefalse0falsefalse')
    ok('B5 API login role: logs in, not superuser, may switch to service_role', 'nobody',
       "SELECT rolcanlogin::text||rolsuper||pg_has_role('authenticator','service_role','SET') FROM pg_roles WHERE rolname='authenticator'", 'truefalsetrue')
    record(su(UNTOUCHED) == 'true', 'B6 Phase 6.1 not applied yet')
    refused('B7 base SQL (7fea80b6) on this replica: refused, its Control C cannot assume the roles', old, 'ASAAS_PHASE61_MAINTENANCE_CHECK_IMPOSSIBLE')

    # --- C. Tampered role states: the whole migration must be refused and rolled back. ---
    role_tampers = [  # (label, tamper, undo, expected detail from Control C1, usable before the application)
        (f'{SX} superuser', f'ALTER ROLE {SX} SUPERUSER', f'ALTER ROLE {SX} NOSUPERUSER', 'superuser', True),
        (f'{SX2} may create roles', f'ALTER ROLE {SX2} CREATEROLE', f'ALTER ROLE {SX2} NOCREATEROLE', 'can create roles', True),
        (f'{SX} replication', f'ALTER ROLE {SX} REPLICATION', f'ALTER ROLE {SX} NOREPLICATION', 'replication', True),
        (f'{SX} member of service_role', f'GRANT service_role TO {SX}', f'REVOKE service_role FROM {SX}', 'member of a role', True),
        (f'{SX2} member of the API login role', f'GRANT authenticator TO {SX2}', f'REVOKE authenticator FROM {SX2}', 'member of a role', True),
        # Membership in the owner itself is impossible on the hosted database: the owner is a member of both roles and
        # PostgreSQL refuses circular memberships. A role that reaches the owner's privileges is tried instead.
        (f'{SX} may only assume service_role (no inheritance)', f'GRANT service_role TO {SX} WITH INHERIT FALSE, SET TRUE', f'REVOKE service_role FROM {SX}', 'member of a role', True),
        (f'{SX2} member of the global read role', f'GRANT pg_read_all_data TO {SX2}', f'REVOKE pg_read_all_data FROM {SX2}', 'member of a role', True),
        (f'{SX} member of a harmless-looking role', f'GRANT pg_monitor TO {SX}', f'REVOKE pg_monitor FROM {SX}', 'member of a role', True),
        (f'{SX2} administers a role without membership rights', f'GRANT anon TO {SX2} WITH ADMIN TRUE, INHERIT FALSE, SET FALSE', f'REVOKE anon FROM {SX2}', 'member of a role', True),
        (f'{SX2} may switch triggers off', f'GRANT SET ON PARAMETER session_replication_role TO {SX2}', f'REVOKE SET ON PARAMETER session_replication_role FROM {SX2}', 'can switch triggers off', True),
        ('everyone may switch triggers off', 'GRANT SET ON PARAMETER session_replication_role TO PUBLIC', 'REVOKE SET ON PARAMETER session_replication_role FROM PUBLIC', 'can switch triggers off', True),
        (f'{SX} owns schema public', f'ALTER SCHEMA public OWNER TO {SX}; GRANT ALL ON SCHEMA public TO {PG}', f'ALTER SCHEMA public OWNER TO pg_database_owner; REVOKE ALL ON SCHEMA public FROM {PG}', 'owns the schema or the database', False),   # rolled-back transaction only: undoing it would reorder the schema ACL
        (f'{SX2} may create objects in schema public', f'GRANT CREATE ON SCHEMA public TO {SX2}', f'REVOKE CREATE ON SCHEMA public FROM {SX2}', 'can create objects in schema public', True),
        ('everyone may create objects in schema public', 'GRANT CREATE ON SCHEMA public TO PUBLIC', 'REVOKE CREATE ON SCHEMA public FROM PUBLIC', 'can create objects in schema public', True),
        (f'{SX} owns the database', f'ALTER DATABASE {m.DB} OWNER TO {SX}', f'ALTER DATABASE {m.DB} OWNER TO {PG}', 'can use or assume pg_database_owner', False),
    ]
    for label, tamper, undo, detail, pre in role_tampers:
        if not pre:
            continue
        su(tamper)
        try:
            refused(f'C1 {label}: migration refused', None, CAP)
        finally:
            su(undo)
    for label, tamper, undo, code_ in (
            # A superuser service_role holds every privilege, so the formal checks of section 10 refuse it first.
            ('service_role superuser', 'ALTER ROLE service_role SUPERUSER', 'ALTER ROLE service_role NOSUPERUSER', 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED'),
            ('API login role superuser', 'ALTER ROLE authenticator SUPERUSER', 'ALTER ROLE authenticator NOSUPERUSER', 'ASAAS_PHASE61_API_PATH_NOT_AS_EXPECTED'),
            ('API login role cannot log in', 'ALTER ROLE authenticator NOLOGIN', 'ALTER ROLE authenticator LOGIN', 'ASAAS_PHASE61_API_PATH_NOT_AS_EXPECTED'),
            ('API login role cannot switch to service_role', 'REVOKE service_role FROM authenticator', 'GRANT service_role TO authenticator', 'ASAAS_PHASE61_API_PATH_NOT_AS_EXPECTED'),
            ('an older trigger sorts before the guard', f'CREATE TRIGGER a000_first BEFORE INSERT ON {T} FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column()',
             f'DROP TRIGGER a000_first ON {T}', 'ASAAS_PHASE61_GUARD_NOT_FIRST'),
            ('an older trigger uses the guard prefix to sort first', f'CREATE TRIGGER a00_asaas_financial_writer_aaa BEFORE INSERT ON {T} FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column()',
             f'DROP TRIGGER a00_asaas_financial_writer_aaa ON {T}', 'ASAAS_PHASE61_GUARD_NOT_FIRST'),
            ('an existing trigger of the table is switched off', f'ALTER TABLE {T} DISABLE TRIGGER trg_store_charges_external_reference',
             f'ALTER TABLE {T} ENABLE TRIGGER trg_store_charges_external_reference', 'ASAAS_PHASE61_TRIGGER_DISABLED'),
            ('an existing policy on the charges table', f'CREATE POLICY p_tamper ON {T} FOR SELECT TO authenticated USING (true)', f'DROP POLICY p_tamper ON {T}', 'ASAAS_PHASE61_RLS_NOT_AS_EXPECTED')):
        su(tamper)
        try:
            refused(f'C2 {label}: migration refused', None, code_)
        finally:
            su(undo)
    import difflib
    record(m.global_snapshot() == m.SNAPSHOT, 'C3 every tampering undone: global state identical to the faithful one',
           ' '.join(difflib.unified_diff(m.SNAPSHOT.replace(';', '\n').split('\n'), m.global_snapshot().replace(';', '\n').split('\n'), lineterm='', n=0)))

    # --- D. Tampered structures inside the migration (inserted right before Control C1): refused and rolled back. ---
    G, GA = 'public._guard_asaas_financial_writer()', 'public._assert_asaas_financial_executor()'
    R1, R2 = m.FN_RPC
    NS = 'ASAAS_PHASE61_FUNCTION_NOT_SAFE'
    TR = 'ASAAS_PHASE61_PROTECTION_TRIGGER_NOT_AS_EXPECTED'
    variants = [
        ('write guard switched to SECURITY DEFINER', f'ALTER FUNCTION {G} SECURITY DEFINER;', NS),
        ('executor check switched to SECURITY DEFINER', f'ALTER FUNCTION {GA} SECURITY DEFINER;', NS),
        ('reservation RPC switched to SECURITY INVOKER', f'ALTER FUNCTION {R1} SECURITY INVOKER;', NS),
        ('read RPC switched to SECURITY INVOKER', f'ALTER FUNCTION {R2} SECURITY INVOKER;', NS),
        ('write guard without search_path', f'ALTER FUNCTION {G} RESET search_path;', NS),
        ('reservation RPC with an unsafe search_path', f'ALTER FUNCTION {R1} SET search_path = public, pg_temp;', NS),
        ('integrity trigger function with an extra setting', f"ALTER FUNCTION public._guard_store_charge_integrity() SET role = 'service_role';", NS),
        ('write guard replaced by a permissive body', f"CREATE OR REPLACE FUNCTION {G} RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $f$ BEGIN RETURN NEW; END $f$;", NS),
        ('executor check replaced by a permissive body', f"CREATE OR REPLACE FUNCTION {GA} RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $f$ BEGIN RETURN; END $f$;", NS),
        ('write guard rewritten in SQL', f"DROP TRIGGER a00_asaas_financial_writer_row ON {T}; ", TR),
        ('row guard switched off on charges', f'ALTER TABLE {T} DISABLE TRIGGER a00_asaas_financial_writer_row;', TR),
        ('statement guard switched off on associations', f'ALTER TABLE {A_T} DISABLE TRIGGER a00_asaas_financial_writer_stmt;', TR),
        ('row guard limited to replica mode on associations', f'ALTER TABLE {A_T} ENABLE REPLICA TRIGGER a00_asaas_financial_writer_row;', TR),
        ('statement guard dropped on charges', f'DROP TRIGGER a00_asaas_financial_writer_stmt ON {T};', TR),
        ('row guard recreated without DELETE', f'DROP TRIGGER a00_asaas_financial_writer_row ON {T}; CREATE TRIGGER a00_asaas_financial_writer_row BEFORE INSERT OR UPDATE ON {T} FOR EACH ROW EXECUTE FUNCTION {G};', TR),
        ('row guard recreated with a condition', f"DROP TRIGGER a00_asaas_financial_writer_row ON {A_T}; CREATE TRIGGER a00_asaas_financial_writer_row BEFORE INSERT OR UPDATE OR DELETE ON {A_T} FOR EACH ROW WHEN (current_user = 'nobody') EXECUTE FUNCTION {G};", TR),
        ('row guard recreated for some columns only', f'DROP TRIGGER a00_asaas_financial_writer_row ON {T}; CREATE TRIGGER a00_asaas_financial_writer_row BEFORE INSERT OR UPDATE OF value OR DELETE ON {T} FOR EACH ROW EXECUTE FUNCTION {G};', TR),
        ('row guard recreated AFTER instead of BEFORE', f'DROP TRIGGER a00_asaas_financial_writer_row ON {T}; CREATE TRIGGER a00_asaas_financial_writer_row AFTER INSERT OR UPDATE OR DELETE ON {T} FOR EACH ROW EXECUTE FUNCTION {G};', TR),
        ('guard trigger pointing at another function', f'DROP TRIGGER a00_asaas_financial_writer_stmt ON {A_T}; CREATE TRIGGER a00_asaas_financial_writer_stmt BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON {A_T} FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();', TR),
        ('integrity trigger switched off', f'ALTER TABLE {T} DISABLE TRIGGER trg_store_charge_integrity;', TR),
        ('TRUNCATE protection dropped', f'DROP TRIGGER trg_store_charges_no_truncate ON {T};', TR),
        ('association immutability trigger switched off', f'ALTER TABLE {A_T} DISABLE TRIGGER trg_asaas_order_payer_association;', TR),
        ('an earlier-phase trigger switched off', f'ALTER TABLE {T} DISABLE TRIGGER trg_store_charges_updated_at;', 'ASAAS_PHASE61_TRIGGER_DISABLED'),
        ('a later trigger sorting before the guard', f'CREATE TRIGGER a00_asaas_financial_writer_a BEFORE INSERT ON {A_T} FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_order_payer_association();', 'ASAAS_PHASE61_GUARD_NOT_FIRST'),
        ('row-level security switched off on associations', f'ALTER TABLE {A_T} DISABLE ROW LEVEL SECURITY;', 'ASAAS_PHASE61_RLS_NOT_AS_EXPECTED'),
        ('a policy added to associations', f'CREATE POLICY p_tamper ON {A_T} FOR SELECT TO authenticated USING (true);', 'ASAAS_PHASE61_RLS_NOT_AS_EXPECTED'),
    ]
    variants[9] = ('write guard no longer raising its refusal', f"CREATE OR REPLACE FUNCTION {G} RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $f$ BEGIN RAISE EXCEPTION 'SOMETHING_ELSE' USING ERRCODE = '42501'; END $f$;", NS)
    for label, extra, code_ in variants:
        refused(f'D1 {label}', with_before(extra), code_)
    marker = "  -- Control B: before any read or lock.\n  PERFORM public._assert_asaas_financial_executor();\n"
    assert new.count(marker) == 1
    refused('D2 read RPC written without the executor check', new.replace(marker, ''), NS)
    marker2 = "  PERFORM public._assert_asaas_financial_executor();\n  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);\n  SELECT * INTO o"
    swapped = "  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);\n  PERFORM public._assert_asaas_financial_executor();\n  SELECT * INTO o"
    if new.count(marker2) == 1:
        refused('D3 reservation RPC calling the executor check only after its first lock', new.replace(marker2, swapped), NS)
    else:
        a = "  PERFORM public._assert_asaas_financial_executor();\n  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);\n"
        b = "  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);\n  PERFORM public._assert_asaas_financial_executor();\n"
        assert new.count(a) == 2
        refused('D3 RPCs calling the executor check only after their first lock', new.replace(a, b), NS)
    su('GRANT CREATE ON SCHEMA public TO service_role')
    try:
        refused('D4 one of the functions handed to another owner', with_before('ALTER FUNCTION public._guard_store_charge_integrity() OWNER TO service_role;'), 'ASAAS_PHASE61_OWNER_MISMATCH')
    finally:
        su('REVOKE CREATE ON SCHEMA public FROM service_role')
    record(m.global_snapshot() == m.SNAPSHOT, 'D5 global state still identical to the faithful one after every refused attempt')

    # --- E. Clean application on the faithful replica: no role assumed, nothing global changed. ---
    rc, err = apply()
    record(rc == 0, 'E01 the SQL with Control C1 applies in one transaction by the owner that cannot assume the maintenance roles', err.strip()[:300])
    record(su(UNTOUCHED) == 'false', 'E02 the phase now exists')
    record(m.global_snapshot() == m.SNAPSHOT, 'E03 default privileges, memberships, role attributes, ownership and schema grants identical to before')
    ok('E04 membership of the owner in the maintenance roles untouched', 'nobody',
       f"SELECT string_agg(admin_option::text||inherit_option||set_option, ',') FROM pg_auth_members WHERE member='{PG}'::regrole AND roleid IN ('{SX}'::regrole,'{SX2}'::regrole)", 'truefalsefalse,truefalsefalse')
    ok('E05 Control C1 passes again on the applied state, run by the owner', PG, block + " SELECT 'passed';", 'passed')
    for label, tamper, undo, detail, pre in role_tampers:
        denied(f'E06 Control C1 alone names the cause: {label}', 'nobody', f'BEGIN; {tamper}; SET LOCAL ROLE {PG}; ' + block + ' ROLLBACK;', CAP, detail)
    for label, tamper in (('service_role superuser', 'ALTER ROLE service_role SUPERUSER'), ('API login role superuser', 'ALTER ROLE authenticator SUPERUSER'),
                          ('API login role cannot log in', 'ALTER ROLE authenticator NOLOGIN'), ('API login role cannot switch to service_role', 'REVOKE service_role FROM authenticator')):
        denied(f'E06 Control C1 alone refuses: {label}', 'nobody', f'BEGIN; {tamper}; SET LOCAL ROLE {PG}; ' + block + ' ROLLBACK;', 'ASAAS_PHASE61_API_PATH_NOT_AS_EXPECTED')
    record(m.global_snapshot() == m.SNAPSHOT, 'E07 those checks ran inside rolled-back transactions: nothing left behind')
    # Behaviour, real sessions (what Control C2 will look for on the hosted database).
    W, X = m.GUARD_W, m.GUARD_X
    denied(f'E08 {SX}: INSERT ... DEFAULT VALUES into charges is refused by the write guard, at statement level', SX,
           f'INSERT INTO {T} DEFAULT VALUES', W, '_guard_asaas_financial_writer()')
    denied(f'E09 {SX}: INSERT ... DEFAULT VALUES into associations is refused by the write guard', SX, f'INSERT INTO {A_T} DEFAULT VALUES', W)
    denied(f'E10 {SX2}: same, charges', SX2, f'INSERT INTO {T} DEFAULT VALUES', W)
    denied(f'E11 {SX2} (holds EXECUTE): reservation RPC refused by the executor check before any argument is read', SX2,
           'SELECT public.reserve_asaas_charge(NULL,NULL,NULL,NULL,NULL,NULL,NULL)', X, '_assert_asaas_financial_executor()')
    denied(f'E12 {SX2}: read RPC refused by the executor check', SX2, 'SELECT public.get_asaas_charge_reservation(NULL,NULL,NULL,NULL,NULL)', X)
    denied(f'E13 {SX} (no EXECUTE): refused by the missing privilege, which is not Control B', SX,
           'SELECT public.reserve_asaas_charge(NULL,NULL,NULL,NULL,NULL,NULL,NULL)', 'permission denied for function reserve_asaas_charge')
    for verb, q in (('UPDATE', f'UPDATE {T} SET id = id'), ('DELETE', f'DELETE FROM {T}'), ('TRUNCATE', f'TRUNCATE {T}')):
        denied(f'E14 {SX}: {verb} refused by the missing privilege', SX, q, 'permission denied for table store_charges')
    p = run('authenticator', "BEGIN; SELECT set_config('role','service_role',true); SELECT public.reserve_asaas_charge(NULL,NULL,NULL,NULL,NULL,NULL,NULL); ROLLBACK;")
    record(p.returncode != 0 and X not in p.stderr and 'permission denied' not in p.stderr and 'ASAAS_' in p.stderr,
           'E15 API path (authenticator + service_role): passes the executor check and is stopped only by the business validation', p.stderr.strip().splitlines()[0][:200])
    denied('E16 API path: direct INSERT refused (service_role holds no write privilege)', 'authenticator',
           f"BEGIN; SELECT set_config('role','service_role',true); INSERT INTO {T} DEFAULT VALUES; ROLLBACK;", 'permission denied for table store_charges')
    ok('E17 both tables still empty', 'nobody', f"SELECT (SELECT count(*) FROM {T})||'/'||(SELECT count(*) FROM {A_T})", '0/0')

    # --- F. Control C2, read-only part: the exact file, run by a read-only platform role. ---
    c2 = C2.read_text()
    bare = re.sub(r"'[^']*'", "''", '\n'.join(l for l in c2.splitlines() if not l.startswith('--')))
    record(not re.search(r'\b(INSERT|UPDATE|DELETE|TRUNCATE|CREATE|ALTER|DROP|GRANT|REVOKE|SET|COPY|CALL|DO|LOCK|reserve_asaas_charge|get_asaas_charge_reservation)\b', bare, re.I)
           and bare.count(';') == 1 and bare.strip().endswith(';') and bare.lstrip().startswith('WITH'),
           'F1 the conference is one single SELECT: no write, DDL, privilege change, setting or function of the phase')
    out = run('supabase_read_only_user', 'BEGIN TRANSACTION READ ONLY; ' + c2 + ' ROLLBACK;')
    rows = [l.split('|') for l in out.stdout.strip().splitlines()]
    record(out.returncode == 0 and len(rows) == 14 and all(r[1] == 't' for r in rows), 'F2 run in a read-only transaction by a read-only role: 14 lines, all true', out.stderr[:200] or str([r[0][:2] for r in rows if r[1] != 't']))
    for label, tamper, expect_false in (
            (f'{SX} member of service_role', f'GRANT service_role TO {SX}', '08'),
            (f'{SX2} may switch triggers off', f'GRANT SET ON PARAMETER session_replication_role TO {SX2}', '09'),
            ('row guard switched off', f'ALTER TABLE {T} DISABLE TRIGGER a00_asaas_financial_writer_row', '05'),
            ('an earlier-phase trigger switched off', f'ALTER TABLE {T} DISABLE TRIGGER trg_store_charges_updated_at', '06'),
            ('write guard switched to SECURITY DEFINER', f'ALTER FUNCTION {G} SECURITY DEFINER', '02'),
            (f'{SX} received UPDATE', f'GRANT UPDATE ON {T} TO {SX}', '10'),
            ('service_role received INSERT', f'GRANT INSERT ON {A_T} TO service_role', '11'),
            ('anon received EXECUTE on the reservation RPC', f'GRANT EXECUTE ON FUNCTION {R1} TO anon', '12'),
            ('row-level security switched off', f'ALTER TABLE {T} DISABLE ROW LEVEL SECURITY', '04'),
            (f'{SX2} superuser', f'ALTER ROLE {SX2} SUPERUSER', '07')):
        o = run('nobody', f'BEGIN; {tamper}; ' + c2 + ' ROLLBACK;')
        bad = [l.split('|')[0][:2] for l in o.stdout.strip().splitlines() if l.split('|')[1] != 't']
        record(o.returncode == 0 and expect_false in bad, f'F3 the conference turns false when {label} (line {expect_false})', str(bad))
    record(m.global_snapshot() == m.SNAPSHOT, 'F4 global state identical at the end')
    ok('F5 both tables empty at the end', 'nobody', f"SELECT (SELECT count(*) FROM {T})||'/'||(SELECT count(*) FROM {A_T})", '0/0')

    # --- G. Control C2, behavioural part: the exact file, by real sessions on the replica only. ---
    BEH = ROOT / 'docs/asaas-phase61-post-application-behaviour.psql'
    def beh(role):
        p = subprocess.run(['psql', f'postgresql://{role}@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable', '-X', '-q', '-f', str(BEH)],
                           env=base.ENV, capture_output=True, text=True, input='')
        return p.stdout + '\n' + p.stderr
    snap = su(f"SELECT (SELECT count(*) FROM {T})||'/'||(SELECT count(*) FROM {A_T})||'/'||(SELECT coalesce(sum(n_tup_ins),0) FROM pg_stat_xact_user_tables WHERE relname IN ('store_charges','asaas_order_payer_associations'))")
    out = beh(SX)
    errs = re.findall(r'ERROR:\s+(\w+): (.*)', out)
    record('C2-00 session is sandbox_exec' in out and 'C2-ABORT' not in out, 'G01 the file accepts a real sandbox_exec session')
    record(len(errs) == 11, 'G02 exactly eleven refusals, one per attempt, and no attempt accepted', str(errs)[:300])
    record(errs[0] == ('42501', W) and errs[1] == ('42501', W) and out.count('PL/pgSQL function _guard_asaas_financial_writer() line') == 2,
           'G03 the two INSERT attempts are refused by the write guard itself (SQLSTATE, message and function context), not by a constraint')
    record(not re.search(r'null value|violates|23\d\d\d', out), 'G04 no constraint, default or foreign key was ever reached')
    record([e[1] for e in errs[2:6]] == ['permission denied for table store_charges'] * 2 + ['permission denied for table asaas_order_payer_associations'] * 2,
           'G05 UPDATE and DELETE are refused by the missing privilege')
    record([e[1] for e in errs[6:8]] == ['permission denied for function reserve_asaas_charge', 'permission denied for function get_asaas_charge_reservation']
           and X not in out, 'G06 the two functions are refused by the missing privilege: Control B is NOT exercised by sandbox_exec')
    record(errs[8][1] == 'permission denied to set role "service_role"' and errs[9][1] == f'permission denied to set role "{PG}"'
           and errs[10][1].startswith('permission denied to set parameter "session_replication_role"'), 'G07 no role can be installed and triggers cannot be switched off', str(errs[8:]))
    record(all(e[0] == '42501' for e in errs), 'G08 every refusal carries SQLSTATE 42501')
    record('C2-00 rows before: 0 / 0' in out and 'C2-12 rows after: 0 / 0' in out and f'C2-12 session after: {SX} / {SX} / none' in out, 'G09 nothing persisted; session ends as it started')
    out2 = beh(SX2)
    record('C2-ABORT' in out2 and 'ERROR' not in out2 and 'C2-01' not in out2, 'G10 run by any other role the file attempts nothing')
    record(beh('nobody').count('C2-ABORT') == 1, 'G11 run by the platform superuser the file attempts nothing')
    # If the guard were missing, the same file must show it (and still persist nothing).
    su(f'ALTER TABLE {T} DISABLE TRIGGER a00_asaas_financial_writer_stmt; ALTER TABLE {T} DISABLE TRIGGER a00_asaas_financial_writer_row')
    try:
        out3 = beh(SX)
        e3 = re.findall(r'ERROR:\s+(\w+): (.*)', out3)
        record(e3[0] != ('42501', W) and e3[1] == ('42501', W), 'G12 with the guard switched off (replica only) the first attempt is no longer refused by it: the failure is visible', str(e3[0]))
        record('C2-12 rows after: 0 / 0' in out3, 'G13 and even then nothing persisted')
    finally:
        su(f'ALTER TABLE {T} ENABLE TRIGGER a00_asaas_financial_writer_stmt; ALTER TABLE {T} ENABLE TRIGGER a00_asaas_financial_writer_row')
    ok('G14 guard enabled again; Control C1 still passes', PG, block + " SELECT 'passed';", 'passed')
    record(m.global_snapshot() == m.SNAPSHOT, 'G15 global state identical at the end')


if __name__ == '__main__':
    try:
        main()
    finally:
        base.as_nobody('pg_ctl', '-D', str(base.DATA), '-m', 'fast', 'stop')
        shutil.rmtree(base.DATA, ignore_errors=True)
        for good, name, detail in RESULTS:
            if not good or os.environ.get('VERBOSE'):
                print(('PASS' if good else 'FAIL'), '|', name, '|', detail.replace('\n', ' ')[:260])
        print('GROUPS:', ' '.join(f'{k}={v}' for k, v in sorted(GROUP.items())))
        print(f'ASAAS PHASE 6.1 CONTROL C1/C2 CHECKS: {sum(1 for r in RESULTS if r[0])}/{len(RESULTS)} passed (localhost only)')
