"""Asaas Phase 6.3 (first boleto issue): proposed migration 0101 over the replica with 0092-0100 applied.
Disposable localhost PostgreSQL only, replica of the hosted roles, synthetic data, simulated provider evidence.
No hosted database, credential, Asaas call or real record. Nothing here applies the proposal anywhere else.
Focused on: issue authorization and claim, duplicates, recovery, linking, bank-slip data, financial webhooks.
"""
import hashlib, importlib.util, json, sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase63-migration-0101-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phase63-migration-0101-rollback.sql'
PRE = ROOT / 'docs/asaas-phase63-0101-pre-conference.sql'
POST = ROOT / 'docs/asaas-phase63-0101-post-conference.sql'
SPEC = importlib.util.spec_from_file_location('financial', ROOT / 'scripts/test-asaas-financial-webhook-db.py')
f = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(f)
h, base = f.h, f.base
base.DATA = Path('/tmp/asaas-phase63-db'); base.PORT = '55490'
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/{h.m.DB}?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
PG, record, su, run, svc, adm, js = h.PG, h.record, h.su, h.run, h.svc, h.adm, h.js
STORE, MASTER, STORE2 = h.STORE, h.MASTER, h.STORE2
ACC = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01'
PACC = h.ASAAS_ACC                                  # the homologation subaccount id the scope lock requires
PAYER = 'dc04f1b8-e19b-4695-95da-5336f4fb8650'      # the homologation payer id the association accepts
CUS = 'cus_synthetic01'
OTHER_ADMIN = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa02'
NOBODY = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa03'     # signed-in user without the admin role
HASH = hashlib.sha256(b'synthetic-serialized-body').hexdigest()
SCOPE = f"'{STORE}','sandbox','{ACC}'"
T, A, G, E = 'public.store_charges', 'public.asaas_order_payer_associations', 'public.asaas_charge_send_authorizations', f.T
X = 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED'
SEQ = [0]


def ch(cid, cols='reservation_state, status'): return su(f"SELECT concat_ws('|', {cols}) FROM {T} WHERE id = '{cid}';")
def call(q): return js(svc(q))
def prepare(total='10.00', actor=MASTER, store=STORE, payer=PAYER):
    return svc(f"SELECT public.prepare_asaas_homologation_order('{actor}','{store}','sandbox','{ACC}','{payer}',{total});")
def reserve(order, due='current_date + 5'):
    return call(f"SELECT public.reserve_asaas_charge('{MASTER}',{SCOPE},'{PAYER}','{order}',{due});")
def row(cid): return json.loads(su(f"SELECT jsonb_build_object('ref', external_reference, 'token', attempt_token, 'order', order_id) FROM {T} WHERE id = '{cid}';"))
def authorize(cid, minutes=5, uid=MASTER, actor=MASTER, token=None, ref=None, digest=HASH):
    r = row(cid)
    return adm(f"SELECT public.admin_authorize_asaas_charge_send({SCOPE},'{cid}','{actor}','{ref or r['ref']}','{token or r['token']}','{digest}', clock_timestamp() + interval '{minutes} minutes');", uid)
def claim_sql(cid, auth, actor=MASTER, digest=HASH, token=None):
    r = row(cid)
    return f"SELECT public.claim_asaas_charge_send('{actor}',{SCOPE},'{cid}',{'NULL' if auth is None else chr(39) + auth + chr(39)},'{token or r['token']}','{r['ref']}','{digest}');"
def claim(cid, auth, **k): return call(claim_sql(cid, auth, **k))
def unknown(cid): return call(f"SELECT public.record_asaas_charge_unknown('{MASTER}',{SCOPE},'{cid}','{row(cid)['token']}');")
def rejected(cid, http=400): return call(f"SELECT public.record_asaas_charge_rejected('{MASTER}',{SCOPE},'{cid}','{row(cid)['token']}',{http});")
def complete(cid, count, payment):
    r = row(cid)
    return call(f"SELECT public.complete_asaas_charge_send('{MASTER}',{SCOPE},'{cid}','{r['token']}','{r['ref']}',{'NULL' if count is None else count},"
                f"{'NULL' if payment is None else '$j$' + json.dumps(payment) + '$j$::jsonb'});")
def slip(cid, pay_id, field='NULL', bar='NULL', inv='NULL', bank='NULL'):
    q = lambda v: v if v == 'NULL' else f"'{v}'"
    return call(f"SELECT public.record_asaas_charge_bank_slip('{MASTER}',{SCOPE},'{cid}','{pay_id}',{q(field)},{q(bar)},{q(inv)},{q(bank)});")
