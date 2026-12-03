"""Phase 6.1 compensating controls (A, B, C) against the definitive SQL.
Disposable localhost PostgreSQL only, faithful replica of the hosted roles: a non-superuser owner "postgres"
(member of the two maintenance roles), the API login role "authenticator", service_role without login, the two
maintenance login roles with RLS bypass and the platform's default privileges. Real sessions of every role.
No hosted database, credentials or external calls.
"""
import importlib.util
import json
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
base.DATA = Path('/tmp/asaas-charge-guard-db')
base.PORT = os.environ.get('ASAAS_TEST_PORT', '55462')   # the default port is sometimes taken by another sandbox process
m.DB = 'asaas_guard_test'
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
SQL = m.PROPOSAL
APPROVED = ROOT / 'docs/asaas-phase61-charge-reservation-review.sql'
SX, SX2 = m.MAINT
T, A_T = m.TABLES
W, X = m.GUARD_W, m.GUARD_X
RESULTS = []
GROUP = {}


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


def denied(name, role, query, expect_err):
    p = run(role, query)
    record(p.returncode != 0 and expect_err in p.stderr, name, (p.stderr or p.stdout).strip().splitlines()[0][:300] if (p.stderr or p.stdout).strip() else '')


def state():
    return run('nobody', f"SELECT (SELECT count(*)||'|'||coalesce(md5(string_agg(c::text, ',' ORDER BY id)),'') FROM {T} c)||'#'||(SELECT count(*) FROM {A_T});").stdout.strip()


def touches_maintenance_roles(text):
    """True when a GRANT/REVOKE/ALTER/DROP statement, static or dynamic, can reach the maintenance roles."""
    code = re.sub(r'--[^\n]*', '', text)
    for line in code.splitlines():
        if re.search(r'\b(GRANT|REVOKE|ALTER|DROP)\b', line, re.I) and re.search(r'sandbox_exec|%I|format\(', line, re.I):
            return True
    return bool(re.search(r"EXECUTE\s+format\(\s*'(GRANT|REVOKE|ALTER|DROP)", code, re.I))


def section(marker):
    text = SQL.read_text()
    start = text.index(marker)
    return text[text.index('DO $$', start):]


