"""Asaas Phase 6.3, proposed migration 0102 (payment id format with inner underscore) over the replica with 0092-0101 applied.
Disposable localhost PostgreSQL only, replica of the hosted roles, synthetic data, simulated provider evidence.
No hosted database, credential, Asaas call or real record. Nothing here applies the proposal anywhere else.
Focused on: old and new id formats, invalid ids, issue -> link -> webhooks -> reconciliation, preservation, held events.
"""
import hashlib, importlib.util, json, sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase63-migration-0102-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phase63-migration-0102-rollback.sql'
PRE = ROOT / 'docs/asaas-phase63-0102-pre-conference.sql'
POST = ROOT / 'docs/asaas-phase63-0102-post-conference.sql'
APPLIED_0101 = ROOT / 'drizzle/migrations/0101_asaas_phase63_charge_issue.sql'
SPEC = importlib.util.spec_from_file_location('issue', ROOT / 'scripts/test-asaas-charge-issue-db.py')
i = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(i)
f, h = i.f, i.h
PG, record, su, run, svc, js = h.PG, h.record, h.su, h.run, h.svc, h.js
STORE, MASTER, ACC, PACC, PAYER, CUS, T, E = i.STORE, i.MASTER, i.ACC, i.PACC, i.PAYER, i.CUS, i.T, i.E
OLD_P, NEW_P = '^pay_[A-Za-z0-9]{6,64}$', '^pay_[A-Za-z0-9_]{6,64}$'
NEW_ID = 'pay_5_k42m913abcdef6'          # synthetic, same shape the provider now issues: pay_<digit>_<14 letters and digits>
NEW_ID2 = 'pay_7_q81z004ghijkl2'
FOUR = "'record_asaas_financial_webhook_event','begin_asaas_charge_reconciliation','apply_asaas_charge_provider_snapshot','complete_asaas_charge_send'"
INVALID = ['pay_abc12', 'pay_' + 'a' * 65, 'PAY_abc123456', 'pay-abc123456', 'pay_abc 123456', 'pay_abc-123456', 'pay_abc.123456',
           'xpay_abc123456', 'pay_abc123456/x', 'pay_abc%123456', 'pay_a\u00e7ao123456', 'ay_abc1234567', '']
OTHERS = ("SELECT md5(string_agg(p.oid::regprocedure::text || md5(p.prosrc) || p.prosecdef::text || coalesce(p.proconfig::text, '') || p.proowner::text || coalesce(p.proacl::text, ''), ',' ORDER BY p.oid::regprocedure::text)) "
          f"FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname NOT IN ({FOUR});")
FOUR_META = ("SELECT string_agg(p.proname || p.prosecdef::text || p.proconfig::text || p.proowner::text || p.proacl::text || p.provolatile::text || pg_get_function_arguments(p.oid) || pg_get_function_result(p.oid), ',' ORDER BY p.proname) "
             f"FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ({FOUR});")
FOUR_SRC = f"SELECT string_agg(md5(p.prosrc), ',' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ({FOUR});"
STRUCT = ("SELECT md5(concat_ws('#', (SELECT string_agg(conrelid::regclass::text || conname || pg_get_constraintdef(oid), ',' ORDER BY conrelid::regclass::text, conname) FROM pg_constraint WHERE connamespace = 'public'::regnamespace "
          "AND conname NOT IN ('store_charges_payment_id_format_check','asaas_financial_webhook_events_payment_id_check')), "
          "(SELECT string_agg(pg_get_triggerdef(oid) || tgenabled::text, ',' ORDER BY tgrelid::regclass::text, tgname) FROM pg_trigger WHERE NOT tgisinternal), "
          "(SELECT string_agg(c.oid::regclass::text || c.relowner::text || c.relrowsecurity::text || coalesce(c.relacl::text, ''), ',' ORDER BY c.oid::regclass::text) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'), "
          "(SELECT string_agg(table_name || column_name || data_type || is_nullable || coalesce(column_default, ''), ',' ORDER BY table_name, ordinal_position) FROM information_schema.columns WHERE table_schema = 'public'), "
          "(SELECT string_agg(indexdef, ',' ORDER BY indexname) FROM pg_indexes WHERE schemaname = 'public'), "
          "(SELECT string_agg(policyname || coalesce(qual, '') || coalesce(with_check, ''), ',' ORDER BY tablename, policyname) FROM pg_policies WHERE schemaname = 'public')));")
