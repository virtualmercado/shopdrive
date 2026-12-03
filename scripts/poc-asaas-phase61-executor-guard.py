"""Phase 6.1 feasibility proof: compensating controls for the platform-managed maintenance roles.
Disposable localhost PostgreSQL only. Role attributes, memberships and default privileges copy the
real database (read on 2026-12-03, read-only). No hosted database, credentials or external calls.
"""
import importlib.util
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('asaas_base', ROOT / 'scripts/test-asaas-phase1-db.py')
base = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(base)
base.DATA = Path('/tmp/asaas-phase61-poc-db')
base.PORT = '55461'
DB = 'asaas_poc'
POC = ROOT / 'docs/asaas-phase61-executor-guard-poc.sql'
SX, SX2 = 'sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez'
RESULTS = []


def run(role, query, db=DB):
    p = subprocess.run(['psql', f'postgresql://{role}@127.0.0.1:{base.PORT}/{db}?sslmode=disable', '-X', '-q',
                        '-v', 'ON_ERROR_STOP=1', '-At', '-c', query], env=base.ENV, capture_output=True, text=True, input='')
    return p.returncode, p.stdout.strip(), p.stderr.strip()


def ok(name, role, query, expect=None):
    rc, out, err = run(role, query)
    good = rc == 0 and (expect is None or expect in out)
    RESULTS.append((good, name, out if rc == 0 else err))
    assert good, (name, out, err)
    return out


def denied(name, role, query, expect_err):
    rc, out, err = run(role, query)
    good = rc != 0 and expect_err in err
    RESULTS.append((good, name, err.splitlines()[0] if err else out))
    assert good, (name, out, err)


def rows():
    return run('nobody', 'select count(*) from public.poc_charges')[1]


