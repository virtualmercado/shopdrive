"""Asaas Phase 6.2 (financial webhooks): proposed migration 0100 over the replica with 0092-0099 applied.
Disposable localhost PostgreSQL only, faithful replica of the hosted roles, synthetic data, mocked provider.
No hosted database, credential, Asaas call or real record. Nothing here applies the proposal anywhere else.
"""
import hashlib, importlib.util, json, subprocess, sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase62-migration-0100-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phase62-migration-0100-rollback.sql'
SPEC = importlib.util.spec_from_file_location('hardening', ROOT / 'scripts/test-asaas-hardening-0099-db.py')
h = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(h)
base = h.base
base.DATA = Path('/tmp/asaas-phase62-db'); base.PORT = '55480'
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/{h.m.DB}?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
PG, SX, SX2 = h.PG, h.SX, h.SX2
STORE, STORE2, STORE3, MASTER = h.STORE, h.STORE2, h.STORE3, h.MASTER
TOKEN1, TOKEN2, TOKEN3 = ('synthetic-webhook-token-0000000000000000000000', 'synthetic-webhook-token-1111111111111111111111',
                          'synthetic-webhook-token-2222222222222222222222')
H1, H2, H3 = (hashlib.sha256(t.encode()).hexdigest() for t in (TOKEN1, TOKEN2, TOKEN3))
ACC1, ACC2, ACC3 = ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb03')
PACC1, PACC2 = 'acc-synthetic-one', 'acc-synthetic-two'
PAYER1, PAYER2 = 'dddddddd-dddd-4ddd-8ddd-dddddddddd01', 'dddddddd-dddd-4ddd-8ddd-dddddddddd02'
CUS1, CUS2 = 'cus_synthetic01', 'cus_synthetic02'
T = 'public.asaas_financial_webhook_events'
W, X = 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED', 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED'
record, su, run, svc, js = h.record, h.su, h.run, h.svc, h.js
SEQ = [0]


def own(q):
    p = run(PG, q); assert p.returncode == 0, p.stderr; return p.stdout.strip()


def fixture(q):
    """Synthetic rows written by the platform superuser with triggers off: they stand for earlier phases' results."""
    return su('SET session_replication_role = replica; ' + q)


def cid(n): return f'cccc0000-0000-4000-8000-{n:012d}'
def oid(n): return f'00000000-0000-4000-8000-{n:012d}'
def pid(n): return f'pay_fixture{n:06d}'


def charge(n, state='linked', status='pending', store=STORE, account=ACC1, payer=PAYER1, value='150.50', due='2027-01-10'):
    linked = state == 'linked'
    fixture(f"""INSERT INTO public.orders(id, store_owner_id, total_amount) VALUES('{oid(n)}','{store}',{value});
      INSERT INTO public.store_charges(id, store_id, environment, store_asaas_account_id, store_asaas_customer_id, order_id, provider,
        billing_type, external_reference, asaas_payment_id, status, value, original_value, due_date, original_due_date, currency,
        reservation_state, attempt_token, lease_expires_at, send_started_at, reserved_by)
      VALUES('{cid(n)}','{store}','sandbox','{account}','{payer}','{oid(n)}','asaas','BOLETO','sd_charge_{cid(n)}',
        {f"'{pid(n)}'" if linked else 'NULL'}, '{status if linked else 'creating'}', {value}, {value}, '{due}', '{due}', 'BRL',
        '{state}', gen_random_uuid(), now() + interval '15 minutes', {'NULL' if state == 'reserved' else 'now()'}, '{MASTER}');""")
    return n


def pay(n, customer=CUS1, **over):
    p = {'id': pid(n), 'customer': customer, 'externalReference': f'sd_charge_{cid(n)}', 'billingType': 'BOLETO', 'status': 'PENDING',
         'value': '150.50', 'netValue': None, 'originalValue': None, 'dueDate': '2027-01-10', 'originalDueDate': '2027-01-10',
         'deleted': False, 'refundedValue': None, 'refunds': []}
    p.update(over); return p


def rec_sql(event_type, payment, created='2027-01-05 10:00:00', evid=None, store=STORE, token=H1, account=PACC1):
    if evid is None:
        SEQ[0] += 1; evid = f'evt_synthetic&{SEQ[0]}'
    payload = {'event': event_type, 'accountId': account, 'dateCreated': created, 'payment': payment}
    text = json.dumps(payload, sort_keys=True)
    digest = hashlib.sha256(text.encode()).hexdigest()
    payment_id = payment.get('id') if isinstance(payment, dict) else None
    return (f"SELECT public.record_asaas_financial_webhook_event('{store}','{token}','{evid}','{event_type}','{account}',"
            f"{'NULL' if payment_id is None else chr(39) + payment_id + chr(39)}, $j${text}$j$::jsonb, '{digest}', "
            f"{'NULL' if created is None else chr(39) + created + chr(39)});")


def rec(*a, **k): return js(svc(rec_sql(*a, **k)))
def proc(row, store=STORE): return js(svc(f"SELECT public.process_asaas_financial_webhook_event('{store}','{row}');"))
def recover(store=STORE, held=False): return js(svc(f"SELECT public.recover_asaas_financial_webhook_events('{store}', 100, {str(held).lower()});"))
def snap(n, snapshot, store=STORE):
    return js(svc(f"SELECT public.apply_asaas_charge_provider_snapshot('{store}','{pid(n)}', $j${json.dumps(snapshot)}$j$::jsonb);"))


def send(event_type, payment, **k):
    """Record and process, as the handler does. Returns the processing result."""
    r = rec(event_type, payment, **k)
    assert r['state'] == 'recorded', r
    out = proc(r['eventRowId'], k.get('store', STORE)); out['row'] = r['eventRowId']; return out


def st(n, cols='status'): return su(f"SELECT concat_ws('|', {cols}) FROM public.store_charges WHERE id = '{cid(n)}';")
def ev(row, cols='processing_status, outcome_code'): return su(f"SELECT concat_ws('|', {cols}) FROM {T} WHERE id = '{row}';")
def count(where='true'): return int(su(f"SELECT count(*) FROM {T} WHERE {where};"))