CONS = "SELECT string_agg(pg_get_constraintdef(oid), ' ' ORDER BY conname) FROM pg_constraint WHERE conname IN ('store_charges_payment_id_format_check','asaas_financial_webhook_events_payment_id_check');"
DATA = ("SELECT md5(concat_ws('#', (SELECT string_agg(row_to_json(c)::text, ',' ORDER BY id) FROM public.store_charges c), (SELECT string_agg(row_to_json(e)::text, ',' ORDER BY id) FROM public.asaas_financial_webhook_events e), "
        "(SELECT string_agg(row_to_json(a)::text, ',' ORDER BY id) FROM public.asaas_charge_send_authorizations a), (SELECT string_agg(row_to_json(o)::text, ',' ORDER BY id) FROM public.orders o), "
        "(SELECT string_agg(row_to_json(s)::text, ',' ORDER BY id) FROM public.asaas_order_payer_associations s)));")
def one(cid): return su(f"SELECT md5(row_to_json(c)::text) FROM {T} c WHERE id = '{cid}';")
def evrow(rid): return su(f"SELECT md5(row_to_json(e)::text) FROM {E} e WHERE id = '{rid}';")
def begin(pid): return js(svc(f"SELECT public.begin_asaas_charge_reconciliation('{STORE}', $i${pid}$i$);"))
def apply_snap(pid, snapshot, revision): return js(svc(f"SELECT public.apply_asaas_charge_provider_snapshot('{STORE}', $i${pid}$i$, $j${json.dumps(snapshot)}$j$::jsonb, {revision});"))


def setup():
    """Replica with 0092-0100 and the applied 0101, exactly as scripts/test-asaas-charge-issue-db.py builds it."""
    h.setup()
    p = h.apply(); assert p.returncode == 0, p.stderr
    p = h.runtext(PG, f.SQL.read_text()); assert p.returncode == 0, p.stderr
    su("""ALTER TABLE public.orders ALTER COLUMN id SET DEFAULT gen_random_uuid(),
        ADD COLUMN customer_name text NOT NULL DEFAULT '', ADD COLUMN subtotal numeric, ADD COLUMN delivery_fee numeric DEFAULT 0,
        ADD COLUMN order_source text NOT NULL DEFAULT 'store', ADD COLUMN is_guest_order boolean NOT NULL DEFAULT false, ADD COLUMN notes text;""")
    owner = su("SELECT relowner::regrole FROM pg_class WHERE oid = 'public.store_charges'::regclass;")
    su(f"ALTER TABLE public.orders OWNER TO {owner};")
    f.fixture(f"""INSERT INTO public.store_asaas_accounts(id, store_id, environment, status, asaas_account_id, wallet_id, encrypted_api_key, api_key_fingerprint, webhook_token_hash,
        commercial_status, bank_account_status, document_status, general_approval_status)
      VALUES('{ACC}','{STORE}','sandbox','active','{PACC}','wallet-one','enc-one','sha256:{'1'*64}','{f.H1}','APPROVED','APPROVED','APPROVED','APPROVED');
      INSERT INTO public.store_asaas_customers(id, store_id, environment, store_asaas_account_id, cpf_cnpj_normalized, asaas_customer_id, name, reservation_state, external_reference)
      VALUES('{PAYER}','{STORE}','sandbox','{ACC}','52998224725','{CUS}','Synthetic payer one','linked','sd_customer_{PAYER}');""")
    p = h.runtext(PG, APPLIED_0101.read_text()); assert p.returncode == 0, p.stderr     # migration 0101, exactly as applied


