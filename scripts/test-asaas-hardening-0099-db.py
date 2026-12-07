"""Migration 0099 (hardening of Asaas Phases 1 to 5.2), refined proposal. Targeted checks only.
Disposable localhost PostgreSQL only: faithful replica of the hosted roles, synthetic data. No hosted database,
credentials, Asaas call or real record. Nothing here applies the migration anywhere but the local replica.
"""
import hashlib, importlib.util, json, os, re, shutil, subprocess, sys, time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-hardening-0099-migration.sql'
PRESTATE = ROOT / 'docs/asaas-hardening-0099-pre-state.sql'
PRE = ROOT / 'docs/asaas-hardening-0099-pre-conference.sql'
POST = ROOT / 'docs/asaas-hardening-0099-post-conference.sql'
os.environ['ASAAS_PHASE61_OWNER'] = 'postgres'
SPEC = importlib.util.spec_from_file_location('charge', ROOT / 'scripts/test-asaas-charge-reservation-db.py')
m = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(m)
base = m.base
base.DATA = Path('/tmp/asaas-hardening-0099-db'); base.PORT = '55470'
m.DB = 'asaas_0099_test'; m.APPLY = False
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
SX, SX2, PG = 'sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez', 'postgres'
STORE, MASTER = m.STORE, m.MASTER
STORE2 = '22222222-2222-4222-8222-222222222222'   # synthetic store used for the creation-failure path
STORE3 = '33333333-3333-4333-8333-333333333333'   # synthetic store with only a visibility row (cascade)
PROFILE = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01'
PROFILE2 = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeee02'
ASAAS_ACC = '111ce0e7-8dd0-4348-97bd-4b25add64fb0'
HASH = 'a' * 64
TABLES = ['store_asaas_accounts', 'store_asaas_customers', 'asaas_subaccount_creation_authorizations',
          'asaas_customer_send_authorizations', 'asaas_webhook_events', 'asaas_baas_ui_access']
W, XB, XA = 'ASAAS_DIRECT_WRITE_BLOCKED', 'ASAAS_BACKEND_EXECUTOR_NOT_AUTHORIZED', 'ASAAS_ADMIN_EXECUTOR_NOT_AUTHORIZED'
RESULTS = []


def url(role): return f'postgresql://{role}@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable'


