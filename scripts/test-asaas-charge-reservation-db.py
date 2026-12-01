"""Phase 6.1 store_charges hardening: disposable localhost PostgreSQL only.
Synthetic stores, orders and payers; no hosted database, credentials or external calls.
"""
import concurrent.futures
import importlib.util
import json
import os
import subprocess
import sys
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
PROPOSAL = Path(os.environ.get('ASAAS_PHASE61_SQL', ROOT / 'docs/asaas-phase61-charge-reservation-review.sql'))
STORE = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'
OTHER = '22222222-2222-4222-8222-222222222222'
MASTER = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
ACCOUNT = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
PROD_ACCOUNT = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb99'
OTHER_ACCOUNT = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
PAYER = 'dddddddd-dddd-4ddd-8ddd-dddddddddd01'        # linked, no commercial profile
PAYER_PROFILE = 'dddddddd-dddd-4ddd-8ddd-dddddddddd02'  # linked, commercial profile A
PAYER_UNLINKED = 'dddddddd-dddd-4ddd-8ddd-dddddddddd03'
PAYER_OTHER = 'dddddddd-dddd-4ddd-8ddd-dddddddddd04'    # belongs to the other store
PAYER_PROD = 'dddddddd-dddd-4ddd-8ddd-dddddddddd05'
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


def val(q):
    return base.sql(q)