def refused(name, p, expect, unchanged=None):
    good = p.returncode != 0 and expect in p.stderr
    if good and unchanged is not None: good = unchanged()
    record(good, f'{name} -> refused ({expect})', p.stderr.strip().replace('\n', ' ')[-300:] or p.stdout[-200:])


TERMS = ("SELECT md5(coalesce(string_agg(concat_ws('|', id, store_id, environment, store_asaas_account_id, store_asaas_customer_id, order_id,"
         " original_value, value, original_due_date, due_date, currency, external_reference, billing_type, reserved_by), ';' ORDER BY id), ''))"
         " FROM public.store_charges;")
ORDERS = "SELECT md5(coalesce(string_agg(o::text, ';' ORDER BY o.id), '')) FROM public.orders o;"
OLD = ("SELECT md5(string_agg(concat(p.oid::regprocedure, pg_get_functiondef(p.oid), p.proacl::text, p.proowner::regrole), ';' ORDER BY p.oid::regprocedure::text))"
       " FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.prokind = 'f' AND p.oid::regprocedure::text = ANY (ARRAY[%s]);")
STRUCT = ("SELECT md5(concat_ws('#',"
          " (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(g.tgrelid::regclass, g.tgname, pg_get_triggerdef(g.oid), g.tgenabled) x FROM pg_trigger g WHERE NOT g.tgisinternal) q),"
          " (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(c.relname, (SELECT string_agg(i::text, ',' ORDER BY i::text) FROM unnest(c.relacl) i), c.relowner::regrole, c.relrowsecurity) x FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'i')) q),"
          " (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(a.attrelid::regclass, a.attname, a.atttypid::regtype, a.attnotnull) x FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped) q),"
          " (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT concat(conrelid::regclass, conname, pg_get_constraintdef(oid)) x FROM pg_constraint WHERE connamespace = 'public'::regnamespace) q),"
          " (SELECT string_agg(x, ';' ORDER BY x) FROM (SELECT p.oid::regprocedure::text x FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace) q)));")


