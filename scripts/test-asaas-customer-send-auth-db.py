"""Phase 5.2 send authorization & claim regression: disposable localhost PostgreSQL only.
Synthetic actors/accounts; no hosted database, credentials or external calls.
"""
import concurrent.futures
import hashlib
import importlib.util
import json
import subprocess
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('asaas_base', ROOT / 'scripts/test-asaas-phase1-db.py')
base = importlib.util.module_from_spec(SPEC)
assert SPEC.loader
SPEC.loader.exec_module(base)
base.DATA = Path('/tmp/asaas-customer-send-auth-db')
base.PORT = '55454'
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/asaas_send_auth_test?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
STORE = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'
OTHER = '22222222-2222-4222-8222-222222222222'
MASTER = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
ACCOUNT = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
OTHER_ACCOUNT = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
HASH_OK = hashlib.sha256(b'canonical-payload-ok').hexdigest()
HASH_OTHER = hashlib.sha256(b'canonical-payload-tampered').hexdigest()
CHECKS = 0


def check(cond):
    global CHECKS
    assert cond
    CHECKS += 1


def q(v):
    return 'NULL' if v is None else "'" + str(v).replace("'", "''") + "'"


def fail(sql, err):
    base.sql(sql, fail=True, expect_err=err)
    check(True)


def reserve(doc='52998224725'):
    return json.loads(base.sql(f"SELECT public.reserve_asaas_customer('{MASTER}','{STORE}','sandbox','{ACCOUNT}',{q(doc)},'Cliente Homologacao Asaas SD 01',NULL);"))


def authorize(c, doc='52998224725', payload_hash=HASH_OK, ttl="interval '15 minutes'", admin=MASTER, actor=MASTER):
    return json.loads(base.sql(
        f"SET LOCAL request.jwt.claim.sub = '{admin}'; "
        f"SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}',"
        f"{q(c['customerId'])},'{actor}',{q(doc)},{q(c['externalReference'])},{q(c['attemptToken'])},{q(payload_hash)},now()+{ttl});"
    ))


def claim(c, auth_id, doc='52998224725', payload_hash=HASH_OK, actor=MASTER, token=None, ref=None, env='sandbox', store=STORE, account=ACCOUNT):
    return json.loads(base.sql(
        f"SELECT public.claim_asaas_customer_send('{actor}','{store}','{env}','{account}',"
        f"{q(c['customerId'])},{q(auth_id)},{q(token or c['attemptToken'])},{q(doc)},{q(ref or c['externalReference'])},{q(payload_hash)});"
    ))


def complete(c, provider='cus_fixture1', count=1, doc='52998224725', token=None, ref=None):
    return json.loads(base.sql(
        f"SELECT public.complete_asaas_customer_reservation('{MASTER}','{STORE}','sandbox','{ACCOUNT}',"
        f"{q(c['customerId'])},{q(token or c['attemptToken'])},{q(ref or c['externalReference'])},{q(doc)},{q(provider)},{q(count)});"
    ))


def recover(c, doc, token=None, ref=None, admin=MASTER, actor=MASTER):
    return json.loads(base.sql(
        f"SET LOCAL request.jwt.claim.sub = '{admin}'; "
        f"SELECT public.admin_recover_asaas_customer_reservation('{STORE}','sandbox','{ACCOUNT}',"
        f"{q(c['customerId'])},'{actor}',{q(doc)},{q(ref or c['externalReference'])},{q(token or c['attemptToken'])});"
    ))