def recover_res(cid, token=None): return call(f"SELECT public.recover_asaas_charge_reservation('{MASTER}',{SCOPE},'{cid}','{token or row(cid)['token']}');")
def expire(cid): f.fixture(f"UPDATE {T} SET lease_expires_at = now() - interval '1 minute' WHERE id = '{cid}';")


def payment(cid, **over):
    """The provider payment as the backend normalizes it (money as two-decimal text)."""
    SEQ[0] += 1
    due = su(f"SELECT original_due_date FROM {T} WHERE id = '{cid}';")
    p = {'id': f'pay_issue{SEQ[0]:06d}', 'customer': CUS, 'externalReference': row(cid)['ref'], 'billingType': 'BOLETO', 'status': 'PENDING',
         'value': '10.00', 'originalValue': None, 'dueDate': due, 'deleted': False,
         'invoiceUrl': f'https://sandbox.asaas.com/i/synthetic{SEQ[0]}', 'bankSlipUrl': f'https://sandbox.asaas.com/b/pdf/synthetic{SEQ[0]}'}
    p.update(over); return p


def event_payload(p):
    """The sanitized payment the Phase 6.2 handler stores (fields the 0100 verdicts read)."""
    return {'id': p['id'], 'customer': p['customer'], 'externalReference': p['externalReference'], 'billingType': p['billingType'],
            'status': p['status'], 'value': p['value'], 'netValue': None, 'originalValue': p.get('originalValue'), 'dueDate': p['dueDate'],
            'originalDueDate': p['dueDate'], 'invalidFields': [], 'deleted': p['deleted'], 'embeddedRefunds': None}


def new_reserved(total='10.00'):
    """Synthetic order + association + local reservation (0098)."""
    o = js(prepare(total)); assert o['state'] == 'prepared', o
    r = reserve(o['orderId']); assert r['state'] == 'reserved', r
    return r['chargeId'], o['orderId']


def new_claimed():
    cid, order = new_reserved()
    a = js(authorize(cid)); c = claim(cid, a['authorizationId']); assert c['state'] == 'claimed', c
    return cid, order


def refused(name, p, expect):
    record(p.returncode != 0 and expect in p.stderr, f'{name} -> refused ({expect})', p.stderr.strip().replace('\n', ' ')[-300:] or p.stdout[-200:])


