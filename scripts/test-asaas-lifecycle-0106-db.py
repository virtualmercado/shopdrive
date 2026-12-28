"""Asaas Phase 6.4.4, proposed migration 0106 (cancellation, due dates, refunds, administrative release of reservations).
Disposable localhost PostgreSQL only, replica of the hosted roles with 0092-0104 applied, synthetic data, simulated provider evidence.
No hosted database, credential, Asaas call or real record. Nothing here applies the proposal anywhere else.
Focused on: cancellation, refunds, release, concurrency, late events, authorization, stock and exclusivity between gateways.
"""
import importlib.util, json, sys, threading, time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase644-migration-0106-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phase644-migration-0106-rollback.sql'
PRE = ROOT / 'docs/asaas-phase644-0106-pre-conference.sql'
POST = ROOT / 'docs/asaas-phase644-0106-post-conference.sql'
SPEC = importlib.util.spec_from_file_location('s0104', ROOT / 'scripts/test-asaas-order-sync-0104-db.py')
s = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(s)
g, h, i, f = s.g, s.h, s.i, s.f
su, run, svc, record, fixture, js, PG, T = s.su, s.run, s.svc, s.record, s.fixture, s.js, s.PG, s.T
STORE, MASTER, SHOP, SHOP_ACC, OTHER, PROFILE, HASH = s.STORE, s.MASTER, s.SHOP, s.SHOP_ACC, s.OTHER, s.PROFILE, s.HASH
OPS = 'public.asaas_charge_operations'
FIVE = "'claim_checkout_payment','claim_order_legacy_gateway_issue','_asaas_order_binding_charge','_sync_order_from_asaas_charge','get_my_asaas_order_charge'"
OLD = {'claim_checkout_payment': 'afa0709d56b3ca5c7fe34532ef889e35', 'claim_order_legacy_gateway_issue': 'e3384d25028f507c81d4f9d26aa42a20',
       '_asaas_order_binding_charge': 'a08c5ecb27cccba78527bf12bbee0114', '_sync_order_from_asaas_charge': '7bba88a922c0bfb963903c372db0ca46',
       'get_my_asaas_order_charge': 'ee0629c9f7212f42bec3b2f5b25e2a39'}
SEQ = [0]; CUST = [None]
SC = f"'{SHOP}','{SHOP}','sandbox','{SHOP_ACC}'"
def md5s(): return dict(l.split(':') for l in su(f"SELECT string_agg(proname || ':' || md5(prosrc), ',' ORDER BY proname) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ({FIVE});").split(','))
def err(pr): return pr.stderr.strip().replace('\n', ' ')[-260:]
def call(q): return g.out(svc(q))
def ost(o, cols="status, payment_status"): return s.order_state(o, cols)
def cst(c, cols="reservation_state, status, coalesce(last_error_code, '-')"): return su(f"SELECT concat_ws('|', {cols}) FROM {T} WHERE id = '{c}';")
def sync(c): return su(f"SELECT concat_ws('|', coalesce(order_sync_status, '-'), coalesce(order_sync_code, '-')) FROM {T} WHERE id = '{c}';")
def ops(c, kind=None): return su(f"SELECT coalesce(string_agg(kind || ':' || state || ':' || coalesce(outcome_code, '-'), ',' ORDER BY created_at, id), '') FROM {OPS} WHERE store_charge_id = '{c}'" + (f" AND kind = '{kind}'" if kind else '') + ';')
def moves(o): return s.moves(o)
def view(o, uid=SHOP): return json.loads(h.last(s.merchant(f"SELECT public.get_my_asaas_order_charge('{o}');", uid)))
def gate(o, gw='mercadopago_boleto'): return g.gate(o, gw, user=SHOP)
def pix(o): fixture(f"UPDATE public.orders SET payment_method = 'pix' WHERE id = '{o}';")
def checkout(o): pix(o); return g.claim(o, user=SHOP)

def shop_setup():
    h.adm(f"SELECT public.admin_set_asaas_homologation_ui_access('{SHOP}', true, NULL);")
    pr = h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);"); assert pr.returncode == 0, pr.stderr
    rp = js(svc(f"SELECT public.reserve_asaas_customer({SC},'11144477735','Synthetic buyer','{PROFILE}');")); cust = rp['customerId']
    fixture(f"UPDATE public.store_asaas_customers SET reservation_state = 'linked', asaas_customer_id = 'cus_shopbuyer01', send_started_at = now(), lease_expires_at = NULL WHERE id = '{cust}';")
    CUST[0] = cust
def shop_reserved(total='25.00'):
    o = s.shop_order(total=total); r = call(f"SELECT public.reserve_asaas_charge({SC},'{CUST[0]}','{o}',current_date + 7);"); assert r.get('state') == 'reserved', r
    return o, r['chargeId']
def row(c): return json.loads(su(f"SELECT jsonb_build_object('ref', external_reference, 'token', attempt_token) FROM {T} WHERE id = '{c}';"))
def shop_claimed(total='25.00'):
    o, c = shop_reserved(total); r = row(c)
    a = g.out(svc(f"SELECT public.merchant_authorize_asaas_charge_send({SC},'{c}','{r['ref']}','{r['token']}','{HASH}', clock_timestamp() + interval '5 minutes');"))
    cl = call(f"SELECT public.claim_asaas_charge_send({SC},'{c}','{a['authorizationId']}','{r['token']}','{r['ref']}','{HASH}');"); assert cl.get('state') == 'claimed', cl
    return o, c