def run(role, q, single=False):
    return subprocess.run(['psql', url(role), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-At'] + (['-1'] if single else []) + ['-c', q],
                          env=base.ENV, capture_output=True, text=True, input='')


def runtext(role, text):
    path = Path('/tmp/asaas-0099-variant.sql'); path.write_text(text)
    return subprocess.run(['psql', url(role), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-At', '-1', '-f', str(path)], env=base.ENV, capture_output=True, text=True)


def su(q):
    p = run('nobody', q); assert p.returncode == 0, p.stderr; return p.stdout.strip()


def last(p): return p.stdout.strip().splitlines()[-1] if p.stdout.strip() else ''


def record(good, name, detail=''):
    RESULTS.append((bool(good), name))
    print(('ok   ' if good else 'FAIL ') + name + ('' if good else ' :: ' + str(detail)[:400]), flush=True)


# The real API paths: login role authenticator, switched to service_role (backend) or authenticated (admin JWT).
def svc(q): return run('authenticator', 'SET ROLE service_role; ' + q)
def adm(q, uid=MASTER): return run('authenticator', f"SET ROLE authenticated; SELECT set_config('request.jwt.claim.sub','{uid}',false); " + q)
def forged(role, q, uid=MASTER): return run(role, f"SELECT set_config('request.jwt.claim.sub','{uid}',false); " + q)
def js(p):
    assert p.returncode == 0, p.stderr
    return json.loads(last(p))


def blocked(name, p, expect, state_q=None, state=None):
    good = p.returncode != 0 and expect in p.stderr
    if good and state_q: good = su(state_q) == state
    record(good, f'{name} -> refused by {expect}', p.stderr.strip().replace('\n', ' ') or p.stdout)


def setup():
    subprocess.run(['pkill', '-u', 'nobody', '-f', str(base.DATA)], capture_output=True); time.sleep(1)
    shutil.rmtree(base.DATA, ignore_errors=True)
    m.setup()   # roles as on the hosted database, migrations 0092, 0093, 0095, 0096, 0097 applied by the owner
    own = lambda q: (lambda p: (p.returncode == 0) or (_ for _ in ()).throw(AssertionError(p.stderr)))(run(PG, q))
    own("""DROP FUNCTION public.has_role(uuid, text);
      CREATE TYPE public.app_role AS ENUM ('admin','user','financeiro','suporte','tecnico');
      ALTER TABLE public.user_roles ALTER COLUMN role TYPE public.app_role USING role::public.app_role;
      CREATE FUNCTION public.has_role(_user_id uuid, _role public.app_role) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
        AS $$ SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = _role) $$;
      CREATE FUNCTION public.can_actor_manage_marca_store(p_actor uuid, p_store_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$ SELECT p_actor = p_store_id $$;""")
    for f in ('0094_asaas_baas_homologation_ui_access.sql', '0098_asaas_phase61_charge_reservation.sql'):
        p = subprocess.run(['psql', url(PG), '-X', '-q', '-1', '-v', 'ON_ERROR_STOP=1', '-f', str(ROOT / 'drizzle/migrations' / f)], env=base.ENV, capture_output=True, text=True)
        assert p.returncode == 0, (f, p.stderr)
    # The platform auth owner and the real parent of profiles (ON DELETE CASCADE), as read from the hosted catalog.
    su("CREATE ROLE supabase_auth_admin LOGIN NOINHERIT CREATEROLE; GRANT USAGE, CREATE ON SCHEMA auth TO supabase_auth_admin;")
    assert run('supabase_auth_admin', "CREATE TABLE auth.users(id uuid PRIMARY KEY); GRANT REFERENCES, SELECT ON auth.users TO postgres;").returncode == 0
    own("ALTER TABLE public.profiles ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;")
    su(f"INSERT INTO auth.users VALUES('{STORE}'),('{MASTER}'),('{STORE2}'),('{STORE3}');")
    own(f"""INSERT INTO public.profiles(id) VALUES('{STORE}'),('{MASTER}'),('{STORE2}'),('{STORE3}');
      INSERT INTO public.user_roles VALUES('{MASTER}','admin');
      INSERT INTO public.customer_profiles VALUES('{PROFILE}'),('{PROFILE2}');
      INSERT INTO public.store_customers VALUES('{STORE}','{PROFILE}'),('{STORE}','{PROFILE2}');
      GRANT DELETE, SELECT ON public.customer_profiles TO authenticated, supabase_auth_admin;
      GRANT USAGE ON SCHEMA public TO supabase_auth_admin;""")


SNAP = """SELECT (concat_ws('#',
  (SELECT string_agg(concat(p.oid::regprocedure, pg_get_functiondef(p.oid), p.proacl::text, p.proowner::regrole, p.provolatile, p.proisstrict, p.proparallel, p.procost), ';' ORDER BY p.oid::regprocedure::text) FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.prokind='f' AND p.proname ~ 'asaas'),
  (SELECT string_agg(concat(c.relname, (SELECT string_agg(a::text, ',' ORDER BY a::text) FROM unnest(c.relacl) a), c.relowner::regrole, c.relrowsecurity, c.relforcerowsecurity), ';' ORDER BY c.relname) FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind='r'),
  (SELECT string_agg(concat(g.tgrelid::regclass, g.tgname, pg_get_triggerdef(g.oid), g.tgenabled), ';' ORDER BY g.tgrelid::regclass::text, g.tgname) FROM pg_trigger g WHERE NOT g.tgisinternal),
  (SELECT string_agg(concat(polrelid::regclass, polname, polcmd, polroles::text, pg_get_expr(polqual, polrelid)), ';' ORDER BY polname) FROM pg_policy),
  (SELECT string_agg(concat(attrelid::regclass, attname, attacl::text), ';' ORDER BY 1) FROM pg_attribute WHERE attacl IS NOT NULL)));"""
GLOBAL = """SELECT (concat_ws('#',
  (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(defaclrole::regrole,':',defaclnamespace::regnamespace,':',defaclobjtype,':',defaclacl::text) x FROM pg_default_acl) q),
  (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(roleid::regrole,'>',member::regrole,':',inherit_option,admin_option,set_option) x FROM pg_auth_members) q),
  (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(rolname,rolsuper,rolinherit,rolcreaterole,rolcreatedb,rolcanlogin,rolreplication,rolbypassrls,rolconfig::text) x FROM pg_roles) q),
  (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(nspname, nspowner::regrole, nspacl::text) x FROM pg_namespace WHERE nspname IN ('public','auth')) q)));"""
DATA = "SELECT md5(concat_ws('#'," + ','.join(f"(SELECT coalesce(string_agg(t::text, ';' ORDER BY t::text), '') FROM public.{t} t)" for t in TABLES + ['store_charges', 'asaas_order_payer_associations']) + "));"
FNS = """SELECT jsonb_object_agg(f.oid::regprocedure::text, jsonb_build_object('src', f.prosrc, 'args', pg_get_function_arguments(f.oid), 'iargs', pg_get_function_identity_arguments(f.oid),
  'ret', pg_get_function_result(f.oid), 'lang', f.prolang::text, 'secdef', f.prosecdef, 'vol', f.provolatile, 'strict', f.proisstrict, 'par', f.proparallel, 'leak', f.proleakproof,
  'cost', f.procost, 'rows', f.prorows, 'set', f.proretset, 'config', f.proconfig, 'owner', f.proowner::regrole::text, 'acl', f.proacl::text, 'oid', f.oid::text))
  FROM pg_proc f WHERE f.pronamespace='public'::regnamespace AND f.proname ~ 'asaas'"""
UNTOUCHED = ("SELECT (NOT EXISTS(SELECT 1 FROM pg_proc WHERE proname IN ('_guard_asaas_core_writer','_assert_asaas_backend_executor','_assert_asaas_admin_executor'))"
             " AND NOT EXISTS(SELECT 1 FROM pg_trigger g WHERE NOT g.tgisinternal AND g.tgfoid = 'public._block_asaas_financial_truncate()'::regprocedure AND g.tgrelid::regclass::text = ANY(ARRAY['" + "','".join(TABLES) + "'])))::text;")


def apply(text=None):
    """The whole migration in one transaction by the non-superuser owner: how the official mechanism applies it."""
    return runtext(PG, SQL.read_text() if text is None else text)


def conference(path):
    p = run('supabase_read_only_user', 'BEGIN TRANSACTION READ ONLY; ' + path.read_text() + ' ROLLBACK;')
    rows = [l.rsplit('|', 1) for l in p.stdout.strip().splitlines() if '|' in l]
    return p.returncode, [r[0][:3] for r in rows if r[1] != 't'], len(rows), p.stderr


def refused(name, expect, tamper=None, undo=None, text=None):
    snap = su(SNAP) if tamper is None else None
    if tamper: su(tamper)
    before = su(SNAP)
    p = apply(text)
    good = p.returncode != 0 and (expect in p.stderr) and su(SNAP) == before and su(UNTOUCHED) == 'true'
    record(good, f'{name}: migration refused ({expect}), full rollback', p.stderr.strip().replace('\n', ' ')[-400:] or 'applied')
    if undo: su(undo)


def main():
    setup()
    new = SQL.read_text()
    code = re.sub(r'--[^\n]*', '', new)

    # ---------------- A. The text and the definitions ----------------
    real_md5 = dict(re.findall(r"\('(public\.[a-z_]+\([a-z,]*\))', '([0-9a-f]{32})'\)", new.split('0.2 ')[0]))
    record(len(real_md5) == 15, 'A01 the precondition lists the 15 functions with the body hashes read from the hosted catalog')
    pre_fns = json.loads(su(FNS))
    record(all(hashlib.md5(pre_fns[su(f"SELECT '{s}'::regprocedure::text")]['src'].encode()).hexdigest() == h for s, h in real_md5.items()),
           'A02 the replica holds the same 15 bodies as the hosted catalog (hash by hash)')
    record(not re.search(r'sandbox_exec|nkoogfznnqlnragbauez', new, re.I), 'A03 no nominal reference to the platform-managed roles, comments included')
    named = set(re.findall(r"'(anon|authenticated|authenticator|service_role|[a-z_]*exec[a-z_]*|supabase_[a-z_]+|dashboard_user|postgres)'", code)) - {'_assert_asaas_backend_executor', '_assert_asaas_admin_executor'}
    record(named == {'anon', 'authenticated', 'authenticator', 'service_role'}, 'A04 the only roles named are anon, authenticated, authenticator and service_role', named)
    targets = set()
    for stmt in re.findall(r'^(?:GRANT|REVOKE)\b[^;]*?\b(?:TO|FROM)\s+([^;]+);', code, re.M | re.S):
        targets |= {x.strip() for x in stmt.split(',')}
    record(targets == {'PUBLIC', 'anon', 'authenticated', 'service_role'}, 'A05 every GRANT and REVOKE addresses only PUBLIC, anon, authenticated or service_role', targets)
    record(not re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT)|storage\.buckets|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER', code, re.I | re.M)
           and not re.search(r'\b(INSERT\s+INTO|DELETE\s+FROM|TRUNCATE\s+(TABLE\s+)?public|DROP\s+(TABLE|COLUMN|FUNCTION|TRIGGER|POLICY))\b', re.sub(r'\$function\$.*?\$function\$|\$\$.*?\$\$', '', code, flags=re.S), re.I),
           'A06 no transaction control, role switch, owner/role/default-privilege change, drop or data statement outside function bodies')
    glob, data0 = su(GLOBAL), su(DATA)
    snap_pre = su(SNAP)
    rc, bad, n, err = conference(PRE)
    record(rc == 0 and n == 12 and not bad, 'A07 external conference before application: 12 lines, all true (read-only role)', (bad, err))

    # ---------------- B. Control C1: every deviation refuses the whole migration ----------------
    T = 'public.asaas_webhook_events'
    F1 = 'public.apply_asaas_account_webhook(uuid,text,text,text,text,jsonb,text,text,text,text)'
    refused('B01 a reviewed function was changed beforehand', 'ASAAS_0099_PRESTATE_FUNCTION_MISMATCH',
            "CREATE FUNCTION public._keep() RETURNS text LANGUAGE sql AS $$ SELECT pg_get_functiondef('public.fail_asaas_subaccount_creation(uuid,text,text,text,text)'::regprocedure) $$; "
            "DO $$ BEGIN EXECUTE replace(public._keep(), 'RETURN true;', 'RETURN true; -- changed'); END $$;",
            "DO $$ BEGIN EXECUTE replace(public._keep(), 'RETURN true; -- changed', 'RETURN true;'); END $$; DROP FUNCTION public._keep();")
    refused('B02 an object with a name of this migration already exists', 'ASAAS_0099_PRESTATE_OBJECT_EXISTS',
            f"CREATE TRIGGER a00_x BEFORE INSERT ON {T} FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();", f"DROP TRIGGER a00_x ON {T};")
    refused('B03 UPDATE granted to another role', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', f"GRANT UPDATE ON {T} TO dashboard_user;", f"REVOKE ALL ON {T} FROM dashboard_user;")
    refused('B04 grantable SELECT', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', f"GRANT SELECT ON {T} TO dashboard_user WITH GRANT OPTION;", f"REVOKE ALL ON {T} FROM dashboard_user;")
    refused('B05 column-level grant', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', f"GRANT SELECT (id) ON {T} TO dashboard_user;", f"REVOKE SELECT (id) ON {T} FROM dashboard_user;")
    refused('B06 REFERENCES or TRIGGER granted', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', f"GRANT REFERENCES, TRIGGER ON public.store_asaas_customers TO dashboard_user;", "REVOKE ALL ON public.store_asaas_customers FROM dashboard_user;")
    refused('B07 write inherited through a membership (no direct grant)', 'ASAAS_0099_DIRECT_WRITE_STILL_GRANTED', "GRANT postgres TO dashboard_user;", "REVOKE postgres FROM dashboard_user;")
    refused('B08 INSERT inherited by an application role', 'ASAAS_0099_DIRECT_WRITE_STILL_GRANTED', f"CREATE ROLE w_x; GRANT INSERT ON {T} TO w_x; GRANT w_x TO service_role;", f"REVOKE ALL ON {T} FROM w_x; DROP ROLE w_x;")
    refused('B09 SELECT inherited by anon', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', f"CREATE ROLE r_x; GRANT SELECT ON {T} TO r_x; GRANT r_x TO anon;", f"REVOKE ALL ON {T} FROM r_x; DROP ROLE r_x;")
    refused('B10 grantable EXECUTE on an RPC', 'ASAAS_0099_UNEXPECTED_FUNCTION_PRIVILEGE', f"GRANT EXECUTE ON FUNCTION {F1} TO dashboard_user WITH GRANT OPTION;", f"REVOKE ALL ON FUNCTION {F1} FROM dashboard_user;")
    refused('B11 EXECUTE of the shared TRUNCATE guard given to service_role', 'ASAAS_0099_UNEXPECTED_FUNCTION_PRIVILEGE',
            "GRANT EXECUTE ON FUNCTION public._block_asaas_financial_truncate() TO service_role;", "REVOKE EXECUTE ON FUNCTION public._block_asaas_financial_truncate() FROM service_role;")
    refused('B12 EXECUTE of a backend RPC inherited by authenticated', 'ASAAS_0099_UNEXPECTED_FUNCTION_PRIVILEGE',
            f"CREATE ROLE e_x; GRANT EXECUTE ON FUNCTION {F1} TO e_x; GRANT e_x TO authenticated;", f"REVOKE ALL ON FUNCTION {F1} FROM e_x; DROP ROLE e_x;")
    refused('B13 the shared TRUNCATE guard made SECURITY DEFINER', 'ASAAS_0099_FUNCTION_NOT_SAFE',
            "ALTER FUNCTION public._block_asaas_financial_truncate() SECURITY DEFINER;", "ALTER FUNCTION public._block_asaas_financial_truncate() SECURITY INVOKER;")
    refused('B14 a Phase 6.1 guard trigger disabled', 'ASAAS_0099_PHASE61_NOT_AS_EXPECTED',
            "ALTER TABLE public.store_charges DISABLE TRIGGER a00_asaas_financial_writer_row;", "ALTER TABLE public.store_charges ENABLE TRIGGER a00_asaas_financial_writer_row;")
    refused('B15 row-level security disabled on one table', 'ASAAS_0099_RLS_NOT_AS_EXPECTED', f"ALTER TABLE {T} DISABLE ROW LEVEL SECURITY;", f"ALTER TABLE {T} ENABLE ROW LEVEL SECURITY;")
    refused('B16 an extra policy on one of the five tables', 'ASAAS_0099_RLS_NOT_AS_EXPECTED', f"CREATE POLICY x ON {T} FOR SELECT TO authenticated USING (true);", f"DROP POLICY x ON {T};")
    refused('B17 the administrative policy of the visibility table widened to anon', 'ASAAS_0099_RLS_NOT_AS_EXPECTED',
            'ALTER POLICY "Admins read asaas baas ui access" ON public.asaas_baas_ui_access TO authenticated, anon;', 'ALTER POLICY "Admins read asaas baas ui access" ON public.asaas_baas_ui_access TO authenticated;')
    refused('B18 the administrative policy condition replaced', 'ASAAS_0099_RLS_NOT_AS_EXPECTED',
            'ALTER POLICY "Admins read asaas baas ui access" ON public.asaas_baas_ui_access USING (true);',
            """ALTER POLICY "Admins read asaas baas ui access" ON public.asaas_baas_ui_access USING (public.has_role(auth.uid(), 'admin'));""")
    refused('B19 an earlier integrity trigger disabled', 'ASAAS_0099_PROTECTION_TRIGGER_NOT_AS_EXPECTED',
            "ALTER TABLE public.store_asaas_customers DISABLE TRIGGER trg_asaas_customer_identity;", "ALTER TABLE public.store_asaas_customers ENABLE TRIGGER trg_asaas_customer_identity;")
    refused('B20 an earlier integrity trigger limited to replica mode', 'ASAAS_0099_PROTECTION_TRIGGER_NOT_AS_EXPECTED',
            "ALTER TABLE public.asaas_customer_send_authorizations ENABLE REPLICA TRIGGER trg_asaas_customer_send_auth_immutable;", "ALTER TABLE public.asaas_customer_send_authorizations ENABLE TRIGGER trg_asaas_customer_send_auth_immutable;")
    refused('B21 an unknown trigger on one of the six tables', 'ASAAS_0099_UNEXPECTED_TRIGGER',
            f"CREATE TRIGGER zz_x BEFORE UPDATE ON {T} FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();", f"DROP TRIGGER zz_x ON {T};")
    refused('B22 authenticator can no longer switch to service_role', 'ASAAS_0099_API_PATH_NOT_AS_EXPECTED', "REVOKE service_role FROM authenticator;", "GRANT service_role TO authenticator;")
    refused('B23 authenticated made able to bypass RLS', 'ASAAS_0099_API_PATH_NOT_AS_EXPECTED', "ALTER ROLE authenticated BYPASSRLS;", "ALTER ROLE authenticated NOBYPASSRLS;")
    p = None
    su(f"CREATE ROLE o_x; ALTER TABLE {T} OWNER TO o_x;")
    before = su(SNAP); p = apply()
    record(p.returncode != 0 and su(SNAP) == before and su(UNTOUCHED) == 'true', 'B24 one table owned by another role: migration refused, full rollback', p.stderr[-300:])
    su(f"ALTER TABLE {T} OWNER TO postgres; REVOKE ALL ON {T} FROM o_x; DROP ROLE o_x;")
    record(su(SNAP) == snap_pre, 'B25 after the 24 refusals the replica is back to the exact starting state')
    # Variants of the text itself: what the in-transaction checks catch if the migration were wrong.
    mut = lambda a, b, count=1: (lambda t: t if new.count(a) >= 1 else (_ for _ in ()).throw(AssertionError(a)))(new.replace(a, b, count))
    refused('B26 variant: one RPC without the executor check', 'ASAAS_0099_FUNCTION_NOT_SAFE', text=mut("BEGIN\n  PERFORM public._assert_asaas_backend_executor();\n  IF p_attempt_token IS NULL OR nullif(btrim(p_error_code)", "BEGIN\n  IF p_attempt_token IS NULL OR nullif(btrim(p_error_code)"))
    refused('B27 variant: executor check not the first statement', 'ASAAS_0099_FUNCTION_NOT_SAFE', text=mut("BEGIN\n  PERFORM public._assert_asaas_backend_executor();\n  IF p_attempt_token IS NULL OR nullif(btrim(p_error_code), '') IS NULL THEN RETURN false; END IF;",
            "BEGIN\n  IF p_attempt_token IS NULL OR nullif(btrim(p_error_code), '') IS NULL THEN RETURN false; END IF;\n  PERFORM public._assert_asaas_backend_executor();"))
    refused('B28 variant: one extra change inside an RPC body', 'ASAAS_0099_FUNCTION_NOT_SAFE', text=mut("interval '15 minutes') RETURNING * INTO c;", "interval '16 minutes') RETURNING * INTO c;"))
    refused('B29 variant: an administrative RPC with the backend check', 'ASAAS_0099_FUNCTION_NOT_SAFE', text=mut("  PERFORM public._assert_asaas_admin_executor();\n  IF v_uid IS NULL", "  PERFORM public._assert_asaas_backend_executor();\n  IF v_uid IS NULL"))
    refused('B30 variant: the write guard as SECURITY DEFINER', 'ASAAS_0099_FUNCTION_NOT_SAFE', text=mut("CREATE FUNCTION public._guard_asaas_core_writer()\nRETURNS trigger LANGUAGE plpgsql SET", "CREATE FUNCTION public._guard_asaas_core_writer()\nRETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET"))
    refused('B31 variant: an executor check as SECURITY DEFINER', 'ASAAS_0099_FUNCTION_NOT_SAFE', text=mut("CREATE FUNCTION public._assert_asaas_backend_executor()\nRETURNS void LANGUAGE plpgsql SET", "CREATE FUNCTION public._assert_asaas_backend_executor()\nRETURNS void LANGUAGE plpgsql SECURITY DEFINER SET"))
    refused('B32 variant: a guard trigger with fewer events', 'ASAAS_0099_PROTECTION_TRIGGER_NOT_AS_EXPECTED', text=mut("BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_webhook_events", "BEFORE INSERT OR DELETE ON public.asaas_webhook_events"))
    refused('B33 variant: a guard trigger with a WHEN condition', 'ASAAS_0099_PROTECTION_TRIGGER_NOT_AS_EXPECTED', text=mut("BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_webhook_events\n  FOR EACH ROW EXECUTE", "BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_webhook_events\n  FOR EACH ROW WHEN (true) EXECUTE"))
    refused('B34 variant: a TRUNCATE trigger missing', 'ASAAS_0099_PROTECTION_TRIGGER_NOT_AS_EXPECTED', text=mut("CREATE TRIGGER trg_asaas_webhook_events_no_truncate\n  BEFORE TRUNCATE ON public.asaas_webhook_events\n  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();\n", ""))
    refused('B35 variant: a guard trigger created disabled', 'ASAAS_0099_PROTECTION_TRIGGER_NOT_AS_EXPECTED', text=mut("-- 2.2 Bloqueio", "ALTER TABLE public.store_asaas_accounts DISABLE TRIGGER a00_asaas_account_writer_row;\n-- 2.2 Bloqueio"))
    refused('B36 variant: service_role keeps direct writes', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', text=mut("public.asaas_webhook_events TO service_role;", "public.asaas_webhook_events TO service_role;\nGRANT INSERT ON public.asaas_webhook_events TO service_role;"))
    refused('B37 variant: authenticated keeps reading a financial table', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', text=mut("GRANT SELECT ON public.asaas_baas_ui_access TO authenticated, service_role;", "GRANT SELECT ON public.asaas_baas_ui_access, public.store_asaas_accounts TO authenticated, service_role;"))
    refused('B38 variant: the administrative read of the visibility table lost', 'ASAAS_0099_UNEXPECTED_TABLE_PRIVILEGE', text=mut("GRANT SELECT ON public.asaas_baas_ui_access TO authenticated, service_role;", "GRANT SELECT ON public.asaas_baas_ui_access TO service_role;"))
    refused('B39 variant: a guard trigger that would not fire first', 'ASAAS_0099_', text=new.replace('a00_asaas_customer_writer', 'u00_asaas_customer_writer'))
    if su(GLOBAL) != glob:
        import difflib; print('\n'.join(difflib.unified_diff(glob.replace(';', '\n').split('\n'), su(GLOBAL).replace(';', '\n').split('\n'), lineterm='', n=0)))
    record(su(SNAP) == snap_pre and su(GLOBAL) == glob and su(DATA) == data0, 'B40 after all refusals: structure, roles, default privileges and data identical to the starting state')

    # ---------------- C. Application and preservation of the existing functions ----------------
    p = apply()
    record(p.returncode == 0, 'C01 the migration applies in one transaction, by the non-superuser owner, assuming no role', p.stderr[-400:])
    post_fns = json.loads(su(FNS))
    mod = {su(f"SELECT '{s}'::regprocedure::text") for s in real_md5}
    keep = ('args', 'iargs', 'ret', 'lang', 'secdef', 'vol', 'strict', 'par', 'leak', 'cost', 'rows', 'set', 'owner', 'acl', 'oid')
    record(all(all(pre_fns[s][k] == post_fns[s][k] for k in keep) for s in mod),
           'C02 the 15 functions keep oid, signature, parameter names and defaults, return type, language, volatility, SECURITY DEFINER, owner and ACL')
    ok = True
    for s in mod:
        a, b = pre_fns[s]['src'].split('\n'), post_fns[s]['src'].split('\n')
        added = [l for l in b if l not in a or b.count(l) != a.count(l)]
        kind = 'admin' if s.startswith(('admin_', '_lock')) else 'backend'
        ok &= added == [f'  PERFORM public._assert_asaas_{kind}_executor();'] and [l for l in b if l != added[0]] == a
        ok &= pre_fns[s]['config'] == ['search_path=public'] and post_fns[s]['config'] == ['search_path=pg_catalog, public, pg_temp']
    record(ok, 'C03 each of the 15 bodies is the previous body plus exactly one line (the executor check, first statement); the only attribute changed is the search_path')
    rest = set(pre_fns) - mod
    record(len(rest) == 11 and all(pre_fns[s] == post_fns[s] for s in rest), 'C04 the other 11 Asaas functions (incl. the 7 of Phase 6.1, the merchant read and the 3-argument stub) are byte-for-byte untouched')
    record(set(post_fns) - set(pre_fns) == {'_guard_asaas_core_writer()', '_assert_asaas_backend_executor()', '_assert_asaas_admin_executor()'}, 'C05 exactly 3 functions were created', set(post_fns) - set(pre_fns))
    r = post_fns['record_asaas_customer_unknown(uuid,uuid,text,uuid,uuid,uuid)']
    record(r['ret'] == 'boolean' and su("SELECT count(*) FROM pg_proc WHERE proname='record_asaas_customer_unknown'") == '1',
           'C06 record_asaas_customer_unknown keeps its 6 parameters and boolean return; no second overload exists')
    record(su(GLOBAL) == glob and su(DATA) == data0, 'C07 roles, attributes, memberships, default privileges, schema ACL and every row of the 8 tables are unchanged by the application')
    rc, bad, n, err = conference(POST)
    record(rc == 0 and n == 14 and not bad, 'C08 external conference after application: 14 lines, all true (read-only role)', (bad, err))
    trig = su("SELECT string_agg(tgrelid::regclass || '.' || tgname || ':' || tgtype::text || tgenabled::text, ',' ORDER BY tgrelid::regclass::text, tgname COLLATE \"C\") FROM pg_trigger WHERE NOT tgisinternal AND tgrelid::regclass::text = ANY(ARRAY['" + "','".join(TABLES) + "']) AND (tgname LIKE 'a00%' OR tgname LIKE '%no_truncate')")
    record(trig.count(',') == 17 and trig.count(':31O') == 6 and trig.count(':62O') == 4 and trig.count(':46O') == 1 and trig.count(':54O') == 1 and trig.count(':34O') == 6,
           'C09 the 18 triggers: 6 row guards (31), statement guards 62 x4, 46 (payers) and 54 (visibility), 6 TRUNCATE blocks (34), all enabled', trig)

    # ---------------- D. Legitimate flows through the real API paths ----------------
    exp = "now() + interval '30 minutes'"
    record(js(adm(f"SELECT public.admin_set_asaas_homologation_ui_access('{STORE}', true, 'homologacao');"))['ok'] is True
           and js(adm(f"SELECT public.admin_set_asaas_homologation_ui_access('{STORE3}', true, NULL);"))['ok'] is True, 'D01 admin_set_asaas_homologation_ui_access (admin JWT)')
    record(js(adm(f"SELECT public.get_my_asaas_homologation_ui_access('{STORE}');", STORE)) == {'enabled': True, 'mode': 'homologation_only', 'storeId': STORE}, 'D02 get_my_asaas_homologation_ui_access (merchant JWT)')
    record(last(adm("SELECT count(*) FROM public.asaas_baas_ui_access;")) == '2' and last(adm("SELECT count(*) FROM public.asaas_baas_ui_access;", STORE)) == '0',
           'D03 administrative read of the visibility table preserved (admin sees 2 rows; a merchant sees none)')
    a1 = js(adm(f"SELECT public.admin_authorize_asaas_subaccount_creation('{STORE}','{STORE}',{exp});"))
    record('authorizationId' in a1, 'D04 admin_authorize_asaas_subaccount_creation (admin JWT)')
    b1 = js(svc(f"SELECT public.begin_asaas_subaccount_creation('{STORE}','{STORE}','{HASH}','{a1['authorizationId']}');"))
    record(b1.get('state') == 'claimed', 'D05 begin_asaas_subaccount_creation (service path) -> claimed', b1)
    w0 = js(svc(f"""SELECT public.apply_asaas_account_webhook('{STORE}','{HASH}','evt_1','ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED','{ASAAS_ACC}','{{"id":"evt_1"}}','APPROVED','APPROVED','APPROVED','APPROVED');"""))
    record(w0 == {'state': 'deferred'} and su("SELECT processing_status FROM public.asaas_webhook_events WHERE event_id='evt_1'") == 'received', 'D06 webhook during creation -> deferred, event kept as received (pending)', w0)
    fp = 'sha256:' + 'b' * 64
    record(last(svc(f"SELECT public.capture_asaas_subaccount_credentials('{b1['attemptToken']}','{ASAAS_ACC}','wallet_fx','123','enc_fixture','{fp}');")) == 't', 'D07 capture_asaas_subaccount_credentials -> true')
    record(last(svc(f"SELECT public.complete_asaas_subaccount_creation('{b1['attemptToken']}','APPROVED','APPROVED','APPROVED','APPROVED','active',NULL);")) == 't'
           and su(f"SELECT status || status_revision FROM public.store_asaas_accounts WHERE store_id='{STORE}'") == 'active1', 'D08 complete_asaas_subaccount_creation -> true, account active')
    acc = su(f"SELECT id FROM public.store_asaas_accounts WHERE store_id='{STORE}'")
    w1 = js(svc(f"""SELECT public.apply_asaas_account_webhook('{STORE}','{HASH}','evt_2','ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED','{ASAAS_ACC}','{{"id":"evt_2"}}','APPROVED','APPROVED','APPROVED','APPROVED');"""))
    record(w1 == {'state': 'reconciliation_required'}, 'D09 apply_asaas_account_webhook -> reconciliation_required', w1)
    run(PG, "UPDATE public.asaas_webhook_events SET processing_status='error', error_code='SYNTHETIC' WHERE event_id='evt_1';")   # owner: a pending event left in error
    rec = js(svc(f"SELECT public.reconcile_asaas_account_events('{STORE}','{ASAAS_ACC}','{HASH}',1,now(),'APPROVED','APPROVED','APPROVED','APPROVED');"))
    record(rec == {'state': 'processed', 'events': 2} and su("SELECT string_agg(processing_status, ',') FROM public.asaas_webhook_events") == 'processed,processed',
           'D10 reprocessing of pending webhooks (one received, one in error) -> processed, events 2', rec)
    record(js(svc(f"""SELECT public.apply_asaas_account_webhook('{STORE}','{HASH}','evt_2','ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED','{ASAAS_ACC}','{{"id":"evt_2"}}','APPROVED','APPROVED','APPROVED','APPROVED');""")) == {'state': 'duplicate'}
           and js(svc(f"SELECT public.reconcile_asaas_account_events('{STORE}','{ASAAS_ACC}','{HASH}',1,now(),'APPROVED','APPROVED','APPROVED','APPROVED');")) == {'state': 'stale_observation'},
           'D11 webhook idempotency preserved: repeated event -> duplicate; old revision -> stale_observation')
    # Creation failure path (other synthetic store).
    a2 = js(adm(f"SELECT public.admin_authorize_asaas_subaccount_creation('{STORE2}','{STORE2}',{exp});"))
    b2 = js(svc(f"SELECT public.begin_asaas_subaccount_creation('{STORE2}','{STORE2}','{'c' * 64}','{a2['authorizationId']}');"))
    record(js(svc(f"SELECT public.begin_asaas_subaccount_creation('{STORE2}','{STORE2}','{'c' * 64}','{a2['authorizationId']}');")) == {'state': 'creation_in_progress'}, 'D12 second begin during the lease -> creation_in_progress (idempotency preserved)')
    f2 = last(svc(f"SELECT public.fail_asaas_subaccount_creation('{b2['attemptToken']}','ASAAS_TIMEOUT',NULL,NULL,NULL);"))
    record(f2 == 't' and su(f"SELECT status || ':' || last_error_code || ':' || (creation_attempt_token IS NULL) FROM public.store_asaas_accounts WHERE store_id='{STORE2}'") == 'error:ASAAS_TIMEOUT:true',
           'D13 creation failure: fail_asaas_subaccount_creation -> true, account in error with the code, attempt released')
    record(last(svc(f"SELECT public.fail_asaas_subaccount_creation('{b2['attemptToken']}','ASAAS_TIMEOUT',NULL,NULL,NULL);")) == 'f'
           and js(svc(f"SELECT public.begin_asaas_subaccount_creation('{STORE2}','{STORE2}','{'c' * 64}','{a2['authorizationId']}');")) == {'state': 'reconciliation_required'},
           'D14 after the failure: repeated fail -> false; new begin -> reconciliation_required (no automatic re-creation)')
    record(js(svc(f"SELECT public.begin_asaas_subaccount_creation('{STORE}','{STORE}','{HASH}');")) == {'state': 'creation_not_authorized'}, 'D15 untouched 3-argument stub still answers creation_not_authorized')
    # Payers.
    base_args = f"'{MASTER}','{STORE}','sandbox','{acc}'"
    def reserve(doc, name, profile='NULL'):
        return js(svc(f"SELECT public.reserve_asaas_customer({base_args},'{doc}','{name}',{profile});"))
    def authorize(c, doc):
        return adm(f"SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{acc}','{c['customerId']}','{MASTER}','{doc}','{c['externalReference']}','{c['attemptToken']}','{'d' * 64}',{exp});")
    def claim(c, doc, auth):
        return js(svc(f"SELECT public.claim_asaas_customer_send({base_args},'{c['customerId']}','{auth}','{c['attemptToken']}','{doc}','{c['externalReference']}','{'d' * 64}');"))
    def complete(c, doc, provider, count):
        return js(svc(f"SELECT public.complete_asaas_customer_reservation({base_args},'{c['customerId']}','{c['attemptToken']}','{c['externalReference']}','{doc}',{provider},{count});"))
    state = lambda c: su(f"SELECT reservation_state || ':' || coalesce(last_error_code,'') FROM public.store_asaas_customers WHERE id='{c['customerId']}'")
    record(last(svc(f"SELECT public._lock_asaas_customer_scope({base_args});")) == '', 'D16 _lock_asaas_customer_scope called directly by the backend (as the Edge Function does)')
    c1 = reserve('52998224725', 'Cliente Sintetico 1', f"'{PROFILE}'")
    record(c1.get('state') == 'reserved', 'D17 reserve_asaas_customer -> reserved', c1)
    record(reserve('52998224725', 'Cliente Sintetico 1', f"'{PROFILE}'").get('state') == 'reservation_exists', 'D18 repeated reservation -> reservation_exists (idempotency preserved)')
    g1 = js(authorize(c1, '52998224725'))
    record('authorizationId' in g1, 'D19 admin_authorize_asaas_customer_send (admin JWT)')
    k1 = claim(c1, '52998224725', g1['authorizationId'])
    record(k1.get('state') == 'claimed' and state(c1) == 'sending:', 'D20 claim_asaas_customer_send -> claimed', k1)
    l1 = complete(c1, '52998224725', "'cus_fx0001'", 1)
    record(l1.get('state') == 'linked' and state(c1) == 'linked:', 'D21 complete_asaas_customer_reservation -> linked', l1)
    # Inconclusive send result.
    c2 = reserve('11144477735', 'Cliente Sintetico 2', f"'{PROFILE2}'")
    record(last(svc(f"SELECT public.record_asaas_customer_unknown({base_args},'{c2['customerId']}','{c2['attemptToken']}');")) == 'f' and state(c2) == 'reserved:',
           'D22 record_asaas_customer_unknown before any send -> false, nothing recorded (rule preserved)')
    g2 = js(authorize(c2, '11144477735')); claim(c2, '11144477735', g2['authorizationId'])
    record(last(svc(f"SELECT public.record_asaas_customer_unknown({base_args},'{c2['customerId']}','{c2['attemptToken']}');")) == 't' and state(c2) == 'unknown:RESULT_UNKNOWN',
           'D23 inconclusive send: record_asaas_customer_unknown -> true, payer in unknown/RESULT_UNKNOWN')
    record(complete(c2, '11144477735', 'NULL', 0) == {'state': 'reconciliation_required'} and state(c2) == 'unknown:RESULT_UNKNOWN'
           and claim(c2, '11144477735', g2['authorizationId']).get('state') == 'reconciliation_required',
           'D24 inconclusive stays inconclusive: lookup with 0 matches -> reconciliation_required; a new send is not released')
    record(complete(c2, '11144477735', "'cus_fx0002'", 1).get('state') == 'linked' and state(c2) == 'linked:', 'D25 inconclusive resolved by a single match -> linked')
    # Recovery of an expired reservation.
    c3 = reserve('12345678909', 'Cliente Sintetico 3')
    rec_q = lambda c, doc: adm(f"SELECT public.admin_recover_asaas_customer_reservation('{STORE}','sandbox','{acc}','{c['customerId']}','{MASTER}','{doc}','{c['externalReference']}','{c['attemptToken']}');")
    p = rec_q(c3, '12345678909')
    record(p.returncode != 0 and 'ASAAS_CUSTOMER_RECOVERY_BLOCKED' in p.stderr, 'D26 recovery of a reservation still within its lease -> ASAAS_CUSTOMER_RECOVERY_BLOCKED (rule preserved)', p.stderr)
    g3 = js(authorize(c3, '12345678909'))
    assert run(PG, f"UPDATE public.store_asaas_customers SET lease_expires_at = clock_timestamp() - interval '1 minute' WHERE id='{c3['customerId']}';").returncode == 0   # owner: time passes
    record(claim(c3, '12345678909', g3['authorizationId']).get('state') == 'recovery_required', 'D27 expired reservation: claim -> recovery_required')
    r3 = js(rec_q(c3, '12345678909'))
    record(r3.get('state') == 'recovered' and r3['attemptToken'] != c3['attemptToken']
           and su(f"SELECT count(*) FROM public.asaas_customer_send_authorizations WHERE store_asaas_customer_id='{c3['customerId']}' AND enabled") == '0',
           'D28 admin_recover_asaas_customer_reservation -> recovered, new attempt token, old authorization disabled', r3)
    c3['attemptToken'] = r3['attemptToken']
    g3 = js(authorize(c3, '12345678909'))
    record(claim(c3, '12345678909', g3['authorizationId']).get('state') == 'claimed' and complete(c3, '12345678909', "'cus_fx0003'", 1).get('state') == 'linked',
           'D29 after recovery the normal cycle completes: authorize -> claim -> linked')
    # Unchanged error contract for a non-admin caller (same messages and codes as before the migration).
    for i, (q, msg) in enumerate([(f"SELECT public.admin_set_asaas_homologation_ui_access('{STORE}', true, NULL);", 'Acesso negado.'),
                                  (f"SELECT public.admin_authorize_asaas_subaccount_creation('{STORE2}','{STORE2}',{exp});", 'forbidden'),
                                  (f"SELECT public.admin_recover_asaas_customer_reservation('{STORE}','sandbox','{acc}','{c3['customerId']}','{MASTER}','1','x','{c3['attemptToken']}');", 'ASAAS_CUSTOMER_FORBIDDEN')]):
        p = adm(q, STORE)
        record(p.returncode != 0 and f'ERROR:  {msg}' in p.stderr, f'D3{i} non-admin JWT on an administrative RPC -> same refusal as before ("{msg}")', p.stderr)
    # Phase 6.1 on top of 0099.
    payer = 'dc04f1b8-e19b-4695-95da-5336f4fb8650'
    assert run(PG, f"""INSERT INTO public.store_asaas_customers(id,store_id,environment,store_asaas_account_id,cpf_cnpj_normalized,name,reservation_state,asaas_customer_id)
        VALUES('{payer}','{STORE}','sandbox','{acc}','39053344705','Cliente Homologacao Asaas SD 01','linked','cus_fx0009');
      INSERT INTO public.orders(id, store_owner_id, total_amount) VALUES('{m.order(1)}','{STORE}','19.90');
      INSERT INTO public.asaas_order_payer_associations(store_id,environment,store_asaas_account_id,store_asaas_customer_id,order_id,authorized_by)
        VALUES('{STORE}','sandbox','{acc}','{payer}','{m.order(1)}','{MASTER}');""").returncode == 0   # owner: administrative exception of the controls
    ch = js(svc(f"SELECT public.reserve_asaas_charge('{MASTER}','{STORE}','sandbox','{acc}','{payer}','{m.order(1)}',current_date + 7);"))
    record(ch.get('state') == 'reserved', 'D33 Phase 6.1 reserve_asaas_charge on top of 0099 -> reserved', ch)
    gt = js(svc(f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','sandbox','{acc}','{m.order(1)}');"))
    record(gt.get('state') == 'found', 'D34 Phase 6.1 get_asaas_charge_reservation -> found', gt)
    record(last(svc("SELECT (SELECT count(*) FROM public.store_asaas_accounts) + (SELECT count(*) FROM public.store_asaas_customers) + (SELECT count(*) FROM public.asaas_webhook_events) "
                    "+ (SELECT count(*) FROM public.asaas_customer_send_authorizations) + (SELECT count(*) FROM public.asaas_subaccount_creation_authorizations) + (SELECT count(*) FROM public.asaas_baas_ui_access);"))
           == su("SELECT (SELECT count(*) FROM public.store_asaas_accounts) + (SELECT count(*) FROM public.store_asaas_customers) + (SELECT count(*) FROM public.asaas_webhook_events) "
                 "+ (SELECT count(*) FROM public.asaas_customer_send_authorizations) + (SELECT count(*) FROM public.asaas_subaccount_creation_authorizations) + (SELECT count(*) FROM public.asaas_baas_ui_access);"),
           'D35 the backend still reads the six tables (Edge Function lookups)')

    # ---------------- E. Referential actions ----------------
    cnt = lambda: su("SELECT count(*) FROM public.store_asaas_customers")
    row = lambda c: su(f"SELECT (to_jsonb(t) - 'customer_profile_id' - 'updated_at')::text FROM public.store_asaas_customers t WHERE id='{c['customerId']}'")
    r1 = row(c1)
    p = run('authenticator', f"SET ROLE authenticated; DELETE FROM public.customer_profiles WHERE id='{PROFILE}';")
    record(p.returncode == 0 and su(f"SELECT customer_profile_id IS NULL FROM public.store_asaas_customers WHERE id='{c1['customerId']}'") == 't' and row(c1) == r1,
           'E01 ON DELETE SET NULL: a commercial profile deleted by the application -> only customer_profile_id becomes NULL, payer preserved', p.stderr)
    r2 = row(c2)
    p = run('supabase_auth_admin', f"DELETE FROM public.customer_profiles WHERE id='{PROFILE2}';")
    record(p.returncode == 0 and su(f"SELECT customer_profile_id IS NULL FROM public.store_asaas_customers WHERE id='{c2['customerId']}'") == 't' and row(c2) == r2,
           'E02 ON DELETE SET NULL triggered by a platform login role (not an accepted origin) -> still works, payer preserved', p.stderr)
    p = run('supabase_auth_admin', f"DELETE FROM auth.users WHERE id='{STORE3}';")
    record(p.returncode == 0 and su(f"SELECT (SELECT count(*) FROM public.profiles WHERE id='{STORE3}') + (SELECT count(*) FROM public.asaas_baas_ui_access WHERE store_id='{STORE3}')") == '0'
           and su("SELECT count(*) FROM public.asaas_baas_ui_access") == '1',
           'E03 ON DELETE CASCADE: account deletion by the auth service removes the store and its visibility row; the other row stays', p.stderr)
    p = run('supabase_auth_admin', f"DELETE FROM auth.users WHERE id='{STORE}';")
    record(p.returncode != 0 and 'violates foreign key constraint' in p.stderr and su(f"SELECT count(*) FROM public.asaas_baas_ui_access WHERE store_id='{STORE}'") == '1',
           'E04 ON DELETE RESTRICT unchanged: a store with an Asaas subaccount still cannot be deleted; nothing is removed', p.stderr)
    blocked('E05 deleting a linked payer (referenced by authorizations and the association), owner', run(PG, f"DELETE FROM public.store_asaas_customers WHERE id='{payer}';"), 'violates foreign key constraint')
    p = run(PG, f"UPDATE public.store_asaas_customers SET customer_profile_id = NULL WHERE id='{c3['customerId']}';")
    record(p.returncode == 0, 'E06 owner path (administrative exception) still writes', p.stderr)

    # ---------------- F. The 38 targeted scenarios, re-run after the changes ----------------
    snap_data = su(DATA)
    cA = reserve('98765432100', 'Cliente Sintetico 4'); gA = js(authorize(cA, '98765432100'))   # an active send authorization
    su(f"INSERT INTO auth.users VALUES('{STORE3}');"); run(PG, f"INSERT INTO public.profiles(id) VALUES('{STORE3}');")
    aS = js(adm(f"SELECT public.admin_authorize_asaas_subaccount_creation('{STORE3}','{STORE3}',{exp});"))   # an active creation authorization
    snap_data = su(DATA)
    ui = f"SELECT public.admin_set_asaas_homologation_ui_access('{STORE}', false, 'forged');"
    au = f"SELECT public.admin_authorize_asaas_subaccount_creation('{STORE3}','{STORE3}',{exp});"
    blocked('F-G01-T01a admin_set_asaas_homologation_ui_access, internal role', forged(SX, ui), 'permission denied for function')
    blocked('F-G01-T01b admin_set_asaas_homologation_ui_access, project internal role with forged admin identity', forged(SX2, ui), XA)
    blocked('F-G01-T02a admin_authorize_asaas_subaccount_creation, internal role', forged(SX, au), 'permission denied for function')
    blocked('F-G01-T02b admin_authorize_asaas_subaccount_creation, project internal role with forged admin identity', forged(SX2, au), XA)
    rs = f"SELECT public.reserve_asaas_customer({base_args},'71428793860','Forjado');"
    blocked('F-G02-T01a reserve_asaas_customer, internal role', run(SX, rs), 'permission denied for function')
    blocked('F-G02-T01b reserve_asaas_customer, project internal role passing the Master as actor', run(SX2, rs), XB)
    for i, t in enumerate(TABLES, 1):
        ins = f"INSERT INTO public.{t} SELECT * FROM public.{t} LIMIT 1;"
        blocked(f'F-G03-T{i:02d}a direct INSERT into {t}, internal role', run(SX, ins), W)
        blocked(f'F-G03-T{i:02d}b direct INSERT into {t}, project internal role', run(SX2, ins), W)
        blocked(f'F-G03-T{i:02d}c direct INSERT into {t}, web client (authenticated)', adm(ins, STORE), 'permission denied for table')
    wh = f"""SELECT public.apply_asaas_account_webhook('{STORE}','{HASH}','evt_forged','ACCOUNT_STATUS_GENERAL_APPROVAL_REJECTED','{ASAAS_ACC}','{{"id":"x"}}','REJECTED','REJECTED','REJECTED','REJECTED');"""
    rq = f"SELECT public.reconcile_asaas_account_events('{STORE}','{ASAAS_ACC}','{HASH}',2,now(),'REJECTED','REJECTED','REJECTED','REJECTED');"
    blocked('F-G04-T01a apply_asaas_account_webhook, internal role', run(SX, wh), 'permission denied for function')
    blocked('F-G04-T01b apply_asaas_account_webhook, project internal role reusing the stored token hash', run(SX2, wh), XB)
    blocked('F-G04-T02a reconcile_asaas_account_events, internal role', run(SX, rq), 'permission denied for function')
    blocked('F-G04-T02b reconcile_asaas_account_events, project internal role reusing the stored token hash', run(SX2, rq), XB)
    bg = f"SELECT public.begin_asaas_subaccount_creation('{STORE3}','{STORE3}','{'e' * 64}','{aS['authorizationId']}');"
    cl = f"SELECT public.claim_asaas_customer_send({base_args},'{cA['customerId']}','{gA['authorizationId']}','{cA['attemptToken']}','98765432100','{cA['externalReference']}','{'d' * 64}');"
    blocked('F-G05-T01a begin_asaas_subaccount_creation with an active authorization, internal role', run(SX, bg), 'permission denied for function')
    blocked('F-G05-T01b begin_asaas_subaccount_creation with an active authorization, project internal role', run(SX2, bg), XB)
    blocked('F-G05-T02a claim_asaas_customer_send with an active authorization, internal role', run(SX, cl), 'permission denied for function')
    blocked('F-G05-T02b claim_asaas_customer_send with an active authorization, project internal role', run(SX2, cl), XB)
    blocked('F-G06-T01 service_role direct INSERT into store_charges', svc("INSERT INTO public.store_charges SELECT * FROM public.store_charges LIMIT 1;"), 'permission denied for table')
    blocked('F-G06-T02 service_role direct INSERT into asaas_order_payer_associations', svc("INSERT INTO public.asaas_order_payer_associations SELECT * FROM public.asaas_order_payer_associations LIMIT 1;"), 'permission denied for table')
    blocked('F-G06-T03 service_role direct INSERT into store_asaas_customers', svc("INSERT INTO public.store_asaas_customers SELECT * FROM public.store_asaas_customers LIMIT 1;"), 'permission denied for table')
    blocked('F-G06-T04 service_role direct UPDATE forcing linked', svc(f"UPDATE public.store_asaas_customers SET reservation_state='linked', asaas_customer_id='cus_forged' WHERE id='{cA['customerId']}';"), 'permission denied for table')
    blocked('F-G06-T05 service_role direct INSERT into asaas_subaccount_creation_authorizations', svc("INSERT INTO public.asaas_subaccount_creation_authorizations SELECT * FROM public.asaas_subaccount_creation_authorizations LIMIT 1;"), 'permission denied for table')
    blocked('F-G06-T06 service_role direct INSERT into asaas_customer_send_authorizations', svc("INSERT INTO public.asaas_customer_send_authorizations SELECT * FROM public.asaas_customer_send_authorizations LIMIT 1;"), 'permission denied for table')
    n38 = sum(1 for g, nm in RESULTS if nm.startswith('F-G'))
    record(n38 == 38 and su(DATA) == snap_data, 'F39 38 scenarios executed; not one row of the eight tables changed (active authorizations still unconsumed)', n38)
    # Complement: the refusals are not side effects.
    blocked('F40 trigger-level refusal for service_role even if the privilege came back (Control A alone)',
            (su("GRANT INSERT, UPDATE ON public.store_asaas_customers TO service_role;"), svc(f"UPDATE public.store_asaas_customers SET name='x' WHERE id='{cA['customerId']}';"))[1], W)
    su("REVOKE INSERT, UPDATE ON public.store_asaas_customers FROM service_role;")
    for i, t in enumerate(TABLES):
        blocked(f'F4{i + 1} TRUNCATE of {t} by the owner', run(PG, f"TRUNCATE public.{t} CASCADE;"), 'ASAAS_')
    blocked('F47 direct call of the executor check by the project internal role', run(SX2, "SELECT public._assert_asaas_backend_executor();"), XB)
    blocked('F48 direct DELETE of a visibility row by the project internal role (store still exists)', run(SX2, f"DELETE FROM public.asaas_baas_ui_access WHERE store_id='{STORE}';"), 'permission denied for table')
    blocked('F49 platform storage login switched to service_role (not the API login)', run('supabase_storage_admin', 'SET ROLE service_role; ' + rs), XB)
    blocked('F50 backend RPC called with an admin JWT (authenticated)', adm(rs), 'permission denied for function')
    record(su(DATA) == snap_data, 'F51 nothing changed after the complementary refusals')

    # ---------------- G. Exact reversal (reference only; never automatic) ----------------
    data_before = su(DATA)
    p = runtext(PG, PRESTATE.read_text())
    record(p.returncode == 0, 'G01 the pre-state file runs in one transaction by the owner', p.stderr[-300:])
    back = json.loads(su(FNS))
    record(back == pre_fns, 'G02 after the reversal the 26 functions equal the pre-migration catalog exactly (definition, attributes, owner, ACL, oid)',
           [s for s in pre_fns if back.get(s) != pre_fns[s]])
    if su(SNAP) != snap_pre or su(GLOBAL) != glob:
        import difflib; print('\n'.join(l[:300] for l in difflib.unified_diff((snap_pre + glob).split(';'), (su(SNAP) + su(GLOBAL)).split(';'), lineterm='', n=0)))
    record(su(SNAP) == snap_pre and su(GLOBAL) == glob, 'G03 after the reversal tables, ACLs, triggers, policies, roles and default privileges equal the starting state exactly')
    record(su(DATA) == data_before, 'G04 the reversal keeps every record, processed event and authorization')
    p = apply()
    rc, bad, n, err = conference(POST)
    record(p.returncode == 0 and rc == 0 and not bad and su(DATA) == data_before, 'G05 the migration applies again over existing records and the post conference is all true', (p.stderr[-200:], bad))

    failed = [nm for g, nm in RESULTS if not g]
    print(f'\n{len(RESULTS) - len(failed)} of {len(RESULTS)} checks passed. SQL sha256 {hashlib.sha256(SQL.read_bytes()).hexdigest()}')
    subprocess.run(['pkill', '-u', 'nobody', '-f', str(base.DATA)], capture_output=True)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
