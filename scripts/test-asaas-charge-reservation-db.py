"""Phase 6.1 store_charges hardening: disposable localhost PostgreSQL only.
Synthetic stores, orders and payers; no hosted database, credentials or external calls.
"""
import concurrent.futures
import importlib.util
import json
import os
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('asaas_base', ROOT / 'scripts/test-asaas-phase1-db.py')
base = importlib.util.module_from_spec(SPEC)
assert SPEC.loader
SPEC.loader.exec_module(base)
base.DATA = Path('/tmp/asaas-charge-reservation-db')
base.PORT = '55456'
DB = 'asaas_charge_test'
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/{DB}?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
PROPOSAL = Path(os.environ.get('ASAAS_PHASE61_SQL', ROOT / 'docs/asaas-phase61-charge-reservation-c1.sql'))
# Set by the Control C1 suite: build the replica and stop before applying, so tampered states can be tried first.
APPLY = True
# Optional faithful replica: a non-superuser owner named as on the hosted database (used by the guard suite).
OWNER = os.environ.get('ASAAS_PHASE61_OWNER')
GUARD_W, GUARD_X = 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED', 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED'
PROJECT_MAINT = 'sandbox_exec_nkoogfznnqlnragbauez'   # the one that receives EXECUTE by default
STORE = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'
OTHER = '22222222-2222-4222-8222-222222222222'
MASTER = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
ACCOUNT = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
PROD_ACCOUNT = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb99'
OTHER_ACCOUNT = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
PAYER = 'dc04f1b8-e19b-4695-95da-5336f4fb8650'        # the homologation payer id: linked, no commercial profile
PAYER_PROFILE = 'dddddddd-dddd-4ddd-8ddd-dddddddddd02'  # linked, commercial profile A
PAYER_UNLINKED = 'dddddddd-dddd-4ddd-8ddd-dddddddddd03'
PAYER_OTHER = 'dddddddd-dddd-4ddd-8ddd-dddddddddd04'    # belongs to the other store
PAYER_PROD = 'dddddddd-dddd-4ddd-8ddd-dddddddddd05'    # production, commercial profile B
PAYER_B = 'dddddddd-dddd-4ddd-8ddd-dddddddddd06'       # sandbox, commercial profile B
PAYER_GUEST2 = 'dddddddd-dddd-4ddd-8ddd-dddddddddd07'  # sandbox, linked, no profile, never associated
PROFILE_A = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01'
PROFILE_B = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeee02'
CHECKS = 0


def check(cond):
    global CHECKS
    assert cond
    CHECKS += 1


def fail(sql, err):
    base.sql(sql, fail=True, expect_err=err)
    check(True)


def order(n):
    return f'00000000-0000-4000-8000-{n:012d}'


def reserve(order_id, payer=PAYER, actor=MASTER, store=STORE, env='sandbox', account=ACCOUNT, due="current_date + 7"):
    return json.loads(base.sql(
        f"SELECT public.reserve_asaas_charge('{actor}','{store}','{env}','{account}','{payer}','{order_id}',{due});"))


def reserve_sql(order_id, payer=PAYER, actor=MASTER, store=STORE, env='sandbox', account=ACCOUNT, due="current_date + 7"):
    return f"SELECT public.reserve_asaas_charge('{actor}','{store}','{env}','{account}','{payer}','{order_id}',{due});"


def associate_sql(n, payer=PAYER, store=STORE, env='sandbox', account=ACCOUNT):
    return (f"INSERT INTO public.asaas_order_payer_associations(store_id,environment,store_asaas_account_id,store_asaas_customer_id,order_id,authorized_by) "
            f"VALUES('{store}','{env}','{account}','{payer}','{order(n)}','{MASTER}');")


def val(q):
    return base.sql(q)


