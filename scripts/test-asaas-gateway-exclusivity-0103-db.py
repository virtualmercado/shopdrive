"""Asaas Phase 6.4.1, proposed migration 0103 (per-order exclusivity between Asaas and the existing gateways).
Disposable localhost PostgreSQL only, replica of the hosted roles with 0092-0102 applied, synthetic data.
No hosted database, credential, gateway call or real record. Nothing here applies the proposal anywhere else.
Focused on: both directions, every charge and attempt state, real concurrency, double clicks, isolation, preservation, reversal,
and the order authorization required by the boleto and InfinitePay claim.
"""
import hashlib, importlib.util, json, sys, threading, time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase641-migration-0103-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phase641-migration-0103-rollback.sql'
PRE = ROOT / 'docs/asaas-phase641-0103-pre-conference.sql'
POST = ROOT / 'docs/asaas-phase641-0103-post-conference.sql'
MIG = ROOT / 'drizzle/migrations'
SPEC = importlib.util.spec_from_file_location('p0102', ROOT / 'scripts/test-asaas-payment-id-0102-db.py')
p2 = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(p2)
i, h = p2.i, p2.h
PG, record, su, run, svc, js = h.PG, h.record, h.su, h.run, h.svc, h.js
STORE, MASTER, ACC, PAYER = i.STORE, i.MASTER, i.ACC, i.PAYER
STORE2 = '22222222-2222-4222-8222-222222222222'
SCOPE = f"'{STORE}','sandbox','{ACC}'"
T, AT = 'public.store_charges', 'public.checkout_payment_attempts'
HOSTED = {'claim_checkout_payment': '818644d27aa7d2f5f648f51c622fe160', 'reserve_asaas_charge': 'f553768beea2b8da801b66ddb745bc81',
          'claim_asaas_charge_send': 'd424046dbf1fc9bae2c57e29c87245c9', 'apply_checkout_payment_result': 'df948adf25a5d2449bb46088006200e8',
          'record_checkout_payment_result': '9755a97cca6cf73fafa7872b898d3c9a', 'expire_abandoned_checkout_attempts': '96b7534350a62cea36480b20537bc147'}
THREE = "'claim_checkout_payment','reserve_asaas_charge','claim_asaas_charge_send','expire_abandoned_checkout_attempts'"   # the replaced functions (four since the refinement)
FOUR = THREE + ",'claim_order_legacy_gateway_issue'"
CONFLICT = 'order_gateway_conflict'
ERRS = []


def md5s(names): return su(f"SELECT string_agg(proname || ':' || md5(prosrc), ',' ORDER BY proname) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ({names});")
OTHERS = ("SELECT md5(string_agg(p.oid::regprocedure::text || md5(p.prosrc) || p.prosecdef::text || coalesce(p.proconfig::text, '') || p.proowner::text || coalesce(p.proacl::text, ''), ',' ORDER BY p.oid::regprocedure::text)) "
          f"FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname NOT IN ({FOUR});")
META = ("SELECT string_agg(p.proname || p.prosecdef::text || p.proconfig::text || p.proowner::text || coalesce(p.proacl::text, '') || pg_get_function_arguments(p.oid) || pg_get_function_result(p.oid), ',' ORDER BY p.proname) "
        f"FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ({THREE});")
def fixture(q): return su('SET session_replication_role = replica; ' + q)
def grab(name, start, end):
    t = (MIG / name).read_text(); a = t.index(start); return t[a:t.index(end, a) + len(end)]
def out(pr):
    """First JSON object printed by a call (a transaction may also print the result of pg_sleep)."""
    ERRS.append(pr.stderr)
    for line in pr.stdout.splitlines():
        if line.startswith('{'): return json.loads(line)
    return {'state': 'ERROR', 'error': pr.stderr.strip().replace('\n', ' ')[-300:]}
def one(q): return su(q)
def order(method='pix', total='10.00', store=STORE, guest=False, assoc=True):
    o = su(f"INSERT INTO public.orders(store_owner_id, total_amount, status, payment_status, payment_method, customer_name, customer_email, is_guest_order) "
           f"VALUES('{store}', {total}, 'pending', 'pending', {'NULL' if method is None else chr(39) + method + chr(39)}, 'Synthetic buyer', 'buyer@example.invalid', {str(guest).lower()}) RETURNING id;")
    if assoc and store == STORE:
        fixture(f"INSERT INTO public.asaas_order_payer_associations(store_id, environment, store_asaas_account_id, store_asaas_customer_id, order_id, authorized_by) "
                f"VALUES('{STORE}','sandbox','{ACC}','{PAYER}','{o}','{MASTER}');")
    return o
def reserve_q(o): return f"SELECT public.reserve_asaas_charge('{MASTER}',{SCOPE},'{PAYER}','{o}',current_date + 5);"
def reserve(o): return out(svc(reserve_q(o)))
def claim_q(o, method='pix', gateway='mercadopago', user=STORE, token=None, status=False):
    return (f"SELECT public.claim_checkout_payment('{o}'::uuid, {'NULL' if user is None else chr(39) + user + chr(39)}::uuid, "
            f"{'NULL' if token is None else chr(39) + token + chr(39)}::text, '{method}', '{gateway}', {str(status).lower()});")
def claim(o, **k): return out(svc(claim_q(o, **k)))
def gate_q(o, gw='mercadopago_boleto', user=STORE, token=None):
    return (f"SELECT public.claim_order_legacy_gateway_issue('{o}'::uuid, {'NULL' if user is None else chr(39) + user + chr(39)}::uuid, "
            f"{'NULL' if token is None else chr(39) + token + chr(39)}::text, '{gw}');")
def gate(o, gw='mercadopago_boleto', **k): return out(svc(gate_q(o, gw, **k)))
def attempts(o, cols='count(*)'): return su(f"SELECT {cols} FROM {AT} WHERE order_id = '{o}';")
def charges(o): return su(f"SELECT count(*) FROM {T} WHERE order_id = '{o}';")
def attempt(o, state, token='x' * 64, gateway=None):
    return su(f"INSERT INTO {AT}(store_owner_id, token_hash, order_id, state, gateway) SELECT store_owner_id, '{token}', id, '{state}', "
              f"{'NULL' if gateway is None else chr(39) + gateway + chr(39)} FROM public.orders WHERE id = '{o}' RETURNING id;")