def main():
    h.setup()
    p = h.apply(); assert p.returncode == 0, p.stderr
    p = h.runtext(PG, f.SQL.read_text()); assert p.returncode == 0, p.stderr     # migration 0100, exactly as applied
    # Replica of what the real orders table has and the proposal uses. The trigger stands for the real automatic
    # customer registration: an order carrying a buyer name gets a customer profile and stops being a visitor order.
    su("""ALTER TABLE public.orders ALTER COLUMN id SET DEFAULT gen_random_uuid(),
        ADD COLUMN customer_name text NOT NULL DEFAULT '', ADD COLUMN subtotal numeric, ADD COLUMN delivery_fee numeric DEFAULT 0,
        ADD COLUMN order_source text NOT NULL DEFAULT 'store', ADD COLUMN is_guest_order boolean NOT NULL DEFAULT false, ADD COLUMN notes text;
      CREATE FUNCTION public.replica_sync_customer() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
      DECLARE v uuid := gen_random_uuid();
      BEGIN
        IF nullif(btrim(NEW.customer_name), '') IS NULL THEN RETURN NEW; END IF;
        INSERT INTO public.customer_profiles VALUES (v);
        UPDATE public.orders SET customer_id = v WHERE id = NEW.id;
        RETURN NEW;
      END $$;
      CREATE TRIGGER on_order_created_add_store_customer AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION public.replica_sync_customer();""")
    owner = su("SELECT relowner::regrole FROM pg_class WHERE oid = 'public.store_charges'::regclass;")
    su(f"ALTER TABLE public.orders OWNER TO {owner}; ALTER FUNCTION public.replica_sync_customer() OWNER TO {owner};")
    su(f"INSERT INTO auth.users VALUES('{OTHER_ADMIN}'),('{NOBODY}');")
    f.own(f"INSERT INTO public.profiles(id) VALUES('{OTHER_ADMIN}'),('{NOBODY}'); INSERT INTO public.user_roles VALUES('{OTHER_ADMIN}','admin');")
    f.fixture(f"""INSERT INTO public.store_asaas_accounts(id, store_id, environment, status, asaas_account_id, wallet_id, encrypted_api_key, api_key_fingerprint, webhook_token_hash,
        commercial_status, bank_account_status, document_status, general_approval_status)
      VALUES('{ACC}','{STORE}','sandbox','active','{PACC}','wallet-one','enc-one','sha256:{'1'*64}','{f.H1}','APPROVED','APPROVED','APPROVED','APPROVED');
      INSERT INTO public.store_asaas_customers(id, store_id, environment, store_asaas_account_id, cpf_cnpj_normalized, asaas_customer_id, name, reservation_state, external_reference)
      VALUES('{PAYER}','{STORE}','sandbox','{ACC}','52998224725','{CUS}','Synthetic payer one','linked','sd_customer_{PAYER}');""")

    # ---------------- A. Application, conferences, fail-closed, reversal ----------------
    text = SQL.read_text()
    code = h.re.sub(r'--[^\n]*', '', text)
    rc, bad, n, err = h.conference(PRE)
    record(rc == 0 and n == 8 and not bad, 'A01 read-only pre-application conference: 8 of 8 true', (bad, n, err[-300:]))
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text, h.re.I), 'A02 no nominal reference to the platform-managed roles, comments included')
    outside = h.re.sub(r'\$\$.*?\$\$', '', code, flags=h.re.S)
    record(not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT)|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER', code, h.re.I | h.re.M)
           and not h.re.search(r'\b(INSERT\s+INTO|UPDATE\s+public|DELETE\s+FROM|TRUNCATE\s+(TABLE\s+)?public|DROP\s+|CREATE\s+OR\s+REPLACE|ALTER\s+FUNCTION|ALTER\s+TABLE\s+public\.(?!asaas_charge_send_authorizations))', outside, h.re.I),
           'A03 no transaction control, role or owner change, drop, replace, data statement or change to an existing table')
    record(not h.re.search(r'UPDATE\s+public\.orders|DELETE\s+FROM\s+public\.orders|payment_status\s*=[^=]|UPDATE\s+public\.(pix_payments|boleto_payments|checkout_payment_attempts|products|product_variants)', code, h.re.I),
           'A04 no function updates or deletes orders, payment_status, gateways or stock; the only write on orders is the insert of the synthetic order')
    names = sorted(json.loads(su(h.FNS)).keys())
    old_q = f.OLD % ','.join("'" + x + "'" for x in names)
    old_before, struct_before = su(old_q), su(f.STRUCT)

    def variant(name, expect, new_text):
        assert new_text != text, name
        p = h.runtext(PG, new_text)
        record(p.returncode != 0 and expect in p.stderr and su(f.STRUCT) == struct_before, f'{name}: proposal refused ({expect}), full rollback',
               p.stderr.strip().replace('\n', ' ')[-300:] or 'applied')
    variant('A05 service_role would keep a direct write on the authorizations', 'ASAAS_0101_UNEXPECTED_TABLE_PRIVILEGE',
            text.replace('GRANT SELECT ON public.asaas_charge_send_authorizations TO service_role;', 'GRANT SELECT, INSERT ON public.asaas_charge_send_authorizations TO service_role;'))
    variant('A06 a signed-in user would execute the send claim', 'ASAAS_0101_UNEXPECTED_FUNCTION_PRIVILEGE',
            text.replace('REVOKE ALL ON FUNCTION public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text) FROM PUBLIC, anon, authenticated;',
                         'REVOKE ALL ON FUNCTION public.claim_asaas_charge_send(uuid,uuid,text,uuid,uuid,uuid,uuid,text,text) FROM PUBLIC, anon;'))
    variant('A07 the send claim would skip the executor assertion', 'ASAAS_0101_FUNCTION_NOT_SAFE',
            text.replace("BEGIN\n  PERFORM public._assert_asaas_financial_executor();\n  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);\n  IF p_charge_id IS NULL OR p_attempt_token IS NULL OR p_external_reference IS NULL THEN",
                         "BEGIN\n  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);\n  IF p_charge_id IS NULL OR p_attempt_token IS NULL OR p_external_reference IS NULL THEN"))
    variant('A08 the write guard of the authorizations would be missing', 'ASAAS_0101_PROTECTION_TRIGGER_NOT_AS_EXPECTED',
            text.replace("CREATE TRIGGER a00_asaas_charge_auth_writer_row\n  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_charge_send_authorizations\n  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_core_writer();", ''))
    variant('A09 row security would be off', 'ASAAS_0101_RLS_NOT_AS_EXPECTED', text.replace('ALTER TABLE public.asaas_charge_send_authorizations ENABLE ROW LEVEL SECURITY;', ''))
    p = h.runtext(PG, text)
    record(p.returncode == 0, 'A10 the proposal applies in one transaction with every structural check passing', p.stderr[-400:])
    rc, bad, n, err = h.conference(POST)
    record(rc == 0 and n == 12 and not bad, 'A11 read-only post-application conference: 12 of 12 true', (bad, n, err[-300:]))
    record(su(old_q) == old_before, 'A12 every function of migrations 0092 to 0100 is byte-identical after the application (body, privileges, owner)')
    p = h.runtext(PG, ROLLBACK.read_text())
    record(p.returncode == 0 and su(f.STRUCT) == struct_before, 'A13 the reversal reference restores the exact previous structure', p.stderr[-300:])
    p = h.runtext(PG, text); assert p.returncode == 0, p.stderr
    p = h.runtext(PG, text)
    record(p.returncode != 0 and 'ASAAS_0101_PRESTATE_OBJECT_EXISTS' in p.stderr, 'A14 a second application is refused', p.stderr[-200:])

    # ---------------- B. Synthetic order and association ----------------
    refused('B01 a signed-in administrator calling the order preparation directly', adm(f"SELECT public.prepare_asaas_homologation_order('{MASTER}',{SCOPE},'{PAYER}',10.00);"), 'permission denied')
    refused('B02 the function owner acting outside the API path', run(h.SX, f"SELECT public.prepare_asaas_homologation_order('{MASTER}',{SCOPE},'{PAYER}',10.00);"), 'permission denied')
    refused('B03 an operator without the admin role', prepare(actor=NOBODY), 'ASAAS_CUSTOMER_FORBIDDEN')
    refused('B04 another store', prepare(store=STORE2), 'ASAAS_CUSTOMER_SCOPE_BLOCKED')
    record(all(js(prepare(t))['state'] == 'invalid_input' for t in ('4.99', '100.01', '10.005')) and su("SELECT count(*) FROM public.orders;") == '0',
           'B05 amounts below 5.00, above 100.00 or with more than two decimals create nothing')
    o = js(prepare('10.00'))
    order = o.get('orderId')
    record(o['state'] == 'prepared' and su(f"SELECT concat_ws('|', customer_id IS NULL, customer_name = '', total_amount, status, payment_status, coalesce(payment_method, 'none'), order_source, is_guest_order) FROM public.orders WHERE id = '{order}';") == 't|t|10.00|pending|pending|none|manual|f'
           and su(f"SELECT concat_ws('|', store_asaas_customer_id, authorized_by, environment) FROM {A} WHERE order_id = '{order}';") == f'{PAYER}|{MASTER}|sandbox'
           and su("SELECT count(*) FROM public.customer_profiles;") == '2',
           'B06 the synthetic order has no customer, no buyer data, no payment means; its association carries the operator; no customer record is created', o)
    record(js(prepare('10.00')) == {'state': 'pending_order_exists', 'orderId': order} and su("SELECT count(*) FROM public.orders;") == '1',
           'B07 one synthetic order at a time: a second preparation creates nothing')
    su(f"INSERT INTO public.orders(store_owner_id, customer_name, total_amount) VALUES('{STORE}','Named buyer',10.00);")
    record(su("SELECT (customer_id IS NOT NULL)::text FROM public.orders WHERE customer_name = 'Named buyer';") == 'true',
           'B08 (why the name is empty) an order carrying a buyer name is linked to a customer record by the existing registration and is no longer a visitor order')
    f.fixture("DELETE FROM public.customer_profiles WHERE id = (SELECT customer_id FROM public.orders WHERE customer_name = 'Named buyer'); DELETE FROM public.orders WHERE customer_name = 'Named buyer';")

    # ---------------- C. Authorization ----------------
    r = reserve(order); cid = r['chargeId']
    record(r['state'] == 'reserved' and ch(cid) == 'reserved|creating', 'C01 the unchanged 0098 reservation accepts the synthetic order', r)
    refused('C02 the backend credential authorizing without a Master session', svc(f"SELECT public.admin_authorize_asaas_charge_send({SCOPE},'{cid}','{MASTER}','{row(cid)['ref']}','{row(cid)['token']}','{HASH}', clock_timestamp() + interval '5 minutes');"), 'ASAAS_CHARGE_FORBIDDEN')
    refused('C03 a signed-in user without the admin role', authorize(cid, uid=NOBODY), 'ASAAS_CHARGE_FORBIDDEN')
    refused('C04 a window longer than the local reservation', authorize(cid, minutes=16), 'ASAAS_CHARGE_INVALID_AUTHORIZATION')
    refused('C05 another attempt token', authorize(cid, token='99999999-9999-4999-8999-999999999999'), 'ASAAS_CHARGE_INVALID_AUTHORIZATION')
    refused('C06 another external reference', authorize(cid, ref='sd_charge_99999999-9999-4999-8999-999999999999'), 'ASAAS_CHARGE_INVALID_AUTHORIZATION')
    refused('C07 a direct insert by the backend credential', svc(f"INSERT INTO {G}(store_id, environment, store_asaas_account_id, store_charge_id, authorized_by, actor_id, external_reference, attempt_token, payload_hash, value, due_date, enabled, expires_at) "
            f"VALUES('{STORE}','sandbox','{ACC}','{cid}','{MASTER}','{MASTER}','{row(cid)['ref']}','{row(cid)['token']}','{HASH}',10.00,current_date + 5,true, now() + interval '5 minutes');"), 'permission denied')
    refused('C07.1 a direct insert by a platform maintenance role (it holds INSERT by default)', run(h.SX2, f"INSERT INTO {G}(store_id, environment, store_asaas_account_id, store_charge_id, authorized_by, actor_id, external_reference, attempt_token, payload_hash, value, due_date, enabled, expires_at) "
            f"VALUES('{STORE}','sandbox','{ACC}','{cid}','{MASTER}','{MASTER}','{row(cid)['ref']}','{row(cid)['token']}','{HASH}',10.00,current_date + 5,true, now() + interval '5 minutes');"), 'ASAAS_DIRECT_WRITE_BLOCKED')
    a = js(authorize(cid)); auth = a['authorizationId']
    record(a['value'] == '10.00' and su(f"SELECT concat_ws('|', authorized_by, actor_id, value, enabled, consumed_at IS NULL, payload_hash = '{HASH}') FROM {G} WHERE id = '{auth}';") == f'{MASTER}|{MASTER}|10.00|t|t|t'
           and ch(cid) == 'reserved|creating', 'C08 the Master session authorizes exactly this charge, attempt, content, amount and due date; the charge is not touched', a)
    refused('C09 a second authorization while one is available', authorize(cid), 'ASAAS_CHARGE_AUTHORIZATION_EXISTS')
    refused('C10 the owner re-enabling or editing an authorization', run(PG, f"UPDATE {G} SET value = 99.00 WHERE id = '{auth}';"), 'ASAAS_CHARGE_AUTH_IMMUTABLE')
    refused('C11 deleting an authorization', run(PG, f"DELETE FROM {G} WHERE id = '{auth}';"), 'ASAAS_CHARGE_AUTH_HISTORY_IMMUTABLE')

    # ---------------- D. Send claim: authorization, exclusivity, duplicates ----------------
    refused('D01 a signed-in administrator calling the claim directly', adm(claim_sql(cid, auth)), 'permission denied')
    refused('D02 a platform maintenance role executing the claim', run(h.SX2, claim_sql(cid, auth)), X)
    keep = lambda: ch(cid) == 'reserved|creating' and su(f"SELECT (enabled AND consumed_at IS NULL)::text FROM {G} WHERE id = '{auth}';") == 'true'
    record(claim(cid, None)['state'] == 'send_not_authorized' and keep(), 'D03 no authorization: nothing is claimed')
    record(claim(cid, auth, digest='b' * 64)['state'] == 'send_not_authorized' and keep(), 'D04 another content (hash) than the authorized one: nothing is claimed, the authorization is not consumed')
    record(claim(cid, auth, actor=OTHER_ADMIN)['state'] == 'send_not_authorized' and keep(), 'D05 another administrator than the authorized operator: nothing is claimed')
    record(claim(cid, auth, token='99999999-9999-4999-8999-999999999999')['state'] == 'stale_attempt' and keep(), 'D06 a stale attempt token: nothing is claimed')
    su(f"INSERT INTO public.pix_payments(order_id, status) VALUES('{order}','pending');")
    record(claim(cid, auth)['state'] == 'payment_conflict' and keep(), 'D07 exclusivity at send time: a pending payment of another gateway on the order blocks the claim')
    su(f"DELETE FROM public.pix_payments WHERE order_id = '{order}';")
    su(f"INSERT INTO public.checkout_payment_attempts(order_id, state) VALUES('{order}','submitting');")
    record(claim(cid, auth)['state'] == 'payment_conflict' and keep(), 'D08 a checkout attempt in progress on the order blocks the claim')
    su(f"DELETE FROM public.checkout_payment_attempts WHERE order_id = '{order}';")
    su(f"UPDATE public.orders SET payment_status = 'approved' WHERE id = '{order}';")
    record(claim(cid, auth)['state'] == 'order_not_eligible' and keep(), 'D09 an order no longer awaiting payment blocks the claim')
    su(f"UPDATE public.orders SET payment_status = 'pending', total_amount = 12.00 WHERE id = '{order}';")
    record(claim(cid, auth)['state'] == 'terms_divergence' and keep(), 'D10 an order whose amount no longer equals the authorized amount blocks the claim')
    su(f"UPDATE public.orders SET total_amount = 10.00 WHERE id = '{order}';")
    order_before = su(f"SELECT o::text FROM public.orders o WHERE id = '{order}';")
    procs = [f.bg(h.url('authenticator'), 'SET ROLE service_role; ' + claim_sql(cid, auth)) for _ in range(4)]
    outs = [json.loads(p.communicate()[0].strip().splitlines()[-1])['state'] for p in procs]
    record(sorted(outs) == ['claimed', 'reconciliation_required', 'reconciliation_required', 'reconciliation_required']
           and ch(cid, 'reservation_state, status, send_started_at IS NOT NULL') == 'sending|creating|t'
           and su(f"SELECT concat_ws('|', enabled, consumed_at IS NOT NULL) FROM {G} WHERE id = '{auth}';") == 'f|t',
           'D11 four concurrent claims with the same authorization: exactly one is claimed; the authorization is consumed once', outs)
    record(claim(cid, auth)['state'] == 'reconciliation_required', 'D12 a consumed authorization and a started send never allow another claim')
    refused('D13 a new authorization for a charge whose send started', authorize(cid), 'ASAAS_CHARGE_INVALID_AUTHORIZATION')
    refused('D14 the owner moving a sent charge back to reserved', run(PG, f"UPDATE {T} SET reservation_state = 'reserved' WHERE id = '{cid}';"), 'ASAAS_CHARGE_INVALID_TRANSITION')
    record(recover_res(cid)['state'] == 'recovery_blocked', 'D15 the reservation renewal refuses a charge whose send started')
    refused('D16 a second charge for the same order (0098 unique key)', run(PG, f"INSERT INTO {T}(store_id, environment, store_asaas_account_id, store_asaas_customer_id, order_id, provider, billing_type, value, original_value, due_date, original_due_date, reservation_state, status, attempt_token, lease_expires_at, reserved_by) "
            f"VALUES('{STORE}','sandbox','{ACC}','{PAYER}','{order}','asaas','BOLETO',10,10,current_date+5,current_date+5,'reserved','creating',gen_random_uuid(),now()+interval '5 minutes','{MASTER}');"), 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE')
    record(reserve(order)['state'] == 'reconciliation_required', 'D17 reserving the same order again only reports that reconciliation is required')

    # ---------------- E. Inconclusive result and linking ----------------
    record(unknown(cid)['state'] == 'reconciliation_required' and ch(cid, 'reservation_state, last_error_code') == 'unknown|RESULT_UNKNOWN', 'E01 an inconclusive send is recorded as unknown')
    record(claim(cid, auth)['state'] == 'reconciliation_required' and ch(cid) == 'unknown|creating', 'E02 an unknown result never allows another send')
    record(complete(cid, None, None)['state'] == 'reconciliation_required' and ch(cid, 'reservation_state, last_error_code') == 'unknown|RESULT_UNKNOWN', 'E03 incomplete official evidence concludes nothing')
    record(complete(cid, 0, None)['state'] == 'reconciliation_required' and ch(cid, 'reservation_state, last_error_code') == 'unknown|NO_MATCH', 'E04 a complete official list without the payment keeps the charge unknown (no new send)')
    pay = payment(cid)
    half = dict(pay); del half['dueDate']
    record(complete(cid, 1, half)['state'] == 'reconciliation_required' and ch(cid) == 'unknown|creating', 'E05 a payment object without the due date is incomplete evidence: not linked, not blocked')

    # webhook events arriving before the link
    e1 = f.rec('PAYMENT_CREATED', event_payload(pay), account=PACC)
    out = f.proc(e1['eventRowId'])
    e2 = f.rec('PAYMENT_CONFIRMED', event_payload(dict(pay, status='CONFIRMED')), account=PACC)
    out2 = f.proc(e2['eventRowId'])
    record(e1['state'] == 'recorded' and f.ev(e1['eventRowId']) == 'received|CHARGE_NOT_LINKED' and f.ev(e2['eventRowId']) == 'received|CHARGE_NOT_LINKED'
           and su(f"SELECT (next_attempt_at IS NOT NULL)::text FROM {E} WHERE id = '{e1['eventRowId']}';") == 'true' and ch(cid) == 'unknown|creating',
           'E06 financial events arriving before the link are stored, stay pending with a scheduled attempt and never link or change the charge', (out, out2))
    rev = su(f"SELECT provider_state_revision FROM {T} WHERE id = '{cid}';")
    done = complete(cid, 1, pay)
    record(done == {'state': 'linked', 'chargeId': cid, 'paymentId': pay['id'], 'reconcile': False, 'pendingEvents': 2}
           and ch(cid, 'reservation_state, status, provider_status, asaas_payment_id, invoice_url, bank_slip_url, lease_expires_at IS NULL, original_value, value') ==
               f"linked|pending|PENDING|{pay['id']}|{pay['invoiceUrl']}|{pay['bankSlipUrl']}|t|10.00|10.00"
           and su(f"SELECT provider_state_revision FROM {T} WHERE id = '{cid}';") == str(int(rev) + 1)
           and su(f"SELECT count(*) FROM {E} WHERE payment_id = '{pay['id']}' AND next_attempt_at IS NOT NULL;") == '0',
           'E07 exactly one payment with the same reference, payer, boleto, amount and due date: linked as pending, links stored, earlier events immediately recoverable', done)
    after = f.recover(force=False)
    record(f.ev(e1['eventRowId'], 'processing_status') == 'processed' and f.ev(e2['eventRowId'], 'processing_status') == 'processed'
           and ch(cid, 'status, paid_value, confirmed_at IS NOT NULL') == 'confirmed|10.00|t',
           'E08 the unchanged Phase 6.2 recovery then processes them in provider order: created (no effect), confirmed (charge confirmed, paid amount recorded)', (after, f.ev(e1['eventRowId']), f.ev(e2['eventRowId'])))
    record(complete(cid, 1, pay)['state'] == 'existing' and complete(cid, 1, dict(pay, id='pay_otherpayment1'))['state'] == 'identity_conflict'
           and ch(cid, 'reservation_state, asaas_payment_id') == f"linked|{pay['id']}", 'E09 repeating the conclusion is idempotent; another payment id never replaces the linked one')
    record(su(f"SELECT o::text FROM public.orders o WHERE id = '{order}';") == order_before,
           'E10 the order row is byte-identical after reservation, claim, link and confirmation: payment_status and status are never written')

    # conflicting evidence
    c2, _ = new_claimed()
    record(complete(c2, 1, payment(c2, value='11.00'))['state'] == 'administrative_review_required' and ch(c2, 'reservation_state, status, last_error_code, asaas_payment_id IS NULL') == 'blocked|creating|IDENTITY_CONFLICT|t',
           'E11 a payment carrying our reference with another amount is never linked: blocked for administrative review')
    record(complete(c2, 1, payment(c2))['state'] == 'administrative_review_required' and claim(c2, None)['state'] == 'reconciliation_required', 'E12 a blocked charge is never linked or sent afterwards')
    c3, _ = new_claimed()
    record(complete(c3, 1, payment(c3, customer='cus_someoneelse'))['state'] == 'administrative_review_required' and ch(c3, 'reservation_state, last_error_code') == 'blocked|IDENTITY_CONFLICT',
           'E13 a payment of another payer is never linked')
    c4, _ = new_claimed()
    record(complete(c4, 2, None)['state'] == 'administrative_review_required' and ch(c4, 'reservation_state, last_error_code') == 'blocked|MULTIPLE_MATCHES',
           'E14 more than one provider payment with our reference: blocked, none linked')
    c5, _ = new_claimed()
    record(complete(c5, 1, payment(c5, id=pay['id']))['state'] == 'administrative_review_required' and ch(c5, 'reservation_state, last_error_code') == 'blocked|IDENTITY_CONFLICT'
           and ch(cid, 'asaas_payment_id') == pay['id'], 'E15 a payment already linked to another local charge is never attached twice')
    c6, _ = new_claimed()
    record(complete(c6, 1, payment(c6, dueDate='2031-01-01'))['state'] == 'administrative_review_required', 'E16 a payment with another due date is never linked')
    c7, o7 = new_claimed()
    late = payment(c7, status='OVERDUE')
    done = complete(c7, 1, late)
    record(done['state'] == 'linked' and done['reconcile'] is True and ch(c7, 'reservation_state, status, coalesce(provider_status, $$none$$)') == 'linked|pending|none',
           'E17 a late link of a payment no longer pending links as pending without asserting a provider status and asks for the official state', done)
    t = call(f"SELECT public.begin_asaas_charge_reconciliation('{STORE}','{late['id']}');")
    b = call(f"SELECT public.apply_asaas_charge_provider_snapshot('{STORE}','{late['id']}', $j${json.dumps(event_payload(late))}$j$::jsonb, {t['revision']});")
    record(b['state'] == 'reconciled' and ch(c7, 'status, provider_status') == 'overdue|OVERDUE', 'E18 the unchanged Phase 6.2 reconciliation then projects the official situation', b)

    c9, _ = new_claimed()
    record(rejected(c9, 500)['state'] == 'not_applicable' and rejected(c9, 429)['state'] == 'not_applicable' and ch(c9) == 'sending|creating',
           'E19 only a definitive provider refusal (HTTP 400) is a rejection: server errors and rate limits are not')
    record(rejected(c9)['state'] == 'provider_rejected' and ch(c9, 'reservation_state, status, last_error_code') == 'blocked|creating|PROVIDER_REJECTED'
           and claim(c9, None)['state'] == 'reconciliation_required', 'E20 a definitive refusal blocks the charge: no new send for it')
    c10, _ = new_claimed()
    unknown(c10)
    record(rejected(c10)['state'] == 'not_applicable' and ch(c10) == 'unknown|creating', 'E21 an inconclusive result is never converted into a refusal')
    record(complete(c10, 1, payment(c10))['state'] == 'linked', 'E22 and it still links when the official evidence appears')

    # ---------------- F. Bank-slip data ----------------
    FIELD, BAR = '1' * 47, '2' * 44
    record(slip(c6, 'pay_issue999999')['state'] == 'charge_not_linked' and slip(c7, 'pay_otherpayment1', FIELD)['state'] == 'charge_not_linked', 'F01 bank-slip data is refused for a charge not linked or for another payment')
    record(slip(c7, late['id'], 'abc')['state'] == 'invalid_input' and slip(c7, late['id'], inv='https://example.com/i/x')['state'] == 'invalid_input'
           and ch(c7, 'identification_field IS NULL') == 't', 'F02 a malformed line or a link outside the provider domain is refused')
    s = slip(c7, late['id'], FIELD, BAR)
    record(s['state'] == 'stored' and s['hasIdentificationField'] and s['hasBarCode'] and s['hasInvoiceUrl'] and s['hasBankSlipUrl']
           and ch(c7, 'identification_field, bar_code') == f'{FIELD}|{BAR}' and ch(c7, 'status, provider_status') == 'overdue|OVERDUE', 'F03 the line and the bar code are stored without touching the financial situation', s)
    record(slip(c7, late['id'], FIELD, BAR)['state'] == 'stored' and slip(c7, late['id'], '3' * 47)['state'] == 'divergent' and ch(c7, 'identification_field') == FIELD,
           'F04 storing again is idempotent; a different value never replaces the stored one')

    # ---------------- G. Reservation recovery (never sent) ----------------
    c8, o8 = new_reserved()
    a8 = js(authorize(c8))['authorizationId']
    old_token = row(c8)['token']
    record(recover_res(c8)['state'] == 'recovery_blocked', 'G01 a reservation still valid is not renewed')
    expire(c8)
    record(claim(c8, a8)['state'] == 'recovery_required' and ch(c8) == 'reserved|creating', 'G02 an expired reservation is never sent, even with an authorization')
    refused('G03 authorizing an expired reservation', authorize(c8), 'ASAAS_CHARGE_INVALID_AUTHORIZATION')
    rcv = recover_res(c8)
    record(rcv['state'] == 'recovered' and rcv['attemptToken'] != old_token and su(f"SELECT enabled::text FROM {G} WHERE id = '{a8}';") == 'false',
           'G04 the renewal issues a new attempt and withdraws the earlier authorization', rcv)
    record(claim(c8, a8)['state'] == 'send_not_authorized' and recover_res(c8, old_token)['state'] == 'stale_attempt', 'G05 the earlier authorization and the earlier attempt are worthless')
    a9 = js(authorize(c8))['authorizationId']
    cl = claim(c8, a9)
    record(cl['state'] == 'claimed' and cl['asaasCustomerId'] == CUS and cl['value'] == '10.00', 'G06 a new Master authorization for the new attempt allows the single send', cl)
    done = complete(c8, 1, payment(c8))
    record(done['state'] == 'linked' and done['pendingEvents'] == 0, 'G07 and its conclusion links the charge', done)

    # ---------------- H. Nothing else changed ----------------
    record(su("SELECT string_agg(DISTINCT concat_ws('|', status, payment_status, coalesce(payment_method, 'none'), customer_id IS NULL), ',') FROM public.orders;") == 'pending|pending|none|t',
           'H01 every synthetic order still is pending, awaiting payment, without payment means and without customer')
    record(su("SELECT concat_ws('|', (SELECT count(*) FROM public.pix_payments), (SELECT count(*) FROM public.boleto_payments), (SELECT count(*) FROM public.checkout_payment_attempts), (SELECT count(*) FROM public.asaas_webhook_events), (SELECT count(*) FROM public.customer_profiles));") == '0|0|0|0|2',
           'H02 no row in the existing gateways, checkout attempts, account webhook events or customer records')
    record(su(old_q) == old_before, 'H03 every function of migrations 0092 to 0100 is still byte-identical')
    rc, bad, n, err = h.conference(POST)
    record(rc == 0 and n == 12 and len(bad) == 2 and {x for x in bad} == {'Q01', 'Q12'},
           'H04 the post-application conference still holds structurally (only its two "empty" rows differ once the flow ran)', (bad, n, err[-200:]))

    total = len(h.RESULTS); ok = sum(1 for g, _ in h.RESULTS if g)
    print(f'\n{ok}/{total} checks passed')
    sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