def setup():
    base.start_cluster()
    subprocess.run(['dropdb', '--if-exists', '--maintenance-db=' + base.ADMIN, DB], env=base.ENV, check=True, capture_output=True)
    subprocess.run(['createdb', '--maintenance-db=' + base.ADMIN, DB], env=base.ENV, check=True, capture_output=True)
    base.sql("""
    DO $$ BEGIN
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated; END IF;
      IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role BYPASSRLS; END IF;
    END $$;
    GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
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
      total_amount numeric NOT NULL CHECK (total_amount >= 0), status text NOT NULL DEFAULT 'pending', payment_status text NOT NULL DEFAULT 'pending');
    CREATE TABLE public.user_roles(user_id uuid, role text);
    CREATE FUNCTION public.has_role(p_user uuid, p_role text) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=p_user AND role=p_role) $$;
    """)
    for name in ('0092_asaas_baas_phase1_foundation.sql', '0093_asaas_baas_phase3_subaccount_provisioning.sql',
                 '0095_asaas_phase3_complementary.sql', '0096_asaas_phase51_customer_reservation.sql',
                 '0097_asaas_phase52_customer_send_authorization.sql'):
        base.sql_file(ROOT / 'drizzle/migrations' / name)
    base.sql_file(PROPOSAL)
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
      ('{PAYER_PROD}','{STORE}','production','{PROD_ACCOUNT}','52998224725','Cliente Producao Sintetico',NULL,'linked','cus_fixture0005');
    INSERT INTO public.store_asaas_customers(id,store_id,environment,store_asaas_account_id,cpf_cnpj_normalized,name,attempt_token,lease_expires_at)
      VALUES('{PAYER_UNLINKED}','{STORE}','sandbox','{ACCOUNT}','39053344705','Cliente Nao Vinculado',gen_random_uuid(),now()+interval '15 minutes');
    """)
    rows = [  # (n, store, customer, total)
        (1, STORE, None, '19.90'), (2, STORE, None, '120.00'), (3, STORE, None, '35.60'), (4, STORE, None, '50.00'),
        (5, STORE, PROFILE_A, '80.00'), (6, STORE, PROFILE_B, '80.00'), (7, OTHER, None, '80.00'),
        (8, STORE, None, '10.005'), (9, STORE, None, '0'), (10, STORE, None, '4.99'), (11, STORE, None, 'NaN'),
        (12, STORE, None, '100000000.00'), (13, STORE, None, '64.10'), (14, STORE, None, '64.10'), (15, STORE, None, '5.00'),
        (16, STORE, None, '77.77'), (17, STORE, None, '12.34'),
    ]
    values = ','.join(f"('{order(n)}','{s}',{'NULL' if c is None else repr(c)},'{t}')" for n, s, c, t in rows)
    base.sql(f"INSERT INTO public.orders(id,store_owner_id,customer_id,total_amount) VALUES {values};")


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
    def raw_insert(n, value="'10.00'", original=None, payer=PAYER, env='sandbox', account=ACCOUNT, store=STORE, extra_cols='', extra_vals=''):
        return (f"INSERT INTO {T}({cols}{extra_cols}) VALUES('{store}','{env}','{account}','{payer}','{order(n)}','BOLETO',"
                f"{value},{original or value},current_date+7,current_date+7,gen_random_uuid(),now()+interval '15 minutes','{MASTER}'{extra_vals});")
    for bad in ("'10.005'", "'NaN'", "'Infinity'", "'-1'", "'0'", "'100000000'"):
        fail(raw_insert(16, bad), 'violates check constraint')
    fail(raw_insert(16, "'10.00'", "'11.00'"), 'ASAAS_CHARGE_INVALID_RESERVATION')   # value must equal authorized original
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
    check(reserve(order(1), payer=PAYER_PROFILE)['state'] == 'payer_order_mismatch')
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
    fail(raw_insert(2), 'idx_store_charges_one_payable_per_order')
    base.sql(f"ALTER TABLE {T} ENABLE TRIGGER trg_store_charge_integrity;")
    fail(f"UPDATE {T} SET status='pending' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    # Legitimate provider-driven update (as a future authenticated webhook would do): paid late with interest.
    base.sql(f"UPDATE {T} SET status='confirmed', provider_status='CONFIRMED', confirmed_at=now(), value=121.50, net_value=119.51, fee_amount=1.99 WHERE id='{c2}';")
    check(val(f"SELECT value||'|'||original_value FROM {T} WHERE id='{c2}';") == '121.50|120.00')
    check(reserve(order(2))['state'] == 'existing_paid' and reserve(order(2))['value'] == '120.00')
    fail(f"UPDATE {T} SET value=121.505 WHERE id='{c2}';", 'violates check constraint')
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
    fail(f"UPDATE {T} SET status='settled' WHERE id='{c2}';", 'ASAAS_CHARGE_INVALID_TRANSITION')
    # Cancelled then restored at the provider.
    r3 = reserve(order(3)); c3 = r3['chargeId']
    base.sql(start(c3))
    base.sql(f"UPDATE {T} SET reservation_state='linked', asaas_payment_id='pay_fixture0003', status='pending' WHERE id='{c3}';")
    base.sql(f"UPDATE {T} SET status='cancelled', cancelled_at=now() WHERE id='{c3}';")
    check(reserve(order(3))['state'] == 'replacement_not_available')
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
                   "provider='other'", "value=1.00", "due_date=current_date+30", "created_at=now()-interval '1 day'",
                   "id=gen_random_uuid()"):
        fail(f"UPDATE {T} SET {change} WHERE id='{c1}';", 'ASAAS_CHARGE_IDENTITY_IMMUTABLE')
    fail(f"UPDATE {T} SET external_reference='sd_charge_'||gen_random_uuid() WHERE id='{c1}';", 'immutable')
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
    check(reserve(order(13))['state'] == 'reserved')
    base.sql(raw_insert(13, env='production', account=PROD_ACCOUNT, payer=PAYER_PROD))
    check(val(f"SELECT count(*) FROM {T} WHERE order_id='{order(13)}';") == '2')
    fail(raw_insert(13, env='production', account=PROD_ACCOUNT, payer=PAYER_PROD), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')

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
    fail(raw_insert(14, extra_cols=',external_reference', extra_vals=",'not-opaque'"), 'violates check constraint')
    check(val(f"SELECT count(*) FROM {T} WHERE order_id='{order(14)}';") == '0')

    # 16. Nothing commercial was touched; no operational authorization exists for charges.
    check(val("SELECT count(*) FROM public.orders WHERE status<>'pending' OR payment_status<>'pending';") == '0')
    check(val("SELECT count(*) FROM public.orders;") == '17')
    check(val("SELECT count(*) FROM pg_proc WHERE proname ~ '(authorize|claim|complete)_asaas_charge';") == '0')
    check(val("SELECT count(*) FROM public.asaas_customer_send_authorizations;") == '0')

    # 16b. Existing payer reservation (Phases 5.1/5.2) keeps working over the hardened structure.
    payer_new = json.loads(val(f"SELECT public.reserve_asaas_customer('{MASTER}','{STORE}','sandbox','{ACCOUNT}','40000000006','Cliente Sintetico Novo',NULL);"))
    check(payer_new['state'] == 'reserved')
    again_payer = json.loads(val(f"SELECT public.reserve_asaas_customer('{MASTER}','{STORE}','sandbox','{ACCOUNT}','52998224725','Cliente Homologacao Asaas SD 01',NULL);"))
    check(again_payer['state'] == 'existing' and again_payer['customerId'] == PAYER)
    check(reserve(order(17), payer=payer_new['customerId'])['state'] == 'payer_not_linked')

    # 17. Re-running the hardening over existing financial rows is refused instead of deleting anything.
    p = subprocess.run(['psql', base.DSN, '-X', '-v', 'ON_ERROR_STOP=1', '-f', str(PROPOSAL)], env=base.ENV, capture_output=True, text=True)
    check(p.returncode != 0 and 'ASAAS_PHASE61_REQUIRES_EMPTY_STORE_CHARGES' in p.stderr)

    print(f'ALL ASAAS PHASE 6.1 CHARGE RESERVATION DB CHECKS PASSED ({CHECKS} checks; 8 concurrent reservations; localhost only)')


if __name__ == '__main__':
    try:
        main()
    finally:
        base.as_nobody('pg_ctl', '-D', str(base.DATA), '-m', 'fast', 'stop')