def refused(pr): return pr.returncode != 0 and CONFLICT in pr.stderr
def charge_in(state):
    """A synthetic order with an Asaas charge taken to the given situation through the real functions (financial status by fixture)."""
    o = order(); r = reserve(o); assert r['state'] == 'reserved', r
    c = r['chargeId']
    if state == 'reserved': return o, c
    if state == 'reservation expired': i.expire(c); return o, c
    a = js(i.authorize(c)); assert i.claim(c, a['authorizationId'])['state'] == 'claimed'
    if state == 'sending': return o, c
    if state == 'unknown': assert i.unknown(c)['state'] == 'reconciliation_required'; return o, c
    if state == 'blocked': assert i.complete(c, 2, None)['state'] == 'administrative_review_required'; return o, c
    assert i.complete(c, 1, i.payment(c))['state'] == 'linked'
    paid = {'confirmed': '10.00', 'settled': '10.00', 'refunded': '10.00'}.get(state)
    if state != 'linked':
        extra = ", refunded_value = 10.00, refunded_at = now()" if state == 'refunded' else ''
        fixture(f"UPDATE {T} SET status = '{state}', paid_value = {paid or 'NULL'}{extra} WHERE id = '{c}';")
    return o, c


def race(calls, delays=None):
    """Each call in its own connection and transaction, released together. Returns (result, seconds) in order."""
    res = [None] * len(calls); gate_ = threading.Barrier(len(calls))
    def go(n, q):
        gate_.wait(); time.sleep((delays or [0] * len(calls))[n]); t0 = time.time(); res[n] = (out(svc(q)), time.time() - t0)
    th = [threading.Thread(target=go, args=(n, q)) for n, q in enumerate(calls)]
    [t.start() for t in th]; [t.join() for t in th]
    return res


def setup():
    p2.setup()
    pr = h.runtext(PG, (MIG / '0102_asaas_phase63_payment_id_format.sql').read_text()); assert pr.returncode == 0, pr.stderr
    owner = su("SELECT relowner::regrole FROM pg_class WHERE oid = 'public.store_charges'::regclass;")
    # The checkout side of the hosted schema: only what the functions under test read or write. Function texts come from the applied migrations.
    su("""ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS customer_email text, ADD COLUMN IF NOT EXISTS customer_phone text,
        ADD COLUMN IF NOT EXISTS pix_qr_code text, ADD COLUMN IF NOT EXISTS pix_qr_code_base64 text, ADD COLUMN IF NOT EXISTS pix_expires_at timestamptz;
      ALTER TABLE public.checkout_payment_attempts ADD COLUMN IF NOT EXISTS id uuid DEFAULT gen_random_uuid(), ADD COLUMN IF NOT EXISTS store_owner_id uuid,
        ADD COLUMN IF NOT EXISTS customer_id uuid, ADD COLUMN IF NOT EXISTS token_hash text, ADD COLUMN IF NOT EXISTS expires_at timestamptz NOT NULL DEFAULT (now() + interval '24 hours'),
        ADD COLUMN IF NOT EXISTS intent jsonb, ADD COLUMN IF NOT EXISTS gateway text, ADD COLUMN IF NOT EXISTS external_payment_id text, ADD COLUMN IF NOT EXISTS qr_code text,
        ADD COLUMN IF NOT EXISTS qr_code_base64 text, ADD COLUMN IF NOT EXISTS pix_expires_at timestamptz, ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now(),
        ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();
      CREATE UNIQUE INDEX IF NOT EXISTS replica_attempt_order ON public.checkout_payment_attempts(order_id);
      ALTER TABLE public.pix_payments ADD COLUMN IF NOT EXISTS id uuid DEFAULT gen_random_uuid(), ADD COLUMN IF NOT EXISTS store_owner_id uuid, ADD COLUMN IF NOT EXISTS gateway text,
        ADD COLUMN IF NOT EXISTS external_payment_id text, ADD COLUMN IF NOT EXISTS amount numeric, ADD COLUMN IF NOT EXISTS qr_code text, ADD COLUMN IF NOT EXISTS qr_code_base64 text,
        ADD COLUMN IF NOT EXISTS expires_at timestamptz, ADD COLUMN IF NOT EXISTS paid_at timestamptz, ADD COLUMN IF NOT EXISTS updated_at timestamptz DEFAULT now();
      CREATE TABLE IF NOT EXISTS public.order_stock_movements(order_id uuid, kind text);
      CREATE TABLE IF NOT EXISTS public.order_items(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), order_id uuid);
      CREATE SCHEMA IF NOT EXISTS extensions;   -- on the hosted database pgcrypto lives in this schema
      CREATE FUNCTION extensions.gen_random_bytes(integer) RETURNS bytea LANGUAGE sql AS 'SELECT public.gen_random_bytes($1)';
      ALTER TABLE public.checkout_payment_attempts ENABLE ROW LEVEL SECURITY; ALTER TABLE public.pix_payments ENABLE ROW LEVEL SECURITY;
      ALTER TABLE public.boleto_payments ENABLE ROW LEVEL SECURITY; ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;""")
    fns = [grab('0070_secure_checkout_attempts.sql', 'CREATE FUNCTION public.authorize_checkout_payment(', 'TO service_role;'),
           grab('0072_checkout_payment_recovery_guards.sql', 'CREATE FUNCTION public.authorize_checkout_payment_status(', 'TO service_role;'),
           grab('0070_secure_checkout_attempts.sql', 'CREATE FUNCTION public.claim_checkout_payment(', 'TO service_role;'),
           grab('0072_checkout_payment_recovery_guards.sql', 'CREATE OR REPLACE FUNCTION public.claim_checkout_payment(', 'END $$;'),
           grab('0070_secure_checkout_attempts.sql', 'CREATE FUNCTION public.record_checkout_payment_result(', 'TO service_role;'),
           grab('0070_secure_checkout_attempts.sql', 'CREATE FUNCTION public.apply_checkout_payment_result(', 'TO service_role;')]
    su("ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS card_payment_id text, ADD COLUMN IF NOT EXISTS pix_payment_id uuid;")
    fns.append(grab('0073_expire_abandoned_checkout_attempts.sql', 'CREATE FUNCTION public.expire_abandoned_checkout_attempts(', 'TO service_role;'))   # existing hourly job
    fns.append(grab('0070_secure_checkout_attempts.sql', 'CREATE FUNCTION public.guard_checkout_payment_stock()', 'guard_checkout_payment_stock();'))   # existing order guard (function and trigger)
    su('\n'.join(fns))
    su(f"""DO $$ DECLARE r record; BEGIN
        FOR r IN SELECT p.oid::regprocedure AS sig FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname ~ 'checkout_(payment|attempts)' LOOP
          EXECUTE format('ALTER FUNCTION %s OWNER TO {owner}', r.sig); END LOOP;
        FOR r IN SELECT c.oid::regclass AS t FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
                 AND c.relname IN ('orders','checkout_payment_attempts','pix_payments','boleto_payments','order_stock_movements') LOOP
          EXECUTE format('ALTER TABLE %s OWNER TO {owner}', r.t); END LOOP; END $$;
      GRANT USAGE ON SCHEMA extensions TO PUBLIC;
      INSERT INTO auth.users VALUES('{STORE2}') ON CONFLICT DO NOTHING; INSERT INTO public.profiles(id) VALUES('{STORE2}') ON CONFLICT DO NOTHING;""")