def main():
    setup()
    text = SQL.read_text()
    code = h.re.sub(r'--[^\n]*', '', text)

    # ---------------- A. State before 0102: the production failure, reproduced ----------------
    old_charge, _ = i.new_claimed()
    old_pay = i.payment(old_charge)                                   # earlier id format
    record(i.complete(old_charge, 1, old_pay)['state'] == 'linked', 'A01 before 0102: a payment with the earlier id format links')
    stuck, _ = i.new_claimed()                                        # stands for the existing charge
    new_pay = i.payment(stuck, id=NEW_ID)
    r = i.complete(stuck, 1, new_pay)
    record(r['state'] == 'reconciliation_required' and i.ch(stuck, 'reservation_state, status, last_error_code, asaas_payment_id IS NULL') == 'unknown|creating|RESULT_UNKNOWN|t',
           'A02 before 0102: the same coherent payment with the new id format is refused as incomplete evidence (the real incident)', r)
    r = f.rec('PAYMENT_CREATED', i.event_payload(new_pay), account=PACC, evid='evt_new_format&1')
    record(r['state'] == 'invalid_event' and f.count() == 0, 'A03 before 0102: a notification carrying the new id format is refused and nothing is stored', r)
    held = f.rec('PAYMENT_CREATED', None, account=PACC, evid='evt_without_payment&1')   # what the deployed handler stores when it cannot read the id
    held_out = f.proc(held['eventRowId']) if held.get('eventRowId') else None
    held_before = evrow(held['eventRowId'])
    record(held['state'] == 'recorded' and su(f"SELECT (payment_id IS NULL)::text FROM {E} WHERE id = '{held['eventRowId']}';") == 'true',
           'A04 before 0102: an event stored without its payment keeps no payment id (' + f.ev(held['eventRowId']) + ')', (held, held_out))
    stuck_before, old_before = one(stuck), one(old_charge)

    # ---------------- B. The proposal text, conferences, fail-closed, reversal ----------------
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text + ROLLBACK.read_text() + PRE.read_text() + POST.read_text(), h.re.I),
           'B01 no nominal reference to the platform-managed roles, comments included')
    outside = h.re.sub(r'\$\$.*?\$\$', '', code, flags=h.re.S)
    record(not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT)|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER|\b(GRANT|REVOKE)\b', code, h.re.I | h.re.M)
           and not h.re.search(r'\b(INSERT\s+INTO|UPDATE\s+public|DELETE\s+FROM|TRUNCATE|DROP\s+(TABLE|FUNCTION|TRIGGER|COLUMN|POLICY|INDEX)|CREATE\s+(TABLE|TRIGGER|POLICY|INDEX)|ALTER\s+FUNCTION)\b', outside, h.re.I)
           and len(h.re.findall(r'\bDROP\s+CONSTRAINT\b', outside)) == 2 and len(h.re.findall(r'\bADD\s+CONSTRAINT\b', outside)) == 2
           and len(h.re.findall(r'CREATE OR REPLACE FUNCTION', outside)) == 4 and len(h.re.findall(r'ALTER\s+TABLE', outside)) == 2,
           'B02 only 2 constraint replacements and 4 function replacements: no transaction control, role, owner, grant, revoke, data statement, drop or creation of anything else')
    applied = {'0100': f.SQL.read_text(), '0101': APPLIED_0101.read_text()}
    same = True
    for block in h.re.findall(r'CREATE OR REPLACE FUNCTION public\.\w+\(.*?\n(?:END; \$\$;)\n', text, h.re.S):
        original = block.replace('CREATE OR REPLACE FUNCTION', 'CREATE FUNCTION', 1).replace(NEW_P, OLD_P)
        same = same and block.count(NEW_P) == 1 and any(original in body for body in applied.values())
    record(same, 'B03 each function text equals the applied migration text with the single pattern substitution')
    rc, bad, n, err = h.conference(PRE)
    record(rc == 0 and n == 9 and not ({'P01', 'P02', 'P03', 'P06', 'P07'} & set(bad)),
           'B04 pre-application conference: the structural rows hold on the replica (rows naming hosted data are conferred on the hosted database)', (bad, n, err[-300:]))
    others, meta, struct, data, src_old = su(OTHERS), su(FOUR_META), su(STRUCT), su(DATA), su(FOUR_SRC)

    def variant(name, expect, new_text):
        p = h.runtext(PG, new_text)
        good = p.returncode != 0 and expect in p.stderr and su(FOUR_SRC) == src_old and OLD_P in su(CONS) and su(STRUCT) == struct and su(DATA) == data
        record(good, f'{name}: proposal refused ({expect}), full rollback', p.stderr.strip().replace('\n', ' ')[-300:] or 'applied')
    first = text.index("p_payment_id !~ '" + NEW_P)
    variant('B05 one function would keep the earlier pattern', 'ASAAS_0102_FUNCTION_VERIFICATION_FAILED', text[:first] + text[first:].replace(NEW_P, OLD_P, 1))
    variant('B06 one constraint would keep the earlier pattern', 'ASAAS_0102_CONSTRAINT_VERIFICATION_FAILED',
            text.replace(f"CHECK (payment_id IS NULL OR payment_id ~ '{NEW_P}')", f"CHECK (payment_id IS NULL OR payment_id ~ '{OLD_P}')"))
    variant('B07 a browser role would execute one of the functions', 'ASAAS_0102_FUNCTION_VERIFICATION_FAILED',
            text.replace('-- 3. FAIL CLOSED', 'GRANT EXECUTE ON FUNCTION public.begin_asaas_charge_reconciliation(uuid,text) TO authenticated;\n-- 3. FAIL CLOSED'))
    variant('B08 a wider pattern than approved (any printable character)', 'ASAAS_0102_FUNCTION_VERIFICATION_FAILED', text.replace('[A-Za-z0-9_]{6,64}', '[!-~]{6,64}'))
    su("CREATE FUNCTION public.replica_other_pattern() RETURNS text LANGUAGE sql AS $$ SELECT '^pay_[A-Za-z0-9]{6,64}$'::text $$;")
    variant('B09 an unexpected seventh object carrying the pattern', 'ASAAS_0102_PRESTATE_UNEXPECTED_PATTERN', text)
    su("DROP FUNCTION public.replica_other_pattern();")
    others, struct = su(OTHERS), su(STRUCT)

    p = h.runtext(PG, text)
    record(p.returncode == 0, 'B10 the proposal applies in one transaction by the non-superuser owner', p.stderr[-300:])
    record(su(OTHERS) == others and su(STRUCT) == struct and su(FOUR_META) == meta and su(DATA) == data,
           'B11 every other function, constraint, trigger, table, column, index, policy, owner, privilege and every row is byte-identical; the four functions keep owner, privileges, SECURITY DEFINER and search_path')
    record(su(FOUR_SRC) != src_old and NEW_P in su(CONS) and OLD_P not in su(CONS)
           and su("SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prosrc ~ 'pay_\\[A-Za-z0-9\\]';") == '0',
           'B12 the four functions and the two constraints carry the new pattern; the earlier one remains nowhere')
    rc, bad, n, err = h.conference(POST)
    record(rc == 0 and n == 9 and not ({'Q01', 'Q02', 'Q03', 'Q06', 'Q07'} & set(bad)), 'B13 post-application conference: the structural rows hold on the replica', (bad, n, err[-300:]))
    p = h.runtext(PG, text)
    record(p.returncode != 0 and 'ASAAS_0102_PRESTATE_FUNCTION_MISMATCH' in p.stderr, 'B14 applying it a second time is refused', p.stderr[-200:])
    record(one(stuck) == stuck_before and one(old_charge) == old_before and evrow(held['eventRowId']) == held_before,
           'B15 the inconclusive charge, the linked charge and the stored event are untouched by the application')
    p = h.runtext(PG, ROLLBACK.read_text())
    record(p.returncode == 0 and su(FOUR_SRC) == src_old and OLD_P in su(CONS) and NEW_P not in su(CONS) and su(OTHERS) == others and su(STRUCT) == struct and su(DATA) == data,
           'B16 reversal (no new-format id stored yet) restores the exact earlier functions and constraints and nothing else', p.stderr[-300:])
    p = h.runtext(PG, text)
    record(p.returncode == 0 and su(FOUR_META) == meta, 'B17 and the proposal applies again from that state', p.stderr[-300:])

    # ---------------- C. Formats: earlier accepted, new accepted, invalid refused ----------------
    def con(table, column, row_id, value):
        return run('nobody', f"SET session_replication_role = replica; UPDATE public.{table} SET {column} = $i${value}$i$ WHERE id = '{row_id}';")
    bad_c = [v for v in INVALID if con('store_charges', 'asaas_payment_id', old_charge, v).returncode == 0]
    bad_e = [v for v in INVALID if con('asaas_financial_webhook_events', 'payment_id', held['eventRowId'], v).returncode == 0]
    record(not bad_c and not bad_e and one(old_charge) == old_before and evrow(held['eventRowId']) == held_before,
           f'C01 both constraints refuse {len(INVALID)} invalid ids (short, long, upper-case prefix, other separators, spaces, other characters, empty)', (bad_c, bad_e))
    su("BEGIN; SET LOCAL session_replication_role = replica; "
       f"UPDATE public.store_charges SET asaas_payment_id = 'pay_9_zz99zz99zz99zz' WHERE id = '{old_charge}'; UPDATE public.store_charges SET asaas_payment_id = 'pay_' || repeat('a', 64) WHERE id = '{old_charge}'; "
       f"UPDATE public.store_charges SET asaas_payment_id = 'pay_abc123' WHERE id = '{old_charge}'; UPDATE public.asaas_financial_webhook_events SET payment_id = 'pay_9_zz99zz99zz99zz' WHERE id = '{held['eventRowId']}'; ROLLBACK;")
    record(one(old_charge) == old_before, 'C02 both constraints accept the earlier format, the new format and the two length limits (6 and 64); probe rolled back')
    fn_bad = []
    for v in INVALID:
        if begin(v)['state'] != 'invalid_request': fn_bad.append(('begin', v))
        if apply_snap(v, dict(i.event_payload(old_pay), id=v), 1)['state'] != 'invalid_snapshot': fn_bad.append(('apply', v))
        if v and js(svc(f.rec_sql('PAYMENT_CREATED', dict(i.event_payload(old_pay), id=v), account=PACC)))['state'] != 'invalid_event': fn_bad.append(('record', v))
    record(not fn_bad and f.count() == 1, f'C03 reconciliation start, official state and notification storage refuse the same {len(INVALID)} invalid ids and store nothing', fn_bad)
    # ---------------- D. The existing-charge case: reconciliation by the same official evidence ----------------
    done = i.complete(stuck, 1, new_pay)
    record(done == {'state': 'linked', 'chargeId': stuck, 'paymentId': NEW_ID, 'reconcile': False, 'pendingEvents': 0}
           and i.ch(stuck, 'reservation_state, status, provider_status, asaas_payment_id, invoice_url, bank_slip_url, last_error_code IS NULL, original_value') ==
               f"linked|pending|PENDING|{NEW_ID}|{new_pay['invoiceUrl']}|{new_pay['bankSlipUrl']}|t|10.00",
           'D01 after 0102 the inconclusive charge links with the very same evidence refused before: id stored as received, terms unchanged', done)
    record(su(f"SELECT concat_ws('|', (SELECT count(*) FROM {T} WHERE order_id = (SELECT order_id FROM {T} WHERE id = '{stuck}')), (SELECT count(*) FROM {i.G} WHERE store_charge_id = '{stuck}'), (SELECT count(*) FROM {T} WHERE asaas_payment_id = '{NEW_ID}'));") == '1|1|1',
           'D02 no new charge, order or issue authorization was created: one charge for the order, the one consumed authorization, one row with that payment id')
    line, bar = '1' * 47, '2' * 44
    s = i.slip(stuck, NEW_ID, line, bar)
    record(s['state'] == 'stored' and s['hasIdentificationField'] and s['hasBarCode'] and i.ch(stuck, 'identification_field, bar_code') == f'{line}|{bar}', 'D03 digitable line and bar code are stored for the new-format payment', s)
    record(i.complete(stuck, 1, new_pay)['state'] == 'existing' and i.complete(stuck, 1, dict(new_pay, id=NEW_ID2))['state'] == 'identity_conflict',
           'D04 repeating the conclusion is idempotent; another id for the same charge is an identity conflict')
    probe, _ = i.new_claimed()
    r = [i.complete(probe, 1, i.payment(probe, id=v))['state'] for v in INVALID]
    record(set(r) == {'reconciliation_required'} and i.ch(probe, 'reservation_state, asaas_payment_id IS NULL') == 'unknown|t', 'D05 linking refuses every invalid id as incomplete evidence: never linked, never blocked', r)
    record(i.complete(probe, 1, i.payment(probe))['state'] == 'linked', 'D06 and that same charge then links with a valid id of the earlier format')
    other, _ = i.new_claimed()
    r = i.complete(other, 1, i.payment(other, id=NEW_ID))
    record(r['state'] == 'administrative_review_required' and i.ch(other, 'reservation_state, last_error_code') == 'blocked|IDENTITY_CONFLICT', 'D07 the same new-format payment can never be linked to a second charge', r)
    r = i.complete(other, 1, i.payment(other, id=NEW_ID2))
    record(r['state'] == 'administrative_review_required', 'D08 a blocked charge stays blocked', r)

    # ---------------- E. Webhooks and official reconciliation with the new format ----------------
    r = f.rec('PAYMENT_CREATED', i.event_payload(new_pay), account=PACC, evid='evt_new_format&1')
    out = f.proc(r['eventRowId'])
    record(r['state'] == 'recorded' and out['state'] in ('processed', 'ignored', 'final') and su(f"SELECT payment_id FROM {E} WHERE id = '{r['eventRowId']}';") == NEW_ID,
           'E01 the notification refused before 0102, delivered again by the provider with its original content, is stored with its payment id and processed', (r, out))
    again = f.rec('PAYMENT_CREATED', i.event_payload(new_pay), account=PACC, evid='evt_new_format&1')
    record(again['state'] == 'duplicate' and f.count(f"event_id = 'evt_new_format&1'") == 1, 'E02 a repeated delivery of the same event is a duplicate (idempotent)', again)
    forged = f.rec('PAYMENT_CONFIRMED', i.event_payload(dict(new_pay, status='CONFIRMED')), account=PACC, evid='evt_new_format&1')
    record(forged['state'] == 'identity_conflict', 'E03 the same event id with other content is an identity conflict', forged)
    conf = f.rec('PAYMENT_CONFIRMED', i.event_payload(dict(new_pay, status='CONFIRMED')), account=PACC, evid='evt_new_format&2', created='2027-01-05 10:05:00')
    out = f.proc(conf['eventRowId'])
    record(i.ch(stuck, 'status, provider_status, paid_value') == 'confirmed|CONFIRMED|10.00' and f.ev(conf['eventRowId'], 'processing_status') == 'processed',
           'E04 a confirmation event with the new-format id confirms the charge and records the paid amount', (out, i.ch(stuck, 'status, provider_status, paid_value')))
    t = begin(NEW_ID)
    snap = dict(i.event_payload(dict(new_pay, status='RECEIVED')), netValue='9.01', officialRefunds=None)
    a = apply_snap(NEW_ID, snap, t.get('revision', 0))
    record(t['state'] == 'ready' and a['state'] == 'reconciled' and i.ch(stuck, 'status, provider_status') == 'settled|RECEIVED',
           'E05 official reconciliation (revision, official state) works with the new-format id', (t, a))
    stale = apply_snap(NEW_ID, snap, t['revision'] - 1)
    record(stale['state'] != 'reconciled' and begin(NEW_ID2)['state'] == 'charge_not_linked', 'E06 a stale revision is still refused and an unknown new-format id is not linked', stale)
    t_old = begin(old_pay['id'])
    a_old = apply_snap(old_pay['id'], dict(i.event_payload(dict(old_pay, status='CONFIRMED')), officialRefunds=None), t_old.get('revision', 0))
    record(t_old['state'] == 'ready' and a_old['state'] == 'reconciled' and i.ch(old_charge, 'status') == 'confirmed', 'E07 the earlier id format keeps working through events and official reconciliation', (t_old, a_old))
    wrong_store = js(svc(f"SELECT public.begin_asaas_charge_reconciliation('{h.STORE2}', '{NEW_ID}');"))
    record(wrong_store['state'] in ('forbidden', 'charge_not_linked'), 'E08 another store cannot start a reconciliation for that payment (isolation preserved)', wrong_store)
    p = run('authenticator', f"SET ROLE authenticated; SELECT public.begin_asaas_charge_reconciliation('{STORE}', '{NEW_ID}');")
    q = run('authenticator', f"SET ROLE anon; SELECT public.complete_asaas_charge_send('{MASTER}','{STORE}','sandbox','{ACC}','{stuck}',gen_random_uuid(),'x',1,'{{}}'::jsonb);")
    record(p.returncode != 0 and 'permission denied' in p.stderr and q.returncode != 0 and 'permission denied' in q.stderr, 'E09 browser roles still cannot execute the replaced functions')

    # ---------------- F. Events held because of the earlier validation ----------------
    rec = f.recover(held=True)
    record(evrow(held['eventRowId']) == held_before or su(f"SELECT concat_ws('|', payment_id IS NULL, payload_sanitized->'payment' = 'null'::jsonb, payload_hash) FROM {E} WHERE id = '{held['eventRowId']}';").startswith('t|t|'),
           'F01 recovery never invents a payment for an event stored without one: its payment id and stored content stay empty and its hash is unchanged', rec)
    record(su(f"SELECT concat_ws('|', processing_status, payment_id IS NULL) FROM {E} WHERE id = '{held['eventRowId']}';").endswith('|t') and i.ch(stuck, 'status') == 'settled',
           'F02 that event changes no charge; the charge state came only from authentic events and the official state (' + f.ev(held['eventRowId']) + ')')

    # ---------------- G. Reversal guard and final state ----------------
    p = h.runtext(PG, ROLLBACK.read_text())
    record(p.returncode != 0 and 'ASAAS_0102_ROLLBACK_WOULD_INVALIDATE_HISTORY' in p.stderr and NEW_P in su(CONS), 'G01 once a new-format id is stored the reversal is refused and nothing changes', p.stderr[-200:])
    record(su(OTHERS) == others and su(STRUCT) == struct and su(FOUR_META) == meta, 'G02 after the whole flow every other object is still byte-identical')
    record(su("SELECT string_agg(DISTINCT concat_ws('|', status, payment_status, coalesce(payment_method, 'none')), ',') FROM public.orders;") == 'pending|pending|none',
           'G03 no order had its status, payment status or payment means changed')

    total = len(h.RESULTS); ok = sum(1 for g, _ in h.RESULTS if g)
    print(f'\n{ok}/{total} checks passed')
    sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