def main():
    h.setup()
    p = h.apply(); assert p.returncode == 0, p.stderr      # migration 0099, exactly as applied
    text = SQL.read_text()
    code = h.re.sub(r'--[^\n]*', '', text)

    # ---------------- A. The proposal text, application, fail-closed and reversal ----------------
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text, h.re.I), 'A01 no nominal reference to the platform-managed roles, comments included')
    targets = set()
    for stmt in h.re.findall(r'^(?:GRANT|REVOKE)\b[^;]*?\b(?:TO|FROM)\s+([^;]+);', code, h.re.M | h.re.S):
        targets |= {x.strip() for x in stmt.split(',')}
    record(targets == {'PUBLIC', 'anon', 'authenticated', 'service_role'}, 'A02 every GRANT and REVOKE addresses only PUBLIC, anon, authenticated or service_role', targets)
    outside = h.re.sub(r'\$\$.*?\$\$', '', code, flags=h.re.S)
    record(not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT)|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER', code, h.re.I | h.re.M)
           and not h.re.search(r'\b(INSERT\s+INTO|DELETE\s+FROM|TRUNCATE\s+(TABLE\s+)?public|DROP\s+|CREATE\s+OR\s+REPLACE|ALTER\s+FUNCTION)\b', outside, h.re.I)
           and not h.re.search(r'\b(orders|payment_status|pix_payments|boleto_payments|checkout_payment_attempts|asaas_webhook_events)\b', h.re.sub(r'asaas_financial_webhook_events', '', code)),
           'A03 no transaction control, role or owner change, drop, replace or data statement; orders, gateways and account events are not referenced')
    names = sorted(json.loads(su(h.FNS)).keys())
    old_q = OLD % ','.join("'" + n + "'" for n in names)
    old_before, struct_before, data_before = su(old_q), su(STRUCT), su(h.DATA)

    def variant(name, expect, new_text, undo=None):
        p = h.runtext(PG, new_text)
        good = p.returncode != 0 and expect in p.stderr and su(STRUCT) == struct_before
        record(good, f'{name}: proposal refused ({expect}), full rollback', p.stderr.strip().replace('\n', ' ')[-300:] or 'applied')
        if undo: undo()
    variant('A04 service_role would keep a direct write', 'ASAAS_0100_UNEXPECTED_TABLE_PRIVILEGE',
            text.replace('GRANT SELECT ON public.asaas_financial_webhook_events TO service_role;', 'GRANT SELECT, INSERT ON public.asaas_financial_webhook_events TO service_role;'))
    variant('A05 the browser roles would keep the table', 'ASAAS_0100_UNEXPECTED_TABLE_PRIVILEGE',
            text.replace('REVOKE ALL ON public.asaas_financial_webhook_events FROM PUBLIC, anon, authenticated, service_role;', 'REVOKE ALL ON public.asaas_financial_webhook_events FROM PUBLIC, anon, service_role;'))
    variant('A06 a browser role would execute an RPC', 'ASAAS_0100_UNEXPECTED_FUNCTION_PRIVILEGE',
            text.replace('REVOKE ALL ON FUNCTION public.process_asaas_financial_webhook_event(uuid,uuid) FROM PUBLIC, anon, authenticated;', 'REVOKE ALL ON FUNCTION public.process_asaas_financial_webhook_event(uuid,uuid) FROM PUBLIC, anon;'))
    variant('A07 service_role would execute an internal function', 'ASAAS_0100_UNEXPECTED_FUNCTION_PRIVILEGE',
            text.replace('REVOKE ALL ON FUNCTION public._apply_asaas_financial_event(uuid, boolean) FROM PUBLIC, anon, authenticated, service_role;', 'REVOKE ALL ON FUNCTION public._apply_asaas_financial_event(uuid, boolean) FROM PUBLIC, anon, authenticated;'))
    variant('A08 an RPC would skip the executor assertion', 'ASAAS_0100_FUNCTION_NOT_SAFE',
            text.replace("BEGIN\n  PERFORM public._assert_asaas_financial_executor();\n  IF p_store_id IS NULL THEN RETURN jsonb_build_object('state', 'not_found'); END IF;",
                         "BEGIN\n  IF p_store_id IS NULL THEN RETURN jsonb_build_object('state', 'not_found'); END IF;"))
    variant('A09 the write guard trigger would be missing', 'ASAAS_0100_PROTECTION_TRIGGER_NOT_AS_EXPECTED',
            text.replace("CREATE TRIGGER a00_asaas_financial_writer_row\n  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_financial_webhook_events\n  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_writer();", ''))
    variant('A10 row security would be off', 'ASAAS_0100_RLS_NOT_AS_EXPECTED', text.replace('ALTER TABLE public.asaas_financial_webhook_events ENABLE ROW LEVEL SECURITY;', ''))
    p = h.runtext(PG, text)
    record(p.returncode == 0, 'A11 the proposal applies in one transaction by the non-superuser owner, with every structural check passing', p.stderr[-400:])
    record(su(old_q) == old_before and su(h.DATA) == data_before,
           'A12 the 26 Asaas functions of migrations 0092-0099 keep definition, owner and ACL; no existing record changed')
    rc, bad, n, err = h.conference(h.POST)
    record(rc == 0 and n == 14 and not bad, 'A13 the 0099 post-application conference is still 14 of 14 true after the proposal', (bad, err))
    p = h.runtext(PG, text)
    record(p.returncode != 0 and 'ASAAS_0100_PRESTATE_OBJECT_EXISTS' in p.stderr, 'A14 a second application is refused', p.stderr[-200:])
    p = h.runtext(PG, ROLLBACK.read_text())
    record(p.returncode == 0 and su(STRUCT) == struct_before and su(old_q) == old_before,
           'A15 the reversal reference restores tables, columns, constraints, triggers, functions and ACLs exactly', p.stderr[-300:])
    p = h.runtext(PG, text)
    record(p.returncode == 0, 'A16 the proposal applies again after the reversal', p.stderr[-300:])

    # ---------------- Synthetic fixtures (results of earlier phases) ----------------
    fixture(f"""INSERT INTO public.store_asaas_accounts(id, store_id, environment, status, asaas_account_id, wallet_id, encrypted_api_key, api_key_fingerprint, webhook_token_hash,
        commercial_status, bank_account_status, document_status, general_approval_status)
      VALUES('{ACC1}','{STORE}','sandbox','active','{PACC1}','wallet-one','enc-one','sha256:{'1'*64}','{H1}','APPROVED','APPROVED','APPROVED','APPROVED'),
            ('{ACC2}','{STORE2}','sandbox','active','{PACC2}','wallet-two','enc-two','sha256:{'2'*64}','{H2}','APPROVED','APPROVED','APPROVED','APPROVED'),
            ('{ACC3}','{STORE3}','production','active','acc-synthetic-prod','wallet-three','enc-three','sha256:{'3'*64}','{H3}','APPROVED','APPROVED','APPROVED','APPROVED');
      INSERT INTO public.store_asaas_customers(id, store_id, environment, store_asaas_account_id, cpf_cnpj_normalized, asaas_customer_id, name, reservation_state, external_reference)
      VALUES('{PAYER1}','{STORE}','sandbox','{ACC1}','52998224725','{CUS1}','Synthetic payer one','linked','sd_customer_{PAYER1}'),
            ('{PAYER2}','{STORE2}','sandbox','{ACC2}','11144477735','{CUS2}','Synthetic payer two','linked','sd_customer_{PAYER2}');""")

    # ---------------- B. Controls A and B, privileges, history ----------------
    c1 = charge(1)
    r = rec('PAYMENT_CREATED', pay(c1))
    record(r['state'] == 'recorded' and count() == 1, 'B01 the API path (authenticator switched to service_role) records an event through the RPC', r)
    first = r['eventRowId']
    ins = (f"INSERT INTO {T}(environment, store_id, store_asaas_account_id, asaas_account_id, event_id, event_type, payload_hash, payload_sanitized)"
           f" VALUES('sandbox','{STORE}','{ACC1}','{PACC1}','evt_direct','PAYMENT_RECEIVED','{'a'*64}','{{}}');")
    only_one = lambda: count() == 1 and st(c1) == 'pending'
    refused('B02 direct INSERT by service_role on the API path', svc(ins), 'permission denied', only_one)
    refused('B03 direct UPDATE by service_role on the API path', svc(f"UPDATE {T} SET processing_status = 'processed';"), 'permission denied', only_one)
    refused('B04 direct UPDATE of a charge by service_role', svc(f"UPDATE public.store_charges SET status = 'settled' WHERE id = '{cid(c1)}';"), 'permission denied', only_one)
    for i, role in enumerate((SX, SX2)):
        refused(f'B05.{i + 1} direct INSERT by internal maintenance role {i + 1} (it holds INSERT by default)', run(role, ins), W, only_one)
        refused(f'B06.{i + 1} direct UPDATE by internal maintenance role {i + 1}', run(role, f"UPDATE {T} SET processing_status = 'processed';"), 'permission denied', only_one)
    rpcs = [rec_sql('PAYMENT_RECEIVED', pay(c1)), f"SELECT public.process_asaas_financial_webhook_event('{STORE}','{first}');",
            f"SELECT public.recover_asaas_financial_webhook_events('{STORE}', 10, true);",
            f"SELECT public.apply_asaas_charge_provider_snapshot('{STORE}','{pid(c1)}', $j${json.dumps(pay(c1, status='RECEIVED'))}$j$::jsonb);"]
    for i, q in enumerate(rpcs):
        refused(f'B07.{i + 1} RPC {i + 1} called by the project maintenance role (it holds EXECUTE by default)', run(SX2, q), X, only_one)
        refused(f'B08.{i + 1} RPC {i + 1} called by the other maintenance role', run(SX, q), 'permission denied', only_one)
        refused(f'B09.{i + 1} RPC {i + 1} called by a signed-in browser role with an administrator claim', h.adm(q), 'permission denied', only_one)
        refused(f'B10.{i + 1} RPC {i + 1} called by the project maintenance role forging role claims',
                run(SX2, "SELECT set_config('request.jwt.claim.role','service_role',false), set_config('request.jwt.claims','{\"role\":\"service_role\"}',false); " + q), X, only_one)
    for i, q in enumerate((f"SELECT public._apply_asaas_financial_event('{first}', false);", f"SELECT public._process_asaas_financial_event('{first}', true);",
                           f"SELECT public._finish_asaas_financial_event('{first}','processed','APPLIED',NULL,true);")):
        refused(f'B11.{i + 1} internal function {i + 1} called by service_role', svc(q), 'permission denied', only_one)
        p = run(SX2, q)
        record(p.returncode != 0 and (W in p.stderr or 'permission denied' in p.stderr) and only_one() and ev(first) == 'received',
               f'B12.{i + 1} internal function {i + 1} called by the project maintenance role changes nothing', p.stderr[-200:] or p.stdout)
    refused('B13 TRUNCATE by the owner', run(PG, f'TRUNCATE {T};'), 'ASAAS_FINANCIAL_HISTORY_IMMUTABLE', only_one)
    refused('B14 DELETE by the owner', run(PG, f'DELETE FROM {T};'), 'ASAAS_FINANCIAL_EVENT_HISTORY_IMMUTABLE', only_one)
    refused('B15 identity of a stored event changed by the owner', run(PG, f"UPDATE {T} SET payload_sanitized = '{{}}';"), 'ASAAS_FINANCIAL_EVENT_IDENTITY_IMMUTABLE', only_one)
    refused('B16 event attached by the owner to a charge of another payment', run(PG, f"UPDATE {T} SET charge_id = '{cid(charge(2))}';"), 'ASAAS_FINANCIAL_EVENT_CHARGE_SCOPE_BLOCKED', only_one)
    out = proc(first)
    record(out['state'] == 'processed' and out['outcome'] == 'NO_FINANCIAL_EFFECT' and st(c1) == 'pending', 'B17 PAYMENT_CREATED is recorded and finished without financial effect', out)
    refused('B18 a finished event reopened by the owner', run(PG, f"UPDATE {T} SET processing_status = 'received', processed_at = NULL WHERE id = '{first}';"), 'ASAAS_FINANCIAL_EVENT_FINAL')

    # ---------------- C. Authentication and tenant isolation inside the database ----------------
    n0 = count()
    record(rec('PAYMENT_RECEIVED', pay(c1), token='f' * 64)['state'] == 'unauthorized' and count() == n0, 'C01 an unknown token hash stores nothing')
    record(rec('PAYMENT_RECEIVED', pay(c1), token=H2)['state'] == 'unauthorized' and count() == n0, "C02 another store's valid token cannot write under this store")
    record(rec('PAYMENT_RECEIVED', pay(c1), store=STORE3, token=H3, account='acc-synthetic-prod')['state'] == 'unauthorized' and count() == n0,
           'C03 a Production subaccount token is refused: Production stays blocked')
    refused('C04 a Production event row written by the owner', run(PG, ins.replace("'sandbox'", "'production'").replace(STORE, STORE3).replace(ACC1, ACC3)), 'asaas_financial_webhook_events_environment_check')
    bad_inputs = [rec_sql('ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED', pay(c1)), rec_sql('PAYMENT_RECEIVED', pay(c1, id='pay_x')),
                  rec_sql('PAYMENT_RECEIVED', pay(c1)).replace("::jsonb, '", "::jsonb, 'zz"), rec_sql('PAYMENT_RECEIVED', pay(c1), evid='evt with space')]
    record(all(js(svc(q))['state'] == 'invalid_event' for q in bad_inputs) and count() == n0, 'C05 malformed type, payment id, hash or event id stores nothing')
    r = rec('PAYMENT_RECEIVED', pay(c1), account=PACC2)
    out = proc(r['eventRowId'])
    record(r['state'] == 'held' and out['state'] == 'held' and out['outcome'] == 'ACCOUNT_MISMATCH' and st(c1) == 'pending' and recover(held=True)['changed'] == 0 and st(c1) == 'pending',
           "C06 an event naming another provider account is kept, held and never produces effect, even on recovery", (r, out))
    c20 = charge(20, store=STORE2, account=ACC2, payer=PAYER2)
    out = send('PAYMENT_RECEIVED', pay(c20, customer=CUS2))
    record(out['state'] == 'held' and out['outcome'] == 'CROSS_TENANT_PAYMENT' and st(c20) == 'pending' and ev(out['row'], 'charge_id') == '',
           "C07 a store's event carrying another store's payment is held; the other store's charge is untouched", out)
    record(js(svc(f"SELECT public.process_asaas_financial_webhook_event('{STORE2}','{out['row']}');"))['state'] == 'not_found', "C08 a store cannot process another store's stored event")
    a = rec('PAYMENT_BANK_SLIP_VIEWED', pay(c1), evid='evt_shared&1')
    b = rec('PAYMENT_RECEIVED', pay(c20, customer=CUS2), evid='evt_shared&1', store=STORE2, token=H2, account=PACC2)
    record(a['state'] == b['state'] == 'recorded' and a['eventRowId'] != b['eventRowId'], 'C09 the same event identifier under two subaccounts is two events: no collision, no reuse', (a, b))
    out = proc(b['eventRowId'], STORE2)
    record(out['state'] == 'processed' and st(c20) == 'settled' and st(c1) == 'pending', 'C10 each subaccount event reaches only its own charge', out)
    proc(a['eventRowId'])

    # ---------------- D. Idempotency and concurrency ----------------
    c3 = charge(3)
    q = rec_sql('PAYMENT_CONFIRMED', pay(c3, status='CONFIRMED', netValue='148.51'), evid='evt_dup&1')
    a, b = js(svc(q)), js(svc(q))
    record(a['state'] == 'recorded' and b['state'] == 'duplicate' and b['status'] == 'received' and b['eventRowId'] == a['eventRowId'] and count("event_id = 'evt_dup&1'") == 1,
           'D01 a repeated notification is one stored event', (a, b))
    c = js(svc(rec_sql('PAYMENT_RECEIVED', pay(c3, status='RECEIVED'), evid='evt_dup&1')))
    record(c['state'] == 'identity_conflict' and ev(a['eventRowId'], 'event_type, conflict_count, processing_status') == 'PAYMENT_CONFIRMED|1|received' and st(c3) == 'pending',
           'D02 the same identifier with other content is not accepted as the event and leaves evidence; nothing is replaced', c)
    procs = [subprocess.Popen(['psql', h.url('authenticator'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-c', 'SET ROLE service_role; ' +
             f"SELECT public.process_asaas_financial_webhook_event('{STORE}','{a['eventRowId']}');"], env=base.ENV, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for _ in range(10)]
    outs = [json.loads(p.communicate()[0].strip().splitlines()[-1]) for p in procs]
    record(sum(o.get('changed') is True for o in outs) == 1 and sum(o['state'] == 'final' for o in outs) == 9
           and st(c3, 'status, net_value, fee_amount') == 'confirmed|148.51|1.99' and ev(a['eventRowId'], 'processing_status, attempts') == 'processed|1',
           'D03 ten concurrent processings of one event apply it exactly once', [o['state'] for o in outs])
    record(js(svc(q))['status'] == 'processed' and proc(a['eventRowId'])['state'] == 'final' and st(c3) == 'confirmed', 'D04 a notification repeated after processing changes nothing')
    c4 = charge(4)
    q = rec_sql('PAYMENT_OVERDUE', pay(c4, status='OVERDUE'), evid='evt_race&1')
    procs = [subprocess.Popen(['psql', h.url('authenticator'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-c', 'SET ROLE service_role; ' + q],
                              env=base.ENV, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for _ in range(12)]
    outs = [json.loads(p.communicate()[0].strip().splitlines()[-1]) for p in procs]
    record(sum(o['state'] == 'recorded' for o in outs) == 1 and sum(o['state'] == 'duplicate' for o in outs) == 11 and count("event_id = 'evt_race&1'") == 1,
           'D05 twelve concurrent deliveries of one notification store exactly one event', [o['state'] for o in outs])
    ra = rec('PAYMENT_CONFIRMED', pay(c4, status='CONFIRMED'), created='2027-01-06 10:00:00')
    rb = rec('PAYMENT_RECEIVED', pay(c4, status='RECEIVED'), created='2027-01-07 10:00:00')
    procs = [subprocess.Popen(['psql', h.url('authenticator'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-c', 'SET ROLE service_role; ' +
             f"SELECT public.process_asaas_financial_webhook_event('{STORE}','{row}');"], env=base.ENV, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
             for row in (rb['eventRowId'], ra['eventRowId'], outs[0]['eventRowId']) * 3]
    for p in procs: p.communicate()
    record(st(c4) == 'settled' and count(f"payment_id = '{pid(c4)}' AND processing_status NOT IN ('processed','ignored')") == 0,
           'D06 three different events of one charge processed concurrently and repeatedly end in the latest situation, none pending', st(c4))

    # ---------------- E. Financial transitions ----------------
    c5 = charge(5)
    out = send('PAYMENT_BANK_SLIP_VIEWED', pay(c5))
    record(out['outcome'] == 'APPLIED' and st(c5, 'status, coalesce(confirmed_at::text, $$none$$), coalesce(settled_at::text, $$none$$)') == 'viewed|none|none',
           'E01 a viewing only marks the charge as viewed: it is never a payment confirmation', out)
    record(send('PAYMENT_CHECKOUT_VIEWED', pay(c5))['outcome'] == 'NO_CHANGE' and st(c5) == 'viewed', 'E02 a second viewing changes nothing')
    record(send('PAYMENT_OVERDUE', pay(c5, status='OVERDUE'))['outcome'] == 'APPLIED' and st(c5) == 'overdue', 'E03 overdue is applied to an open charge')
    out = send('PAYMENT_BANK_SLIP_CANCELLED', pay(c5, status='OVERDUE'), created='2027-02-01 08:00:00')
    record(out['outcome'] == 'APPLIED' and st(c5, "status, (bank_slip_cancelled_at IS NOT NULL), (cancelled_at IS NULL)") == 'overdue|t|t',
           'E04 cancellation of the bank slip registration is recorded as such: the charge is neither cancelled nor deleted', out)
    out = send('PAYMENT_CONFIRMED', pay(c5, status='CONFIRMED', value='155.00', originalValue='150.50', netValue='153.01'), created='2027-02-02 08:00:00')
    record(out['outcome'] == 'APPLIED' and st(c5, 'status, original_value, value, net_value, fee_amount, (confirmed_at IS NOT NULL)') == 'confirmed|150.50|150.50|153.01|1.99|t',
           'E05 a late payment with interest confirms the charge; the authorized amount is preserved', (out, st(c5, 'status, original_value, value, net_value, fee_amount')))
    record(send('PAYMENT_RECEIVED', pay(c5, status='RECEIVED', value='155.00', originalValue='150.50', netValue='153.01'))['outcome'] == 'APPLIED' and st(c5, 'status, (settled_at IS NOT NULL)') == 'settled|t',
           'E06 received settles a confirmed charge')
    late = [send('PAYMENT_BANK_SLIP_VIEWED', pay(c5)), send('PAYMENT_OVERDUE', pay(c5, status='OVERDUE')), send('PAYMENT_CONFIRMED', pay(c5, status='CONFIRMED'))]
    record(all(o['state'] == 'ignored' and o['outcome'] == 'STALE_EVENT' for o in late) and st(c5) == 'settled', 'E07 late viewing, overdue and confirmation never regress a settled charge', late)
    out = send('PAYMENT_PARTIALLY_REFUNDED', pay(c5, status='RECEIVED', refundedValue='10.00'), created='2027-02-10 08:00:00')
    record(out['outcome'] == 'APPLIED' and st(c5, 'status, refunded_value') == 'settled|10.00', 'E08 a partial refund records the returned amount and keeps the charge settled', out)
    record(send('PAYMENT_PARTIALLY_REFUNDED', pay(c5, status='RECEIVED', refundedValue='25.50'))['outcome'] == 'APPLIED' and st(c5, 'status, refunded_value') == 'settled|25.50', 'E09 a second partial refund raises the returned total')
    record(send('PAYMENT_PARTIALLY_REFUNDED', pay(c5, status='RECEIVED', refundedValue='10.00'))['outcome'] == 'NO_CHANGE' and st(c5, 'refunded_value') == '25.50', 'E10 a late, smaller partial refund never lowers the returned total')
    out = send('PAYMENT_PARTIALLY_REFUNDED', pay(c5, status='RECEIVED', refundedValue=None))
    record(out['state'] == 'reconciliation_required' and st(c5, 'status, refunded_value') == 'settled|25.50', 'E11 a partial refund without a concluded amount asks for the official state and changes nothing', out)
    info = [send('PAYMENT_REFUND_IN_PROGRESS', pay(c5, status='RECEIVED')), send('PAYMENT_REFUND_DENIED', pay(c5, status='RECEIVED')), send('PAYMENT_UPDATED', pay(c5, status='RECEIVED'))]
    record(all(o['outcome'] == 'NO_FINANCIAL_EFFECT' for o in info) and st(c5, 'status, refunded_value') == 'settled|25.50', 'E12 refund in progress, refund denied and an update with the same terms have no financial effect', info)
    out = send('PAYMENT_REFUNDED', pay(c5, status='REFUNDED'), created='2027-02-12 08:00:00')
    record(out['outcome'] == 'APPLIED' and st(c5, 'status, refunded_value, original_value') == 'refunded|150.50|150.50', 'E13 a full refund ends the charge as refunded with the whole amount returned', out)
    record(send('PAYMENT_RECEIVED', pay(c5, status='RECEIVED'))['outcome'] == 'STALE_EVENT' and send('PAYMENT_PARTIALLY_REFUNDED', pay(c5, refundedValue='5.00'))['outcome'] == 'STALE_EVENT' and st(c5) == 'refunded',
           'E14 nothing received late reopens a refunded charge')
    recover()   # the pending E11 event is re-examined and stays pending without the official state
    c6 = charge(6)
    out = send('PAYMENT_DELETED', pay(c6, deleted=True), created='2027-01-06 10:00:00')
    record(out['outcome'] == 'APPLIED' and st(c6, 'status, (cancelled_at IS NOT NULL), (bank_slip_cancelled_at IS NULL)') == 'cancelled|t|t', 'E15 deletion of the charge cancels it (distinct from bank slip cancellation)', out)
    record(send('PAYMENT_RESTORED', pay(c6), created='2027-01-07 10:00:00')['outcome'] == 'APPLIED' and st(c6) == 'pending', 'E16 restoration reopens the same charge')
    out = send('PAYMENT_DELETED', pay(c6, deleted=True), created='2027-01-06 10:00:00', evid='evt_old_delete&1')
    record(out['outcome'] == 'STALE_EVENT' and st(c6) == 'pending', 'E17 a deletion older than the applied restoration is late and does not cancel again', out)
    c7 = charge(7)
    a = send('PAYMENT_RESTORED', pay(c7), created='2027-01-07 10:00:00')
    b = send('PAYMENT_DELETED', pay(c7, deleted=True), created='2027-01-06 10:00:00')
    record(a['outcome'] == 'NO_CHANGE' and b['outcome'] == 'STALE_EVENT' and st(c7) == 'pending', 'E18 restoration delivered before its deletion: the charge ends open, as at the provider', (a, b))
    c8 = charge(8)
    a = send('PAYMENT_REFUNDED', pay(c8, status='REFUNDED'), created='2027-01-09 10:00:00')
    record(a['state'] == 'deferred' and a['outcome'] == 'AWAITING_PRIOR_EVENT' and st(c8) == 'pending', 'E19 a refund delivered before the payment waits; an unpaid charge is never refunded', a)
    b = send('PAYMENT_RECEIVED', pay(c8, status='RECEIVED'), created='2027-01-08 10:00:00')
    after = recover()
    record(b['outcome'] == 'APPLIED' and after['changed'] >= 1 and st(c8, 'status, refunded_value') == 'refunded|150.50' and ev(a['row']) == 'processed|APPLIED',
           'E20 once the payment arrives, recovery applies the waiting refund in provider order', (b, after))
    c9 = charge(9, status='settled')
    a = send('PAYMENT_DELETED', pay(c9, deleted=True))
    record(a['state'] == 'reconciliation_required' and st(c9) == 'settled' and ev(a['row']) == 'received|RECONCILIATION_REQUIRED', 'E21 a deletion against a settled charge changes nothing and asks for the official state', a)
    b = snap(c9, pay(c9, status='RECEIVED'))
    record(b['state'] == 'reconciled' and not b['changed'] and st(c9) == 'settled' and ev(a['row']) == 'ignored|SUPERSEDED_BY_PROVIDER_STATE',
           'E22 the simulated official state confirms the charge and closes the contradictory event without effect', b)
    record(snap(c9, pay(c9, status='PENDING'))['state'] == 'regression_blocked' and snap(c9, pay(c9, deleted=True))['state'] == 'regression_blocked' and st(c9) == 'settled',
           'E23 even an official state is never allowed to regress a settled charge')
    record(snap(c9, pay(c9, status='RECEIVED', value='999.00'))['outcome'] == 'TERMS_DIVERGENCE' and snap(c9, pay(c9, status='RECEIVED', customer='cus_other'))['outcome'] == 'IDENTITY_MISMATCH'
           and snap(c9, pay(c9, status='AWAITING_RISK_ANALYSIS'))['state'] == 'unsupported_provider_status' and st(c9) == 'settled',
           'E24 an official state with other terms, another payer or an unsupported situation is not applied')
    record(snap(c9, pay(c9, status='RECEIVED'), store=STORE2)['state'] == 'forbidden' and snap(99, pay(99))['state'] == 'charge_not_linked', "E25 a store cannot reconcile another store's charge; an unknown payment reconciles nothing")
    c10 = charge(10)
    b = snap(c10, pay(c10, status='RECEIVED', netValue='148.51', refundedValue='20.00'))
    record(b['state'] == 'reconciled' and b['changed'] and st(c10, 'status, net_value, refunded_value') == 'settled|148.51|20.00', 'E26 the official state can advance a charge whose notifications were lost, partial refund included', b)
    held = [send('PAYMENT_CHARGEBACK_REQUESTED', pay(c10)), send('PAYMENT_RECEIVED_IN_CASH_UNDONE', pay(c10)), send('PAYMENT_SPLIT_DONE', pay(c10)), send('PAYMENT_FUTURE_UNKNOWN_KIND', pay(c10)),
            send('PAYMENT_ANTICIPATED', pay(c10)), send('PAYMENT_DUNNING_RECEIVED', pay(c10))]
    record(all(o['state'] == 'held' and o['outcome'] == 'UNSUPPORTED_EVENT' for o in held) and st(c10, 'status, refunded_value') == 'settled|20.00'
           and count("processing_status = 'held' AND outcome_code = 'UNSUPPORTED_EVENT'") == 6, 'E27 chargeback, undone cash receipt, split, anticipation, dunning and unknown events are kept, identifiable and without effect', held)
    r = rec('PAYMENT_CONFIRMED', {'note': 'no usable payment'})
    out = proc(r['eventRowId'])
    record(out['state'] == 'held' and out['outcome'] == 'INCOMPLETE_PAYLOAD', 'E28 an event without a usable payment is kept and held', out)

    # ---------------- F. Identity and authorized terms ----------------
    c11 = charge(11)
    terms = su(TERMS)
    cases = [('F01 another external reference', pay(c11, status='RECEIVED', externalReference='sd_charge_' + cid(1)), 'IDENTITY_MISMATCH'),
             ('F02 another payer', pay(c11, status='RECEIVED', customer=CUS2), 'IDENTITY_MISMATCH'),
             ('F03 another billing type', pay(c11, status='RECEIVED', billingType='PIX'), 'IDENTITY_MISMATCH'),
             ('F04 another amount', pay(c11, status='RECEIVED', value='15.05'), 'TERMS_DIVERGENCE'),
             ('F05 an original amount different from the authorized one', pay(c11, status='RECEIVED', value='150.50', originalValue='100.00'), 'TERMS_DIVERGENCE'),
             ('F06 another due date', pay(c11, status='RECEIVED', dueDate='2027-03-10'), 'TERMS_DIVERGENCE'),
             ('F07 an amount without exact cents', pay(c11, status='RECEIVED', value='150.5'), 'INCOMPLETE_PAYLOAD'),
             ('F08 no external reference', pay(c11, status='RECEIVED', externalReference=None), 'IDENTITY_MISMATCH')]
    for name, payment, outcome in cases:
        out = send('PAYMENT_RECEIVED', payment)
        record(out['state'] == 'held' and out['outcome'] == outcome and st(c11) == 'pending', f'{name}: the payment event is held, the charge is not settled', out)
    out = send('PAYMENT_UPDATED', pay(c11, value='200.00', dueDate='2027-04-01'))
    record(out['state'] == 'held' and out['outcome'] == 'TERMS_DIVERGENCE' and st(c11, 'status, original_value, value, original_due_date, due_date') == 'pending|150.50|150.50|2027-01-10|2027-01-10',
           'F09 an update of amount or due date at the provider never rewrites the authorized terms', out)
    record(recover(held=True)['changed'] == 0 and st(c11) == 'pending' and su(TERMS) == terms, 'F10 recovery of held events still produces no effect and no term changed')

    # ---------------- G. Charge not linked yet ----------------
    c12 = charge(12, state='sending')
    a = send('PAYMENT_CREATED', pay(c12), created='2027-01-05 09:00:00')
    b = send('PAYMENT_CONFIRMED', pay(c12, status='CONFIRMED'), created='2027-01-05 11:00:00')
    record(a['state'] == b['state'] == 'deferred' and a['outcome'] == 'CHARGE_NOT_LINKED' and ev(b['row']) == 'received|CHARGE_NOT_LINKED'
           and st(c12, "reservation_state, status, coalesce(asaas_payment_id, 'none')") == 'sending|creating|none',
           'G01 events of a charge still being sent are kept pending; a notification never links the charge by itself', (a, b))
    c = send('PAYMENT_RECEIVED', pay(98))
    record(c['state'] == 'deferred' and c['outcome'] == 'CHARGE_UNKNOWN' and ev(c['row']) == 'received|CHARGE_UNKNOWN', 'G02 an event of a payment unknown to the store is kept pending, not discarded', c)
    record(recover()['changed'] == 0 and ev(b['row']) == 'received|CHARGE_NOT_LINKED', 'G03 recovery before the link changes nothing and keeps the events')
    fixture(f"UPDATE public.store_charges SET reservation_state = 'linked', asaas_payment_id = '{pid(c12)}', status = 'pending' WHERE id = '{cid(c12)}';")
    after = recover()
    record(after['changed'] == 1 and st(c12) == 'confirmed' and ev(a['row']) == 'processed|NO_FINANCIAL_EFFECT' and ev(b['row']) == 'processed|APPLIED' and ev(b['row'], 'charge_id') == cid(c12),
           'G04 after the link exists (simulated result of the future send), recovery applies the kept events in provider order', after)

    # ---------------- H. Failures and recovery ----------------
    c13 = charge(13)
    own(f"""CREATE FUNCTION public._synthetic_failure() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'SYNTHETIC_FAILURE'; END $$;
            CREATE TRIGGER zz_synthetic_failure BEFORE INSERT ON {T} FOR EACH ROW EXECUTE FUNCTION public._synthetic_failure();""")
    n0 = count()
    refused('H01 storage failure: the RPC fails as a whole, so the handler cannot answer success', svc(rec_sql('PAYMENT_CONFIRMED', pay(c13, status='CONFIRMED'), evid='evt_fail&1')), 'SYNTHETIC_FAILURE', lambda: count() == n0)
    own(f"DROP TRIGGER zz_synthetic_failure ON {T}; CREATE TRIGGER zz_synthetic_failure BEFORE UPDATE ON public.store_charges FOR EACH ROW EXECUTE FUNCTION public._synthetic_failure();")
    r = rec('PAYMENT_CONFIRMED', pay(c13, status='CONFIRMED'), evid='evt_fail&1')
    out = proc(r['eventRowId'])
    record(r['state'] == 'recorded' and out['state'] == 'error' and ev(r['eventRowId']) == 'error|PROCESSING_FAILED' and st(c13) == 'pending',
           'H02 after a failed first delivery the retry is stored; a processing failure keeps the stored event and leaves the charge untouched', (r, out))
    record(js(svc(rec_sql('PAYMENT_CONFIRMED', pay(c13, status='CONFIRMED'), evid='evt_fail&1')))['status'] == 'error' and proc(r['eventRowId'])['state'] == 'error' and st(c13) == 'pending',
           'H03 while the failure lasts, retries neither lose nor half-apply the event')
    own("DROP TRIGGER zz_synthetic_failure ON public.store_charges; DROP FUNCTION public._synthetic_failure();")
    after = recover()
    record(after['changed'] >= 1 and st(c13) == 'confirmed' and ev(r['eventRowId'], 'processing_status, outcome_code, attempts') == 'processed|APPLIED|3', 'H04 recovery after the failure applies the event once', after)
    refused('H05 returned total lowered by the owner', run(PG, f"UPDATE public.store_charges SET refunded_value = 1.00 WHERE id = '{cid(c10)}';"), 'ASAAS_CHARGE_FINANCIAL_HISTORY_IMMUTABLE')
    refused('H06 refund recorded by the owner on an unpaid charge', run(PG, f"UPDATE public.store_charges SET refunded_value = 1.00, refunded_at = now() WHERE id = '{cid(c11)}';"), 'store_charges_refunded_value_check')
    refused('H07 invalid financial transition by the owner (settled back to pending) still refused by the 0098 rule', run(PG, f"UPDATE public.store_charges SET status = 'pending' WHERE id = '{cid(c9)}';"), 'ASAAS_CHARGE_INVALID_TRANSITION')
    refused('H08 authorized amount changed by the owner still refused by the 0098 rule', run(PG, f"UPDATE public.store_charges SET value = 1.00 WHERE id = '{cid(c9)}';"), 'ASAAS_CHARGE_AUTHORIZED_TERMS_IMMUTABLE')

    # ---------------- I. Account webhooks keep working, separately ----------------
    pending_fin = count("processing_status IN ('received','error')")
    fin_md5 = su(f"SELECT md5(string_agg(t::text, ';' ORDER BY t.id)) FROM {T} t;")
    acc = lambda evid, etype, status='APPROVED': js(svc(f"SELECT public.apply_asaas_account_webhook('{STORE}','{H1}','{evid}','{etype}','{PACC1}','{{\"id\":\"{evid}\"}}'::jsonb,'{status}','{status}','{status}','{status}');"))
    a = acc('evt_account&1', 'ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED')
    b = js(svc(f"SELECT public.reconcile_asaas_account_events('{STORE}','{PACC1}','{H1}',(SELECT status_revision FROM public.store_asaas_accounts WHERE id='{ACC1}'),now(),'APPROVED','APPROVED','APPROVED','APPROVED');"))
    record(a['state'] == 'reconciliation_required' and b['state'] == 'processed' and su("SELECT processing_status FROM public.asaas_webhook_events WHERE event_id='evt_account&1';") == 'processed',
           'I01 an account-status event is stored and reconciled by the existing functions exactly as before', (a, b))
    record(pending_fin > 0 and count("processing_status IN ('received','error')") == pending_fin and su(f"SELECT md5(string_agg(t::text, ';' ORDER BY t.id)) FROM {T} t;") == fin_md5,
           'I02 account reconciliation does not close, ignore or touch the pending financial events', pending_fin)
    record(su("SELECT count(*) FROM public.asaas_webhook_events WHERE event_type LIKE 'PAYMENT%';") == '0' and acc('evt_account&1', 'ACCOUNT_STATUS_GENERAL_APPROVAL_APPROVED')['state'] == 'duplicate',
           'I03 financial events never enter the account-event table; account duplicates are still recognized')
    rc, bad, n, err = h.conference(h.POST)
    record(rc == 0 and n == 14 and not bad, 'I04 the 0099 conference is still 14 of 14 true at the end', (bad, err))

    # ---------------- J. The real handler against the replica; scope preserved ----------------
    c14, c15 = charge(14), charge(15, status='settled')
    orders = su(ORDERS)
    p = subprocess.run(['deno', 'run', '--no-lock', '--allow-run=psql', '--allow-env=PATH', str(ROOT / 'scripts/asaasFinancialWebhookLocalIntegration.ts'),
                        h.url('authenticator'), TOKEN1, TOKEN2, STORE, PACC1, CUS1, pid(c14), cid(c14), pid(c15), cid(c15)], env=base.ENV, capture_output=True, text=True)
    print(p.stdout.strip() or p.stderr.strip()[-1500:])
    record(p.returncode == 0 and 'PASS' in p.stdout, 'J01 the real handler and router run against the replica through the API path (authenticated storage, processing, duplicates, failure, simulated reconciliation, account events)', p.stderr[-600:])
    record(su(ORDERS) == orders and su(TERMS) != '' and su("SELECT count(*) FROM public.asaas_order_payer_associations;") == '0',
           'J02 no order, payment situation or payer association was written by any event')
    all_terms = su("SELECT bool_and(value = original_value AND due_date = original_due_date AND currency = 'BRL') FROM public.store_charges;")
    record(all_terms == 't', 'J03 every charge still carries its authorized amount, due date and currency')
    p = h.runtext(PG, ROLLBACK.read_text())
    record(p.returncode != 0 and 'ASAAS_0100_ROLLBACK_WOULD_LOSE_HISTORY' in p.stderr and count() > 0, 'J04 the reversal reference refuses to run once financial history exists', p.stderr[-200:])

    failed = [nm for g, nm in h.RESULTS if not g]
    print(f'\n{len(h.RESULTS) - len(failed)} of {len(h.RESULTS)} checks passed. Proposal sha256 {hashlib.sha256(SQL.read_bytes()).hexdigest()}')
    subprocess.run(['pkill', '-u', 'nobody', '-f', str(base.DATA)], capture_output=True)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