def shop_linked(total='25.00'):
    o, c = shop_claimed(total); r = row(c)
    pay = i.payment(c, value=total, customer='cus_shopbuyer01')
    lk = call(f"SELECT public.complete_asaas_charge_send({SC},'{c}','{r['token']}','{r['ref']}',1,$j${json.dumps(pay)}$j$::jsonb);"); assert lk.get('state') == 'linked', lk
    return o, c, pay
def event(kind, pay, status, deleted=False, process=True):
    SEQ[0] += 1
    body = dict(i.event_payload(dict(pay, status=status)), deleted=deleted)
    fixture(f"INSERT INTO public.asaas_financial_webhook_events(environment, store_id, store_asaas_account_id, asaas_account_id, event_id, event_type, payment_id, payload_hash, payload_sanitized, event_created_at) "
            f"VALUES('sandbox','{SHOP}','{SHOP_ACC}','acc-synthetic-shop','evt_life_{SEQ[0]}','{kind}','{pay['id']}',md5('{SEQ[0]}') || md5('x{SEQ[0]}'), $j${json.dumps({'payment': body})}$j$::jsonb, clock_timestamp());")
    ev = su(f"SELECT id FROM public.asaas_financial_webhook_events WHERE event_id = 'evt_life_{SEQ[0]}';")
    return js(svc(f"SELECT public.process_asaas_financial_webhook_event('{SHOP}','{ev}');")) if process else ev
def official(pay, status, deleted=False, refunds=None):
    """Official state read by the backend: begin (revision), then the simulated provider answer applied under it."""
    t = js(svc(f"SELECT public.begin_asaas_charge_reconciliation('{SHOP}', $i${pay['id']}$i$);"))
    if t.get('state') != 'ready': return t
    body = dict(i.event_payload(dict(pay, status=status)), deleted=deleted, officialRefunds=refunds if refunds is not None else f.refs())
    return js(svc(f"SELECT public.apply_asaas_charge_provider_snapshot('{SHOP}', $i${pay['id']}$i$, $j${json.dumps(body)}$j$::jsonb, {t['revision']});"))
def begin_q(o, kind='cancel', actor=SHOP, store=SHOP, acc=SHOP_ACC): return f"SELECT public.begin_asaas_charge_operation('{actor}','{store}','sandbox','{acc}','{o}','{kind}');"
def begin(o, kind='cancel', **k): return call(begin_q(o, kind, **k))
def result(op, res, http='NULL', url=None, token=None):
    return call(f"SELECT public.record_asaas_charge_operation_result({SC},'{op['operationId']}','{token or op['attemptToken']}','{res}',{http},{'NULL' if url is None else chr(39) + url + chr(39)});")
def settle(op_id, off=None):
    return call(f"SELECT public.settle_asaas_charge_operation({SC},'{op_id}',{'NULL' if off is None else '$j$' + json.dumps(off) + '$j$::jsonb'});")
def age(c, minutes=2): fixture(f"UPDATE {OPS} SET send_started_at = send_started_at - interval '{minutes} minutes', created_at = created_at - interval '{minutes} minutes' WHERE store_charge_id = '{c}' AND kind <> 'release';")
def release_q(c, actor=MASTER, reason='Reserva encerrada, conferida pelo Master'): return f"SELECT public.admin_release_asaas_order_charge('{actor}','{c}',$r${reason}$r$);"
def release(c, **k): return call(release_q(c, **k))
def verdict(c): return su(f"SELECT public._asaas_charge_release_verdict('{c}');")
def paid(pay, value='25.00'): return dict(pay, value=value)
def cancelled_officially():
    o, c, pay = shop_linked(); r = official(pay, 'PENDING', deleted=True); assert r.get('state') == 'reconciled' and cst(c) == 'linked|cancelled|-', (r, cst(c))
    return o, c, pay
def settled():
    o, c, pay = shop_linked(); r = event('PAYMENT_RECEIVED', pay, 'RECEIVED'); assert r.get('outcome') == 'APPLIED', r
    return o, c, pay