shutil.rmtree(base.DATA, ignore_errors=True)
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
base.start_cluster()
try:
    # --- Replica of the real roles ("nobody" plays supabase_admin, the only superuser). ---
    rc, out, err = run('nobody', f"""
      CREATE ROLE postgres LOGIN CREATEROLE CREATEDB REPLICATION BYPASSRLS;
      CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN;
      CREATE ROLE service_role NOLOGIN BYPASSRLS;
      CREATE ROLE authenticator LOGIN NOINHERIT;
      CREATE ROLE {SX} LOGIN BYPASSRLS; CREATE ROLE {SX2} LOGIN BYPASSRLS;
      GRANT anon, authenticated, service_role TO authenticator;
      GRANT anon, authenticated, service_role, authenticator, {SX}, {SX2}, pg_read_all_data, pg_monitor TO postgres;""", db='postgres')
    assert rc == 0, err
    rc, out, err = run('nobody', f'CREATE DATABASE {DB} OWNER postgres', db='postgres')
    assert rc == 0, err
    rc, out, err = run('nobody', f"""
      ALTER SCHEMA public OWNER TO pg_database_owner;
      GRANT USAGE ON SCHEMA public TO postgres, anon, authenticated, service_role, {SX}, {SX2};
      GRANT CONNECT ON DATABASE {DB} TO {SX}, {SX2};""")
    assert rc == 0, err
    rc, out, err = run('postgres', f"""
      ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO postgres, anon, authenticated, service_role;
      ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT INSERT, SELECT ON TABLES TO {SX}, {SX2};
      ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO postgres, anon, authenticated, service_role, {SX2};
      SET check_function_bodies = off;  -- stand-ins for pre-existing objects of the platform owner
      CREATE FUNCTION public.legacy_definer_calls_rpc(p uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = public
        AS $f$ SELECT public.poc_reserve_charge(p, p, 10) $f$;
      CREATE FUNCTION public.legacy_definer_writes(p uuid) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public
        AS $f$ INSERT INTO public.poc_charges(order_id, value, reserved_by) VALUES (p, 10, p) $f$;
      GRANT EXECUTE ON FUNCTION public.legacy_definer_calls_rpc(uuid), public.legacy_definer_writes(uuid) TO {SX};""")
    assert rc == 0, err

    # --- A. The proof SQL never grants to, revokes from, alters or drops the maintenance roles. ---
    text = re.sub(r'--[^\n]*', '', POC.read_text())
    stmts = [s for s in re.split(r';', text) if re.search(r'\b(GRANT|REVOKE|ALTER|DROP)\b', s, re.I)]
    good = not any(re.search(r'sandbox_exec', s, re.I) and not re.search(r'\bDO\b', s) for s in stmts) \
        and not re.search(r'(GRANT|REVOKE)[^;]*(%I|sandbox_exec)', text, re.I) \
        and not re.search(r'(ALTER|DROP)\s+ROLE', text, re.I)
    RESULTS.append((good, 'A1 proof SQL has no GRANT/REVOKE/ALTER/DROP on the maintenance roles', ''))
    assert good

    SNAP = ("select md5(coalesce((select string_agg(defaclrole::regrole || defaclobjtype::text || defaclacl::text, '|' order by 1) from pg_default_acl), '')"
            " || (select string_agg(rolname || rolsuper || rolbypassrls || rolcanlogin || rolinherit || rolcreaterole, '|' order by rolname) from pg_roles where rolname !~ '^pg_')"
            " || coalesce((select string_agg(roleid::regrole || '>' || member::regrole, '|' order by 1) from pg_auth_members), '')"
            " || (select nspacl::text from pg_namespace where nspname = 'public') || (select datacl::text from pg_database where datname = current_database()))")
    before = run('nobody', SNAP)[1]

    # --- Apply the proof as the owner, in ONE transaction (as the migration mechanism does). ---
    p = subprocess.run(['psql', f'postgresql://postgres@127.0.0.1:{base.PORT}/{DB}?sslmode=disable', '-X', '-q', '-1',
                        '-v', 'ON_ERROR_STOP=1', '-f', str(POC)], env=base.ENV, capture_output=True, text=True)
    RESULTS.append((p.returncode == 0, 'A2 proof applies in a single transaction, behavioural fail-closed check included', p.stderr.strip()))
    assert p.returncode == 0, p.stderr

    # --- B. Formal privileges stay exactly as the platform gives them. ---
    ok('B1 maintenance roles keep formal INSERT+SELECT on the table (untouched)', 'nobody',
       f"select has_table_privilege('{SX}','public.poc_charges','INSERT') and has_table_privilege('{SX2}','public.poc_charges','INSERT')"
       f" and has_table_privilege('{SX}','public.poc_charges','SELECT')", 't')
    ok('B2 project maintenance role keeps formal EXECUTE on the RPC (untouched)', 'nobody',
       f"select has_function_privilege('{SX2}','public.poc_reserve_charge(uuid,uuid,numeric)','EXECUTE')", 't')
    ok('B3 attributes: BYPASSRLS, login, not superuser, member of no role', 'nobody',
       f"select bool_and(rolbypassrls and rolcanlogin and not rolsuper) and (select count(*) from pg_auth_members where member in "
       f"('{SX}'::regrole,'{SX2}'::regrole)) = 0 from pg_roles where rolname in ('{SX}','{SX2}')", 't')

    # --- C. Direct writes by the maintenance roles (they hold INSERT and bypass RLS). ---
    ins = "insert into public.poc_charges(order_id, value, reserved_by) values (gen_random_uuid(), 10, gen_random_uuid())"
    for r in (SX, SX2):
        denied(f'C1 {r}: INSERT', r, ins, 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED')
        denied(f'C2 {r}: INSERT inside DO block', r, f"do $$ begin {ins}; end $$", 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED')
        denied(f'C3 {r}: COPY FROM STDIN', r, "copy public.poc_charges(order_id, value, reserved_by) from stdin", 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED')
        denied(f'C4 {r}: INSERT with forged request.jwt.claims/role settings', r,
               "select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', false), "
               "set_config('request.jwt.claim.role', 'service_role', false); " + ins, 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED')
        denied(f'C5 {r}: SET ROLE service_role', r, 'set role service_role', 'permission denied to set role')
        denied(f"C6 {r}: set_config('role','service_role')", r, "select set_config('role','service_role',true)", 'permission denied to set role')
        denied(f'C7 {r}: SET ROLE postgres (owner)', r, 'set role postgres', 'permission denied to set role')
        denied(f'C8 {r}: SET SESSION AUTHORIZATION', r, 'set session authorization postgres', 'permission denied')
        denied(f'C9 {r}: session_replication_role = replica', r, "set session_replication_role = replica", 'permission denied')
        denied(f'C10 {r}: ALTER TABLE DISABLE TRIGGER', r, 'alter table public.poc_charges disable trigger all', 'must be owner')
        denied(f'C11 {r}: UPDATE', r, 'update public.poc_charges set value = 1', 'permission denied')
        denied(f'C12 {r}: DELETE', r, 'delete from public.poc_charges', 'permission denied')
        denied(f'C13 {r}: TRUNCATE', r, 'truncate public.poc_charges', 'permission denied')
        denied(f'C14 {r}: replace the guard function', r,
               "create or replace function public._guard_asaas_financial_writer() returns trigger language plpgsql as $$ begin return new; end $$",
               'permission denied')
    denied(f'C15 {SX}: write through a pre-existing SECURITY DEFINER function of the owner', SX,
           "select public.legacy_definer_writes(gen_random_uuid())", 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED')
    ok('C16 no row was written by any attempt above', 'nobody', 'select count(*) from public.poc_charges', '0')

    # --- D. Operational calls of the RPCs. ---
    call = "select public.poc_reserve_charge(gen_random_uuid(), gen_random_uuid(), 10)"
    denied(f'D1 {SX2} (holds EXECUTE): reserve RPC', SX2, call, 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED')
    denied(f'D2 {SX2}: read RPC', SX2, "select public.poc_get_charge(gen_random_uuid())", 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED')
    denied(f'D3 {SX2}: reserve RPC with forged claims', SX2,
           "select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', false); " + call, 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED')
    denied(f'D4 {SX2}: reserve RPC through its own temporary SECURITY DEFINER wrapper', SX2,
           "create function pg_temp.w() returns jsonb language sql security definer as $f$ " + call + " $f$; select pg_temp.w()",
           'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED')
    denied(f'D5 {SX} (no EXECUTE): reserve RPC', SX, call, 'permission denied for function')
    denied(f'D6 {SX}: reserve RPC through a pre-existing SECURITY DEFINER function of the owner', SX,
           "select public.legacy_definer_calls_rpc(gen_random_uuid())", 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED')
    pgrst = "select set_config('role', '{}', true); "
    denied('D7 API connection as anon', 'authenticator', 'begin; ' + pgrst.format('anon') + call + '; commit', 'permission denied for function')
    denied('D8 API connection as authenticated', 'authenticator', 'begin; ' + pgrst.format('authenticated') + call + '; commit',
           'permission denied for function')
    denied('D9 API login role without any role selected', 'authenticator', call, 'permission denied for function')
    denied('D10 service_role: direct INSERT (no grant)', 'authenticator', 'begin; ' + pgrst.format('service_role') + ins + '; commit',
           'permission denied for table')
    ok('D11 still no row', 'nobody', 'select count(*) from public.poc_charges', '0')

    # --- E. Legitimate paths keep working. ---
    ok('E1 service_role through the API connection (login authenticator + transaction-local role): reservation succeeds', 'authenticator',
       'begin; ' + pgrst.format('service_role') + call + '; commit', '"state": "reserved"')
    ok('E2 identities of the E1 session before entering the RPC: session_user/role setting/current_user', 'authenticator',
       "begin; select set_config('role','service_role',true); select session_user || '/' || current_setting('role') || '/' || current_user; commit",
       'authenticator/service_role/service_role')
    ok('E3 service_role read RPC', 'authenticator', 'begin; ' + pgrst.format('service_role')
       + "select public.poc_get_charge(gen_random_uuid()); commit", '"state": "none"')
    ok('E4 exactly one row, written by the RPC', 'nobody', 'select count(*) from public.poc_charges', '1')
    ok('E5 service_role reads the table', 'authenticator', 'begin; ' + pgrst.format('service_role') + 'select count(*) from public.poc_charges; commit', '1')
    ok(f'E6 {SX} keeps reading', SX, 'select count(*) from public.poc_charges', '1')
    ok(f'E7 {SX2} keeps reading', SX2, 'select count(*) from public.poc_charges', '1')
    ok('E8 owner (migrations) keeps its administrative write, as in the approved matrix', 'postgres',
       ins + '; select count(*) from public.poc_charges', '2')
    ok('E9 owner acting as a maintenance role is refused too (SET ROLE is the origin)', 'postgres',
       f"do $$ begin set local role {SX}; begin {ins}; raise exception 'NOT_BLOCKED'; "
       "exception when insufficient_privilege then null; end; reset role; end $$; select 'refused'", 'refused')
    ok('E10 default privileges, role attributes, memberships, schema and database grants identical before/after', 'nobody', SNAP, before)
finally:
    base.as_nobody('pg_ctl', '-D', str(base.DATA), '-m', 'fast', 'stop')
    shutil.rmtree(base.DATA, ignore_errors=True)
    for good, name, detail in RESULTS:
        print(('PASS' if good else 'FAIL'), '|', name, '|', detail[:110])
    print(f'{sum(1 for r in RESULTS if r[0])}/{len(RESULTS)} checks passed')