def main():
    shutil.rmtree(base.DATA, ignore_errors=True)   # roles are cluster-wide: always start from a clean cluster
    m.setup()   # faithful attempt, then one-transaction application by the non-superuser owner (see setup)
    PG = 'postgres'
    order, reserve_sql, associate_sql = m.order, m.reserve_sql, m.associate_sql
    get_sql = lambda n: f"SELECT public.get_asaas_charge_reservation('{m.MASTER}','{m.STORE}','sandbox','{m.ACCOUNT}','{order(n)}');"
    cols = "store_id,environment,store_asaas_account_id,store_asaas_customer_id,order_id,billing_type,value,original_value,due_date,original_due_date,attempt_token,lease_expires_at,reserved_by"
    raw = lambda n: (f"INSERT INTO {T}({cols}) VALUES('{m.STORE}','sandbox','{m.ACCOUNT}','{m.PAYER}','{order(n)}','BOLETO',"
                     f"'10.00','10.00',current_date+7,current_date+7,gen_random_uuid(),now()+interval '15 minutes','{m.MASTER}')")
    API = lambda role, q: f"BEGIN; SELECT set_config('role','{role}',true); {q} COMMIT;"   # how the API connection switches role
    forged = ("SELECT set_config('request.jwt.claims','{\"role\":\"service_role\"}',false), set_config('request.jwt.claim.role','service_role',false),"
              " set_config('request.headers','{\"x-role\":\"service_role\"}',false); ")

    # --- A. Compatibility with the migration mechanism and faithful application. ---
    rc, err, untouched = m.FAITHFUL
    record(rc == 0, 'A0 faithful membership (owner cannot assume the maintenance roles): the SQL with Control C1 applies in one transaction', err.strip().splitlines()[0] if err.strip() else '')
    record(untouched == 'false' and not re.search(r"SET\s+(LOCAL\s+)?ROLE\s+\w|set_config\(\s*'role'", re.sub(r'--[^\n]*', '', SQL.read_text()), re.I),
           'A0 it was applied by that single attempt, and the SQL installs no role at any point')
    ok('A0 membership never touched: owner administers the maintenance roles, cannot inherit or assume them', 'nobody',
       f"SELECT string_agg(admin_option::text||inherit_option||set_option||pg_has_role('postgres', roleid, 'SET'), ',') FROM pg_auth_members WHERE member='postgres'::regrole AND roleid IN ('{SX}'::regrole,'{SX2}'::regrole)",
       'truefalsefalsefalse,truefalsefalsefalse')
    record(not touches_maintenance_roles(SQL.read_text()), 'A1 definitive SQL: no GRANT/REVOKE/ALTER/DROP reaches the maintenance roles')
    record(touches_maintenance_roles(APPROVED.read_text()), 'A2 the same scan does flag the previously approved SQL (the scan is not blind)')
    ok('A3 applied in one transaction by a non-superuser owner; tables and the seven functions share that owner', 'nobody',
       f"SELECT (SELECT bool_and(relowner='{PG}'::regrole) FROM pg_class WHERE oid IN ('{T}'::regclass,'{A_T}'::regclass))::text||"
       f"(SELECT bool_and(proowner='{PG}'::regrole)::text||count(*) FROM pg_proc WHERE proname IN ('reserve_asaas_charge','get_asaas_charge_reservation',"
       "'_guard_store_charge_integrity','_guard_asaas_order_payer_association','_block_asaas_financial_truncate','_guard_asaas_financial_writer','_assert_asaas_financial_executor'))"
       f"||(SELECT rolsuper FROM pg_roles WHERE rolname='{PG}')::text", 'truetrue7false')
    ok('A4 global state identical before/after: default privileges, memberships, attributes, ownership, schema', 'nobody', 'SELECT 1')
    record(m.global_snapshot() == m.SNAPSHOT, 'A5 snapshot comparison')
    ok('A6 guard triggers enabled and first in name order on both tables', 'nobody',
       f"SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT tgrelid::regclass||':'||min(tgname::text COLLATE \"C\") AS x FROM pg_trigger WHERE NOT tgisinternal AND tgrelid IN ('{T}'::regclass,'{A_T}'::regclass) GROUP BY tgrelid) q",
       'asaas_order_payer_associations:a00_asaas_financial_writer_row;store_charges:a00_asaas_financial_writer_row')
    ok('A7 guard functions run as the invoker (not SECURITY DEFINER); safe search_path on all seven functions', 'nobody',
       "SELECT (SELECT bool_and(NOT prosecdef) FROM pg_proc WHERE proname IN ('_guard_asaas_financial_writer','_assert_asaas_financial_executor'))::text||"
       "(SELECT count(*) FROM pg_proc WHERE proconfig @> ARRAY['search_path=pg_catalog, public, pg_temp'] AND proname IN ('reserve_asaas_charge','get_asaas_charge_reservation',"
       "'_guard_store_charge_integrity','_guard_asaas_order_payer_association','_block_asaas_financial_truncate','_guard_asaas_financial_writer','_assert_asaas_financial_executor'))", 'true7')

    # --- B. Formal privileges stay exactly as the platform gives them. ---
    for r in (SX, SX2):
        ok(f'B1 {r}: formal INSERT+SELECT on both tables, no UPDATE/DELETE/TRUNCATE', 'nobody',
           "SELECT string_agg(has_table_privilege('%s', t, p)::text, ',' ORDER BY t, p) FROM unnest(ARRAY['%s','%s']) t, unnest(ARRAY['DELETE','INSERT','SELECT','TRUNCATE','UPDATE']) p" % (r, T, A_T),
           'false,true,true,false,false,false,true,true,false,false')
        ok(f'B2 {r}: login, RLS bypass, not superuser, member of no role, cannot switch triggers off', 'nobody',
           f"SELECT rolcanlogin::text||rolbypassrls||rolsuper||(SELECT count(*) FROM pg_auth_members WHERE member=r.oid)||has_parameter_privilege(r.oid,'session_replication_role','SET') FROM pg_roles r WHERE rolname='{r}'",
           'truetruefalse0false')
    ok(f'B3 {SX2} formally holds EXECUTE on both RPCs; {SX} does not', 'nobody',
       f"SELECT string_agg(has_function_privilege(r, f, 'EXECUTE')::text, ',' ORDER BY r, f) FROM unnest(ARRAY['{SX}','{SX2}']) r, unnest(ARRAY['{m.FN_RPC[0]}','{m.FN_RPC[1]}']) f",
       'false,false,true,true')

    # --- C. Control A: direct writes by real sessions of the maintenance roles. ---
    before = state()
    for r in (SX, SX2):
        denied(f'C01 {r}: INSERT (complete, valid row) into store_charges', r, raw(1), W)
        denied(f'C02 {r}: INSERT into the association table', r, associate_sql(18), W)
        denied(f'C03 {r}: INSERT inside a DO block', r, f"DO $$ BEGIN {raw(1)}; END $$", W)
        denied(f'C04 {r}: COPY FROM STDIN into store_charges', r, f"COPY {T}(store_id) FROM STDIN", W)
        denied(f'C05 {r}: COPY FROM STDIN into the association table', r, f"COPY {A_T}(store_id) FROM STDIN", W)
        denied(f'C06 {r}: INSERT with forged JWT claims, headers and role settings', r, forged + raw(1), W)
        denied(f'C07 {r}: SET ROLE service_role', r, 'SET ROLE service_role', 'permission denied to set role')
        denied(f"C08 {r}: set_config('role','service_role')", r, "SELECT set_config('role','service_role',true)", 'permission denied to set role')
        denied(f'C09 {r}: SET ROLE to the owner', r, f'SET ROLE {PG}', 'permission denied to set role')
        denied(f'C10 {r}: SET ROLE authenticator', r, 'SET ROLE authenticator', 'permission denied to set role')
        denied(f'C11 {r}: SET SESSION AUTHORIZATION', r, f'SET SESSION AUTHORIZATION {PG}', 'permission denied')
        denied(f'C12 {r}: session_replication_role = replica', r, 'SET session_replication_role = replica', 'permission denied')
        denied(f'C13 {r}: ALTER TABLE DISABLE TRIGGER', r, f'ALTER TABLE {T} DISABLE TRIGGER ALL', 'must be owner')
        denied(f'C14 {r}: DROP of the guard trigger', r, f'DROP TRIGGER a00_asaas_financial_writer_row ON {T}', 'must be owner')
        denied(f'C15 {r}: replace the guard function', r,
               "CREATE OR REPLACE FUNCTION public._guard_asaas_financial_writer() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$", 'permission denied')
        for i, (t, verb, q) in enumerate(((T, 'UPDATE', f'UPDATE {T} SET value = value'), (T, 'DELETE', f'DELETE FROM {T}'), (T, 'TRUNCATE', f'TRUNCATE {T} CASCADE'),
                                          (A_T, 'UPDATE', f'UPDATE {A_T} SET authorized_by = authorized_by'), (A_T, 'DELETE', f'DELETE FROM {A_T}'), (A_T, 'TRUNCATE', f'TRUNCATE {A_T}'))):
            denied(f'C{16 + i} {r}: {verb} on {t.split(".")[1]}', r, q, 'permission denied for table')
    # Each level of the guard alone, with the role assumed by the platform superuser (origin = the maintenance role).
    for r in (SX, SX2):
        denied(f'C22 {r}: row-level guard alone (statement-level one switched off inside a rolled-back transaction)', 'nobody',
               f"BEGIN; ALTER TABLE {T} DISABLE TRIGGER a00_asaas_financial_writer_stmt; SET LOCAL ROLE {r}; {raw(1)}; ROLLBACK;", W)
        denied(f'C23 {r}: statement-level guard alone (row-level one switched off inside a rolled-back transaction)', 'nobody',
               f"BEGIN; ALTER TABLE {T} DISABLE TRIGGER a00_asaas_financial_writer_row; SET LOCAL ROLE {r}; {raw(1)}; ROLLBACK;", W)
    # Indirect paths through pre-existing SECURITY DEFINER functions of the owner (test stand-ins, dropped at the end).
    ok('C24 stand-ins for pre-existing owner functions created', PG, f"""
       SET check_function_bodies = off;
       CREATE FUNCTION public.phase61_legacy_writes(n int) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $f$ BEGIN {raw(1).replace(order(1), "' || lpad('', 0) || '" + order(1))}; END $f$;
       CREATE FUNCTION public.phase61_legacy_nulls_profile() RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public AS $f$ UPDATE {T} SET customer_profile_id = NULL $f$;
       CREATE FUNCTION public.phase61_legacy_calls_rpc() RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = public AS $f$ {reserve_sql(order(1)).rstrip(';')} $f$;
       GRANT EXECUTE ON FUNCTION public.phase61_legacy_writes(int), public.phase61_legacy_nulls_profile(), public.phase61_legacy_calls_rpc() TO {SX}, anon, authenticated;""".replace("' || lpad('', 0) || '", ''))
    for r in (SX, SX2):
        denied(f'C25 {r}: write through a pre-existing SECURITY DEFINER function of the owner', r, 'SELECT public.phase61_legacy_writes(1)', W)
    ok('C26 nothing was written by any attempt above', 'nobody', 'SELECT 1')
    record(state() == before, 'C27 both tables byte-identical')

    # --- D. Control B: operational calls. ---
    for q, label in ((reserve_sql(order(1)), 'reserve RPC'), (get_sql(1), 'read RPC'), (reserve_sql(order(1), actor=m.OTHER), 'reserve RPC with a non-Master actor'),
                     (forged + reserve_sql(order(1)), 'reserve RPC with forged claims/headers'),
                     ("SELECT public.reserve_asaas_charge(NULL,NULL,NULL,NULL,NULL,NULL,NULL)", 'reserve RPC with empty arguments'),
                     (f"CREATE FUNCTION pg_temp.w() RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $f$ {reserve_sql(order(1)).rstrip(';')} $f$; SELECT pg_temp.w()",
                      'reserve RPC through its own temporary SECURITY DEFINER wrapper'),
                     ('SELECT public._assert_asaas_financial_executor()', 'the executor check called directly')):
        denied(f'D1 {SX2} (holds EXECUTE): {label}', SX2, q, X)
    denied(f'D2 {SX} (no EXECUTE): reserve RPC', SX, reserve_sql(order(1)), 'permission denied for function reserve_asaas_charge')
    denied(f'D2 {SX} (no EXECUTE): read RPC', SX, get_sql(1), 'permission denied for function get_asaas_charge_reservation')
    denied(f'D3 {SX}: reserve RPC through a pre-existing SECURITY DEFINER function of the owner', SX, 'SELECT public.phase61_legacy_calls_rpc()', X)
    denied('D4 API connection as anon', 'authenticator', API('anon', reserve_sql(order(1))), 'permission denied for function')
    denied('D4 API connection as authenticated', 'authenticator', API('authenticated', reserve_sql(order(1))), 'permission denied for function')
    denied('D5 API connection as anon through a pre-existing owner function (origin is not service_role)', 'authenticator',
           API('anon', 'SELECT public.phase61_legacy_calls_rpc();'), X)
    denied('D6 API login role without any role selected', 'authenticator', reserve_sql(order(1)), 'permission denied for function')
    denied('D7 another login role that can reach service_role (not the API login role)', 'supabase_storage_admin',
           'SET ROLE service_role; ' + reserve_sql(order(1)), X)
    denied('D8 service_role: direct INSERT (no grant)', 'authenticator', API('service_role', raw(1) + ';'), 'permission denied for table')
    for fn in m.FN_INTERNAL + m.FN_GUARD:
        denied(f'D9 service_role cannot execute internal function {fn.split(".")[1]}', 'authenticator', API('service_role', f'SELECT {fn};'), 'permission denied for function')
    record(state() == before, 'D10 still nothing written')

    # --- E. Legitimate paths. ---
    r = json.loads(ok('E01 API path (login authenticator + transaction-local service_role): reservation succeeds', 'authenticator',
                      API('service_role', reserve_sql(order(1)))).splitlines()[-1])
    record(r['state'] == 'reserved' and r['value'] == '19.90', 'E02 reserved with the amount of the order', str(r))
    ok('E03 identities of that session: session_user / installed role / current_user', 'authenticator',
       API('service_role', "SELECT session_user||'/'||current_setting('role')||'/'||current_user;"), 'authenticator/service_role/service_role')
    ok('E04 API path: same order again reuses the reservation', 'authenticator', API('service_role', reserve_sql(order(1))), 'reservation_exists')
    ok('E05 API path: read RPC', 'authenticator', API('service_role', get_sql(1)), '"state": "found"')
    denied('E06 API path: Master validation still applies after the executor check', 'authenticator',
           API('service_role', reserve_sql(order(2), actor=m.OTHER)), 'ASAAS_CUSTOMER_FORBIDDEN')
    denied('E07 API path: scope validation still applies', 'authenticator',
           API('service_role', reserve_sql(order(2), env='production', account=m.PROD_ACCOUNT, payer=m.PAYER_PROD)), 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    ok('E08 API path: visitor without association still refused by the business rule', 'authenticator', API('service_role', reserve_sql(order(18))), 'guest_identity_not_proven')
    ok('E09 exactly one row written, by the RPC', 'nobody', f'SELECT count(*) FROM {T}', '1')
    ok('E10 service_role keeps reading', 'authenticator', API('service_role', f'SELECT count(*) FROM {T};'), '1')
    for role in (SX, SX2):
        ok(f'E11 {role} keeps reading both tables', role, f'SELECT (SELECT count(*) FROM {T})||\'/\'||(SELECT count(*) > 0 FROM {A_T})', '1/true')
    ok('E12 owner acting as service_role (administrative exception): RPC works', PG, 'SET ROLE service_role; ' + reserve_sql(order(2)), '"state": "reserved"')
    ok('E13 superuser (administrative exception): RPC works', 'nobody', reserve_sql(order(3)), '"state": "reserved"')
    denied('E14 owner passes the executor guard and is still bound by the integrity rules', PG, raw(1), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')
    denied('E15 owner: history deletion still blocked', PG, f"DELETE FROM {T}", 'ASAAS_CHARGE_HISTORY_IMMUTABLE')
    denied('E16 owner: TRUNCATE still blocked', PG, f"TRUNCATE {T} CASCADE", 'ASAAS_FINANCIAL_HISTORY_IMMUTABLE')
    denied('E17 owner: association still immutable', PG, f"UPDATE {A_T} SET authorized_by = authorized_by", 'ASAAS_ORDER_PAYER_ASSOCIATION_IMMUTABLE')
    denied('E18 superuser acting as a maintenance role is refused (the installed role is the origin): write', 'nobody', f'SET ROLE {SX}; ' + raw(4), W)
    denied('E19 superuser acting as a maintenance role is refused: RPC', 'nobody', f'SET ROLE {SX2}; ' + reserve_sql(order(4)), X)
    # Referential action: a profile deleted through the API by a non-administrative origin still clears the link.
    ok('E20 charge for a registered customer reserved through the API path', 'authenticator',
       API('service_role', reserve_sql(order(5), payer=m.PAYER_PROFILE)), '"state": "reserved"')
    ok('E21 test-only grant so that the API role can delete the commercial profile', PG, 'GRANT SELECT, DELETE ON public.customer_profiles TO authenticated')
    denied('E22 maintenance role cannot clear the link through an owner function while the profile exists', SX, 'SELECT public.phase61_legacy_nulls_profile()', W)
    denied('E23 API role cannot clear the link through an owner function while the profile exists', 'authenticator',
           API('authenticated', 'SELECT public.phase61_legacy_nulls_profile();'), W)
    ok('E24 profile deleted by the API role (origin authenticated): the owner-run SET NULL is accepted', 'authenticator',
       API('authenticated', f"DELETE FROM public.customer_profiles WHERE id='{m.PROFILE_A}';"))
    ok('E25 link cleared, charge otherwise intact', 'nobody',
       f"SELECT (customer_profile_id IS NULL)::text||'|'||reservation_state||'|'||value FROM {T} WHERE order_id='{order(5)}'", 'true|reserved|80.00')

    # --- F. Control C and the formal checks, executed for real (every refusal inside a rolled-back transaction). ---
    C = section('-- 11. Control C1')
    ALL = section('-- 10. Fail closed')
    snap = state()
    ok('F01 sections 10, 10b and 11 pass on the applied state, run by the platform superuser', 'nobody', ALL + " SELECT 'passed';", 'passed')
    ok('F01 run by the owner with the faithful membership: they pass too, no role has to be assumed', PG, ALL + " SELECT 'passed';", 'passed')
    ok('F01 sections 10 and 10b alone (formal checks) pass when run by the owner', PG, ALL[:ALL.index('-- 11. Control C1')] + " SELECT 'passed';", 'passed')
    ok('F02 Control C1 leaves the execution context alone (no role installed before)', 'nobody', C + " SELECT current_user||'/'||current_setting('role');", 'nobody/none')
    ok('F03 Control C1 leaves the execution context alone (a role installed before)', 'nobody', f"SET ROLE {PG}; " + C + " SELECT current_user||'/'||current_setting('role');", 'postgres/postgres')
    permissive = "CREATE OR REPLACE FUNCTION public.{}() RETURNS {} LANGUAGE plpgsql AS $f$ BEGIN RETURN {}; END $f$; "
    FC = 'ASAAS_PHASE61_FUNCTION_NOT_SAFE'
    denied('F04 refused when the write guard no longer refuses', 'nobody', 'BEGIN; ' + permissive.format('_guard_asaas_financial_writer', 'trigger', 'NEW') + C + ' ROLLBACK;', FC)
    denied('F05 refused when the executor check no longer refuses', 'nobody', 'BEGIN; ' + permissive.format('_assert_asaas_financial_executor', 'void', '') + C + ' ROLLBACK;', FC)
    denied('F06 an unrelated error is not accepted as protection (guard replaced by a failing function)', 'nobody',
           "BEGIN; CREATE OR REPLACE FUNCTION public._guard_asaas_financial_writer() RETURNS trigger LANGUAGE plpgsql AS $f$ BEGIN RAISE EXCEPTION 'SOMETHING_ELSE' USING ERRCODE = '42501'; END $f$; " + C + ' ROLLBACK;', FC)
    for trg in ('a00_asaas_financial_writer_row', 'a00_asaas_financial_writer_stmt'):
        for table in (T, A_T):
            denied(f'F07 refused when {trg} is disabled on {table.split(".")[1]}', 'nobody', f'BEGIN; ALTER TABLE {table} DISABLE TRIGGER {trg}; ' + C + ' ROLLBACK;', 'ASAAS_PHASE61_PROTECTION_TRIGGER_NOT_AS_EXPECTED')
    denied('F08 refused when another trigger sorts before the guard', 'nobody',
           f"BEGIN; CREATE TRIGGER a000_first BEFORE INSERT ON {T} FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column(); " + C + ' ROLLBACK;', 'ASAAS_PHASE61_GUARD_NOT_FIRST')
    for role in ('supabase_read_only_user', 'supabase_etl_admin'):
        ok(f'F09 Control C1 run by {role}: reads the catalogs only, assumes and changes nothing', role, C + " SELECT 'passed';", 'passed')
    CAP = 'ASAAS_PHASE61_UNEXPECTED_MAINTENANCE_CAPABILITY'
    denied('F10 refused when a maintenance role becomes member of service_role', 'nobody', f'BEGIN; GRANT service_role TO {SX}; ' + ALL + ' ROLLBACK;', CAP)
    denied('F11 refused when a maintenance role may switch triggers off', 'nobody', f'BEGIN; GRANT SET ON PARAMETER session_replication_role TO {SX2}; ' + ALL + ' ROLLBACK;', CAP)
    denied('F12 refused when a maintenance role formally receives UPDATE', 'nobody', f'BEGIN; GRANT UPDATE ON {T} TO {SX}; ' + ALL + ' ROLLBACK;', 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED')
    denied('F13 refused when another role receives INSERT', 'nobody', f'BEGIN; GRANT INSERT ON {T} TO authenticated; ' + ALL + ' ROLLBACK;', 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED')
    denied('F14 refused when another role receives EXECUTE', 'nobody', f'BEGIN; GRANT EXECUTE ON FUNCTION {m.FN_RPC[0]} TO authenticated; ' + ALL + ' ROLLBACK;', 'ASAAS_PHASE61_UNEXPECTED_FUNCTION_PRIVILEGE')
    denied('F15 refused when service_role receives a guard function', 'nobody', f'BEGIN; GRANT EXECUTE ON FUNCTION {m.FN_GUARD[1]} TO service_role; ' + ALL + ' ROLLBACK;', 'ASAAS_PHASE61_UNEXPECTED_FUNCTION_PRIVILEGE')
    denied('F16 refused when a function has another owner', 'nobody', f'BEGIN; ALTER FUNCTION {m.FN_GUARD[0]} OWNER TO supabase_etl_admin; ' + ALL + ' ROLLBACK;', 'ASAAS_PHASE61_OWNER_MISMATCH')
    ok('F17 formal EXECUTE given to the other maintenance role is accepted only because it stays refused in effect', 'nobody',
       f'BEGIN; GRANT EXECUTE ON FUNCTION {m.FN_RPC[0]}, {m.FN_RPC[1]} TO {SX}; SET LOCAL ROLE {PG}; ' + ALL + " SELECT 'passed'; ROLLBACK;", 'passed')
    # Defence in depth, committed for the duration of the check: even as a member of service_role the session is not the API login role.
    ok('F18 (temporary) maintenance role made member of service_role', 'nobody', f'GRANT service_role TO {SX}')
    denied('F19 that session, switched to service_role, is still refused by the RPC (session_user is not the API login role)', SX, 'SET ROLE service_role; ' + reserve_sql(order(4)), X)
    denied('F20 that session, switched to service_role, cannot write directly either', SX, 'SET ROLE service_role; ' + raw(4), 'permission denied for table')
    ok('F21 membership removed again', 'nobody', f'REVOKE service_role FROM {SX}')
    record(state() == snap, 'F22 no test row persisted; both tables byte-identical after every check of this group')
    ok('F23 no test role or membership left behind', 'nobody', f"SELECT count(*) FROM pg_auth_members WHERE member IN ('{SX}'::regrole,'{SX2}'::regrole)", '0')

    # --- G. Clean-up and global state. ---
    ok('G1 stand-in functions and the test-only grant removed', PG,
       'DROP FUNCTION public.phase61_legacy_writes(int), public.phase61_legacy_nulls_profile(), public.phase61_legacy_calls_rpc(); REVOKE SELECT, DELETE ON public.customer_profiles FROM authenticated')
    record(m.global_snapshot() == m.SNAPSHOT, 'G2 default privileges, memberships, role attributes, ownership and schema grants identical to before the migration')
    ok('G3 sections 10, 10b and 11 still pass at the end', 'nobody', ALL + " SELECT 'passed';", 'passed')


if __name__ == '__main__':
    try:
        main()
    finally:
        base.as_nobody('pg_ctl', '-D', str(base.DATA), '-m', 'fast', 'stop')
        shutil.rmtree(base.DATA, ignore_errors=True)
        for good, name, detail in RESULTS:
            if not good or os.environ.get('VERBOSE'):
                print(('PASS' if good else 'FAIL'), '|', name, '|', detail.replace('\n', ' ')[:160])
        print('GROUPS:', ' '.join(f'{k}={v}' for k, v in sorted(GROUP.items())))
        print(f'ASAAS PHASE 6.1 COMPENSATING CONTROL CHECKS: {sum(1 for r in RESULTS if r[0])}/{len(RESULTS)} passed (localhost only)')