def main():
    s.setup()
    pr = h.runtext(PG, s.SQL.read_text()); assert pr.returncode == 0, pr.stderr          # migration 0104, exactly as applied
    text = SQL.read_text(); rb = ROLLBACK.read_text()

    # ---------------- A. Proposal, preconditions, application, reversal on a clean database ----------------
    record(md5s() == OLD, 'A01 the five replica functions to be replaced have the exact bodies read on the hosted database', md5s())
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text + rb + PRE.read_text() + POST.read_text(), h.re.I)
           and not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT)|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER', h.re.sub(r'--[^\n]*', '', text), h.re.I | h.re.M),
           'A02 no platform role named, no transaction control, no role, owner, default-privilege or trigger-disabling statement')
    same = True
    for name in OLD:
        a = rb.index(f'CREATE OR REPLACE FUNCTION public.{name}('); old = rb[a:rb.index('$$;', a)].splitlines()
        a = text.index(f'CREATE OR REPLACE FUNCTION public.{name}('); new = text[a:text.index('$$;', a)].splitlines()
        removed = [l for l in old if l not in new]; added = [l for l in new if l not in old]
        same = same and len(removed) <= 3 and len(added) <= 22 and any('0106' in l for l in added)
    record(same, 'A03 each replaced function is the applied text plus only the marked 0106 lines')
    homolog_o, homolog_c, homolog_pay = s.linked()                     # stands for the settled homologation charge and its synthetic order
    fixture(f"UPDATE {T} SET status = 'settled', paid_value = 10.00, net_value = 9.01, confirmed_at = now(), settled_at = now() WHERE id = '{homolog_c}';")
    before_data = su(g.p2.DATA)
    drift = rb[rb.index('CREATE OR REPLACE FUNCTION public.claim_order_legacy_gateway_issue('):]; drift = drift[:drift.index('$$;') + 3]
    h.runtext(PG, drift.replace('BEGIN\n', 'BEGIN\n  -- drift\n', 1))
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0106_PRECONDITION_FAILED' in pr.stderr and su("SELECT to_regclass('public.asaas_charge_operations') IS NULL;") == 't',
           'A04 a function that differs from the homologated body: proposal refused, nothing changed', err(pr))
    h.runtext(PG, drift)
    pr = h.runtext(PG, text.replace("    IF r.proname = 'admin_list_asaas_charge_lifecycle' THEN", "    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', r.sig);\n    IF r.proname = 'admin_list_asaas_charge_lifecycle' THEN", 1))
    record(pr.returncode != 0 and 'ASAAS_0106_NEW_FUNCTION_NOT_SAFE' in pr.stderr and su("SELECT to_regclass('public.asaas_charge_operations') IS NULL;") == 't' and md5s() == OLD,
           'A05 a variant that would let visitors execute the new functions is refused by the final check, full rollback', err(pr))
    rc, bad, n, e = h.conference(PRE)
    record(rc == 0 and n == 9 and not bad, 'A06 pre-application conference: every row true on the replica', (bad, n, e[-300:]))
    pr = h.runtext(PG, text)
    record(pr.returncode == 0, 'A07 the proposal applies in one transaction with every final check passing', err(pr))
    record(su(g.p2.DATA) == before_data and su(f"SELECT count(*) FROM {OPS};") == '0' and ost(homolog_o) == 'pending|pending',
           'A08 charges, orders, events, authorizations and payer associations are byte-identical after the application (homologation charge and its order included)')
    rc, bad, n, e = h.conference(POST)
    record(rc == 0 and n == 12 and not bad, 'A09 post-application conference: every row true on the replica', (bad, n, e[-300:]))
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0106_ALREADY_APPLIED' in pr.stderr, 'A10 a second application is refused', err(pr))
    pr = h.runtext(PG, rb)
    record(pr.returncode == 0 and md5s() == OLD and su("SELECT to_regclass('public.asaas_charge_operations') IS NULL AND to_regprocedure('public._asaas_order_gateway_locked(uuid)') IS NULL;") == 't'
           and su(g.p2.DATA) == before_data, 'A11 with no operation recorded the reversal restores the five homologated bodies, removes table, triggers and functions and keeps every record', err(pr) or md5s())
    pr = h.runtext(PG, text); assert pr.returncode == 0, pr.stderr
    shop_setup()

    # ---------------- K. Cancellation ----------------
    o, c, pay = shop_linked()
    v = view(o)['charge']
    record(v['stage'] == 'pending' and v['canCancel'] is True and v['canRefund'] is False and v['operation'] is None and v['released'] is False,
           'K01 unpaid linked boleto: the panel reading offers cancellation, not refund', v)
    r = begin(o)
    record(r == {'state': 'official_check_required', 'paymentId': pay['id']} and ops(c) == '',
           'K02 cancellation is not started without the official situation read in the last two minutes; nothing recorded', r)
    bad = [svc(begin_q(o, actor=OTHER)), svc(begin_q(o, actor=MASTER)), svc(begin_q(o, actor=OTHER, store=OTHER, acc='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb55')),
           svc(begin_q(homolog_o, actor=STORE, store=STORE, acc=s.ACC)), svc(begin_q(homolog_o, actor=MASTER, store=STORE, acc=s.ACC)),
           s.merchant(begin_q(o)), run('authenticator', 'SET ROLE anon; ' + begin_q(o)), h.adm(begin_q(o))]
    record(all(p.returncode != 0 for p in bad) and ops(c) == '' and ops(homolog_c) == '',
           'K03 another owner, the Master, an unauthorized store, the homologation store, and the merchant, visitor and Master sessions cannot start a cancellation: backend only, own store only', [err(p)[-60:] for p in bad])
    official(pay, 'PENDING')
    two = g.race([begin_q(o), begin_q(o)])
    states = sorted(x[0].get('state') for x in two)
    op = next(x[0] for x in two if x[0].get('state') == 'claimed')
    record(states == ['claimed', 'operation_in_progress'] and ops(c) == 'cancel:claimed:-' and cst(c) == 'linked|pending|-' and view(o)['charge']['canCancel'] is False,
           'K04 after the official read: two simultaneous confirmations yield a single cancellation request; the charge itself is not changed by the request', states)
    r1 = result(op, 'accepted')
    record(r1 == {'state': 'awaiting_official_state'} and cst(c) == 'linked|pending|-' and ops(c) == 'cancel:claimed:PROVIDER_ACCEPTED',
           'K05 the provider answer alone never cancels the charge: it waits for the official situation', (r1, ops(c)))
    r2 = official(pay, 'PENDING', deleted=True)
    record(r2.get('state') == 'reconciled' and cst(c, 'status, cancelled_at IS NOT NULL') == 'cancelled|t' and ops(c) == 'cancel:done:OFFICIAL_CANCELLED'
           and ost(o) == 'pending|pending' and moves(o) == '0' and settle(op['operationId']).get('final') is True,
           'K06 official situation "removed": charge cancelled, request concluded; the order is not cancelled and no stock moves', (r2, cst(c), ops(c)))
    record(gate(o).get('state') != 'clear' and checkout(o).get('charge') is not True and g.attempts(o) == '0',
           'K07 a cancelled charge that was not released still keeps the order away from the other gateways (0103 preserved)', gate(o))
    for label, status in (('confirmed', 'CONFIRMED'), ('settled', 'RECEIVED')):
        o, c, pay = shop_linked(); official(paid(pay), status)
        r = begin(o)
        record(r == {'state': 'charge_paid'} and ops(c) == '' and view(o)['charge']['canCancel'] is False, f'K08 a {label} charge is never cancelled: request refused, nothing recorded', r)
    o, c, pay = shop_linked(); official(pay, 'PENDING'); op = begin(o); r = result(op, 'unknown')
    locked = [run(PG, f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{o}';"), run(PG, f"UPDATE public.orders SET total_amount = 30 WHERE id = '{o}';")]
    record(r == {'state': 'verification_required'} and ops(c) == 'cancel:unknown:RESULT_UNKNOWN' and cst(c) == 'linked|pending|-' and all(p.returncode != 0 and 'boleto Asaas' in p.stderr for p in locked)
           and gate(o).get('state') != 'clear' and begin(o).get('state') == 'operation_in_progress' and verdict(c) == 'OPERATION_IN_PROGRESS',
           'K09 inconclusive cancellation (timeout, communication failure): charge still active, order still locked, gateways still refused, no second request, not releasable', (r, ops(c)))
    official(pay, 'PENDING'); r = settle(op['operationId'])
    record(r.get('final') is False and ops(c) == 'cancel:unknown:RESULT_UNKNOWN', 'K10 an official read made right after the send does not conclude "nothing happened"', r)
    age(c); official(pay, 'PENDING'); r = settle(op['operationId']); seen = ops(c)
    again = begin(o)
    record(r.get('state') == 'not_applied' and seen == 'cancel:not_applied:OFFICIAL_NOT_CANCELLED' and cst(c) == 'linked|pending|-' and again.get('state') == 'claimed',
           'K11 a later official read still showing the boleto active concludes the request as not applied; only then a new request is accepted', (r, again))
    r = event('PAYMENT_RECEIVED', paid(pay), 'RECEIVED')
    record(r.get('outcome') == 'APPLIED' and cst(c, 'status') == 'settled' and ops(c) == 'cancel:not_applied:OFFICIAL_NOT_CANCELLED,cancel:refused:CHARGE_PAID' and ost(o) == 'confirmed|approved',
           'K12 payment arriving while a cancellation is open: the charge keeps the true situation (settled), the order is approved and the request ends refused', (r, ops(c)))
    o, c, pay = shop_linked(); official(pay, 'PENDING'); op = begin(o)
    wrong = [result(op, 'refused', 500), result(op, 'refused'), result(op, 'accepted', token='00000000-0000-4000-8000-000000000000'), result(op, 'other')]
    r = result(op, 'refused', 400)
    record([x.get('state') for x in wrong] == ['not_applicable', 'not_applicable', 'not_found', 'invalid_input'] and r == {'state': 'refused'} and ops(c) == 'cancel:refused:PROVIDER_REFUSED' and cst(c) == 'linked|pending|-',
           'K13 only the validation refusal of the provider (HTTP 400) ends the request as refused; any other answer or another token changes nothing', (wrong, r))
    o, c, pay = shop_linked(); r = event('PAYMENT_OVERDUE', pay, 'OVERDUE')
    locked = run(PG, f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{o}';")
    record(cst(c) == 'linked|overdue|-' and verdict(c) == 'CHARGE_ACTIVE' and locked.returncode != 0 and gate(o).get('state') != 'clear' and release(c) == {'state': 'not_eligible', 'code': 'CHARGE_ACTIVE'}
           and view(o)['charge']['canCancel'] is True,
           'K14 an overdue boleto is not closed by the due date: still locks the order and the gateways, is not releasable, and can be cancelled by the merchant', (cst(c), verdict(c)))
    official(pay, 'OVERDUE'); op = begin(o); ev = event('PAYMENT_DELETED', pay, 'OVERDUE', deleted=True)
    record(op.get('state') == 'claimed' and ev.get('outcome') == 'APPLIED' and cst(c, 'status') == 'cancelled' and ops(c) == 'cancel:done:OFFICIAL_CANCELLED',
           'K15 the authentic removal notification concludes an open cancellation of an overdue boleto', (op, ev, ops(c)))
    o, c, pay = shop_linked(); official(pay, 'PENDING')
    ev = event('PAYMENT_CONFIRMED', paid(pay), 'CONFIRMED', process=False); r = begin(o)
    record(r.get('state') == 'pending_events' and ops(c) == '', 'K16 a payment notification still waiting to be processed blocks the cancellation', r)
    o2, c2 = shop_reserved(); o3, c3 = shop_claimed()
    record(begin(o2) == {'state': 'charge_not_linked'} and begin(o3) == {'state': 'charge_not_linked'} and begin(s.shop_order()) == {'state': 'no_charge'}
           and begin('00000000-0000-4000-8000-000000000001') == {'state': 'not_found'} and begin(o, 'other') == {'state': 'invalid_input'},
           'K17 reservation, send in progress, order without charge, unknown order and unknown operation are refused without recording anything')

    # ---------------- F. Refund ----------------
    o, c, pay = shop_linked(); official(pay, 'PENDING'); a = begin(o, 'refund')
    official(paid(pay), 'CONFIRMED'); b = begin(o, 'refund')
    record(a == {'state': 'not_refundable'} and b == {'state': 'not_refundable'} and ops(c) == '' and view(o)['charge']['canRefund'] is False,
           'F01 unpaid and merely confirmed charges cannot have a refund requested (settlement is never presumed)', (a, b))
    o, c, pay = settled(); pp = paid(pay)
    a = begin(o, 'refund'); official(pp, 'RECEIVED'); op = begin(o, 'refund')
    record(a.get('state') == 'official_check_required' and op.get('state') == 'claimed' and op.get('value') == '25.00' and view(o)['charge']['canRefund'] is False,
           'F02 refund of a settled boleto: only after the official read; the amount is the paid amount recorded, never sent by the caller', (a, op))
    url = 'https://sandbox.asaas.com/r/synthetic-refund-1'
    r = result(op, 'accepted', url=url); v = view(o)['charge']
    locked = run(PG, f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{o}';")
    record(r == {'state': 'requested'} and ops(c) == 'refund:requested:REFUND_REQUESTED' and cst(c, 'status, refunded_value IS NULL') == 'settled|t' and ost(o) == 'confirmed|approved' and moves(o) == '0'
           and v['operation']['state'] == 'requested' and v['operation']['payerUrl'] == url and locked.returncode != 0 and 'pay_' not in json.dumps(v),
           'F03 refund requested: the charge stays settled (no money presumed returned), the order stays approved and locked, no stock moves; the panel shows the payer link and no provider id', (r, v))
    r = event('PAYMENT_REFUND_IN_PROGRESS', pp, 'REFUND_IN_PROGRESS')
    record(ops(c) == 'refund:processing:REFUND_IN_PROGRESS' and cst(c, 'status, refunded_value IS NULL') == 'settled|t' and ost(o) == 'confirmed|approved',
           'F04 authentic "refund in progress" notification: the request moves to processing; the charge is still settled', (r, ops(c)))
    r = official(pp, 'REFUNDED', refunds=f.refs(total='20.00', done=1))
    record(r.get('state') != 'reconciled' and cst(c, 'status') == 'settled' and ops(c) == 'refund:processing:REFUND_IN_PROGRESS',
           'F05 an official answer whose completed refunds do not reach the paid amount does not conclude the refund', r)
    r = official(pp, 'REFUNDED', refunds=f.refs(total='25.00', done=1))
    record(r.get('state') == 'reconciled' and cst(c, 'status, refunded_value') == 'refunded|25.00' and ops(c) == 'refund:done:OFFICIAL_REFUNDED' and ost(o) == 'confirmed|approved'
           and sync(c) == 'review|CHARGE_REFUNDED_AFTER_ORDER_APPROVAL' and moves(o) == '0',
           'F06 full refund proven by the complete official list: charge refunded, request concluded; the order is not cancelled, stock is not returned, the case goes to review', (r, cst(c), ops(c), sync(c)))
    pr = s.merchant(f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{o}';")
    record(pr.returncode == 0 and ost(o, 'status') == 'cancelled' and moves(o) == '1',
           'F07 after the proven refund the merchant cancels the order through the normal order transition, which returns the stock once', err(pr) or moves(o))
    o, c, pay = settled(); pp = paid(pay); official(pp, 'RECEIVED'); op = begin(o, 'refund'); result(op, 'accepted', url='http://evil.example/x')
    stored = su(f"SELECT coalesce(payer_action_url, '-') FROM {OPS} WHERE id = '{op['operationId']}';")
    r = event('PAYMENT_REFUND_DENIED', pp, 'RECEIVED'); seen = ops(c)
    again = begin(o, 'refund')
    record(stored == '-' and seen == 'refund:denied:REFUND_DENIED' and cst(c, 'status, refunded_value IS NULL') == 'settled|t' and ost(o) == 'confirmed|approved' and again.get('state') in ('claimed', 'official_check_required'),
           'F08 refund denied by the provider: request ends denied, charge still settled, order untouched; an address outside the provider is never stored; a new request is possible', (stored, seen, again))
    o, c, pay = settled(); pp = paid(pay); official(pp, 'RECEIVED'); op = begin(o, 'refund'); result(op, 'unknown')
    early = settle(op['operationId'], {'status': 'RECEIVED', 'refunds': {'complete': True, 'count': 0, 'openCount': 0}})
    r = settle(op['operationId'], {'status': 'REFUND_REQUESTED', 'refunds': {'complete': True, 'count': 1, 'openCount': 1}})
    record(early.get('final') is False and r.get('state') == 'requested' and ops(c) == 'refund:requested:REFUND_REQUESTED' and cst(c, 'status') == 'settled',
           'F09 inconclusive refund request: an early read concludes nothing; the official situation "refund requested" confirms the request, without touching the charge', (early, r))
    r = settle(op['operationId'], {'status': 'REFUND_IN_PROGRESS', 'refunds': {'complete': True, 'count': 1, 'openCount': 1}})
    age(c); official(pp, 'RECEIVED')
    partial = settle(op['operationId'], {'status': 'RECEIVED', 'refunds': {'complete': False, 'count': 1, 'openCount': 0}})
    d = settle(op['operationId'], {'status': 'RECEIVED', 'refunds': {'complete': True, 'count': 1, 'openCount': 0}})
    record(r.get('state') == 'processing' and partial.get('final') is False and d.get('state') == 'denied' and cst(c, 'status, refunded_value IS NULL') == 'settled|t',
           'F10 follow-up by official reads: processing, then denied only with the complete official list showing no refund in progress; an incomplete list concludes nothing', (r, partial, d))
    o, c, pay = settled(); pp = paid(pay); official(pp, 'RECEIVED'); op = begin(o, 'refund'); result(op, 'unknown'); age(c); official(pp, 'RECEIVED')
    r = settle(op['operationId'], {'status': 'RECEIVED', 'refunds': {'complete': True, 'count': 0, 'openCount': 0}})
    record(r.get('state') == 'not_applied' and ops(c) == 'refund:not_applied:OFFICIAL_NO_REFUND' and cst(c, 'status') == 'settled',
           'F11 inconclusive refund request that the later official read shows never existed: concluded as not applied', r)

    # ---------------- L. Administrative release ----------------
    o, c = shop_reserved()
    bad = [svc(release_q(c, actor=SHOP)), svc(release_q(c, actor=OTHER)), s.merchant(release_q(c)), h.adm(release_q(c)), run('authenticator', 'SET ROLE anon; ' + release_q(c))]
    short = [release(c, reason='curto'), release(c, reason='x' * 501), release('00000000-0000-4000-8000-000000000002')]
    record(all(p.returncode != 0 for p in bad) and [x.get('state') for x in short] == ['invalid_input', 'invalid_input', 'not_found'] and ops(c) == '',
           'L01 only the backend acting for a verified Master releases; merchants, visitors and browser sessions cannot; a reason is mandatory', ([err(p)[-60:] for p in bad], short))
    codes = {}
    codes['reservation with a valid lease'] = (release(c).get('code'), 'RESERVATION_LEASE_ACTIVE')
    o1, c1 = shop_claimed(); codes['send in progress'] = (release(c1).get('code'), 'SEND_INCONCLUSIVE')
    call(f"SELECT public.record_asaas_charge_unknown({SC},'{c1}','{row(c1)['token']}');"); codes['inconclusive send'] = (release(c1).get('code'), 'SEND_INCONCLUSIVE')
    o2, c2, pay2 = shop_linked(); codes['active boleto'] = (release(c2).get('code'), 'CHARGE_ACTIVE')
    official(paid(pay2), 'CONFIRMED'); codes['confirmed payment'] = (release(c2).get('code'), 'CHARGE_PAID')
    official(paid(pay2), 'RECEIVED'); codes['settled payment'] = (release(c2).get('code'), 'CHARGE_PAID')
    o3, c3 = shop_claimed(); r3 = row(c3); call(f"SELECT public.complete_asaas_charge_send({SC},'{c3}','{r3['token']}','{r3['ref']}',2,NULL);"); codes['send under review'] = (release(c3).get('code'), 'UNDER_REVIEW')
    o4, c4, pay4 = shop_linked(); event('PAYMENT_DELETED', pay4, 'PENDING', deleted=True); codes['cancelled known only by notification'] = (release(c4).get('code'), 'OFFICIAL_CHECK_REQUIRED')
    o5, c5, pay5 = cancelled_officially(); event('PAYMENT_RECEIVED', paid(pay5), 'RECEIVED', process=False); codes['payment notification pending'] = (release(c5).get('code'), 'PENDING_EVENTS')
    codes['homologation charge'] = (release(homolog_c).get('code'), 'HOMOLOGATION_PROTECTED')
    record(all(a == b for a, b in codes.values()) and su(f"SELECT count(*) FROM {OPS} WHERE kind = 'release';") == '0' and cst(homolog_c) == 'linked|settled|-',
           'L02 never released: reservation still valid, send in progress, inconclusive, under review, active, paid, cancelled without official proof, with pending payment notification, and the homologation charge',
           {k: v for k, v in codes.items() if v[0] != v[1]})
    i.expire(c)
    r = release(c); tok = row(c)
    after = [call(f"SELECT public.recover_asaas_charge_reservation({SC},'{c}','{tok['token']}');").get('state'),
             call(f"SELECT public.claim_asaas_charge_send({SC},'{c}',NULL,'{tok['token']}','{tok['ref']}','{HASH}');").get('state'),
             call(f"SELECT public.reserve_asaas_charge({SC},'{CUST[0]}','{o}',current_date + 7);").get('state')]
    audit = json.loads(su(f"SELECT jsonb_build_object('actor', actor_id, 'role', actor_role, 'code', outcome_code, 'reason', reason, 'snap', charge_snapshot->>'reservationState', 'done', concluded_at IS NOT NULL) FROM {OPS} WHERE store_charge_id = '{c}';"))
    record(r.get('state') == 'released' and r.get('code') == 'NEVER_SENT' and cst(c) == 'blocked|creating|RELEASED_BEFORE_SEND' and after == ['recovery_blocked', 'reconciliation_required', 'blocked']
           and g.charges(o) == '1' and audit == {'actor': MASTER, 'role': 'admin', 'code': 'NEVER_SENT', 'reason': 'Reserva encerrada, conferida pelo Master', 'snap': 'reserved', 'done': True},
           'L03 expired reservation never sent: released and blocked in the same transaction; it can no longer be renewed, sent or reissued; who, when, why and the previous situation are recorded', (r, cst(c), after, audit))
    g1 = gate(o)
    pr = s.merchant(f"UPDATE public.orders SET payment_method = 'pix', total_amount = 26.00 WHERE id = '{o}';")
    oo, cc = shop_reserved(); i.expire(cc); release(cc); ck = checkout(oo)
    record(g1.get('state') == 'clear' and ck.get('state') in ('submitting', 'ready') and pr.returncode == 0 and view(o)['charge']['stage'] == 'not_issued' and view(o)['charge']['released'] is True,
           'L04 after the release the order accepts another gateway (boleto claim and checkout) and can be edited; the Asaas history remains on the order', (g1, ck, err(pr)))
    o, c = shop_claimed(); assert call(f"SELECT public.record_asaas_charge_rejected({SC},'{c}','{row(c)['token']}',400);").get('state') == 'provider_rejected'
    before = gate(o).get('state'); r = release(c)
    record(before != 'clear' and r.get('code') == 'PROVIDER_REJECTED' and gate(o).get('state') == 'clear' and cst(c) == 'blocked|creating|PROVIDER_REJECTED',
           'L05 definitive refusal of the provider: refused by the gateways before the release, accepted after; the charge row is not changed', (before, r))
    o, c, pay = cancelled_officially(); before = (gate(o).get('state'), checkout(o).get('state')); r = release(c); r2 = release(c)
    record(before[0] != 'clear' and r.get('code') == 'OFFICIAL_CANCELLED' and r2 == {'state': 'already_released', 'code': 'ALREADY_RELEASED'} and ops(c, 'release') == 'release:done:OFFICIAL_CANCELLED'
           and gate(o, 'infinitepay').get('state') == 'clear' and cst(c) == 'linked|cancelled|-' and view(o)['charge']['canCancel'] is False,
           'L06 boleto cancelled with official proof: released once (a repetition is answered "already released"), then InfinitePay accepts the order', (before, r, r2))
    o, c, pay = settled(); pp = paid(pay); official(pp, 'REFUNDED', refunds=f.refs(total='25.00', done=1)); r = release(c)
    record(r.get('code') == 'FULLY_REFUNDED' and cst(c, 'status') == 'refunded' and ost(o) == 'confirmed|approved' and moves(o) == '0',
           'L07 fully refunded charge: releasable; the release itself never changes the order or the stock', r)
    o, c = shop_reserved(); i.expire(c); tok = row(c)
    pix(o)
    out = g.race([release_q(c), release_q(c), f"SELECT public.recover_asaas_charge_reservation({SC},'{c}','{tok['token']}');", g.claim_q(o, user=SHOP)])
    st = [x[0].get('state') for x in out]; rel = st[:2].count('released')
    record(rel + (1 if st[2] == 'recovered' else 0) == 1 and su(f"SELECT count(*) FROM {OPS} WHERE store_charge_id = '{c}' AND kind = 'release';") == str(rel)
           and (cst(c, 'reservation_state') == ('blocked' if rel else 'reserved')) and (g.attempts(o) == '0' or rel == 1),
           'L08 two releases, a renewal of the reservation and a checkout claim at the same time: exactly one of release or renewal wins, a single release record, and the checkout only advances if the release won', st)
    o, c = shop_reserved(); i.expire(c); res = {}
    def hold(): res['hold'] = svc(f"BEGIN; SELECT pg_advisory_xact_lock(hashtextextended('{o}', 0)); SELECT pg_sleep(1.5); COMMIT;")
    t = threading.Thread(target=hold); t.start(); time.sleep(0.5); t0 = time.time(); r = release(c); waited = time.time() - t0; t.join()
    record(waited > 0.7 and r.get('state') == 'released', 'L09 a release requested while another operation holds the order (issue, checkout, notification) waits for it: same lock order, no deadlock', (round(waited, 2), r))
    o, c, pay = cancelled_officially(); release(c); assert gate(o).get('state') == 'clear'
    ev = event('PAYMENT_RESTORED', pay, 'PENDING')
    locked = run(PG, f"UPDATE public.orders SET total_amount = 31 WHERE id = '{o}';")
    record(ev.get('outcome') == 'APPLIED' and cst(c, 'status') == 'pending' and sync(c) == 'review|REACTIVATED_AFTER_RELEASE' and ost(o) == 'pending|pending' and locked.returncode != 0
           and su(f"SELECT public._asaas_order_gateway_locked('{o}');") == 't',
           'L10 a released boleto restored at the provider: the charge shows the true situation, locks the order again, is refused by new gateway claims and goes to review', (ev, sync(c)))
    ev = event('PAYMENT_RECEIVED', paid(pay), 'RECEIVED')
    record(cst(c, 'status, paid_value') == 'settled|25.00' and sync(c) == 'review|PAID_AFTER_RELEASE' and ost(o) == 'pending|pending' and moves(o) == '0',
           'L11 late payment of a released boleto: recorded as settled with the paid amount, never approves the order by itself, registered for review', (ev, sync(c), ost(o)))
    o, c, pay = cancelled_officially(); release(c); ck = checkout(o)
    fixture(f"UPDATE public.orders SET payment_status = 'approved', status = 'confirmed', pix_payment_status = 'approved' WHERE id = '{o}';")
    ev = event('PAYMENT_RECEIVED', paid(pay), 'RECEIVED')
    lst = json.loads(h.last(h.adm("SELECT public.admin_list_asaas_order_sync_reviews();")))
    record(ck.get('charge') is True and cst(c, 'status') == 'settled' and sync(c) == 'review|PAID_AFTER_RELEASE' and ost(o) == 'confirmed|approved' and moves(o) == '0'
           and any(x['chargeId'] == c and x['code'] == 'PAID_AFTER_RELEASE' for x in lst),
           'L12 order released, paid by another gateway, and then the old boleto is paid too: both payments stay recorded, the order is not approved twice, the Master sees the case in the review list', (ck, sync(c)))
    pr = h.adm("SELECT public.admin_list_asaas_charge_lifecycle();"); lst = json.loads(h.last(pr)) if pr.returncode == 0 else []
    mine = next((x for x in lst if x['chargeId'] == c), {})
    record(pr.returncode == 0 and mine.get('release', {}).get('code') == 'OFFICIAL_CANCELLED' and mine.get('releaseVerdict') == 'ALREADY_RELEASED' and 'pay_' not in json.dumps(lst)
           and s.merchant("SELECT public.admin_list_asaas_charge_lifecycle();").returncode != 0 and run('authenticator', "SET ROLE anon; SELECT public.admin_list_asaas_charge_lifecycle();").returncode != 0,
           'L13 the Master reads charges, verdicts, open requests and releases, without provider ids; merchants and visitors cannot', err(pr) or mine)
    direct = [svc(f"UPDATE {OPS} SET reason = 'outro motivo qualquer' WHERE kind = 'release';"), svc(f"DELETE FROM {OPS};"), svc(f"INSERT INTO {OPS}(store_id) VALUES('{SHOP}');"),
              run(PG, f"DELETE FROM {OPS} WHERE kind = 'release';"), run(PG, f"UPDATE {OPS} SET outcome_code = 'CHANGED' WHERE state = 'done';"), run(PG, f"TRUNCATE {OPS};"),
              s.merchant(f"SELECT count(*) FROM {OPS};")]
    record(all(p.returncode != 0 for p in direct), 'L14 the operations history cannot be written, changed, deleted or read outside the functions: not by the backend credential, not by a merchant, and concluded records not even by the owner',
           [err(p)[-50:] for p in direct])

    # ---------------- P. Preservation and isolation ----------------
    g1, ck = gate(s.shop_order()), checkout(s.shop_order(method='pix'))
    record(g1.get('state') == 'clear' and ck.get('charge') is True, 'P01 an order that never used Asaas goes to the existing gateways exactly as before', (g1, ck))
    o, c, pay = shop_linked(); r = event('PAYMENT_CONFIRMED', paid(pay), 'CONFIRMED')
    record(r.get('outcome') == 'APPLIED' and sync(c) == 'applied|-' and ost(o) == 'confirmed|approved' and moves(o) == '0', 'P02 the 0104 synchronization is unchanged for a charge that was never released', (r, sync(c)))
    other = view(o, OTHER); foreign = svc(begin_q(o, actor=OTHER, store=OTHER, acc='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb55'))
    record(other == {'available': False} and foreign.returncode != 0, 'P03 another store sees nothing of this order and cannot act on it', (other, err(foreign)))
    oh, ch_ = g.charge_in('linked')
    record(su(f"SELECT public._asaas_charge_release_verdict('{ch_}');") == 'HOMOLOGATION_PROTECTED' and g.gate(oh).get('state') != 'clear' and cst(homolog_c) == 'linked|settled|-' and ost(homolog_o) == 'pending|pending'
           and sync(homolog_c) == '-|-' and ops(homolog_c) == '',
           'P04 the homologation store keeps its path and its protection: its charges are never released, and the settled historical charge and its order were not touched by any test')
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    o, c, pay = (o, c, pay); denied = [svc(begin_q(o)), svc(f"SELECT public.settle_asaas_charge_operation({SC},gen_random_uuid(),NULL);")]
    record(all(p.returncode != 0 and 'ASAAS_CHARGE_FORBIDDEN' in p.stderr for p in denied) and view(o) == {'available': False},
           'P05 withdrawing the individual authorization closes cancellation, refund and the panel reading immediately', [err(p)[-60:] for p in denied])

    # ---------------- R. Reversal with history ----------------
    pr = h.runtext(PG, rb)
    record(pr.returncode != 0 and 'ASAAS_0106_ROLLBACK_WOULD_LOSE_HISTORY' in pr.stderr and su(f"SELECT count(*) > 0 FROM {OPS};") == 't',
           'R01 once any operation or release exists the reversal is refused: history is never erased', err(pr))

    total = len(h.RESULTS); ok = sum(1 for x, _ in h.RESULTS if x)
    print(f'\n{ok}/{total} checks passed'); sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