def setup():
    base.start_cluster()
    subprocess.run(['dropdb', '--if-exists', '--maintenance-db=' + base.ADMIN, DB], env=base.ENV, check=True, capture_output=True)
    subprocess.run(['createdb', '--maintenance-db=' + base.ADMIN, DB], env=base.ENV, check=True, capture_output=True)
    if OWNER:
        # Roles exactly as read from the hosted database; "nobody" plays the platform superuser.
        admin = lambda q: subprocess.run(['psql', base.ADMIN, '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-c', q], env=base.ENV, check=True, capture_output=True, text=True)
        admin(f"""DO $$ BEGIN
          IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='{OWNER}') THEN
            CREATE ROLE {OWNER} LOGIN CREATEROLE CREATEDB REPLICATION BYPASSRLS;
            CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role BYPASSRLS;
            CREATE ROLE sandbox_exec LOGIN BYPASSRLS; CREATE ROLE sandbox_exec_nkoogfznnqlnragbauez LOGIN BYPASSRLS;
            CREATE ROLE authenticator LOGIN NOINHERIT; GRANT anon, authenticated, service_role TO authenticator;
            CREATE ROLE dashboard_user;
            CREATE ROLE supabase_read_only_user LOGIN BYPASSRLS IN ROLE pg_read_all_data;
            CREATE ROLE supabase_etl_admin LOGIN BYPASSRLS IN ROLE pg_read_all_data;
            CREATE ROLE supabase_storage_admin LOGIN NOINHERIT; GRANT authenticator TO supabase_storage_admin;
            GRANT anon, authenticated, service_role, authenticator, pg_read_all_data, pg_monitor TO {OWNER} WITH ADMIN TRUE;
            -- As on the hosted database: the owner administers the maintenance roles but can neither inherit nor assume them.
            GRANT sandbox_exec, sandbox_exec_nkoogfznnqlnragbauez TO {OWNER} WITH ADMIN TRUE, INHERIT FALSE, SET FALSE;
          END IF; END $$;""")
        admin(f'ALTER DATABASE {DB} OWNER TO {OWNER};')
        base.DSN = f'postgresql://{OWNER}@127.0.0.1:{base.PORT}/{DB}?sslmode=disable'
    base.sql("""
    DO $$ BEGIN
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role BYPASSRLS; END IF;
      -- The platform's internal maintenance roles, as on the hosted database: login, RLS bypass, no membership.
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='sandbox_exec') THEN CREATE ROLE sandbox_exec LOGIN BYPASSRLS; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='sandbox_exec_nkoogfznnqlnragbauez') THEN CREATE ROLE sandbox_exec_nkoogfznnqlnragbauez LOGIN BYPASSRLS; END IF;
      -- Platform roles shaped as on the hosted database: a non-inheriting login member of the API roles and
      -- holders of the global read-only role.
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticator') THEN
        CREATE ROLE authenticator LOGIN NOINHERIT; GRANT anon, authenticated, service_role TO authenticator; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='dashboard_user') THEN CREATE ROLE dashboard_user; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='supabase_read_only_user') THEN CREATE ROLE supabase_read_only_user LOGIN BYPASSRLS IN ROLE pg_read_all_data; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='supabase_etl_admin') THEN CREATE ROLE supabase_etl_admin LOGIN BYPASSRLS IN ROLE pg_read_all_data; END IF;
    END $$;
    GRANT USAGE ON SCHEMA public TO authenticator, dashboard_user, supabase_read_only_user, supabase_etl_admin;
    ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO sandbox_exec_nkoogfznnqlnragbauez;
    GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role, sandbox_exec, sandbox_exec_nkoogfznnqlnragbauez;
    ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT ON TABLES TO sandbox_exec, sandbox_exec_nkoogfznnqlnragbauez;
    -- Same default privileges as the hosted schema: new tables and functions are granted to the API roles.
    ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
    ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
    CREATE EXTENSION pgcrypto;
    CREATE SCHEMA IF NOT EXISTS auth;
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
    CREATE FUNCTION public.update_updated_at_column() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.updated_at=now(); RETURN NEW; END; $$;
    CREATE TABLE public.profiles(id uuid PRIMARY KEY, deleted_at timestamptz, account_status text DEFAULT 'active');
    CREATE TABLE public.customer_profiles(id uuid PRIMARY KEY);
    CREATE TABLE public.store_customers(store_owner_id uuid, customer_id uuid REFERENCES public.customer_profiles(id) ON DELETE CASCADE, UNIQUE(store_owner_id, customer_id));
    CREATE TABLE public.orders(id uuid PRIMARY KEY, store_owner_id uuid NOT NULL,
      customer_id uuid REFERENCES public.customer_profiles(id) ON DELETE SET NULL,
      total_amount numeric NOT NULL CHECK (total_amount >= 0), status text NOT NULL DEFAULT 'pending', payment_status text NOT NULL DEFAULT 'pending',
      pix_payment_id text, pix_payment_status text DEFAULT 'pending', boleto_payment_id uuid, boleto_payment_status text, card_payment_id text, payment_method text);
    CREATE TABLE public.pix_payments(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
      status text NOT NULL CHECK (status IN ('pending','approved','expired','cancelled')));
    CREATE TABLE public.boleto_payments(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE, status text NOT NULL);
    CREATE TABLE public.checkout_payment_attempts(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid REFERENCES public.orders(id),
      state text NOT NULL CHECK (state IN ('ready','submitting','unknown','pending','approved','rejected','cancelled','expired')));
    CREATE TABLE public.user_roles(user_id uuid, role text);
    CREATE FUNCTION public.has_role(p_user uuid, p_role text) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=p_user AND role=p_role) $$;
    """)
    for name in ('0092_asaas_baas_phase1_foundation.sql', '0093_asaas_baas_phase3_subaccount_provisioning.sql',
                 '0095_asaas_phase3_complementary.sql', '0096_asaas_phase51_customer_reservation.sql',
                 '0097_asaas_phase52_customer_send_authorization.sql'):
        base.sql_file(ROOT / 'drizzle/migrations' / name)
    global SNAPSHOT
    SNAPSHOT = global_snapshot()
    if not APPLY:
        return
    if OWNER:
        # Faithful attempt first: the owner cannot assume the maintenance roles. The historical SQL (7fea80b6) is
        # refused here by its Control C; the SQL with Control C1 applies without any role being assumed.
        global FAITHFUL
        t = subprocess.run(['psql', base.DSN, '-X', '-q', '-1', '-v', 'ON_ERROR_STOP=1', '-f', str(PROPOSAL)], env=base.ENV, capture_output=True, text=True)
        FAITHFUL = (t.returncode, t.stderr, val("SELECT (to_regclass('public.asaas_order_payer_associations') IS NULL AND NOT EXISTS(SELECT 1 FROM pg_proc WHERE proname IN "
            "('reserve_asaas_charge','_guard_asaas_financial_writer')) AND NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_name='store_charges' AND column_name='reservation_state')"
            " AND NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname LIKE 'a00_%') AND EXISTS(SELECT 1 FROM pg_indexes WHERE indexname='idx_store_charges_one_active_per_order'))::text;"))
    if not (OWNER and FAITHFUL[0] == 0):
        if OWNER:
            # Historical SQL only, test-only: let the owner assume the roles for the application, then restore.
            admin('GRANT sandbox_exec, sandbox_exec_nkoogfznnqlnragbauez TO ' + OWNER + ' WITH SET TRUE;')
        # One transaction, as the migration mechanism applies it.
        applied = subprocess.run(['psql', base.DSN, '-X', '-q', '-1', '-v', 'ON_ERROR_STOP=1', '-f', str(PROPOSAL)], env=base.ENV, capture_output=True, text=True)
        assert applied.returncode == 0, applied.stderr
        if OWNER:
            admin('GRANT sandbox_exec, sandbox_exec_nkoogfznnqlnragbauez TO ' + OWNER + ' WITH SET FALSE;')
    acct = "'synthetic-encrypted-fixture','active','APPROVED','APPROVED','APPROVED','APPROVED'"
    base.sql(f"""
    INSERT INTO public.profiles(id) VALUES('{STORE}'),('{OTHER}'),('{MASTER}');
    INSERT INTO public.user_roles VALUES('{MASTER}','admin');
    INSERT INTO public.customer_profiles VALUES('{PROFILE_A}'),('{PROFILE_B}');
    INSERT INTO public.store_customers VALUES('{STORE}','{PROFILE_A}'),('{STORE}','{PROFILE_B}');
    INSERT INTO public.store_asaas_accounts(id,store_id,environment,asaas_account_id,wallet_id,encrypted_api_key,status,
      commercial_status,bank_account_status,document_status,general_approval_status) VALUES
      ('{ACCOUNT}','{STORE}','sandbox','111ce0e7-8dd0-4348-97bd-4b25add64fb0','wallet_fixture',{acct}),
      ('{PROD_ACCOUNT}','{STORE}','production','account_prod_fixture','wallet_prod_fixture',{acct}),
      ('{OTHER_ACCOUNT}','{OTHER}','sandbox','account_other_fixture','wallet_other_fixture',{acct});
    INSERT INTO public.store_asaas_customers(id,store_id,environment,store_asaas_account_id,cpf_cnpj_normalized,name,customer_profile_id,reservation_state,asaas_customer_id) VALUES
      ('{PAYER}','{STORE}','sandbox','{ACCOUNT}','52998224725','Cliente Homologacao Asaas SD 01',NULL,'linked','cus_fixture0001'),
      ('{PAYER_PROFILE}','{STORE}','sandbox','{ACCOUNT}','11144477735','Cliente Sintetico A','{PROFILE_A}','linked','cus_fixture0002'),
      ('{PAYER_OTHER}','{OTHER}','sandbox','{OTHER_ACCOUNT}','52998224725','Cliente Outra Loja',NULL,'linked','cus_fixture0004'),
      ('{PAYER_PROD}','{STORE}','production','{PROD_ACCOUNT}','52998224725','Cliente Producao Sintetico','{PROFILE_B}','linked','cus_fixture0005'),
      ('{PAYER_B}','{STORE}','sandbox','{ACCOUNT}','12345678909','Cliente Sintetico B','{PROFILE_B}','linked','cus_fixture0006'),
      ('{PAYER_GUEST2}','{STORE}','sandbox','{ACCOUNT}','98765432100','Visitante Sintetico 2',NULL,'linked','cus_fixture0007');
    INSERT INTO public.store_asaas_customers(id,store_id,environment,store_asaas_account_id,cpf_cnpj_normalized,name,attempt_token,lease_expires_at)
      VALUES('{PAYER_UNLINKED}','{STORE}','sandbox','{ACCOUNT}','39053344705','Cliente Nao Vinculado',gen_random_uuid(),now()+interval '15 minutes');
    """)
    rows = [  # (n, store, customer, total)
        (1, STORE, None, '19.90'), (2, STORE, None, '120.00'), (3, STORE, None, '35.60'), (4, STORE, None, '50.00'),
        (5, STORE, PROFILE_A, '80.00'), (6, STORE, PROFILE_B, '80.00'), (7, OTHER, None, '80.00'),
        (8, STORE, None, '10.005'), (9, STORE, None, '0'), (10, STORE, None, '4.99'), (11, STORE, None, 'NaN'),
        (12, STORE, None, '100000000.00'), (13, STORE, None, '64.10'), (14, STORE, None, '64.10'), (15, STORE, None, '5.00'),
        (16, STORE, None, '77.77'), (17, STORE, None, '12.34'),
        (18, STORE, None, '30.00'),                                   # visitor order never associated
        (20, STORE, None, '40.00'), (21, STORE, None, '40.00'), (22, STORE, None, '40.00'), (23, STORE, None, '40.00'),
        (24, STORE, None, '40.00'), (25, STORE, None, '40.00'),       # ineligible situations
        (30, STORE, None, '40.00'), (31, STORE, None, '40.00'), (32, STORE, None, '40.00'), (33, STORE, None, '40.00'),
        (34, STORE, None, '40.00'), (35, STORE, None, '40.00'), (36, STORE, None, '40.00'), (37, STORE, None, '40.00'),
        (38, STORE, None, '40.00'), (39, STORE, None, '40.00'), (40, STORE, None, '40.00'),   # payment conflicts
        (50, STORE, None, '50.00'), (51, STORE, None, '50.00'), (52, STORE, None, '50.00'), (53, STORE, PROFILE_B, '50.00'),
        (54, STORE, None, '50.00'), (55, STORE, None, '50.00'),       # concurrency
        (60, STORE, None, '45.00'), (61, STORE, None, '45.00'), (62, STORE, None, '45.00'), (63, STORE, None, '45.00'),
        (64, STORE, None, '45.00'), (65, STORE, None, '45.00'), (66, STORE, None, '45.00'), (67, STORE, None, '45.00'),
        (68, STORE, PROFILE_B, '45.00'),                              # permissions and "to be arranged"
    ]
    global TOTAL_ORDERS
    TOTAL_ORDERS = len(rows)
    values = ','.join(f"('{order(n)}','{s}',{'NULL' if c is None else repr(c)},'{t}')" for n, s, c, t in rows)
    base.sql(f"INSERT INTO public.orders(id,store_owner_id,customer_id,total_amount) VALUES {values};")
    # Explicit visitor associations exist only here, in the disposable database.
    for n in (1, 2, 3, 4, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 20, 21, 22, 23, 24, 25,
              30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 50, 51, 52, 54, 55, 60, 61, 62, 63, 64, 65, 66, 67):
        base.sql(associate_sql(n))