def main():
    setup()
    text = SQL.read_text(); code = h.re.sub(r'--[^\n]*', '', text)

    # ---------------- A. Replica fidelity, proposal text, conferences, fail-closed ----------------
    live = dict(x.split(':') for x in md5s(','.join("'" + k + "'" for k in HOSTED)).split(','))
    record(live == HOSTED, 'A01 the six replica functions (checkout claim/record/apply, abandoned-attempt expiration, Asaas reserve/send claim) have the exact bodies read on the hosted database', live)
    outside = h.re.sub(r'\$\$.*?\$\$', '', code, flags=h.re.S)
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text + ROLLBACK.read_text() + PRE.read_text() + POST.read_text(), h.re.I)
           and not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT|TABLE|FUNCTION)|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER', code, h.re.I | h.re.M)
           and not h.re.search(r'\b(INSERT\s+INTO|UPDATE\s+public|DELETE\s+FROM|TRUNCATE|DROP\s|CREATE\s+(TABLE|TRIGGER|POLICY|INDEX))', outside, h.re.I)
           and len(h.re.findall(r'CREATE OR REPLACE FUNCTION', outside)) == 4 and len(h.re.findall(r'CREATE FUNCTION', outside)) == 1
           and len(h.re.findall(r'\bGRANT\b', outside)) == 1 and len(h.re.findall(r'\bREVOKE\b', outside)) == 1,
           'A02 only 4 function replacements and 1 new function with its own revoke/grant: no table, column, constraint, trigger, policy, data statement, role or owner change')
    same = True
    for name, src, start, end in (('claim_checkout_payment', '0072_checkout_payment_recovery_guards.sql', 'CREATE OR REPLACE FUNCTION public.claim_checkout_payment(', 'END $$;'),
                                  ('reserve_asaas_charge', '0098_asaas_phase61_charge_reservation.sql', 'CREATE OR REPLACE FUNCTION public.reserve_asaas_charge(', 'END; $$;'),
                                  ('claim_asaas_charge_send', '0101_asaas_phase63_charge_issue.sql', 'CREATE FUNCTION public.claim_asaas_charge_send(', 'END; $$;'),
                                  ('expire_abandoned_checkout_attempts', '0073_expire_abandoned_checkout_attempts.sql', 'CREATE FUNCTION public.expire_abandoned_checkout_attempts(', 'END $$;')):
        old = grab(src, start, end).splitlines(); a = text.index(f'CREATE OR REPLACE FUNCTION public.{name}('); new = text[a:text.index(end, a) + len(end)].splitlines()
        removed = [l for l in old[1:] if l not in new]; added = [l for l in new[1:] if l not in old]
        same = same and len(removed) <= 5 and len(added) <= 8 and all(('0103' in l or 'pg_advisory_xact_lock' in l or CONFLICT in l or 'store_charges c' in l or 'END IF;' in l
                                                                        or 'x.order_id' in l or 't.order_id' in l or 'gateway IS NULL' in l or 'desses dois meios' in l or 'included)' in l or 'emitida' in l or 'Tentativas' in l) for l in added)
    record(same, 'A03 each replaced function is the applied migration text plus only the marked 0103 lines (lock, refusal, state-independent conflict)')
    rc, bad, n, err = h.conference(PRE)
    record(rc == 0 and n == 9 and not ({'P01', 'P02', 'P03', 'P04', 'P05', 'P08'} & set(bad)),
           'A04 pre-application conference: the structural rows hold on the replica (rows naming hosted hashes are conferred on the hosted database)', (bad, n, err[-300:]))
    others, meta, struct = su(OTHERS), su(META), su(p2.STRUCT)

    def variant(name, expect, new_text=None, tamper=None, undo=None):
        if tamper: tamper()
        before = su(p2.STRUCT) + md5s(FOUR)
        pr = h.runtext(PG, new_text or text)
        record(pr.returncode != 0 and expect in pr.stderr and su(p2.STRUCT) + md5s(FOUR) == before, f'{name}: proposal refused ({expect}), full rollback',
               pr.stderr.strip().replace('\n', ' ')[-300:] or 'applied')
        if undo: undo()
    drift = grab('0072_checkout_payment_recovery_guards.sql', 'CREATE OR REPLACE FUNCTION public.claim_checkout_payment(', 'END $$;')
    variant('A05 the checkout claim differs from the homologated body', 'ASAAS_0103_PRECONDITION_FAILED',
            tamper=lambda: h.runtext(PG, drift.replace('BEGIN\n', 'BEGIN\n -- drift\n', 1)), undo=lambda: h.runtext(PG, drift))
    dual_o, dual_c = charge_in('reserved')
    variant('A06 an order already has an Asaas charge and a checkout attempt', 'ASAAS_0103_PREEXISTING_GATEWAY_CONFLICT',
            tamper=lambda: attempt(dual_o, 'ready'), undo=lambda: su(f"DELETE FROM {AT} WHERE order_id = '{dual_o}';"))
    variant('A07 signed-in users would execute the legacy claim', 'ASAAS_0103_GATE_FUNCTION_NOT_SAFE',
            text.replace('REVOKE ALL ON FUNCTION public.claim_order_legacy_gateway_issue(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;',
                         'REVOKE ALL ON FUNCTION public.claim_order_legacy_gateway_issue(uuid, uuid, text, text) FROM PUBLIC, anon;'))
    variant('A08 the Asaas reservation would not take the per-order lock', 'ASAAS_0103_FUNCTION_NOT_AS_EXPECTED',
            text.replace("  PERFORM pg_advisory_xact_lock(hashtextextended(p_order_id::text, 0));\n\n  -- FOR UPDATE", "\n  -- FOR UPDATE"))
    # The gap that exists today, reproduced before applying: the checkout authorizes a send for an order reserved by Asaas.
    gap = claim(dual_o)
    record(gap.get('charge') is True and charges(dual_o) == '1', 'A09 before 0103 (the gap): an order reserved by Asaas is still authorized for a checkout PIX send', gap)
    su(f"DELETE FROM {AT} WHERE order_id = '{dual_o}';")
    pr = h.runtext(PG, text)
    record(pr.returncode == 0, 'A10 the proposal applies in one transaction with every structural check passing', pr.stderr[-400:])
    rc, bad, n, err = h.conference(POST)
    record(rc == 0 and n == 8 and not ({'A01', 'A02', 'A03', 'A04', 'A07'} & set(bad)), 'A11 post-application conference: the structural rows hold on the replica', (bad, n, err[-300:]))
    record(su(OTHERS) == others and su(META) == meta and su(p2.STRUCT) == struct,
           'A12 every other function, and the owner, privileges, signature and settings of the three replaced ones, tables, constraints, triggers, indexes and policies are byte-identical')
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0103_PRECONDITION_FAILED' in pr.stderr, 'A13 a second application is refused', pr.stderr[-200:])

    # ---------------- B. Asaas first: no other gateway obtains an issue, whatever the charge became ----------------
    for n, state in enumerate(('reserved', 'reservation expired', 'sending', 'unknown', 'blocked', 'linked', 'confirmed', 'settled', 'overdue', 'cancelled', 'refunded'), 1):
        o, c = (dual_o, dual_c) if state == 'reserved' else charge_in(state)
        before = p2.one(c)
        a = svc(claim_q(o)); b = svc(claim_q(o, gateway='pagbank')); g1 = gate(o); g2 = gate(o, 'infinitepay')
        record(refused(a) and refused(b) and g1.get('state') == 'gateway_conflict' and g2.get('state') == 'gateway_conflict' and attempts(o) == '0' and p2.one(c) == before,
               f'B{n:02d} Asaas charge {state}: PIX (Mercado Pago, PagBank), legacy boleto and InfinitePay are all refused; no attempt is created; the charge is untouched',
               (a.stderr[-120:], b.stderr[-120:], g1, g2, attempts(o)))
    o, c = charge_in('linked'); su(f"UPDATE public.orders SET payment_method = 'cartao_credito' WHERE id = '{o}';")
    record(refused(svc(claim_q(o, method='cartao_credito'))) and refused(svc(claim_q(o, method='cartao_credito', status=True))) and attempts(o) == '0',
           'B12 Asaas charge linked: a card payment and a card status call are refused and create nothing')
    token = hashlib.sha256(b'guest').hexdigest()
    o, c = charge_in('linked'); fixture(f"UPDATE public.orders SET is_guest_order = true WHERE id = '{o}';"); attempt(o, 'ready', token)
    pr = svc(claim_q(o, user=None, token=token))
    record(refused(pr) and attempts(o, 'state') == 'ready', 'B13 visitor order holding a not-yet-sent attempt and an Asaas charge (forced by fixture): the visitor capability does not obtain a send',
           pr.stderr[-200:])
    fixture(f"UPDATE {AT} SET state = 'pending', gateway = 'mercadopago', external_payment_id = '123' WHERE order_id = '{o}';")
    s = claim(o, user=None, token=token, status=True)
    record(s.get('state') == 'pending' and s.get('charge') is False, 'B14 an attempt that was already sent keeps answering its status (never a new send), so its reconciliation is not broken', s)

    # ---------------- C. Other gateway first: Asaas neither reserves nor sends, whatever the record became ----------------
    states = ('ready', 'submitting', 'unknown', 'pending', 'approved', 'rejected', 'cancelled', 'expired')
    got = {}
    for st in states:
        o = order(); attempt(o, st); got[st] = (reserve(o).get('state'), charges(o))
    record(all(v == ('payment_conflict', '0') for v in got.values()), 'C01 checkout attempt in any of its 8 states (rejected, cancelled and expired included): no Asaas reservation', got)
    got = {}
    for st in ('pending', 'approved', 'expired', 'cancelled'):
        o = order(); fixture(f"INSERT INTO public.pix_payments(order_id, status) VALUES('{o}','{st}');"); got[st] = (reserve(o).get('state'), charges(o))
    record(all(v == ('payment_conflict', '0') for v in got.values()), 'C02 PIX payment record in any status (expired and cancelled included): no Asaas reservation', got)
    o = order(method='boleto'); fixture(f"INSERT INTO public.boleto_payments(order_id, status) VALUES('{o}','pending');")
    o2 = order(method='cartao_credito'); su(f"UPDATE public.orders SET card_payment_id = '987' WHERE id = '{o2}';")
    record((reserve(o).get('state'), reserve(o2).get('state'), charges(o), charges(o2)) == ('payment_conflict', 'payment_conflict', '0', '0'),
           'C03 legacy boleto record or card payment reference: no Asaas reservation')
    got = {}
    for gw in ('mercadopago_boleto', 'infinitepay'):
        o = order(method=None); row = one(f"SELECT md5(row_to_json(x)::text) FROM public.orders x WHERE id = '{o}';")
        g = gate(o, gw); got[gw] = (g.get('state'), attempts(o, "concat_ws('|', state, gateway = '" + gw + "', external_payment_id IS NULL, intent IS NULL, length(token_hash))"),
                                     one(f"SELECT md5(row_to_json(x)::text) FROM public.orders x WHERE id = '{o}';") == row, reserve(o).get('state'), charges(o))
    record(all(v == ('clear', 'ready|t|t|t|64', True, 'payment_conflict', '0') for v in got.values()),
           'C04 order without attempt claimed for the legacy boleto or InfinitePay: a reservation marked for that gateway is persisted before any send (order row unchanged) and Asaas is refused afterwards', got)
    o = order(); r = reserve(o); c = r['chargeId']; a = js(i.authorize(c)); attempt(o, 'rejected')
    s = i.claim(c, a['authorizationId'])
    record(s.get('state') == 'payment_conflict' and i.ch(c) == 'reserved|creating'
           and su(f"SELECT concat_ws('|', enabled, consumed_at IS NULL) FROM public.asaas_charge_send_authorizations WHERE id = '{a['authorizationId']}';") == 't|t',
           'C05 a record of another gateway appearing after the reservation (forced by fixture): the Asaas send claim is refused, the authorization is not consumed, nothing is sent', s)
    o = order(); r = reserve(o); c = r['chargeId']; a = js(i.authorize(c)); fixture(f"INSERT INTO public.pix_payments(order_id, status) VALUES('{o}','expired');")
    record(i.claim(c, a['authorizationId']).get('state') == 'payment_conflict' and i.ch(c) == 'reserved|creating', 'C06 the same with an expired PIX record: send claim refused')

    # ---------------- D. Real concurrency (separate connections and transactions) ----------------
    o = order(); r = race([reserve_q(o) + ' SELECT pg_sleep(1.5);', claim_q(o)], [0, 0.4])
    record(r[0][0].get('state') == 'reserved' and CONFLICT in r[1][0].get('error', '') and r[1][1] > 0.8 and attempts(o) == '0',
           f'D01 Asaas reservation still open in its transaction: the checkout waits for it ({r[1][1]:.2f}s) and is then refused', r)
    o = order(); r = race([claim_q(o) + ' SELECT pg_sleep(1.5);', reserve_q(o)], [0, 0.4])
    record(r[0][0].get('charge') is True and r[1][0].get('state') == 'payment_conflict' and r[1][1] > 0.8 and charges(o) == '0',
           f'D02 checkout claim still open in its transaction: the Asaas reservation waits for it ({r[1][1]:.2f}s) and is then refused', r)
    o = order(method='boleto'); r = race([gate_q(o) + ' SELECT pg_sleep(1.5);', reserve_q(o)], [0, 0.4])
    record(r[0][0].get('state') == 'clear' and r[1][0].get('state') == 'payment_conflict' and r[1][1] > 0.8 and charges(o) == '0',
           f'D03 legacy boleto claim still open: the Asaas reservation waits ({r[1][1]:.2f}s) and is refused', r)
    o = order(method='boleto'); r = race([reserve_q(o) + ' SELECT pg_sleep(1.5);', gate_q(o), gate_q(o, 'infinitepay')], [0, 0.4, 0.4])
    record(r[0][0].get('state') == 'reserved' and r[1][0].get('state') == r[2][0].get('state') == 'gateway_conflict' and min(r[1][1], r[2][1]) > 0.8 and attempts(o) == '0',
           f'D04 Asaas reservation still open: the legacy boleto and InfinitePay claims wait ({r[1][1]:.2f}s, {r[2][1]:.2f}s) and are refused; nothing is persisted', r)
    o = order(); res = reserve(o); c = res['chargeId']; a = js(i.authorize(c)); row = i.row(c)
    send_q = i.claim_sql(c, a['authorizationId'])
    r = race([send_q + ' SELECT pg_sleep(1.5);', claim_q(o), gate_q(o)], [0, 0.4, 0.4])
    record(r[0][0].get('state') == 'claimed' and CONFLICT in r[1][0].get('error', '') and r[2][0].get('state') == 'gateway_conflict' and min(r[1][1], r[2][1]) > 0.8 and attempts(o) == '0',
           f'D05 Asaas send claim (the step right before the provider call) still open: checkout and legacy wait ({r[1][1]:.2f}s, {r[2][1]:.2f}s) and are refused', r)
    wins = {'asaas': 0, 'other': 0}; ok = True; detail = []
    for n in range(16):
        o = order(); first = n % 2 == 0
        r = race([reserve_q(o), claim_q(o), gate_q(o), gate_q(o, 'infinitepay')], [0, 0.03, 0.03, 0.03] if first else [0.03, 0, 0, 0])
        ch, at = charges(o), attempts(o); asaas = r[0][0].get('state') == 'reserved'
        other = r[1][0].get('charge') is True or r[2][0].get('state') == 'clear' or r[3][0].get('state') == 'clear'
        good = (asaas != other) and ((ch, at) == (('1', '0') if asaas else ('0', '1')))
        if asaas: good = good and CONFLICT in r[1][0].get('error', '') and r[2][0].get('state') == r[3][0].get('state') == 'gateway_conflict'
        else: good = good and r[0][0].get('state') == 'payment_conflict'
        wins['asaas' if asaas else 'other'] += 1; ok = ok and good
        if not good: detail.append((n, ch, at, [x[0] for x in r]))
    record(ok and wins['asaas'] > 0 and wins['other'] > 0,
           f"D06 16 orders, each with Asaas reservation, checkout PIX, legacy boleto and InfinitePay fired together: exactly one side wins every time (Asaas {wins['asaas']}, others {wins['other']}), never both", detail)
    ok = True; detail = []
    for n in range(8):
        o = order(); r = race([claim_q(o), claim_q(o), claim_q(o)])
        sends = sum(1 for x in r if x[0].get('charge') is True); ok = ok and sends == 1 and attempts(o, 'state') == 'submitting'
        if sends != 1: detail.append([x[0] for x in r])
    record(ok, 'D07 triple simultaneous click on the checkout payment, 8 orders: exactly one send is authorized each time (idempotency preserved)', detail)
    ok = True; detail = []
    for n in range(8):
        o = order(); r = race([reserve_q(o), reserve_q(o), reserve_q(o)])
        st = sorted(x[0].get('state') for x in r); ok = ok and st == ['reservation_exists', 'reservation_exists', 'reserved'] and charges(o) == '1'
        if st.count('reserved') != 1: detail.append(st)
        c = [x[0] for x in r if x[0].get('state') == 'reserved'][0]['chargeId']; a = js(i.authorize(c)); q = i.claim_sql(c, a['authorizationId'])
        r = race([q, q, q]); st = sorted(x[0].get('state') for x in r); ok = ok and st.count('claimed') == 1
        if st.count('claimed') != 1: detail.append(st)
    record(ok, 'D08 triple simultaneous Asaas reservation and triple simultaneous send claim, 8 orders: exactly one reservation and exactly one send claim each time', detail)
    record(not any('deadlock' in e.lower() for e in ERRS), 'D09 no deadlock was reported in any call of this run (single lock order: account scope, order lock, order row, attempt/charge)')

    # ---------------- E. Isolation and preservation ----------------
    o1, c1 = charge_in('linked'); o2 = order(); os2 = order(store=STORE2)
    a, b = claim(o2), claim(os2, user=STORE2)
    record(a.get('charge') is True and b.get('charge') is True and gate(order(store=STORE2, method='boleto'), user=STORE2).get('state') == 'clear',
           'E01 an Asaas charge of one order blocks only that order: another order of the same store and orders of another store pay normally', (a, b))
    o = order(method='pix')
    s1 = claim(o); s2 = claim(o)
    pr = svc(f"SELECT public.record_checkout_payment_result('{o}','pending','555','qr','b64', now() + interval '30 minutes'); SELECT public.apply_checkout_payment_result('{o}');")
    pr2 = svc(f"SELECT public.record_checkout_payment_result('{o}','approved','555'); SELECT public.apply_checkout_payment_result('{o}');")
    final = one(f"SELECT concat_ws('|', status, payment_status, pix_payment_status) FROM public.orders WHERE id = '{o}';")
    record(s1.get('state') == 'submitting' and s1.get('charge') is True and s1.get('idempotencyKey') == 'order-' + o and s2.get('charge') is False
           and pr.returncode == 0 and pr2.returncode == 0 and final == 'confirmed|approved|approved' and claim(o).get('state') == 'approved',
           'E02 order that never used Asaas: PIX claim, second click without a second send, same idempotency key, pending and approved results applied exactly as before', (s1, s2, pr.stderr[-200:], pr2.stderr[-200:], final))
    o = order(method='cartao_credito', guest=True, assoc=False); tk = hashlib.sha256(b'guest-two').hexdigest(); attempt(o, 'ready', tk)
    g = claim(o, method='cartao_credito', user=None, token=tk); bad = svc(claim_q(o, method='cartao_credito', user=None, token='0' * 64))
    record(g.get('charge') is True and bad.returncode != 0 and 'autorizado' in bad.stderr, 'E03 visitor order without Asaas: the capability token still authorizes the card payment and a wrong token is still refused', (g, bad.stderr[-150:]))
    o = order(method='boleto', guest=True, assoc=False); attempt(o, 'ready', tk[::-1]); KEEP = "concat_ws('|', id, token_hash, store_owner_id, customer_id IS NULL, intent IS NULL, external_payment_id IS NULL, expires_at)"; before = attempts(o, KEEP)
    record(gate(o).get('state') == 'clear' and gate(o).get('state') == 'clear' and attempts(o, KEEP) == before and attempts(o) == '1' and attempts(o, "state || '|' || gateway") == 'ready|mercadopago_boleto',
           'E04 checkout order claimed for the legacy boleto, twice: allowed both times, its existing attempt is reused (same row, token and content, now marked with that gateway, state unchanged) and nothing is duplicated')
    record(gate(o, 'asaas').get('state') == 'invalid_input' and gate('00000000-0000-4000-8000-000000000000').get('state') == 'not_found'
           and all(x.returncode != 0 and 'permission denied' in x.stderr for x in (run('authenticator', 'SET ROLE anon; ' + gate_q(o)), run('authenticator', 'SET ROLE authenticated; ' + gate_q(o)),
                                                                                    run('authenticator', 'SET ROLE anon; ' + claim_q(o)), run('authenticator', 'SET ROLE authenticated; ' + reserve_q(o)))),
           'E05 the legacy claim accepts only its two gateways and an existing order; visitors and signed-in users cannot execute it nor the three replaced functions')
    o, c = charge_in('linked')
    record(i.ch(c, 'reservation_state, status, asaas_payment_id IS NOT NULL') == 'linked|pending|t' and reserve(o).get('state') == 'existing',
           'E06 order that uses only Asaas: reservation, authorization, send claim and linking work as before; a new reservation only reports the existing charge')
    record(one("SELECT count(*) FROM (SELECT order_id FROM public.store_charges INTERSECT SELECT order_id FROM public.checkout_payment_attempts) x;") == '2'
           and one("SELECT string_agg(DISTINCT concat_ws('|', o.status, o.payment_status), ',') FROM public.orders o JOIN public.store_charges c ON c.order_id = o.id;") == 'pending|pending',
           'E07 across the whole run the only orders on both sides are the two forced by fixture (B13, C05); no function changed the status or payment status of an order with an Asaas charge')

    # ---------------- G. Refinement: InfinitePay authorization, legitimate attempts and recovery ----------------
    KEEP = "md5(row_to_json(checkout_payment_attempts)::text)"
    def sha(s): return hashlib.sha256(s.encode()).hexdigest()
    CUSTOMER, STRANGER = STORE2, '99999999-9999-4999-8999-999999999999'
    def guest_order(tok, method='pix', state='ready'):
        o = order(method=method, guest=True, assoc=False); attempt(o, state, sha(tok)); return o
    o = guest_order('visitor-one'); other = guest_order('visitor-two'); before = attempts(o, KEEP)
    bad = [gate(o, 'infinitepay', user=None, token=None), gate(o, 'infinitepay', user=None, token='0' * 64), gate(o, 'infinitepay', user=None, token=sha('visitor-two')),
           gate(o, 'infinitepay', user=None, token='visitor-one'), gate(o, 'infinitepay', user=STRANGER), gate(o, 'infinitepay', user=CUSTOMER)]
    record(all(b.get('state') == 'not_authorized' for b in bad) and attempts(o, KEEP) == before and attempts(other, "concat_ws('|', state, gateway IS NULL)") == 'ready|t',
           'G01 visitor order, InfinitePay: order id alone, wrong token, token of another order, raw token instead of its hash, unrelated signed-in user and another store owner are all refused; nothing is marked', bad)
    ok = gate(o, 'infinitepay', user=None, token=sha('visitor-one')); again = gate(o, 'infinitepay', user=None, token=sha('visitor-one'))
    record(ok.get('state') == 'clear' and again.get('state') == 'clear' and attempts(o) == '1' and attempts(o, "concat_ws('|', state, gateway, token_hash)") == 'ready|infinitepay|' + sha('visitor-one')
           and reserve(o).get('state') in ('payment_conflict', 'payer_not_found', 'not_found', 'association_required') and charges(o) == '0',
           'G02 visitor with the capability bound to the order: authorized without any account, the reservation is marked for InfinitePay; a retry after a failed link is authorized again on the same single record', (ok, again, reserve(o)))
    o = guest_order('visitor-old'); fixture(f"UPDATE {AT} SET expires_at = now() - interval '1 minute' WHERE order_id = '{o}';"); before = attempts(o, KEEP)
    o2 = order(method='pix', guest=True, assoc=False)
    r1, r2 = gate(o, 'infinitepay', user=None, token=sha('visitor-old')), gate(o2, 'infinitepay', user=None, token=sha('visitor-old'))
    record(r1.get('state') == 'not_authorized' and r2.get('state') == 'not_authorized' and attempts(o, KEEP) == before and attempts(o2) == '0',
           'G03 expired capability, or a visitor order that has no capability at all: refused, and no reservation record is created for it', (r1, r2))
    got = {}
    for who, uid in (('customer', CUSTOMER), ('store owner', STORE), ('administrator', MASTER), ('unrelated user', STRANGER), ('no identity', None)):
        o = order(method='cartao_credito', assoc=False); fixture(f"UPDATE public.orders SET customer_id = '{CUSTOMER}' WHERE id = '{o}';")
        got[who] = (gate(o, 'infinitepay', user=uid).get('state'), attempts(o, "count(*) || '|' || coalesce(max(state || '|' || gateway), '')"))
    record(got == {'customer': ('clear', '1|ready|infinitepay'), 'store owner': ('clear', '1|ready|infinitepay'), 'administrator': ('clear', '1|ready|infinitepay'),
                   'unrelated user': ('not_authorized', '0|'), 'no identity': ('not_authorized', '0|')},
           'G04 signed-in order, InfinitePay: its customer, the store owner and an administrator are authorized; an unrelated user or no identity is refused and nothing is created', got)
    o, c = charge_in('linked'); before = p2.one(c)
    r1, r2 = gate(o, 'infinitepay', user=STRANGER), gate(o, 'infinitepay', user=None, token='0' * 64)
    record(r1.get('state') == 'not_authorized' and r2.get('state') == 'not_authorized' and gate(o, 'infinitepay').get('state') == 'gateway_conflict' and attempts(o) == '0' and p2.one(c) == before,
           'G05 an unauthorized caller learns nothing about an Asaas charge (refused as unauthorized, not as conflict); the authorized caller gets the conflict and nothing is sent or written', (r1, r2))
    got = {}
    for st in ('submitting', 'unknown', 'pending', 'approved', 'rejected', 'cancelled', 'expired'):
        o = order(method='pix', assoc=False); attempt(o, st, gateway='mercadopago'); before = attempts(o, KEEP)
        got[st] = (gate(o, 'infinitepay').get('state'), gate(o).get('state'), attempts(o, KEEP) == before)
    o = order(method='pix', assoc=False); g1 = gate(o, 'infinitepay'); cross = gate(o); pix = svc(claim_q(o))
    record(all(v == ('gateway_conflict', 'gateway_conflict', True) for v in got.values()) and g1.get('state') == 'clear' and cross.get('state') == 'gateway_conflict'
           and pix.returncode != 0 and 'Gateway do pedido' in pix.stderr and attempts(o, "state || '|' || gateway") == 'ready|infinitepay',
           'G06 a record already handed to one gateway is never handed to another: PIX/card attempts in 7 states refuse both legacy gateways untouched, and an InfinitePay order refuses the boleto and the checkout PIX', (got, cross, pix.stderr[-120:]))
    abandoned, claimed, boleto = guest_order('left'), guest_order('paid-link'), guest_order('boleto-guest', method='boleto')
    c1, c2 = gate(claimed, 'infinitepay', user=None, token=sha('paid-link')), gate(boleto)
    fixture(f"UPDATE {AT} SET intent = '{{}}'::jsonb, expires_at = now() - interval '1 hour' WHERE order_id IN ('{abandoned}','{claimed}','{boleto}');")
    n = su("SELECT public.expire_abandoned_checkout_attempts(200);")
    st = {k: one(f"SELECT concat_ws('|', o.status, o.payment_status, a.state) FROM public.orders o JOIN {AT} a ON a.order_id = o.id WHERE o.id = '{v}';") for k, v in (('abandoned', abandoned), ('claimed', claimed), ('boleto', boleto))}
    record(c1.get('state') == 'clear' and c2.get('state') == 'clear' and n == '1' and st == {'abandoned': 'cancelled|expired|expired', 'claimed': 'pending|pending|ready', 'boleto': 'pending|pending|ready'},
           'G07 abandoned-attempt expiration (existing hourly job): a never-sent attempt is still closed after its window, while an order handed to InfinitePay or to the boleto stays open exactly as such orders do today', (n, st))
    held = order(method='pix', assoc=False); attempt(held, 'unknown', gateway='mercadopago')
    blocked = svc(f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{held}';")
    ok1 = su(f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{claimed}' RETURNING status;"); ok2 = su(f"UPDATE public.orders SET status = 'confirmed', payment_status = 'approved' WHERE id = '{boleto}' RETURNING status;")
    record(blocked.returncode != 0 and 'Reconcilie' in blocked.stderr and ok1 == 'cancelled' and ok2 == 'confirmed',
           'G10 existing order guard: an inconclusive PIX still blocks cancellation, while an order handed to InfinitePay or to the boleto can still be cancelled or confirmed by the store as today', (blocked.stderr[-120:], ok1, ok2))
    o = order(method='pix', assoc=False); attempt(o, 'unknown', gateway='mercadopago'); su(f"UPDATE {AT} SET external_payment_id = '777' WHERE order_id = '{o}';")
    s = claim(o, status=True); s2 = claim(o)
    pr = svc(f"SELECT public.record_checkout_payment_result('{o}','approved','777'); SELECT public.apply_checkout_payment_result('{o}');")
    final = one(f"SELECT concat_ws('|', status, payment_status) FROM public.orders WHERE id = '{o}';")
    record(s.get('charge') is False and s2.get('charge') is False and pr.returncode == 0 and final == 'confirmed|approved',
           'G08 recovery of the existing gateways after 0103: an inconclusive PIX is still consulted without a new send and its confirmed result is still applied to the order', (s, s2, pr.stderr[-200:], final))
    g = guest_order('card-guest', method='cartao_credito'); cg = claim(g, method='cartao_credito', user=None, token=sha('card-guest')); cg2 = claim(g, method='cartao_credito', user=None, token=sha('card-guest'))
    record(cg.get('state') == 'submitting' and cg.get('charge') is True and cg2.get('charge') is False,
           'G09 legitimate visitor attempt of the existing gateways: first click authorized to send, second click never sends again', (cg, cg2))

    # ---------------- H. Final adjustment: the Mercado Pago boleto requires the same order authorization ----------------
    o = guest_order('boleto-one', method='boleto'); other = guest_order('boleto-two', method='boleto'); before = attempts(o, KEEP)
    bare = order(method='boleto', guest=True, assoc=False)  # recent unpaid visitor order with no capability: the former two-hour rule
    bad = [gate(o, user=None, token=None), gate(o, user=None, token='0' * 64), gate(o, user=None, token=sha('boleto-two')), gate(o, user=None, token='boleto-one'),
           gate(o, user=STRANGER), gate(o, user=CUSTOMER), gate(bare, user=None, token=None), gate(bare, user=None, token=sha('boleto-one'))]
    record(all(b.get('state') == 'not_authorized' for b in bad) and attempts(o, KEEP) == before and attempts(bare) == '0' and attempts(other, "concat_ws('|', state, gateway IS NULL)") == 'ready|t',
           'H01 visitor order, boleto: order id alone, wrong token, token of another order, raw token, unrelated user, another store owner, and a recent unpaid visitor order without capability are all refused; nothing is marked or created', bad)
    ok = gate(o, user=None, token=sha('boleto-one')); again = gate(o, user=None, token=sha('boleto-one'))
    record(ok.get('state') == 'clear' and again.get('state') == 'clear' and attempts(o) == '1' and attempts(o, "concat_ws('|', state, gateway, token_hash)") == 'ready|mercadopago_boleto|' + sha('boleto-one') and charges(o) == '0',
           'H02 visitor with the capability bound to the order: boleto authorized without any account; a new try on the same order after a provider failure is authorized again on the same single record', (ok, again))
    got = {}
    for who, uid in (('customer', CUSTOMER), ('store owner', STORE), ('administrator', MASTER), ('unrelated user', STRANGER), ('no identity', None)):
        o = order(method='boleto', assoc=False); fixture(f"UPDATE public.orders SET customer_id = '{CUSTOMER}' WHERE id = '{o}';")
        got[who] = (gate(o, user=uid).get('state'), attempts(o, "count(*) || '|' || coalesce(max(state || '|' || gateway), '')"))
    record(got == {'customer': ('clear', '1|ready|mercadopago_boleto'), 'store owner': ('clear', '1|ready|mercadopago_boleto'), 'administrator': ('clear', '1|ready|mercadopago_boleto'),
                   'unrelated user': ('not_authorized', '0|'), 'no identity': ('not_authorized', '0|')},
           'H03 signed-in order, boleto: its customer, the store owner and an administrator are authorized; an unrelated user or no identity is refused and nothing is created', got)
    o, c = charge_in('linked'); before = p2.one(c)
    r1, r2 = gate(o, user=STRANGER), gate(o, user=None, token='0' * 64)
    record(r1.get('state') == 'not_authorized' and r2.get('state') == 'not_authorized' and gate(o).get('state') == 'gateway_conflict' and attempts(o) == '0' and p2.one(c) == before,
           'H04 boleto: an unauthorized caller learns nothing about an Asaas charge; the authorized caller gets the conflict and nothing is written', (r1, r2))
    fixture(f"UPDATE {AT} SET expires_at = now() - interval '1 minute' WHERE order_id = '{other}';")
    late = gate(other, user=None, token=sha('boleto-two'))
    # A definitive failure leaves only its own order marked: the same visitor and the same customer start a new order on any gateway.
    failed = guest_order('gone-wrong'); f1 = gate(failed, 'infinitepay', user=None, token=sha('gone-wrong'))
    n1 = guest_order('next-pix'); n2 = guest_order('next-card', method='cartao_credito'); n3 = guest_order('next-boleto', method='boleto')
    c1, c2, c3 = claim(n1, user=None, token=sha('next-pix')), claim(n2, method='cartao_credito', user=None, token=sha('next-card')), gate(n3, user=None, token=sha('next-boleto'))
    s1 = order(method='boleto', assoc=False); fixture(f"UPDATE public.orders SET customer_id = '{CUSTOMER}' WHERE id = '{s1}';"); gate(s1, user=CUSTOMER)
    s2 = order(method='pix', assoc=False); fixture(f"UPDATE public.orders SET customer_id = '{CUSTOMER}' WHERE id = '{s2}';"); c4 = claim(s2, user=CUSTOMER)
    record(late.get('state') == 'not_authorized' and f1.get('state') == 'clear' and c1.get('charge') is True and c2.get('charge') is True and c3.get('state') == 'clear' and c4.get('charge') is True
           and gate(failed, 'infinitepay', user=None, token=sha('gone-wrong')).get('state') == 'clear',
           'H05 after a definitive failure only that order stays marked: the same order may be retried on its own gateway, and the next order of the same visitor or customer is authorized on PIX, card and boleto; an expired capability is refused', (late, f1, c1, c2, c3, c4))

    # ---------------- F. Reversal ----------------
    pr = h.runtext(PG, ROLLBACK.read_text())
    record(pr.returncode != 0 and 'ASAAS_0103_ROLLBACK_WITH_OPEN_RESERVATION' in pr.stderr and 'afa0709d' in md5s(THREE), 'F01 the reversal is refused while an Asaas reservation is open or being sent', pr.stderr[-200:])
    fixture(f"UPDATE {T} SET reservation_state = 'blocked' WHERE reservation_state IN ('reserved','sending');")
    data = one(f"SELECT md5(concat_ws('#', (SELECT string_agg(row_to_json(c)::text, ',' ORDER BY id) FROM {T} c), (SELECT string_agg(row_to_json(a)::text, ',' ORDER BY id) FROM {AT} a), (SELECT string_agg(row_to_json(o)::text, ',' ORDER BY id) FROM public.orders o)));")
    pr = h.runtext(PG, ROLLBACK.read_text())
    live = dict(x.split(':') for x in md5s(THREE).split(','))
    record(pr.returncode == 0 and all(live[k] == HOSTED[k] for k in live) and su("SELECT to_regprocedure('public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)') IS NULL;") == 't'
           and su(OTHERS) == others and su(META) == meta and su(p2.STRUCT) == struct
           and one(f"SELECT md5(concat_ws('#', (SELECT string_agg(row_to_json(c)::text, ',' ORDER BY id) FROM {T} c), (SELECT string_agg(row_to_json(a)::text, ',' ORDER BY id) FROM {AT} a), (SELECT string_agg(row_to_json(o)::text, ',' ORDER BY id) FROM public.orders o)));") == data,
           'F02 manual reversal: the three functions return byte-identical to the homologated bodies, the new function is removed, every other object and all data are unchanged', (pr.stderr[-300:], live))
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0103_PREEXISTING_GATEWAY_CONFLICT' in pr.stderr, 'F03 after the reversal the proposal re-checks its preconditions (here it refuses because of the order forced onto both sides)', pr.stderr[-200:])

    total = len(h.RESULTS); ok = sum(1 for g, _ in h.RESULTS if g)
    print(f'\n{ok}/{total} checks passed')
    sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