def setup():
    base.start_cluster()
    subprocess.run(['dropdb', '--if-exists', '--maintenance-db=' + base.ADMIN, 'asaas_send_auth_test'], env=base.ENV, check=True, capture_output=True)
    subprocess.run(['createdb', '--maintenance-db=' + base.ADMIN, 'asaas_send_auth_test'], env=base.ENV, check=True, capture_output=True)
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
    CREATE TABLE public.orders(id uuid PRIMARY KEY, store_owner_id uuid);
    CREATE TABLE public.user_roles(user_id uuid, role text);
    CREATE FUNCTION public.has_role(p_user uuid, p_role text) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=p_user AND role=p_role) $$;
    """)
    base.sql_file(ROOT / 'drizzle/migrations/0092_asaas_baas_phase1_foundation.sql')
    base.sql_file(ROOT / 'drizzle/migrations/0096_asaas_phase51_customer_reservation.sql')
    base.sql_file(ROOT / 'docs/asaas-phase52-send-authorization-review.sql')
    base.sql(f"""
    INSERT INTO public.profiles(id) VALUES('{STORE}'),('{OTHER}'),('{MASTER}');
    INSERT INTO public.user_roles VALUES('{MASTER}','admin');
    INSERT INTO public.store_asaas_accounts(id,store_id,environment,asaas_account_id,wallet_id,encrypted_api_key,status,
      commercial_status,bank_account_status,document_status,general_approval_status)
    VALUES('{ACCOUNT}','{STORE}','sandbox','111ce0e7-8dd0-4348-97bd-4b25add64fb0','wallet_fixture','synthetic-encrypted-fixture','active','APPROVED','APPROVED','APPROVED','APPROVED'),
      ('{OTHER_ACCOUNT}','{OTHER}','sandbox','account_other_fixture','wallet_other_fixture','synthetic-encrypted-fixture','active','APPROVED','APPROVED','APPROVED','APPROVED');
    """)


def main():
    setup()
    # 1. Permissions: anon/authenticated cannot access table or claim_asaas_customer_send.
    for role in ('anon', 'authenticated'):
        fail(f'SET ROLE {role}; SELECT * FROM public.asaas_customer_send_authorizations;', 'permission denied')
        check(base.sql(f"SELECT bool_and(NOT has_function_privilege('{role}',oid,'EXECUTE')) FROM pg_proc WHERE proname='claim_asaas_customer_send';") == 't')
    check(base.sql("SELECT bool_and(NOT has_function_privilege('anon',oid,'EXECUTE')) FROM pg_proc WHERE proname='admin_authorize_asaas_customer_send';") == 't')
    check(base.sql("SELECT count(*) FROM public.asaas_customer_send_authorizations;") == '0')

    # 2. Reserve payer; cannot complete without send_started_at.
    c = reserve('52998224725')
    check(c['state'] == 'reserved')
    check(complete(c, provider='cus_premature')['state'] == 'send_not_claimed')
    check(base.sql(f"SELECT reservation_state FROM public.store_asaas_customers WHERE id='{c['customerId']}';") == 'reserved')

    # 3. Missing authorization cannot claim; non-admin cannot authorize; invalid TTL/hash rejected.
    check(claim(c, OTHER)['state'] == 'send_not_authorized')
    fail(f"SET LOCAL request.jwt.claim.sub = '{OTHER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}','{c['customerId']}','{MASTER}','52998224725','{c['externalReference']}','{c['attemptToken']}','{HASH_OK}',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_FORBIDDEN')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}','{c['customerId']}','{OTHER}','52998224725','{c['externalReference']}','{c['attemptToken']}','{HASH_OK}',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_FORBIDDEN')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}','{c['customerId']}','{MASTER}','52998224725','{c['externalReference']}','{c['attemptToken']}','{HASH_OK}',now()+interval '2 hours');", 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}','{c['customerId']}','{MASTER}','52998224725','{c['externalReference']}','{c['attemptToken']}','badhash',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','production','{ACCOUNT}','{c['customerId']}','{MASTER}','52998224725','{c['externalReference']}','{c['attemptToken']}','{HASH_OK}',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{OTHER}','sandbox','{OTHER_ACCOUNT}','{c['customerId']}','{MASTER}','52998224725','{c['externalReference']}','{c['attemptToken']}','{HASH_OK}',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_SCOPE_BLOCKED')

    # 4. Grant authorization; duplicate active authorization rejected; payload hash immutable.
    auth = authorize(c)
    auth_id = auth['authorizationId']
    check(bool(auth_id))
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}','{c['customerId']}','{MASTER}','52998224725','{c['externalReference']}','{c['attemptToken']}','{HASH_OK}',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_AUTHORIZATION_EXISTS')
    fail(f"UPDATE public.asaas_customer_send_authorizations SET payload_hash='{HASH_OTHER}' WHERE id='{auth_id}';", 'ASAAS_CUSTOMER_AUTH_IMMUTABLE')

    # 5. Divergent payload hash, stale attempt token, wrong ref/doc/env/store all blocked without consuming auth.
    check(claim(c, auth_id, payload_hash=HASH_OTHER)['state'] == 'send_not_authorized')
    check(claim(c, auth_id, token=OTHER)['state'] == 'stale_attempt')
    check(claim(c, auth_id, ref='sd_customer_' + OTHER)['state'] == 'identity_conflict')
    fail(f"SELECT public.claim_asaas_customer_send('{MASTER}','{STORE}','production','{ACCOUNT}','{c['customerId']}','{auth_id}','{c['attemptToken']}','52998224725','{c['externalReference']}','{HASH_OK}');", 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    fail(f"SELECT public.claim_asaas_customer_send('{MASTER}','{OTHER}','sandbox','{OTHER_ACCOUNT}','{c['customerId']}','{auth_id}','{c['attemptToken']}','52998224725','{c['externalReference']}','{HASH_OK}');", 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    check(base.sql(f"SELECT consumed_at IS NULL AND enabled FROM public.asaas_customer_send_authorizations WHERE id='{auth_id}';") == 't')

    # 6. 8 concurrent claims -> exactly 1 claimed, 7 reconciliation_required; auth consumed atomically.
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda _: claim(c, auth_id), range(8)))
    check(sum(r['state'] == 'claimed' for r in results) == 1)
    check(sum(r['state'] == 'reconciliation_required' for r in results) == 7)
    check(base.sql(f"SELECT reservation_state='sending' AND send_started_at IS NOT NULL FROM public.store_asaas_customers WHERE id='{c['customerId']}';") == 't')
    check(base.sql(f"SELECT consumed_at IS NOT NULL AND NOT enabled FROM public.asaas_customer_send_authorizations WHERE id='{auth_id}';") == 't')
    fail(f"UPDATE public.asaas_customer_send_authorizations SET enabled=true WHERE id='{auth_id}';", 'ASAAS_CUSTOMER_AUTH_IMMUTABLE')

    # 7. Expired sending lease or unknown result NEVER allows another authorization or another claim.
    base.sql(f"UPDATE public.store_asaas_customers SET lease_expires_at=now()-interval '1 hour' WHERE id='{c['customerId']}';")
    check(claim(c, auth_id)['state'] == 'reconciliation_required')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}','{c['customerId']}','{MASTER}','52998224725','{c['externalReference']}','{c['attemptToken']}','{HASH_OK}',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION')
    check(base.sql(f"SELECT public.record_asaas_customer_unknown('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{c['customerId']}','{c['attemptToken']}');") == 't')
    check(claim(c, auth_id)['state'] == 'reconciliation_required')

    # 8. Complete from unknown/sending transitions to linked; subsequent claim/reserve returns existing.
    check(complete(c, provider='cus_sandbox001')['state'] == 'linked')
    check(claim(c, auth_id)['state'] == 'existing')
    check(reserve('52998224725')['state'] == 'existing')
    check(reserve('52998224725')['asaasCustomerId'] == 'cus_sandbox001')

    # 9. Expired authorization rejected; fresh authorization can replace an expired unused one.
    c2 = reserve('11144477735')
    auth2 = authorize(c2, doc='11144477735', ttl="interval '2 seconds'")
    # Simulate expiry via direct test-only clock shift (disable trigger only in local test fixture).
    base.sql(f"ALTER TABLE public.asaas_customer_send_authorizations DISABLE TRIGGER trg_asaas_customer_send_auth_immutable; UPDATE public.asaas_customer_send_authorizations SET expires_at=now()-interval '1 minute' WHERE id='{auth2['authorizationId']}'; ALTER TABLE public.asaas_customer_send_authorizations ENABLE TRIGGER trg_asaas_customer_send_auth_immutable;")
    check(claim(c2, auth2['authorizationId'], doc='11144477735')['state'] == 'send_not_authorized')
    check(base.sql(f"SELECT reservation_state FROM public.store_asaas_customers WHERE id='{c2['customerId']}';") == 'reserved')
    auth2_fresh = authorize(c2, doc='11144477735')
    check(auth2_fresh['authorizationId'] != auth2['authorizationId'])
    check(claim(c2, auth2_fresh['authorizationId'], doc='11144477735')['state'] == 'claimed')
    check(complete(c2, doc='11144477735', provider='cus_sandbox002')['state'] == 'linked')

    # 10. Pre-send conflict still marks reserved row blocked without linking.
    c3 = reserve('39053344705')
    check(complete(c3, doc='39053344705', count=2, provider='cus_dup')['state'] == 'reconciliation_required')
    check(base.sql(f"SELECT reservation_state='blocked' AND last_error_code='MULTIPLE_MATCHES' FROM public.store_asaas_customers WHERE id='{c3['customerId']}';") == 't')
    check(complete(c3, doc='39053344705', count=1, provider='cus_dup')['state'] == 'administrative_review_required')
    check(base.sql("SELECT count(*) FROM public.store_charges;") == '0')

    # 11. Expired pre-send reservation: no automatic renewal; explicit recovery preserves identity,
    # rotates fencing, invalidates old authorization and never recovers a sent/unknown attempt.
    c4 = reserve('40000000001')
    check(base.sql(f"SELECT lease_expires_at > clock_timestamp()+interval '14 minutes' FROM public.store_asaas_customers WHERE id='{c4['customerId']}';") == 't')
    auth4 = authorize(c4, doc='40000000001')
    check(base.sql(f"SELECT c.lease_expires_at=a.expires_at FROM public.store_asaas_customers c JOIN public.asaas_customer_send_authorizations a ON a.store_asaas_customer_id=c.id WHERE c.id='{c4['customerId']}' AND a.id='{auth4['authorizationId']}';") == 't')
    base.sql(f"UPDATE public.store_asaas_customers SET lease_expires_at=clock_timestamp()-interval '1 second' WHERE id='{c4['customerId']}';")
    check(claim(c4, auth4['authorizationId'], doc='40000000001')['state'] == 'recovery_required')
    check(base.sql(f"SELECT consumed_at IS NULL AND enabled FROM public.asaas_customer_send_authorizations WHERE id='{auth4['authorizationId']}';") == 't')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_authorize_asaas_customer_send('{STORE}','sandbox','{ACCOUNT}','{c4['customerId']}','{MASTER}','40000000001','{c4['externalReference']}','{c4['attemptToken']}','{HASH_OK}',now()+interval '10 minutes');", 'ASAAS_CUSTOMER_INVALID_AUTHORIZATION')
    original_ref4 = c4['externalReference']
    original_token4 = c4['attemptToken']
    c4 = recover(c4, doc='40000000001')
    check(c4['state'] == 'recovered' and c4['externalReference'] == original_ref4 and c4['attemptToken'] != original_token4)
    check(base.sql(f"SELECT NOT enabled AND consumed_at IS NULL FROM public.asaas_customer_send_authorizations WHERE id='{auth4['authorizationId']}';") == 't')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_recover_asaas_customer_reservation('{STORE}','sandbox','{ACCOUNT}','{c4['customerId']}','{MASTER}','40000000001','{original_ref4}','{original_token4}');", 'ASAAS_CUSTOMER_RECOVERY_BLOCKED')
    auth4_fresh = authorize(c4, doc='40000000001')
    check(claim(c4, auth4_fresh['authorizationId'], doc='40000000001')['state'] == 'claimed')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_recover_asaas_customer_reservation('{STORE}','sandbox','{ACCOUNT}','{c4['customerId']}','{MASTER}','40000000001','{c4['externalReference']}','{c4['attemptToken']}');", 'ASAAS_CUSTOMER_RECOVERY_BLOCKED')
    check(claim(c4, auth4_fresh['authorizationId'], doc='40000000001')['state'] == 'reconciliation_required')
    check(base.sql(f"SELECT public.record_asaas_customer_unknown('{MASTER}','{STORE}','sandbox','{ACCOUNT}','{c4['customerId']}','{c4['attemptToken']}');") == 't')
    fail(f"SET LOCAL request.jwt.claim.sub = '{MASTER}'; SELECT public.admin_recover_asaas_customer_reservation('{STORE}','sandbox','{ACCOUNT}','{c4['customerId']}','{MASTER}','40000000001','{c4['externalReference']}','{c4['attemptToken']}');", 'ASAAS_CUSTOMER_RECOVERY_BLOCKED')

    # 12. Authorization expires while claim waits for its row lock: post-lock clock blocks sending.
    c5 = reserve('40000000002')
    auth5 = authorize(c5, doc='40000000002', ttl="interval '2 seconds'")
    def hold_authorization_lock():
        base.sql(f"BEGIN; SELECT 1 FROM public.asaas_customer_send_authorizations WHERE id='{auth5['authorizationId']}' FOR UPDATE; SELECT pg_sleep(3); COMMIT;")
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        holder = pool.submit(hold_authorization_lock)
        time.sleep(0.3)
        locked_result = claim(c5, auth5['authorizationId'], doc='40000000002')
        holder.result()
    check(locked_result['state'] == 'send_not_authorized')
    check(base.sql(f"SELECT reservation_state='reserved' AND send_started_at IS NULL FROM public.store_asaas_customers WHERE id='{c5['customerId']}';") == 't')
    check(base.sql(f"SELECT consumed_at IS NULL AND enabled FROM public.asaas_customer_send_authorizations WHERE id='{auth5['authorizationId']}';") == 't')

    # 13. Empty and incomplete reconciliation remain unknown/read-only, then exact original evidence links.
    c6 = reserve('40000000003')
    auth6 = authorize(c6, doc='40000000003')
    check(claim(c6, auth6['authorizationId'], doc='40000000003')['state'] == 'claimed')
    check(complete(c6, doc='40000000003', count=0)['state'] == 'reconciliation_required')
    check(base.sql(f"SELECT reservation_state='unknown' AND last_error_code='RESULT_UNKNOWN' AND asaas_customer_id IS NULL FROM public.store_asaas_customers WHERE id='{c6['customerId']}';") == 't')
    check(complete(c6, doc='40000000003', count=None)['state'] == 'reconciliation_required')
    check(claim(c6, auth6['authorizationId'], doc='40000000003')['state'] == 'reconciliation_required')
    check(complete(c6, doc='40000000003', provider='cus_recovered01', count=1)['state'] == 'linked')
    check(complete(c6, doc='40000000003', provider='cus_recovered01', count=1)['state'] == 'existing')

    # 14. Linked reuse requires exact attempt/document/reference, needs no fresh authorization,
    # and never exposes the provider ID on divergence.
    reused = claim(c6, None, doc='40000000003', payload_hash=None)
    check(reused['state'] == 'existing' and reused['asaasCustomerId'] == 'cus_recovered01')
    divergent_linked = claim(c6, None, doc='40000000099', payload_hash=None)
    check(divergent_linked['state'] == 'identity_conflict' and 'asaasCustomerId' not in divergent_linked)
    divergent_ref = claim(c6, None, doc='40000000003', payload_hash=None, ref='sd_customer_' + OTHER)
    check(divergent_ref['state'] == 'identity_conflict' and 'asaasCustomerId' not in divergent_ref)

    # 15. Multiple matches and cadastral divergence after sending are definitive administrative blocks.
    c7 = reserve('40000000004')
    auth7 = authorize(c7, doc='40000000004')
    check(claim(c7, auth7['authorizationId'], doc='40000000004')['state'] == 'claimed')
    check(complete(c7, doc='40000000004', count=2, provider='cus_multiple')['state'] == 'reconciliation_required')
    check(base.sql(f"SELECT reservation_state='blocked' AND last_error_code='MULTIPLE_MATCHES' FROM public.store_asaas_customers WHERE id='{c7['customerId']}';") == 't')
    c8 = reserve('40000000005')
    auth8 = authorize(c8, doc='40000000005')
    check(claim(c8, auth8['authorizationId'], doc='40000000005')['state'] == 'claimed')
    check(complete(c8, doc='40000000099', count=1, provider='cus_wrong_identity')['state'] == 'reconciliation_required')
    check(base.sql(f"SELECT reservation_state='blocked' AND last_error_code='IDENTITY_CONFLICT' AND asaas_customer_id IS NULL FROM public.store_asaas_customers WHERE id='{c8['customerId']}';") == 't')

    # 16. Deterministic server payload bytes: changing one field changes SHA-256 and cannot claim.
    canonical_payload = json.dumps({'cpfCnpj': '40000000006', 'externalReference': 'sd_customer_fixed', 'name': 'Cliente Homologacao Asaas SD 01', 'notificationDisabled': True}, sort_keys=True, separators=(',', ':')).encode()
    altered_payload = json.dumps({'cpfCnpj': '40000000006', 'externalReference': 'sd_customer_fixed', 'name': 'Cliente Homologacao Asaas SD 02', 'notificationDisabled': True}, sort_keys=True, separators=(',', ':')).encode()
    payload_hash = hashlib.sha256(canonical_payload).hexdigest()
    altered_hash = hashlib.sha256(altered_payload).hexdigest()
    check(payload_hash != altered_hash)
    c9 = reserve('40000000006')
    auth9 = authorize(c9, doc='40000000006', payload_hash=payload_hash)
    check(claim(c9, auth9['authorizationId'], doc='40000000006', payload_hash=altered_hash)['state'] == 'send_not_authorized')
    check(base.sql(f"SELECT consumed_at IS NULL AND enabled FROM public.asaas_customer_send_authorizations WHERE id='{auth9['authorizationId']}';") == 't')
    check(claim(c9, auth9['authorizationId'], doc='40000000006', payload_hash=payload_hash)['state'] == 'claimed')

    check(base.sql("SELECT count(*) FROM public.store_charges;") == '0')
    print(f'ALL ASAAS PHASE 5.2 SEND AUTH DB CHECKS PASSED ({CHECKS} checks; 8 concurrent claims; post-lock expiry; localhost only)')
    subprocess.run(['deno', 'run', '--allow-run=psql', '--allow-env=PATH',
        str(ROOT / 'scripts/asaasCustomerSendLocalIntegration.ts'), base.DSN], env=base.ENV, check=True)


if __name__ == '__main__':
    try:
        main()
    finally:
        base.as_nobody('pg_ctl', '-D', str(base.DATA), '-m', 'fast', 'stop')