def main():
    setup()
    T = 'public.store_charges'

    # 1. RLS and permissions: no direct access, functions service-role only.
    check(val(f"SELECT relrowsecurity FROM pg_class WHERE oid='{T}'::regclass;") == 't')
    check(val("SELECT count(*) FROM pg_policies WHERE tablename='store_charges';") == '0')
    for role in ('anon', 'authenticated'):
        fail(f'SET ROLE {role}; SELECT * FROM {T};', 'permission denied')
        fail(f"SET ROLE {role}; {reserve_sql(order(1))}", 'permission denied')
        for fn in ('reserve_asaas_charge', 'get_asaas_charge_reservation', '_guard_store_charge_integrity'):
            check(val(f"SELECT bool_and(NOT has_function_privilege('{role}',oid,'EXECUTE')) FROM pg_proc WHERE proname='{fn}';") == 't')
    check(val("SELECT has_function_privilege('service_role',oid,'EXECUTE') FROM pg_proc WHERE proname='reserve_asaas_charge';") == 't')

    # 2. Scope: validated Master, homologation store, Sandbox, approved subaccount. Production blocked.
    fail(reserve_sql(order(1), actor=OTHER), 'ASAAS_CUSTOMER_FORBIDDEN')
    fail(f"SELECT public.reserve_asaas_charge(NULL,'{STORE}','sandbox','{ACCOUNT}','{PAYER}','{order(1)}',current_date+7);", 'ASAAS_CUSTOMER_FORBIDDEN')
    fail(reserve_sql(order(1), env='production', account=PROD_ACCOUNT, payer=PAYER_PROD), 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    fail(reserve_sql(order(7), store=OTHER, account=OTHER_ACCOUNT, payer=PAYER_OTHER), 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    fail(reserve_sql(order(1), account=OTHER_ACCOUNT), 'ASAAS_CUSTOMER_ACCOUNT_NOT_APPROVED')
    base.sql(f"UPDATE public.store_asaas_accounts SET status='suspended' WHERE id='{ACCOUNT}';")
    fail(reserve_sql(order(1)), 'ASAAS_CUSTOMER_ACCOUNT_NOT_APPROVED')
    base.sql(f"UPDATE public.store_asaas_accounts SET status='active' WHERE id='{ACCOUNT}';")
    fail(f"SELECT public.get_asaas_charge_reservation('{OTHER}','{STORE}','sandbox','{ACCOUNT}','{order(1)}');", 'ASAAS_CUSTOMER_FORBIDDEN')
    fail(f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','production','{PROD_ACCOUNT}','{order(1)}');", 'ASAAS_CUSTOMER_SCOPE_BLOCKED')

    # 3. Order and payer must belong to the store, subaccount and to each other.
    fail(reserve_sql(order(7)), 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED')                # order of another store
    fail(reserve_sql('99999999-9999-4999-8999-999999999999'), 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED')
    fail(reserve_sql(order(1), payer=PAYER_OTHER), 'ASAAS_CHARGE_PAYER_SCOPE_BLOCKED')  # payer of another store
    fail(reserve_sql(order(1), payer=PAYER_PROD), 'ASAAS_CHARGE_PAYER_SCOPE_BLOCKED')   # payer of another environment
    check(reserve(order(1), payer=PAYER_UNLINKED)['state'] == 'payer_not_linked')
    check(reserve(order(1), payer=PAYER_PROFILE)['state'] == 'payer_order_mismatch')   # guest order, profiled payer
    check(reserve(order(5), payer=PAYER)['state'] == 'payer_order_mismatch')           # customer order, anonymous payer
    check(reserve(order(6), payer=PAYER_PROFILE)['state'] == 'payer_order_mismatch')   # another customer's order
    check(val(f'SELECT count(*) FROM {T};') == '0')

    # 4. Exact money: amount only from the order, never rounded.
    for n in (8, 9, 10, 11, 12):
        fail(reserve_sql(order(n)), 'ASAAS_CHARGE_INVALID_AMOUNT')
    r15 = reserve(order(15))
    check(r15['state'] == 'reserved' and r15['value'] == '5.00')
    cols = "store_id,environment,store_asaas_account_id,store_asaas_customer_id,order_id,billing_type,value,original_value,due_date,original_due_date,attempt_token,lease_expires_at,reserved_by"
    def raw_insert(n, value="'10.00'", original=None, payer=PAYER, env='sandbox', account=ACCOUNT, store=STORE, extra_cols='', extra_vals='', due='current_date+7'):
        return (f"INSERT INTO {T}({cols}{extra_cols}) VALUES('{store}','{env}','{account}','{payer}','{order(n)}','BOLETO',"
                f"{value},{original or value},{due},current_date+7,gen_random_uuid(),now()+interval '15 minutes','{MASTER}'{extra_vals});")
    for bad in ("'10.005'", "'NaN'", "'Infinity'", "'-1'", "'0'", "'100000000'"):
        fail(raw_insert(16, bad), 'violates check constraint')
    fail(raw_insert(16, "'10.00'", "'11.00'"), 'ASAAS_CHARGE_INVALID_RESERVATION')   # value must equal authorized original
    fail(raw_insert(16, due='current_date+8'), 'ASAAS_CHARGE_INVALID_RESERVATION')    # due date must equal authorized original
    check(val("SELECT data_type FROM information_schema.columns WHERE table_name='store_charges' AND column_name='original_value';") == 'numeric')

    # 5. Due date window.
    for due in ('current_date - 2', 'current_date + 62', 'NULL::date'):
        fail(reserve_sql(order(1), due=due), 'ASAAS_CHARGE_INVALID_DUE_DATE')

    # 6. Eight simultaneous reservations for one order -> exactly one reservation.
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda _: reserve(order(1)), range(8)))
    states = sorted(r['state'] for r in results)
    check(states.count('reserved') == 1 and states.count('reservation_exists') == 7)
    check(len({r['chargeId'] for r in results}) == 1)
    check(val(f"SELECT count(*) FROM {T} WHERE order_id='{order(1)}';") == '1')
    r1 = next(r for r in results if r['state'] == 'reserved')
    check(r1['value'] == '19.90' and r1['externalReference'] == 'sd_charge_' + r1['chargeId'])
    row = val(f"SELECT reservation_state||'|'||status||'|'||(asaas_payment_id IS NULL)||'|'||(send_started_at IS NULL)||'|'||reserved_by||'|'||currency FROM {T} WHERE id='{r1['chargeId']}';")
    check(row == f'reserved|creating|true|true|{MASTER}|BRL')

    # 7. Reuse of the existing reservation: same charge, token never disclosed again.
    again = reserve(order(1))
    check(again['state'] == 'reservation_exists' and again['chargeId'] == r1['chargeId'] and 'attemptToken' not in again)
    seen = json.loads(val(f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{order(1)}');"))
    check(seen['state'] == 'found' and seen['reservationState'] == 'reserved' and seen['value'] == '19.90' and 'attemptToken' not in seen)
    check(json.loads(val(f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{order(17)}');"))['state'] == 'none')
    check(reserve(order(1), payer=PAYER_PROFILE)['state'] == 'identity_conflict')      # existing charge belongs to another payer
    # Later change of the order does not change the reserved charge.
    base.sql(f"UPDATE public.orders SET total_amount=999.99 WHERE id='{order(1)}';")
    check(reserve(order(1))['value'] == '19.90')
    check(val(f"SELECT value||'|'||original_value FROM {T} WHERE id='{r1['chargeId']}';") == '19.90|19.90')

    # 8. Transaction failure rolls the reservation back.
    before = val(f'SELECT count(*) FROM {T};')
    fail(f"{reserve_sql(order(2))} SELECT 1/0;", 'division by zero')
    check(val(f'SELECT count(*) FROM {T};') == before)

    # 9. Expired lease and stale attempt can never start a send, nor reopen one.
    r2 = reserve(order(2))
    c2 = r2['chargeId']
    start = lambda cid, token="attempt_token": f"UPDATE {T} SET reservation_state='sending', send_started_at=clock_timestamp(), attempt_token={token} WHERE id='{cid}';"
    fail(start(c2, 'gen_random_uuid()'), 'ASAAS_CHARGE_STALE_ATTEMPT')            # another token
    base.sql(f"UPDATE {T} SET lease_expires_at=clock_timestamp()-interval '1 second' WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'reservation_expired')
    check(json.loads(val(f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{order(2)}');"))['leaseExpired'] is True)
    fail(start(c2), 'ASAAS_CHARGE_STALE_ATTEMPT')                                 # expired lease
    fail(raw_insert(2), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')                 # expiry does not free the order
    fail(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0002', status='pending', send_started_at=now() WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    fail(f"UPDATE {T} SET reservation_state='unknown', send_started_at=now() WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    base.sql(f"UPDATE {T} SET lease_expires_at=clock_timestamp()+interval '10 minutes' WHERE id='{c2}';")
    base.sql(start(c2))                                                           # local stand-in for a future claim
    check(reserve(order(2))['state'] == 'reconciliation_required')
    base.sql(f"UPDATE {T} SET lease_expires_at=clock_timestamp()-interval '1 hour' WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'reconciliation_required')                # expired lease after send: still no new send
    fail(f"UPDATE {T} SET reservation_state='reserved', send_started_at=NULL WHERE id='{c2}';", 'ASAAS_CHARGE_IDENTITY_IMMUTABLE')
    fail(f"UPDATE {T} SET reservation_state='reserved' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    fail(f"UPDATE {T} SET send_started_at=now()+interval '1 minute' WHERE id='{c2}';", 'ASAAS_CHARGE_IDENTITY_IMMUTABLE')
    fail(f"UPDATE {T} SET attempt_token=gen_random_uuid() WHERE id='{c2}';", 'ASAAS_CHARGE_IDENTITY_IMMUTABLE')
    fail(raw_insert(2), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')

    # 10. Inconclusive attempt keeps blocking; "failed" proves nothing and is unreachable.
    base.sql(f"UPDATE {T} SET reservation_state='unknown', last_error_code='RESULT_UNKNOWN' WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'reconciliation_required')
    fail(raw_insert(2), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')
    fail(f"UPDATE {T} SET status='failed' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    fail(f"UPDATE {T} SET last_error_code='raw provider text with data' WHERE id='{c2}';", 'violates check constraint')
    fail(f"UPDATE {T} SET reservation_state='sending' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')

    # 11. Linked charge: official situations, overdue and paid keep blocking, no regressions.
    fail(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='not-a-payment-id', status='pending' WHERE id='{c2}';", 'violates check constraint')
    # First link must carry exactly the authorized amount and due date.
    fail(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0002', status='pending', value=120.01 WHERE id='{c2}';", 'ASAAS_CHARGE_AUTHORIZED_TERMS_IMMUTABLE')
    fail(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0002', status='pending', due_date=due_date+1 WHERE id='{c2}';", 'ASAAS_CHARGE_AUTHORIZED_TERMS_IMMUTABLE')
    base.sql(f"ALTER TABLE {T} DISABLE TRIGGER trg_store_charge_integrity;")     # the constraint alone also refuses both
    fail(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0002', status='pending', value=120.01 WHERE id='{c2}';", 'store_charges_authorized_terms_check')
    fail(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0002', status='pending', due_date=due_date+1 WHERE id='{c2}';", 'store_charges_authorized_terms_check')
    base.sql(f"ALTER TABLE {T} ENABLE TRIGGER trg_store_charge_integrity;")
    fail(f"UPDATE {T} SET reservation_state='linked', status='pending' WHERE id='{c2}';", 'violates check constraint')   # no provider id
    base.sql(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0002', status='pending', provider_status='PENDING', last_error_code=NULL WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'existing')
    fail(f"UPDATE {T} SET asaas_payment_id='pay_fixture9999' WHERE id='{c2}';", 'ASAAS_CHARGE_IDENTITY_IMMUTABLE')
    fail(f"UPDATE {T} SET reservation_state='blocked' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    fail(f"UPDATE {T} SET status='creating' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    base.sql(f"UPDATE {T} SET status='overdue', provider_status='OVERDUE' WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'existing_overdue')
    fail(raw_insert(2), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')
    base.sql(f"ALTER TABLE {T} DISABLE TRIGGER trg_store_charge_integrity;")     # index alone still refuses a second payable charge
    fail(raw_insert(2), 'idx_store_charges_one_per_order')
    base.sql(f"ALTER TABLE {T} ENABLE TRIGGER trg_store_charge_integrity;")
    fail(f"UPDATE {T} SET status='pending' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    # Legitimate provider-driven update (as a future authenticated webhook would do): paid late with interest.
    base.sql(f"UPDATE {T} SET status='confirmed', provider_status='CONFIRMED', confirmed_at=now(), net_value=118.01, fee_amount=1.99 WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'existing_paid' and reserve(order(2))['value'] == '120.00')
    # Amount and due date can no longer be changed arbitrarily, even on a linked charge.
    fail(f"UPDATE {T} SET value=121.50 WHERE id='{c2}';", 'ASAAS_CHARGE_AUTHORIZED_TERMS_IMMUTABLE')
    fail(f"UPDATE {T} SET due_date=due_date+5 WHERE id='{c2}';", 'ASAAS_CHARGE_AUTHORIZED_TERMS_IMMUTABLE')
    fail(f"UPDATE {T} SET net_value=118.015 WHERE id='{c2}';", 'violates check constraint')
    check(val(f"SELECT value||'|'||original_value||'|'||(due_date=original_due_date) FROM {T} WHERE id='{c2}';") == '120.00|120.00|true')
    fail(f"UPDATE {T} SET confirmed_at=now()+interval '1 day' WHERE id='{c2}';", 'ASAAS_CHARGE_IDENTITY_IMMUTABLE')
    for back in ('pending', 'viewed', 'overdue', 'cancelled'):
        fail(f"UPDATE {T} SET status='{back}' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    base.sql(f"UPDATE {T} SET status='settled', provider_status='RECEIVED', settled_at=now() WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'existing_paid')
    fail(raw_insert(2), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')
    fail(f"UPDATE {T} SET status='confirmed' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    base.sql(f"UPDATE {T} SET status='refunded', provider_status='REFUNDED' WHERE id='{c2}';")
    check(reserve(order(2))['state'] == 'replacement_not_available')              # no automatic re-issue in this phase
    fail(raw_insert(2), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')
    base.sql(f"ALTER TABLE {T} DISABLE TRIGGER trg_store_charge_integrity;")     # refunded: the key alone still refuses a second charge
    fail(raw_insert(2), 'idx_store_charges_one_per_order')
    base.sql(f"ALTER TABLE {T} ENABLE TRIGGER trg_store_charge_integrity;")
    fail(f"UPDATE {T} SET status='settled' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    # Cancelled then restored at the provider.
    r3 = reserve(order(3)); c3 = r3['chargeId']
    base.sql(start(c3))
    base.sql(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0003', status='pending' WHERE id='{c3}';")
    base.sql(f"UPDATE {T} SET status='cancelled', cancelled_at=now() WHERE id='{c3}';")
    check(reserve(order(3))['state'] == 'replacement_not_available')
    # Concurrent second-charge attempts after a cancellation: none succeeds, by function or by direct write.
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        after_cancel = list(pool.map(lambda _: reserve(order(3))['state'], range(8)))
    check(after_cancel == ['replacement_not_available'] * 8)
    def try_raw(n):
        return subprocess.run(['psql', base.DSN, '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-c', raw_insert(n)], env=base.ENV, capture_output=True, text=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        raws = list(pool.map(lambda _: try_raw(3), range(8)))
    check(all(p.returncode != 0 and ('ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE' in p.stderr or 'idx_store_charges_one_per_order' in p.stderr) for p in raws))
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:                    # same after the refund of order 2
        raws = list(pool.map(lambda _: try_raw(2), range(8)))
    check(all(p.returncode != 0 for p in raws))
    check(val(f"SELECT count(*) FROM {T} WHERE order_id IN ('{order(2)}','{order(3)}');") == '2')
    base.sql(f"ALTER TABLE {T} DISABLE TRIGGER trg_store_charge_integrity;")     # cancelled: the key alone
    fail(raw_insert(3), 'idx_store_charges_one_per_order')
    base.sql(f"ALTER TABLE {T} ENABLE TRIGGER trg_store_charge_integrity;")
    base.sql(f"UPDATE {T} SET status='overdue' WHERE id='{c3}';")
    check(reserve(order(3))['state'] == 'existing_overdue')
    # A provider payment id can never be attached to a second charge, in any environment.
    r4 = reserve(order(4)); c4 = r4['chargeId']
    base.sql(start(c4))
    fail(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0003', status='pending' WHERE id='{c4}';", 'idx_store_charges_payment_id_global')
    base.sql(f"UPDATE {T} SET reservation_state='blocked', last_error_code='IDENTITY_CONFLICT' WHERE id='{c4}';")
    check(reserve(order(4))['state'] == 'blocked')
    fail(f"UPDATE {T} SET reservation_state='reserved' WHERE id='{c4}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    fail(raw_insert(4), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')

    # 12. Immutable identity, amounts and evidence.
    c1 = r1['chargeId']
    for change in (f"store_id='{OTHER}'", "environment='production'", f"store_asaas_account_id='{PROD_ACCOUNT}'",
                   f"store_asaas_customer_id='{PAYER_PROFILE}'", f"order_id='{order(13)}'", "original_value=1.00",
                   "original_due_date=current_date+30", "currency='USD'", f"reserved_by='{OTHER}'", "billing_type='PIX'",
                   "provider='other'", "created_at=now()-interval '1 day'",
                   "id=gen_random_uuid()"):
        fail(f"UPDATE {T} SET {change} WHERE id='{c1}';", 'ASAAS_CHARGE_IDENTITY_IMMUTABLE')
    for change in ("value=1.00", "due_date=current_date+30"):
        fail(f"UPDATE {T} SET {change} WHERE id='{c1}';", 'ASAAS_CHARGE_AUTHORIZED_TERMS_IMMUTABLE')
    # external_reference: the Phase 1 protection is effective, for the owner and for service_role.
    fail(f"UPDATE {T} SET external_reference='sd_charge_'||gen_random_uuid() WHERE id='{c1}';", 'immutable')
    fail(f"SET ROLE service_role; UPDATE {T} SET external_reference='sd_charge_'||gen_random_uuid() WHERE id='{c1}';", 'permission denied')
    fail(f"SET ROLE service_role; UPDATE {T} SET external_reference=NULL WHERE id='{c1}';", 'permission denied')
    fail(f"UPDATE {T} SET external_reference=NULL WHERE id='{c1}';", 'immutable')   # the trigger itself still refuses the owner
    check(val(f"SELECT external_reference FROM {T} WHERE id='{c1}';") == 'sd_charge_' + c1)
    # History cannot be emptied either.
    fail(f"SET ROLE service_role; TRUNCATE {T};", 'permission denied')
    fail(f"SET ROLE service_role; TRUNCATE public.asaas_order_payer_associations;", 'permission denied')
    fail(f"TRUNCATE {T} CASCADE;", 'ASAAS_FINANCIAL_HISTORY_IMMUTABLE')
    fail(f"SET ROLE service_role; DELETE FROM {T} WHERE id='{c1}';", 'permission denied')
    check(val("SELECT has_table_privilege('service_role','public.store_charges','SELECT')::text||'|'||has_table_privilege('service_role','public.store_charges','TRUNCATE')::text;") == 'true|false')
    fail(f"DELETE FROM {T} WHERE id='{c1}';", 'ASAAS_CHARGE_HISTORY_IMMUTABLE')
    fail(f"DELETE FROM public.orders WHERE id='{order(1)}';", 'violates foreign key constraint')
    fail(f"DELETE FROM public.store_asaas_customers WHERE id='{PAYER}';", 'violates foreign key constraint')
    fail(f"DELETE FROM public.store_asaas_accounts WHERE id='{ACCOUNT}';", 'violates foreign key constraint')

    # 13. Store / environment / subaccount isolation enforced by keys even for direct writes.
    fail(raw_insert(13, store=OTHER), 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED')
    fail(raw_insert(13, payer=PAYER_OTHER), 'ASAAS_CHARGE_PAYER_SCOPE_BLOCKED')
    fail(raw_insert(13, account=PROD_ACCOUNT), 'ASAAS_CHARGE_PAYER_SCOPE_BLOCKED')
    fail(raw_insert(13, payer=PAYER_UNLINKED), 'ASAAS_CHARGE_PAYER_NOT_LINKED')
    fail(raw_insert(5), 'ASAAS_CHARGE_PAYER_ORDER_MISMATCH')
    base.sql(f"ALTER TABLE {T} DISABLE TRIGGER trg_store_charge_integrity;")     # keys alone
    fail(raw_insert(13, store=OTHER), 'violates foreign key constraint')
    fail(raw_insert(13, payer=PAYER_OTHER), 'violates foreign key constraint')
    fail(raw_insert(13, account=PROD_ACCOUNT), 'violates foreign key constraint')
    fail(raw_insert(13, env='production'), 'violates foreign key constraint')
    base.sql(f"ALTER TABLE {T} ENABLE TRIGGER trg_store_charge_integrity;")
    # Same order may hold one Sandbox and one Production charge; each environment keeps its own single slot.
    check(reserve(order(6), payer=PAYER_B)['state'] == 'reserved')
    prod = dict(env='production', account=PROD_ACCOUNT, payer=PAYER_PROD, extra_cols=',customer_profile_id', extra_vals=f",'{PROFILE_B}'")
    base.sql(raw_insert(6, **prod))
    check(val(f"SELECT count(*) FROM {T} WHERE order_id='{order(6)}';") == '2')
    fail(raw_insert(6, **prod), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')
    fail(raw_insert(13, env='production', account=PROD_ACCOUNT, payer=PAYER_PROD), 'ASAAS_CHARGE_PAYER_ORDER_MISMATCH')

    # 14. Legitimate commercial deletion keeps the financial history.
    r5 = reserve(order(5), payer=PAYER_PROFILE); c5 = r5['chargeId']
    check(r5['state'] == 'reserved' and val(f"SELECT customer_profile_id FROM {T} WHERE id='{c5}';") == PROFILE_A)
    fail(f"UPDATE {T} SET customer_profile_id=NULL WHERE id='{c5}';", 'ASAAS_CHARGE_PROFILE_REASSIGNMENT_BLOCKED')
    fail(f"UPDATE {T} SET customer_profile_id='{PROFILE_B}' WHERE id='{c5}';", 'ASAAS_CHARGE_PROFILE_REASSIGNMENT_BLOCKED')
    snapshot = val(f"SELECT md5(row(id,store_id,environment,store_asaas_account_id,store_asaas_customer_id,order_id,external_reference,original_value,original_due_date,attempt_token,reserved_by,created_at)::text) FROM {T} WHERE id='{c5}';")
    base.sql(f"DELETE FROM public.customer_profiles WHERE id='{PROFILE_A}';")
    check(val(f"SELECT (customer_profile_id IS NULL)::text FROM {T} WHERE id='{c5}';") == 'true')
    check(val(f"SELECT (customer_id IS NULL)::text FROM public.orders WHERE id='{order(5)}';") == 'true')
    check(val(f"SELECT (customer_profile_id IS NULL)::text||'|'||reservation_state FROM public.store_asaas_customers WHERE id='{PAYER_PROFILE}';") == 'true|linked')
    check(val(f"SELECT md5(row(id,store_id,environment,store_asaas_account_id,store_asaas_customer_id,order_id,external_reference,original_value,original_due_date,attempt_token,reserved_by,created_at)::text) FROM {T} WHERE id='{c5}';") == snapshot)
    fail(f"UPDATE {T} SET customer_profile_id='{PROFILE_B}' WHERE id='{c5}';", 'ASAAS_CHARGE_PROFILE_REASSIGNMENT_BLOCKED')

    # 15. Invalid direct inserts never bypass the reservation shape.
    fail(raw_insert(14, extra_cols=',reservation_state', extra_vals=",'sending'"), 'ASAAS_CHARGE_INVALID_RESERVATION')
    fail(raw_insert(14, extra_cols=',status', extra_vals=",'pending'"), 'ASAAS_CHARGE_INVALID_RESERVATION')
    fail(raw_insert(14, extra_cols=',asaas_payment_id', extra_vals=",'pay_fixture0014'"), 'violates check constraint')
    fail(raw_insert(14, extra_cols=',provider', extra_vals=",'other'"), 'ASAAS_CHARGE_INVALID_RESERVATION')
    fail(raw_insert(14, extra_cols=',external_reference', extra_vals=",'not-opaque'"), 'ASAAS_CHARGE_INVALID_RESERVATION')
    fail(raw_insert(14, extra_cols=',external_reference', extra_vals=",'sd_charge_'||gen_random_uuid()"), 'ASAAS_CHARGE_INVALID_RESERVATION')
    check(val(f"SELECT count(*) FROM {T} WHERE order_id='{order(14)}';") == '0')

    # 16. Nothing commercial was touched; no operational authorization exists for charges.
    check(val("SELECT count(*) FROM public.orders;") == str(TOTAL_ORDERS))
    check(val("SELECT count(*) FROM pg_proc WHERE proname ~ '(authorize|claim|complete)_asaas_charge';") == '0')
    check(val("SELECT count(*) FROM public.asaas_customer_send_authorizations;") == '0')

    # 16b. Existing payer reservation (Phases 5.1/5.2) keeps working over the hardened structure.
    payer_new = json.loads(val(f"SELECT public.reserve_asaas_customer('{MASTER}','{STORE}','sandbox','{ACCOUNT}','40000000006','Cliente Sintetico Novo',NULL);"))
    check(payer_new['state'] == 'reserved')
    again_payer = json.loads(val(f"SELECT public.reserve_asaas_customer('{MASTER}','{STORE}','sandbox','{ACCOUNT}','52998224725','Cliente Homologacao Asaas SD 01',NULL);"))
    check(again_payer['state'] == 'existing' and again_payer['customerId'] == PAYER)
    check(reserve(order(17), payer=payer_new['customerId'])['state'] == 'payer_not_linked')

    # 18. Financial eligibility of the order (real situations of the orders table only).
    T_ORD = 'public.orders'
    for n, change in ((20, "status='paid'"), (21, "status='confirmed', payment_status='approved'"), (22, "status='cancelled'"),
                      (23, "status='delivered'"), (24, "payment_status='aguardando_combinar'"), (25, "status='cancelled', payment_status='expired'")):
        base.sql(f"UPDATE {T_ORD} SET {change} WHERE id='{order(n)}';")
        check(reserve(order(n))['state'] == 'order_not_eligible')
    # Conflicting payments in the existing payment means.
    base.sql(f"""UPDATE {T_ORD} SET pix_payment_id='pix-fixture' WHERE id='{order(30)}';
      UPDATE {T_ORD} SET pix_payment_status='approved' WHERE id='{order(31)}';
      UPDATE {T_ORD} SET boleto_payment_status='pending' WHERE id='{order(32)}';
      UPDATE {T_ORD} SET card_payment_id='card-fixture' WHERE id='{order(33)}';
      INSERT INTO public.pix_payments(order_id,status) VALUES('{order(34)}','pending'),('{order(35)}','approved'),('{order(39)}','expired'),('{order(39)}','cancelled');
      INSERT INTO public.boleto_payments(order_id,status) VALUES('{order(36)}','pending');
      INSERT INTO public.checkout_payment_attempts(order_id,state) VALUES('{order(37)}','ready'),('{order(38)}','unknown'),('{order(39)}','rejected'),('{order(39)}','expired'),('{order(40)}','approved');
      WITH b AS (INSERT INTO public.boleto_payments(order_id,status) VALUES('{order(40)}','paid') RETURNING id)
        UPDATE {T_ORD} SET boleto_payment_id=(SELECT id FROM b) WHERE id='{order(40)}';""")
    for n in (30, 31, 32, 33, 34, 35, 36, 37, 38, 40):
        check(reserve(order(n))['state'] == 'payment_conflict')
    check(reserve(order(39))['state'] == 'reserved')            # only closed legacy attempts: still an open obligation
    check(val(f"SELECT count(*) FROM {T} WHERE order_id IN ({','.join(repr(order(n)) for n in (20,21,22,23,24,25,30,31,32,33,34,35,36,37,38,40))});") == '0')
    # An existing charge is still reported after the order was paid by another means; nothing new is issued.
    base.sql(f"UPDATE {T_ORD} SET status='paid', payment_status='approved', pix_payment_status='approved' WHERE id='{order(39)}';")
    late = reserve(order(39))
    check(late['state'] == 'reservation_exists' and 'attemptToken' not in late)
    check(json.loads(val(f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{order(39)}');"))['state'] == 'found')
    check(val(f"SELECT status||'|'||payment_status FROM {T_ORD} WHERE id='{order(39)}';") == 'paid|approved')   # function never writes orders

    # 19. Visitor identity: NULL on both sides proves nothing; only the explicit association does.
    check(reserve(order(18))['state'] == 'guest_identity_not_proven')
    check(reserve(order(18), payer=PAYER_GUEST2)['state'] == 'guest_identity_not_proven')
    check(reserve(order(17), payer=PAYER_GUEST2)['state'] == 'guest_identity_not_proven')   # associated to another payer
    fail(raw_insert(18), 'ASAAS_CHARGE_GUEST_IDENTITY_NOT_PROVEN')
    fail(raw_insert(17, payer=PAYER_GUEST2), 'ASAAS_CHARGE_GUEST_IDENTITY_NOT_PROVEN')
    fail(associate_sql(18, payer=PAYER_GUEST2), 'asaas_order_payer_associations_homologation_check')   # wrongly associated visitor payer
    fail(associate_sql(7, store=OTHER, account=OTHER_ACCOUNT, payer=PAYER_OTHER), 'asaas_order_payer_associations_homologation_check')
    fail(associate_sql(7), 'ASAAS_ORDER_PAYER_ASSOCIATION_INVALID')                        # order of another store
    fail(associate_sql(53), 'ASAAS_ORDER_PAYER_ASSOCIATION_INVALID')                       # order of a registered customer
    fail(associate_sql(17), 'asaas_order_payer_associations_order_key')                    # one association per order
    fail(f"UPDATE public.asaas_order_payer_associations SET order_id='{order(18)}' WHERE order_id='{order(17)}';", 'ASAAS_ORDER_PAYER_ASSOCIATION_IMMUTABLE')
    fail(f"DELETE FROM public.asaas_order_payer_associations WHERE order_id='{order(17)}';", 'ASAAS_ORDER_PAYER_ASSOCIATION_IMMUTABLE')
    for role in ('anon', 'authenticated'):
        fail(f'SET ROLE {role}; SELECT * FROM public.asaas_order_payer_associations;', 'permission denied')
    check(val("SELECT relrowsecurity::text||'|'||(SELECT count(*) FROM pg_policies WHERE tablename='asaas_order_payer_associations') FROM pg_class WHERE oid='public.asaas_order_payer_associations'::regclass;") == 'true|0')
    check(val(f"SELECT count(*) FROM {T} WHERE order_id='{order(18)}';") == '0')
    check(reserve(order(17))['state'] == 'reserved')                                       # the associated payer is accepted

    # 20. Real concurrent changes of amount, customer and financial situation.
    def timed(sql_text, delay=0.0, out=None, key=None):
        time.sleep(delay)
        started = time.monotonic()
        result = base.sql(sql_text)
        out[key] = (result, time.monotonic() - started)
    def race(first_sql, second_sql):
        out = {}
        a = threading.Thread(target=timed, args=(first_sql, 0.0, out, 'first'))
        b = threading.Thread(target=timed, args=(second_sql, 0.5, out, 'second'))
        a.start(); b.start(); a.join(); b.join()
        return out
    hold = "SELECT pg_sleep(1.6);"
    # a) reservation holds the order: a concurrent change of amount and situation waits and cannot leak in.
    out = race(f"{reserve_sql(order(50))} {hold}", f"UPDATE {T_ORD} SET total_amount=99.99, payment_status='approved' WHERE id='{order(50)}' RETURNING 'updated';")
    check(out['second'][1] > 0.8)                                                           # the update had to wait
    check(val(f"SELECT original_value||'|'||value FROM {T} WHERE order_id='{order(50)}';") == '50.00|50.00')
    check(val(f"SELECT total_amount||'|'||payment_status FROM {T_ORD} WHERE id='{order(50)}';") == '99.99|approved')
    # b) the order is being paid: the reservation waits and then sees the committed situation.
    out = race(f"BEGIN; UPDATE {T_ORD} SET payment_status='approved', status='confirmed' WHERE id='{order(51)}'; {hold} COMMIT;", reserve_sql(order(51)))
    check(out['second'][1] > 0.8 and json.loads(out['second'][0])['state'] == 'order_not_eligible')
    # c) the amount is being changed: the reservation uses only the committed amount.
    out = race(f"BEGIN; UPDATE {T_ORD} SET total_amount=75.25 WHERE id='{order(52)}'; {hold} COMMIT;", reserve_sql(order(52)))
    r52 = json.loads(out['second'][0])
    check(out['second'][1] > 0.8 and r52['state'] == 'reserved' and r52['value'] == '75.25')
    # d) the customer is being changed: the reservation sees the committed customer.
    out = race(f"BEGIN; UPDATE {T_ORD} SET customer_id=NULL WHERE id='{order(53)}'; {hold} COMMIT;", reserve_sql(order(53), payer=PAYER_B))
    check(out['second'][1] > 0.8 and json.loads(out['second'][0])['state'] == 'payer_order_mismatch')
    # e) a legacy payment row cannot slip in while the reservation is being decided.
    out = race(f"{reserve_sql(order(54))} {hold}", f"INSERT INTO public.pix_payments(order_id,status) VALUES('{order(54)}','pending') RETURNING 'inserted';")
    check(out['second'][1] > 0.8 and json.loads(out['first'][0])['state'] == 'reserved')
    # f) reservation rolled back while an update waits: nothing reserved, update applied.
    check(val(f"SELECT count(*) FROM {T} WHERE order_id IN ('{order(51)}','{order(53)}');") == '0')

    # g) the order becomes "to be arranged" while the reservation waits: refused with the committed method.
    out = race(f"BEGIN; UPDATE {T_ORD} SET payment_method='whatsapp' WHERE id='{order(55)}'; {hold} COMMIT;", reserve_sql(order(55)))
    check(out['second'][1] > 0.8 and json.loads(out['second'][0])['state'] == 'order_not_eligible')

    permissions_and_arrangement(T, T_ORD, raw_insert, start)
    execution_privileges(T, T_ORD, raw_insert)

    # 17. Re-running the hardening over existing financial rows is refused instead of deleting anything.
    p = subprocess.run(['psql', base.DSN, '-X', '-v', 'ON_ERROR_STOP=1', '-f', str(PROPOSAL)], env=base.ENV, capture_output=True, text=True)
    check(p.returncode != 0 and 'ASAAS_PHASE61_REQUIRES_EMPTY_STORE_CHARGES' in p.stderr)

    print(f'ALL ASAAS PHASE 6.1 CHARGE RESERVATION DB CHECKS PASSED ({CHECKS} checks; 8 concurrent reservations; localhost only)')


def permissions_and_arrangement(T, T_ORD, raw_insert, start):
    """Final adjustment: minimum privileges and "to be arranged" orders."""
    A = 'public.asaas_order_payer_associations'
    SR = 'SET ROLE service_role; '
    priv = lambda table, p: val(f"SELECT has_table_privilege('service_role','{table}','{p}')::text;")
    # 21. service_role: read only on both tables, each privilege checked on its own.
    for table in (T, A):
        check(priv(table, 'SELECT') == 'true')
        for p in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'):
            check(priv(table, p) == 'false')
        for role in ('anon', 'authenticated', 'public'):
            check(val(f"SELECT count(*) FROM information_schema.role_table_grants WHERE table_schema='public' AND table_name='{table.split('.')[1]}' AND grantee ILIKE '{role}';") == '0')
        check(val(f"SELECT count(*) FROM information_schema.column_privileges WHERE table_schema='public' AND table_name='{table.split('.')[1]}' AND grantee='service_role' AND privilege_type<>'SELECT';") == '0')
    # Direct writes by service_role are refused before any trigger runs.
    before = val(f"SELECT count(*)||'|'||coalesce(md5(string_agg(c::text, ',' ORDER BY id)),'') FROM {T} c;")
    c1 = val(f"SELECT id FROM {T} WHERE order_id='{order(1)}';")
    fail(SR + raw_insert(60), 'permission denied for table store_charges')
    fail(SR + f"UPDATE {T} SET last_error_code='RESULT_UNKNOWN' WHERE id='{c1}';", 'permission denied for table store_charges')
    fail(SR + f"UPDATE {T} SET status='pending' WHERE id='{c1}';", 'permission denied for table store_charges')
    fail(SR + start(c1), 'permission denied for table store_charges')
    fail(SR + f"DELETE FROM {T} WHERE id='{c1}';", 'permission denied for table store_charges')
    fail(SR + f"TRUNCATE {T};", 'permission denied for table store_charges')
    fail(SR + f"SELECT id FROM {T} WHERE id='{c1}' FOR UPDATE;", 'permission denied for table store_charges')
    fail(SR + f"INSERT INTO {T} SELECT * FROM {T} LIMIT 1;", 'permission denied for table store_charges')
    check(val(f"SELECT count(*)||'|'||coalesce(md5(string_agg(c::text, ',' ORDER BY id)),'') FROM {T} c;") == before)
    check(val(SR + f"SELECT count(*) > 0 FROM {T};") == 't')                               # reading stays available
    # Associations: no direct write by service_role, reading allowed, table otherwise unchanged.
    assoc = val(f"SELECT count(*) FROM {A};")
    fail(SR + associate_sql(18), 'permission denied for table asaas_order_payer_associations')
    fail(SR + f"UPDATE {A} SET authorized_by='{OTHER}';", 'permission denied for table asaas_order_payer_associations')
    fail(SR + f"DELETE FROM {A};", 'permission denied for table asaas_order_payer_associations')
    fail(SR + f"TRUNCATE {A};", 'permission denied for table asaas_order_payer_associations')
    check(val(SR + f"SELECT count(*) FROM {A};") == assoc and val(f"SELECT count(*) FROM {A};") == assoc)
    check(val("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.prosrc ~* '(insert\\s+into|update|delete\\s+from)\\s+(public\\.)?asaas_order_payer_associations';") == '0')
    # 22. The legitimate path: service_role reserves and reads only through the functions.
    sig = 'public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'
    check(val(f"SELECT prosecdef::text||'|'||(proconfig @> ARRAY['search_path=pg_catalog, public, pg_temp'])::text FROM pg_proc WHERE oid='{sig}'::regprocedure;") == 'true|true')
    check(val(f"SELECT (p.proowner = c.relowner)::text FROM pg_proc p, pg_class c WHERE p.oid='{sig}'::regprocedure AND c.oid='{T}'::regclass;") == 'true')
    for table, p in ((T, 'SELECT'), (T, 'INSERT'), (T, 'UPDATE'), ('public.orders', 'UPDATE'), ('public.store_asaas_customers', 'UPDATE'), (A, 'SELECT')):
        check(val(f"SELECT has_table_privilege(proowner,'{table}','{p}')::text FROM pg_proc WHERE oid='{sig}'::regprocedure;") == 'true')
    for role in ('anon', 'authenticated'):
        check(val(f"SELECT has_function_privilege('{role}','{sig}','EXECUTE')::text;") == 'false')
    r60 = json.loads(val(SR + reserve_sql(order(60))))
    check(r60['state'] == 'reserved' and r60['value'] == '45.00' and r60['externalReference'] == 'sd_charge_' + r60['chargeId'])
    check(val(f"SELECT reservation_state||'|'||status||'|'||reserved_by FROM {T} WHERE id='{r60['chargeId']}';") == f'reserved|creating|{MASTER}')
    again = json.loads(val(SR + reserve_sql(order(60))))
    check(again['state'] == 'reservation_exists' and again['chargeId'] == r60['chargeId'] and 'attemptToken' not in again)
    seen = json.loads(val(SR + f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{order(60)}');"))
    check(seen['state'] == 'found' and seen['reservationState'] == 'reserved')
    # Every validation still applies when the caller is service_role.
    fail(SR + reserve_sql(order(61), actor=OTHER), 'ASAAS_CUSTOMER_FORBIDDEN')
    fail(SR + reserve_sql(order(61), env='production', account=PROD_ACCOUNT, payer=PAYER_PROD), 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    fail(SR + reserve_sql(order(7)), 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED')
    fail(SR + reserve_sql(order(61), due='current_date + 62'), 'ASAAS_CHARGE_INVALID_DUE_DATE')
    check(json.loads(val(SR + reserve_sql(order(18))))['state'] == 'guest_identity_not_proven')
    check(json.loads(val(SR + reserve_sql(order(61), payer=PAYER_B)))['state'] == 'payer_order_mismatch')
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda _: json.loads(val(SR + reserve_sql(order(61)))), range(8)))
    states = sorted(r['state'] for r in results)
    check(states.count('reserved') == 1 and states.count('reservation_exists') == 7 and len({r['chargeId'] for r in results}) == 1)
    # The commercial profile deletion (owner-run referential action) still works with the reduced grants.
    r68 = json.loads(val(SR + reserve_sql(order(68), payer=PAYER_B)))
    check(r68['state'] == 'reserved')
    base.sql(f"DELETE FROM public.customer_profiles WHERE id='{PROFILE_B}';")
    check(val(f"SELECT (customer_profile_id IS NULL)::text FROM {T} WHERE id='{r68['chargeId']}';") == 'true')

    # 23. "To be arranged" orders, with the real markers of the orders table.
    base.sql(f"""UPDATE {T_ORD} SET payment_method='whatsapp' WHERE id='{order(62)}';
      UPDATE {T_ORD} SET payment_method='whatsapp', payment_status='aguardando_combinar' WHERE id='{order(63)}';
      UPDATE {T_ORD} SET payment_status='aguardando_combinar' WHERE id='{order(64)}';
      UPDATE {T_ORD} SET payment_method='boleto' WHERE id='{order(65)}';
      UPDATE {T_ORD} SET payment_method='whatsapp', status='paid' WHERE id='{order(66)}';""")
    check(val(f"SELECT status||'|'||payment_status FROM {T_ORD} WHERE id='{order(62)}';") == 'pending|pending')   # as older orders were recorded
    for n in (62, 63, 64, 66):
        check(reserve(order(n))['state'] == 'order_not_eligible')
        check(json.loads(val(SR + reserve_sql(order(n))))['state'] == 'order_not_eligible')
    check(val(f"SELECT count(*) FROM {T} WHERE order_id IN ({','.join(repr(order(n)) for n in (62, 63, 64, 66))});") == '0')
    check(reserve(order(65))['state'] == 'reserved')                                       # boleto order stays eligible
    # An order charged first and turned into "to be arranged" later keeps its charge visible, with no new issue.
    base.sql(f"UPDATE {T_ORD} SET payment_method='whatsapp', payment_status='aguardando_combinar' WHERE id='{order(65)}';")
    check(reserve(order(65))['state'] == 'reservation_exists')
    check(val(f"SELECT count(*) FROM {T} WHERE order_id='{order(65)}';") == '1')
    check(val(f"SELECT payment_method||'|'||payment_status||'|'||status FROM {T_ORD} WHERE id='{order(62)}';") == 'whatsapp|pending|pending')   # orders never written
    # 24. The migration's own final assertion refuses a wrong privilege state.
    check('ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED' in PROPOSAL.read_text() and 'ASAAS_PHASE61_OWNER_PRIVILEGES_MISSING' in PROPOSAL.read_text())

    maintenance_roles(T, T_ORD)


MAINT = ('sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez')
TABLES = ('public.store_charges', 'public.asaas_order_payer_associations')
WRITES = ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')


def final_assertion():
    text = PROPOSAL.read_text()
    start = text.index('-- 10. Fail closed')
    return text[text.index('DO $$', start):]


def maintenance_roles(T, T_ORD):
    before = CHECKS
    c1 = val(f"SELECT id FROM {T} ORDER BY created_at LIMIT 1;")
    # 25. Internal maintenance roles: reading kept, no effective direct write on the two tables.
    for role in MAINT:
        check(val(f"SELECT count(*) FROM pg_auth_members WHERE member='{role}'::regrole;") == '0')      # nothing inherited
        for table in TABLES:
            check(val(f"SELECT has_table_privilege('{role}','{table}','SELECT')::text;") == 'true')
            check(int(val(f"SET ROLE {role}; SELECT count(*) FROM {table};")) >= 0)
            for p in WRITES:   # ADAPTED: the default INSERT stays as a formal grant; the write itself is refused below
                check(val(f"SELECT has_table_privilege('{role}','{table}','{p}')::text;") == ('true' if p == 'INSERT' else 'false'))
        R = f'SET ROLE {role}; '
        fail(R + f"INSERT INTO {T}(store_id) VALUES('{STORE}');", GUARD_W)             # ADAPTED: refused by the guard
        fail(R + f"UPDATE {T} SET value=value WHERE id='{c1}';", 'permission denied')
        fail(R + f"DELETE FROM {T} WHERE id='{c1}';", 'permission denied')
        fail(R + f"TRUNCATE {T};", 'permission denied')
        fail(R + associate_sql(91), GUARD_W)                                           # ADAPTED: refused by the guard
        fail(R + "UPDATE public.asaas_order_payer_associations SET authorized_by=authorized_by;", 'permission denied')
        fail(R + "DELETE FROM public.asaas_order_payer_associations;", 'permission denied')
        fail(R + "TRUNCATE public.asaas_order_payer_associations;", 'permission denied')
        # Nothing else changed: attributes, other tables and the schema's default privileges.
        check(val(f"SELECT rolcanlogin::text||rolbypassrls::text||rolsuper::text FROM pg_roles WHERE rolname='{role}';") == 'truetruefalse')
        check(val(f"SELECT has_table_privilege('{role}','public.store_asaas_customers','INSERT')::text;") == 'true')
        check(val(f"SELECT has_table_privilege('{role}','public.orders','INSERT')::text;") == 'true')
    base.sql("CREATE TABLE public.phase61_default_probe(id int);")
    for role in MAINT:
        check(val(f"SELECT has_table_privilege('{role}','public.phase61_default_probe','INSERT')::text;") == 'true')
    base.sql("DROP TABLE public.phase61_default_probe;")
    for table in TABLES:   # ownership unchanged, owner keeps what the reservation function needs
        check(val(f"SELECT (relowner=(SELECT proowner FROM pg_proc WHERE proname='reserve_asaas_charge'))::text FROM pg_class WHERE oid='{table}'::regclass;") == 'true')
    # 26. The reservation function keeps working, and service_role stays read only.
    base.sql(f"INSERT INTO {T_ORD}(id,store_owner_id,total_amount) VALUES('{order(91)}','{STORE}','45.00');" + associate_sql(91))
    r = json.loads(val('SET ROLE service_role; ' + reserve_sql(order(91))))
    check(r['state'] == 'reserved')
    check(json.loads(val('SET ROLE service_role; ' + reserve_sql(order(91))))['state'] == 'reservation_exists')
    check(val(f"SELECT count(*)||'|'||min(value) FROM {T} WHERE order_id='{order(91)}';") == '1|45.00')
    for p in WRITES:
        check(val(f"SELECT has_table_privilege('service_role','public.store_charges','{p}')::text;") == 'false')
    fail(f"UPDATE {T} SET value=value+1 WHERE id='{r['chargeId']}';", 'ASAAS_CHARGE')            # owner still bound by the guard
    fail(f"DELETE FROM {T} WHERE id='{r['chargeId']}';", 'ASAAS_')
    # 27. The migration's final assertion, executed for real: passes now, refuses each wrong state (rolled back).
    A = final_assertion()
    base.sql(A)
    check(True)
    for role in MAINT:
        for table in TABLES:
            for p in WRITES:
                if p == 'INSERT':   # ADAPTED: already held by default and accepted as formal only; still refused in effect
                    base.sql(f"BEGIN; GRANT {p} ON {table} TO {role}; " + A + " ROLLBACK;")
                    fail(f"SET ROLE {role}; INSERT INTO {table} DEFAULT VALUES;", GUARD_W)
                    check(val(f"SELECT has_table_privilege('{role}','{table}','{p}')::text;") == 'true')
                    continue
                fail(f"GRANT {p} ON {table} TO {role}; " + A, 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED')
                check(val(f"SELECT has_table_privilege('{role}','{table}','{p}')::text;") == 'false')
            fail(f"REVOKE SELECT ON {table} FROM {role}; " + A, 'ASAAS_PHASE61_MAINTENANCE_READ_MISSING')
            check(val(f"SELECT has_table_privilege('{role}','{table}','SELECT')::text;") == 'true')
    # Inherited through a membership, and any other role.
    fail(f"CREATE ROLE phase61_parent; GRANT INSERT ON {T} TO phase61_parent; GRANT phase61_parent TO sandbox_exec; " + A,
         'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED')
    fail("CREATE ROLE phase61_writer IN ROLE pg_write_all_data; " + A, 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED')
    fail("GRANT DELETE ON public.asaas_order_payer_associations TO authenticated; " + A, 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED')
    fail(f"GRANT UPDATE ON {T} TO service_role; " + A, 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED')
    check(val("SELECT count(*) FROM pg_roles WHERE rolname LIKE 'phase61_%';") == '0')
    print(f'MAINTENANCE ROLE CHECKS: {CHECKS - before}')


FN_RPC = ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)',
          'public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)')
FN_INTERNAL = ('public._guard_asaas_order_payer_association()', 'public._block_asaas_financial_truncate()',
               'public._guard_store_charge_integrity()')
FN_GUARD = ('public._guard_asaas_financial_writer()', 'public._assert_asaas_financial_executor()')
PLATFORM_READERS = ('supabase_read_only_user', 'supabase_etl_admin')
NO_ACCESS = ('anon', 'authenticated', 'authenticator', 'dashboard_user')
SNAPSHOT = None


def global_snapshot():
    """Default privileges, memberships, role attributes and ownership: must be identical before and after."""
    return val("""SELECT (concat_ws(E'\n#',
      (SELECT string_agg(concat(defaclrole::regrole,':',defaclnamespace::regnamespace,':',defaclobjtype,':',defaclacl::text), ';' ORDER BY 1) FROM pg_default_acl),
      (SELECT string_agg(concat(roleid::regrole,'>',member::regrole,':',inherit_option,admin_option,set_option), ';' ORDER BY 1) FROM pg_auth_members),
      (SELECT string_agg(concat(rolname,rolsuper,rolinherit,rolcreaterole,rolcreatedb,rolcanlogin,rolreplication,rolbypassrls), ';' ORDER BY 1) FROM pg_roles WHERE rolname !~ '^pg_'),
      (SELECT string_agg(concat(relname,':',relowner::regrole), ';' ORDER BY 1) FROM pg_class WHERE relnamespace='public'::regnamespace AND relkind='r' AND relname <> 'asaas_order_payer_associations'),
      (SELECT nspacl::text FROM pg_namespace WHERE nspname='public')));""")


def as_role(role, query):
    """A real connection as the role itself (not SET ROLE)."""
    dsn = f'postgresql://{role}@127.0.0.1:{base.PORT}/{DB}?sslmode=disable'
    return subprocess.run(['psql', dsn, '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-At', '-c', query], env=base.ENV, capture_output=True, text=True)


def execution_privileges(T, T_ORD, raw_insert):
    """Definitive privilege check: execution of the functions and the joint matrix."""
    before = CHECKS
    A_T = 'public.asaas_order_payer_associations'
    get_sql = lambda n: f"SELECT public.get_asaas_charge_reservation('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{order(n)}');"
    data = lambda: val(f"SELECT (SELECT count(*)||'|'||coalesce(md5(string_agg(c::text, ',' ORDER BY id)),'') FROM {T} c)||'#'||(SELECT count(*) FROM {A_T});")
    grantees = lambda cat, col, obj, cast: val(
        f"SELECT string_agg(g, ',' ORDER BY g COLLATE \"C\") FROM (SELECT DISTINCT CASE WHEN a.grantee=o.owner THEN 'owner' WHEN a.grantee=0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END"
        f" || CASE WHEN a.grantee=o.owner THEN '' ELSE ':'||a.privilege_type END AS g"
        f" FROM (SELECT {col} AS acl, {'relowner' if cat == 'pg_class' else 'proowner'} AS owner FROM {cat} WHERE oid='{obj}'::{cast}) o, aclexplode(o.acl) a) x;")
    # 28. Nothing global changed by the migration: default privileges, memberships, attributes, ownership, schema.
    if global_snapshot() != SNAPSHOT:
        import difflib; print('\n'.join(difflib.unified_diff(SNAPSHOT.replace(';','\n').split('\n'), global_snapshot().replace(';','\n').split('\n'), lineterm='', n=0)))
    check(global_snapshot() == SNAPSHOT)
    # 29. Direct grants are exactly the intended matrix.
    for table in TABLES:
        # ADAPTED: the default INSERT of the two maintenance roles stays listed.
        check(grantees('pg_class', 'relacl', table, 'regclass') == 'owner,sandbox_exec:INSERT,sandbox_exec:SELECT,sandbox_exec_nkoogfznnqlnragbauez:INSERT,sandbox_exec_nkoogfznnqlnragbauez:SELECT,service_role:SELECT')
        check(val(f"SELECT count(*) FROM pg_attribute WHERE attrelid='{table}'::regclass AND attacl IS NOT NULL;") == '0')
    for fn in FN_RPC:       # ADAPTED: the default EXECUTE of the project maintenance role stays listed
        check(grantees('pg_proc', 'proacl', fn, 'regprocedure') == f'owner,{PROJECT_MAINT}:EXECUTE,service_role:EXECUTE')
    for fn in FN_INTERNAL + FN_GUARD:
        check(grantees('pg_proc', 'proacl', fn, 'regprocedure') == f'owner,{PROJECT_MAINT}:EXECUTE')
    # 30. Effective privileges (direct, inherited or by default) of every role.
    fpriv = lambda role, fn: val(f"SELECT has_function_privilege('{role}','{fn}','EXECUTE')::text;")
    tpriv = lambda role, table, p: val(f"SELECT has_table_privilege('{role}','{table}','{p}')::text;")
    for role in NO_ACCESS + PLATFORM_READERS + MAINT + ('public',):
        for fn in FN_RPC + FN_INTERNAL + FN_GUARD:   # ADAPTED: formal EXECUTE only for the project maintenance role
            check(fpriv(role, fn) == ('true' if role == PROJECT_MAINT else 'false'))
    for fn in FN_RPC:
        check(fpriv('service_role', fn) == 'true')
    for fn in FN_INTERNAL + FN_GUARD:
        check(fpriv('service_role', fn) == 'false')
    for fn in FN_RPC + FN_INTERNAL + FN_GUARD:   # the owner keeps its administrative privilege
        check(val(f"SELECT has_function_privilege(proowner,oid,'EXECUTE')::text FROM pg_proc WHERE oid='{fn}'::regprocedure;") == 'true')
    for table in TABLES:
        for role in NO_ACCESS:
            for p in ('SELECT',) + WRITES + ('REFERENCES', 'TRIGGER'):
                check(tpriv(role, table, p) == 'false')
        for role in PLATFORM_READERS + MAINT + ('service_role',):
            check(tpriv(role, table, 'SELECT') == 'true')
            for p in WRITES + ('REFERENCES', 'TRIGGER'):   # ADAPTED: formal INSERT of the maintenance roles
                check(tpriv(role, table, p) == ('true' if p == 'INSERT' and role in MAINT else 'false'))
    # 31. Real unauthorized calls: refused before the function body runs, nothing written.
    snap = data()
    # ADAPTED for the project maintenance role only: it formally holds EXECUTE, so the refusal comes from the
    # executor check (RPCs) or from PostgreSQL itself (a trigger function cannot be called directly).
    held = lambda role: role == PROJECT_MAINT
    for role in NO_ACCESS + PLATFORM_READERS + MAINT:
        R = f'SET ROLE {role}; '
        fail(R + reserve_sql(order(92)), GUARD_X if held(role) else 'permission denied for function reserve_asaas_charge')
        fail(R + get_sql(1), GUARD_X if held(role) else 'permission denied for function get_asaas_charge_reservation')
        direct = 'trigger functions can only be called as triggers' if held(role) else 'permission denied for function'
        fail(R + 'SELECT public._guard_store_charge_integrity();', direct)
        fail(R + 'SELECT public._guard_asaas_order_payer_association();', direct)
        fail(R + 'SELECT public._block_asaas_financial_truncate();', direct)
    for role in MAINT:   # real sessions of the maintenance roles
        for q, err in ((reserve_sql(order(92)), GUARD_X if held(role) else 'permission denied for function reserve_asaas_charge'),
                       (get_sql(1), GUARD_X if held(role) else 'permission denied for function get_asaas_charge_reservation'),
                       (reserve_sql(order(1), actor=OTHER), GUARD_X if held(role) else 'permission denied for function reserve_asaas_charge'),
                       (f"INSERT INTO {T}(store_id) VALUES('{STORE}');", GUARD_W),
                       (associate_sql(92), GUARD_W)):
            p = as_role(role, q)
            check(p.returncode != 0 and err in p.stderr)
        for table in TABLES:
            p = as_role(role, f'SELECT count(*) FROM {table};')
            check(p.returncode == 0 and int(p.stdout.strip()) >= 0)
    p = as_role('authenticator', reserve_sql(order(92)))   # the API login role without switching to service_role
    check(p.returncode != 0 and 'permission denied for function reserve_asaas_charge' in p.stderr)
    for fn in ('_guard_store_charge_integrity', '_guard_asaas_order_payer_association', '_block_asaas_financial_truncate'):
        fail(f'SET ROLE service_role; SELECT public.{fn}();', f'permission denied for function {fn}')
    check(data() == snap)
    # 32. Legitimate use by service_role, with the guards still firing.
    SR = 'SET ROLE service_role; '
    base.sql(f"INSERT INTO {T_ORD}(id,store_owner_id,total_amount) VALUES('{order(92)}','{STORE}','61.10'),('{order(93)}','{STORE}','61.20');"
             + associate_sql(92) + associate_sql(93))
    r = json.loads(val(SR + reserve_sql(order(92))))
    check(r['state'] == 'reserved' and r['value'] == '61.10' and r['externalReference'] == 'sd_charge_' + r['chargeId'])
    again = json.loads(val(SR + reserve_sql(order(92))))
    check(again['state'] == 'reservation_exists' and again['chargeId'] == r['chargeId'] and 'attemptToken' not in again)
    seen = json.loads(val(SR + get_sql(92)))
    check(seen['state'] == 'found' and seen['reservationState'] == 'reserved' and seen['value'] == '61.10')
    check(json.loads(val(SR + get_sql(18)))['state'] == 'none')
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        states = sorted(json.loads(val(SR + reserve_sql(order(93))))['state'] for _ in pool.map(lambda _: 0, range(1)))
        results = list(pool.map(lambda _: json.loads(val(SR + reserve_sql(order(93)))), range(8)))
    check(states == ['reserved'] and all(x['state'] == 'reservation_exists' for x in results) and len({x['chargeId'] for x in results}) == 1)
    p = as_role('authenticator', SR + reserve_sql(order(92)))   # the real API path: login role switching to service_role
    check(p.returncode == 0 and json.loads(p.stdout)['state'] == 'reservation_exists')
    fail(SR + reserve_sql(order(92), actor=OTHER), 'ASAAS_CUSTOMER_FORBIDDEN')
    fail(raw_insert(92), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')                       # insert guard fires
    fail(f"DELETE FROM {T} WHERE id='{r['chargeId']}';", 'ASAAS_CHARGE_HISTORY_IMMUTABLE')
    fail(f"TRUNCATE {T} CASCADE;", 'ASAAS_FINANCIAL_HISTORY_IMMUTABLE')
    fail(f"UPDATE {A_T} SET authorized_by=authorized_by WHERE order_id='{order(92)}';", 'ASAAS_ORDER_PAYER_ASSOCIATION_IMMUTABLE')
    fail(f"TRUNCATE {A_T};", 'ASAAS_FINANCIAL_HISTORY_IMMUTABLE')
    # Earlier phases and the schema defaults are untouched.
    check(json.loads(val(SR + f"SELECT public.reserve_asaas_customer('{MASTER}','{STORE}','sandbox','{ACCOUNT}','52998224725','Cliente Homologacao Asaas SD 01',NULL);"))['state'] == 'existing')
    check(val("SELECT bool_and(has_function_privilege('sandbox_exec_nkoogfznnqlnragbauez',oid,'EXECUTE'))::text FROM pg_proc WHERE proname IN ('reserve_asaas_customer','_lock_asaas_customer_scope');") == 'true')
    base.sql("CREATE FUNCTION public.phase61_default_fn() RETURNS int LANGUAGE sql AS 'SELECT 1';")
    check(fpriv('sandbox_exec_nkoogfznnqlnragbauez', 'public.phase61_default_fn()') == 'true' and fpriv('service_role', 'public.phase61_default_fn()') == 'true')
    base.sql("DROP FUNCTION public.phase61_default_fn();")
    check(global_snapshot() == SNAPSHOT)
    # 33. The migration's joint assertion: passes now, refuses every undue privilege (each attempt rolled back).
    A = final_assertion()
    check('-- 10b.' in A)
    base.sql(A)
    check(True)
    FE, TE = 'ASAAS_PHASE61_UNEXPECTED_FUNCTION_PRIVILEGE', 'ASAAS_PHASE61_UNEXPECTED_TABLE_PRIVILEGE'
    for fn in FN_RPC + FN_INTERNAL:
        for grantee in MAINT:   # ADAPTED: accepted as formal only (the platform's default), still refused in effect
            base.sql(f"BEGIN; GRANT EXECUTE ON FUNCTION {fn} TO {grantee}; " + A + " ROLLBACK;")
            check(True)
        for grantee in ('anon', 'authenticated', 'PUBLIC', 'dashboard_user'):
            fail(f"GRANT EXECUTE ON FUNCTION {fn} TO {grantee}; " + A, FE)
        fail(f"CREATE ROLE phase61_fn_parent; GRANT EXECUTE ON FUNCTION {fn} TO phase61_fn_parent; GRANT phase61_fn_parent TO sandbox_exec; " + A,
             'ASAAS_PHASE61_UNEXPECTED_MAINTENANCE_CAPABILITY')   # ADAPTED: refused earlier, by the membership check
    for fn in FN_INTERNAL:
        fail(f"GRANT EXECUTE ON FUNCTION {fn} TO service_role; " + A, FE)
    for fn in FN_RPC:
        fail(f"REVOKE EXECUTE ON FUNCTION {fn} FROM service_role; " + A, 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING')
        fail(f"GRANT EXECUTE ON FUNCTION {fn} TO service_role WITH GRANT OPTION; " + A, FE)
    fail("CREATE ROLE phase61_svc_child IN ROLE service_role; " + A, 'ASAAS_PHASE61_UNEXPECTED_')      # inherits service_role
    fail("GRANT service_role TO sandbox_exec; " + A, 'ASAAS_PHASE61_UNEXPECTED_')
    for table in TABLES:
        for grantee in ('anon', 'authenticated', 'PUBLIC', 'dashboard_user'):
            fail(f"GRANT SELECT ON {table} TO {grantee}; " + A, TE)
        for grantee in ('service_role',) + MAINT:
            for p in ('REFERENCES', 'TRIGGER'):
                fail(f"GRANT {p} ON {table} TO {grantee}; " + A, TE)
        fail(f"GRANT SELECT ON {table} TO service_role WITH GRANT OPTION; " + A, TE)
        fail(f"GRANT UPDATE (created_at) ON {table} TO service_role; " + A, TE)             # column-level grant
        fail(f"GRANT SELECT (id) ON {table} TO anon; " + A, TE)
        fail(f"REVOKE SELECT ON {table} FROM service_role; " + A, 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING')
    check(val("SELECT count(*) FROM pg_roles WHERE rolname LIKE 'phase61_%';") == '0')
    check(global_snapshot() == SNAPSHOT)
    for fn in FN_RPC:
        check(grantees('pg_proc', 'proacl', fn, 'regprocedure') == f'owner,{PROJECT_MAINT}:EXECUTE,service_role:EXECUTE')
    base.sql(A)
    check(True)
    print(f'EXECUTION PRIVILEGE CHECKS: {CHECKS - before}')


TOTAL_ORDERS = 0
FAITHFUL = None


if __name__ == '__main__':
    try:
        main()
    finally:
        base.as_nobody('pg_ctl', '-D', str(base.DATA), '-m', 'fast', 'stop')
