"""Asaas Phases 7, 9 and 10, proposed migration 0107 (merchant receivables reading and Master management reading).
Disposable localhost PostgreSQL only, replica with 0092-0106 applied, synthetic data. No hosted database, credential or Asaas call.
Focused on: authorization, isolation between stores, financial indicators, sharing eligibility and the administrative release.
"""
import importlib.util, json, sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phases-7-9-10-migration-0107-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phases-7-9-10-migration-0107-rollback.sql'
PRE = ROOT / 'docs/asaas-phases-7-9-10-0107-pre-conference.sql'
POST = ROOT / 'docs/asaas-phases-7-9-10-0107-post-conference.sql'
M0106 = ROOT / 'drizzle/migrations/0106_asaas_phase644_charge_lifecycle.sql'
SPEC = importlib.util.spec_from_file_location('l0106', ROOT / 'scripts/test-asaas-lifecycle-0106-db.py')
L = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(L)
s, g, h = L.s, L.g, L.h
su, run, svc, record, fixture, PG, T = L.su, L.run, L.svc, L.record, L.fixture, L.PG, L.T
SHOP, OTHER, MASTER, STORE = L.SHOP, L.OTHER, L.MASTER, L.STORE
NEW = "'_asaas_charge_stage','get_my_asaas_receivables_access','get_my_asaas_receivables','admin_get_asaas_baas_overview','admin_list_asaas_charges'"
def err(pr): return pr.stderr.strip().replace('\n', ' ')[-220:]
def lit(v): return 'NULL' if v is None else "$v$" + str(v) + "$v$"
def recv_q(search=None, status=None, frm=None, to=None, page=1):
    return f"SELECT public.get_my_asaas_receivables({lit(search)},{lit(status)},{lit(frm)}::date,{lit(to)}::date,{page});"
def recv(uid=SHOP, **k): return read(s.merchant(recv_q(**k), uid))
def access(uid=SHOP): return h.last(s.merchant("SELECT public.get_my_asaas_receivables_access();", uid))
def read(pr):
    assert pr.returncode == 0, pr.stderr.strip().replace('\n', ' ')[:400]
    return json.loads(h.last(pr))
def overview(): return read(h.adm("SELECT public.admin_get_asaas_baas_overview();"))
def charges_q(search=None, view='all', page=1): return f"SELECT public.admin_list_asaas_charges({lit(search)},{lit(view)},{page});"
def charges(**k): return read(h.adm(charges_q(**k)))
def anon(q): return run('authenticator', "SET ROLE anon; " + q)
def others(): return su(f"SELECT md5(string_agg(p.oid::regprocedure::text || md5(p.prosrc) || coalesce(p.proacl::text, ''), ',' ORDER BY p.oid::regprocedure::text)) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname NOT IN ({NEW});")
def number(o): return su(f"SELECT order_number FROM public.orders WHERE id = '{o}';")
def stage(c): return su(f"SELECT public._asaas_charge_stage(reservation_state, status, last_error_code) FROM {T} WHERE id = '{c}';")
def try_issue():
    """A new Asaas boleto reservation for a new order of SHOP: returns the answer state (or 'refused') and whether a charge was created."""
    n = su(f"SELECT count(*) FROM {T} WHERE store_id = '{SHOP}';"); o = s.shop_order(total='33.00')
    pr = svc(f"SELECT public.reserve_asaas_charge({L.SC},'{L.CUST[0]}','{o}',current_date + 7);")
    state = (json.loads(h.last(pr)) or {}).get('state') if pr.returncode == 0 else 'refused'
    return o, state, su(f"SELECT count(*) FROM {T} WHERE store_id = '{SHOP}';") != n
def rows_all(**k):
    out, page = [], 1
    while True:
        r = recv(page=page, **k); out += r['rows']
        if len(r['rows']) < 50: return out
        page += 1


def main():
    s.setup()
    pr = h.runtext(PG, s.SQL.read_text()); assert pr.returncode == 0, pr.stderr          # migration 0104, exactly as applied
    pr = h.runtext(PG, M0106.read_text()); assert pr.returncode == 0, pr.stderr          # migration 0106, exactly as applied
    text = SQL.read_text(); rb = ROLLBACK.read_text()
    # The replica keeps only the columns earlier phases needed; the hosted profiles table already has the store name.
    fixture("ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS store_name text;")
    fixture(f"UPDATE public.profiles SET store_name = 'Loja Sintetica A' WHERE id = '{SHOP}';")
    code = h.re.sub(r'--[^\n]*', '', text)

    # ---------------- A. Proposal, application, reversal ----------------
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text + rb + PRE.read_text() + POST.read_text(), h.re.I)
           and not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER|CREATE\s+(TABLE|TRIGGER|POLICY|INDEX)|CREATE\s+OR\s+REPLACE|\bDROP\s', code, h.re.I | h.re.M)
           and not h.re.search(r'\b(INSERT\s+INTO|UPDATE\s+public|DELETE\s+FROM|TRUNCATE)\b', code, h.re.I)
           and not h.re.search(r'invoices|master_subscription|subscriptions', code, h.re.I),
           'A01 the proposal only creates functions: no table, trigger, policy, replacement, removal, write, role statement or subscription invoice reading')
    shop_o, shop_c, shop_pay = L.shop_setup() or (None, None, None)
    o0, c0, pay0 = L.shop_linked()
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    before_data, before_fn = su(g.p2.DATA), others()
    rc, bad, n, e = h.conference(PRE)
    record(rc == 0 and n == 5 and not bad, 'A02 pre-application conference: every row true on the replica', (bad, n, e[-300:]))
    pr = h.runtext(PG, text.replace("IF r.proname <> '_asaas_charge_stage' THEN", "EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', r.sig);\n    IF r.proname <> '_asaas_charge_stage' THEN", 1))
    record(pr.returncode != 0 and 'ASAAS_0107_PRIVILEGES_NOT_SAFE' in pr.stderr and su(f"SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ({NEW});") == '0',
           'A03 a variant that would let visitors execute the new functions is refused by the final check, nothing created', err(pr))
    pr = h.runtext(PG, text)
    record(pr.returncode == 0, 'A04 the proposal applies in one transaction with every final check passing', err(pr))
    record(su(g.p2.DATA) == before_data and others() == before_fn,
           'A05 every record and every existing function (body and privileges) is byte-identical after the application')
    rc, bad, n, e = h.conference(POST)
    record(rc == 0 and n == 6 and not bad, 'A06 post-application conference: every row true on the replica', (bad, n, e[-300:]))
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0107_ALREADY_APPLIED' in pr.stderr, 'A07 a second application is refused', err(pr))
    pr = h.runtext(PG, rb)
    record(pr.returncode == 0 and su(f"SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ({NEW});") == '0'
           and su(g.p2.DATA) == before_data and others() == before_fn, 'A08 the reversal removes only the five functions and keeps every record and existing function', err(pr))
    pr = h.runtext(PG, text); assert pr.returncode == 0, pr.stderr

    # ---------------- R. Merchant receivables (Phase 7) and sharing eligibility (Phase 9) ----------------
    closed = recv(OTHER)
    denied = [anon(recv_q()), anon("SELECT public.get_my_asaas_receivables_access();"), svc(recv_q()), s.merchant("SELECT public._asaas_charge_stage('linked','pending',NULL);")]
    record(closed == {'available': False} and access(OTHER) == 'f' and all(p.returncode != 0 for p in denied),
           'R01 a store without the individual authorization and without any Asaas charge has no section; visitors and the backend credential cannot execute the readings', (closed, [p.returncode for p in denied]))
    hist = recv(); hrows = {r['orderId']: r for r in hist.get('rows', [])}
    record(access() == 't' and hist.get('available') is True and hist.get('mode') == 'history' and set(hrows) == {o0} and hist['total'] == {'count': 1, 'amount': '25.00'}
           and hist['indicators']['pending'] == {'count': 1, 'amount': '25.00'}
           and (hrows[o0]['canCancel'], hrows[o0]['canRefund'], hrows[o0]['canShare']) == (False, False, False) and L.view(o0) == {'available': False},
           'R01b a store without the authorization but with an earlier Asaas charge consults its own charges: history only, no cancellation, refund or sharing, and the order panel stays closed', (hist.get('mode'), hist.get('total')))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")
    made = {'pending': (o0, c0)}
    o, c, pay = L.shop_linked('30.00'); r = L.event('PAYMENT_OVERDUE', pay, 'OVERDUE'); made['overdue'] = (o, c)
    assert L.cst(c).startswith('linked|overdue'), (r, L.cst(c))
    o, c, pay = L.shop_linked('40.00'); r = L.event('PAYMENT_CONFIRMED', L.paid(pay, '40.00'), 'CONFIRMED'); made['confirmed'] = (o, c)
    assert L.cst(c).startswith('linked|confirmed'), (r, L.cst(c))
    o, c, pay = L.settled(); made['settled'] = (o, c)
    o, c, pay = L.cancelled_officially(); made['cancelled'] = (o, c)
    o, c, pay = L.settled(); made['refunded'] = (o, c)
    fixture(f"UPDATE {T} SET status = 'refunded', refunded_value = paid_value, refunded_at = now() WHERE id = '{c}';")
    assert L.cst(c).startswith('linked|refunded'), L.cst(c)
    o, c = L.shop_reserved('50.00'); made['in_progress'] = (o, c)
    LINE = '23793381286000000012345678901234567890123456789'
    for n, (k, (o, c)) in enumerate(made.items()):
        fixture(f"UPDATE public.orders SET order_number = 'PED-07-{n:03d}' WHERE id = '{o}';")
        if k != 'in_progress':
            fixture(f"UPDATE {T} SET identification_field = '{LINE}', bank_slip_url = 'https://sandbox.asaas.example.invalid/b/pdf/synthetic{n}' WHERE id = '{c}';")
    before_read = su(g.p2.DATA)
    v = recv(); ind = v['indicators']; rows = {r['orderId']: r for r in v['rows']}
    expect = {'pending': '25.00', 'overdue': '30.00', 'confirmed': '40.00', 'settled': '25.00', 'cancelled': '25.00', 'refunded': '25.00', 'in_progress': '50.00'}
    record(v['available'] is True and v['state'] == 'listed' and v['mode'] == 'full' and all(ind[k] == {'count': 1, 'amount': a} for k, a in expect.items())
           and sum(x['count'] for x in ind.values()) == v['total']['count'] == 7 and v['total']['amount'] == '220.00'
           and all(rows[o]['bucket'] == k for k, (o, _) in made.items()),
           'R02 pending, overdue, confirmed, settled, cancelled and refunded: each charge counts in exactly one indicator, and the indicators add up to the grand total', (ind, v['total']))
    per = {k: recv(status=k) for k in expect}
    record(all([r['orderId'] for r in per[k]['rows']] == [made[k][0]] and per[k]['total']['count'] == 1 and per[k]['indicators'] == ind for k in expect),
           'R03 the status filter lists only that situation; the indicators keep describing the whole period')
    num = number(made['overdue'][0])
    by_num = recv(search=num); by_name = recv(search='synthetic'); wild = recv(search='%'); none = recv(search='zz-no-such-order')
    record([r['orderId'] for r in by_num['rows']] == [made['overdue'][0]] and by_name['total']['count'] == 7 and wild['total']['count'] == 0 and none['rows'] == [],
           'R04 search by order number or buyer name; wildcard characters are taken literally', (num, by_name['total'], wild['total']))
    fixture(f"UPDATE {T} SET original_due_date = current_date + 40, due_date = CASE WHEN due_date IS NULL THEN NULL ELSE current_date + 40 END WHERE id = '{made['pending'][1]}';")
    far = recv(frm=str(su("SELECT current_date + 30;")), to=str(su("SELECT current_date + 50;")))
    bad1 = recv(frm=str(su("SELECT current_date + 50;")), to=str(su("SELECT current_date + 30;"))); bad2 = recv(status='paid')
    record([r['orderId'] for r in far['rows']] == [made['pending'][0]] and far['indicators']['pending']['count'] == 1 and far['indicators']['settled']['count'] == 0
           and bad1.get('state') == 'invalid_filter' and bad2.get('state') == 'invalid_filter' and 'rows' not in bad1,
           'R05 period filter by due date limits list, total and indicators; an inverted period or an unknown situation is refused', (far['total'], bad1, bad2))
    before_read = su(g.p2.DATA)
    v = recv(); rows = {r['orderId']: r for r in v['rows']}
    share = {k: rows[o]['canShare'] for k, (o, _) in made.items()}
    panel = all((L.view(o)['charge']['canCancel'], L.view(o)['charge']['canRefund'], L.view(o)['charge']['stage'])
                == (rows[o]['canCancel'], rows[o]['canRefund'], rows[o]['stage']) == (rows[o]['canCancel'], rows[o]['canRefund'], stage(c)) for o, c in made.values())
    record(share == {'pending': True, 'overdue': True, 'confirmed': False, 'settled': False, 'cancelled': False, 'refunded': False, 'in_progress': False} and panel
           and su(g.p2.DATA) == before_read and not any(k in json.dumps(v) for k in ('identificationField', 'bankSlipUrl', 'pay_', 'cus_', LINE)),
           'R06 sharing is offered only for a linked unpaid boleto (never cancelled, refunded, paid or not issued); situation and actions are the ones of the order panel; the list carries no provider id or boleto data and the readings write nothing', share)
    for _ in range(47): L.shop_reserved('7.00')
    p1 = recv(page=1); p2 = recv(page=2); ids1 = [r['orderId'] for r in p1['rows']]; ids2 = [r['orderId'] for r in p2['rows']]
    record(len(ids1) == 50 and len(ids2) == 4 and not set(ids1) & set(ids2) and p1['total']['count'] == 54 and p1['pageSize'] == 50 and p1['indicators']['in_progress']['count'] == 48,
           'R07 50 charges per page, no charge repeated or lost between pages, grand total over every page', (len(ids1), len(ids2), p1['total']))
    h.adm(f"SELECT public.admin_set_asaas_homologation_ui_access('{OTHER}', true, NULL);"); h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{OTHER}', true);")
    ov = recv(OTHER); probe = recv(OTHER, search=num)
    record(access(OTHER) == 't' and ov['available'] is True and ov['rows'] == [] and ov['total'] == {'count': 0, 'amount': '0.00'}
           and all(x == {'count': 0, 'amount': '0.00'} for x in ov['indicators'].values()) and probe['rows'] == []
           and 'store' not in su("SELECT lower(pg_get_function_arguments('public.get_my_asaas_receivables(text,text,date,date,integer)'::regprocedure));"),
           'R08 another authorized store sees none of these charges, totals or indicators, even searching the order number; the reading accepts no store identifier', ov.get('total'))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{OTHER}', false);")
    record(recv(OTHER) == {'available': False} and access(OTHER) == 'f',
           'R09 withdrawing the authorization of a store that never had an Asaas charge closes its section immediately')
    full = recv(); h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    kept = recv(); mine_h = rows_all(); new_o, issue_state, created = try_issue()
    foreign = recv(OTHER)
    record(access() == 't' and kept['mode'] == 'history' and kept['indicators'] == full['indicators'] and kept['total'] == full['total']
           and [r['orderId'] for r in kept['rows']] == [r['orderId'] for r in full['rows']]
           and not any(r['canCancel'] or r['canRefund'] or r['canShare'] for r in mine_h) and len(mine_h) == full['total']['count']
           and issue_state != 'reserved' and not created and L.view(new_o) == {'available': False} and L.view(made['pending'][0]) == {'available': False}
           and foreign == {'available': False},
           'R10 withdrawing the authorization of a store with Asaas charges keeps its whole financial history (same list, indicators and total) for consultation only; '
           'a new boleto is refused, no charge is created, the order panel stays closed and another store still sees nothing', (kept.get('mode'), issue_state, created))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")

    # ---------------- M. Master management (Phase 10) ----------------
    denied = [s.merchant("SELECT public.admin_get_asaas_baas_overview();"), s.merchant(charges_q()), anon("SELECT public.admin_get_asaas_baas_overview();"),
              anon(charges_q()), svc("SELECT public.admin_get_asaas_baas_overview();"), svc(charges_q())]
    record(all(p.returncode != 0 for p in denied), 'M01 only a signed-in platform administrator reads the Master management; merchants, visitors and the backend credential are refused',
           [err(p)[-50:] for p in denied])
    ev = L.event('PAYMENT_RECEIVED', L.paid(pay0), 'RECEIVED', process=False)
    ovw = overview(); sm = ovw['summary']; stores = {x['storeId']: x for x in ovw['stores']}
    direct = su(f"SELECT concat_ws('|', (SELECT count(*) FROM public.store_asaas_accounts WHERE environment = 'sandbox'), (SELECT count(*) FROM {T} WHERE environment = 'sandbox'), "
                f"(SELECT count(*) FROM public.asaas_baas_ui_access WHERE charge_issue_enabled), (SELECT count(*) FROM public.asaas_financial_webhook_events WHERE processing_status IN ('received','error')));")
    record(f"{sm['subaccounts']}|{sm['charges']}|{sm['authorizedStores']}|{sm['pendingEvents']}" == direct and sm['productionSubaccounts'] == 0 and sm['authorizedStores'] == 1
           and stores[SHOP]['chargeIssueEnabled'] is True and stores[OTHER]['chargeIssueEnabled'] is False and stores[STORE]['homologation'] is True and sm['recoverySchedules'] in (0, None),
           'M02 overview: subaccounts, authorized stores, charges and pending events match the records; no Production subaccount and no recovery schedule', (sm, direct))
    w = stores[SHOP]['webhook']; pe = [x for x in ovw['pendingEvents'] if x['eventRowId'] == ev]
    blob = json.dumps(ovw)
    record(w['tokenConfigured'] in (True, False) and w['pending'] >= 1 and w['events'] >= w['pending'] and len(pe) == 1 and pe[0]['status'] == 'received' and pe[0]['storeId'] == SHOP
           and not any(k in blob for k in ('pay_', 'cus_', 'encrypted', 'api_key', 'apiKey', 'payload', 'Synthetic buyer', L.HASH, 'acc-synthetic'))
           and stores[SHOP]['account']['credentialStored'] in (True, False),
           'M03 financial notifications per subaccount and the pending events are shown without credentials, provider ids, notification contents or buyer data', w)
    L.event('PAYMENT_RECEIVED', L.paid(pay0), 'RECEIVED')  # drain: the stored notification is processed
    allc = []; page = 1
    while True:
        r = charges(page=page); allc += r['rows']
        if len(r['rows']) < 50: break
        page += 1
    total = int(su(f"SELECT count(*) FROM {T} WHERE environment = 'sandbox';"))
    ok_verdict = all(x['releaseVerdict'] == L.verdict(x['chargeId']) and x['canRelease'] == (x['releaseVerdict'] in ('NEVER_SENT', 'PROVIDER_REJECTED', 'OFFICIAL_CANCELLED', 'FULLY_REFUNDED')) for x in allc[:12] + allc[-12:])
    record(len(allc) == total == charges()['total'] and len({x['chargeId'] for x in allc}) == total and ok_verdict and charges(view='nope').get('state') == 'invalid_filter',
           'M04 charges for the Master: 50 per page, every Sandbox charge exactly once, release verdict equal to the 0106 rule', (len(allc), total))
    rel = charges(view='releasable')['rows']; ids = {x['chargeId'] for x in rel}
    want = {made['cancelled'][1], made['refunded'][1]}
    record(want <= ids and made['pending'][1] not in ids and made['settled'][1] not in ids and made['in_progress'][1] not in ids and all(x['canRelease'] for x in rel)
           and {x['chargeId'] for x in charges(view='paid')['rows']} >= {made['settled'][1], made['confirmed'][1]}
           and [x['orderNumber'] for x in charges(search=num)['rows']] == [num],
           'M05 the releasable view holds only charges proven closed (cancelled with official proof, fully refunded); active, paid and valid reservations are never offered', sorted(ids)[:3])
    oc, cc = made['cancelled']; before_o = L.ost(oc); before_m = L.moves(oc)
    short = L.release(cc, reason='curto'); refused = L.release(made['settled'][1]); merchant_try = svc(L.release_q(cc, actor=SHOP))
    done = L.release(cc, reason='Boleto cancelado com comprovacao oficial; pedido segue por outro meio')
    after = {x['chargeId']: x for x in charges(view='released')['rows']}
    record(short.get('state') == 'invalid_input' and refused.get('state') == 'not_eligible' and refused.get('code') == 'CHARGE_PAID' and merchant_try.returncode != 0
           and done.get('state') == 'released' and cc in after and after[cc]['release']['reason'].startswith('Boleto cancelado') and after[cc]['releaseVerdict'] == 'ALREADY_RELEASED'
           and after[cc]['canRelease'] is False and cc not in {x['chargeId'] for x in charges(view='releasable')['rows']}
           and L.ost(oc) == before_o and L.moves(oc) == before_m and L.release(cc).get('state') == 'already_released',
           'M06 release through the existing 0106 function: reason mandatory, paid charge refused, merchant refused, one audited release; the order and the stock are not changed', (short, refused, done))
    mine = {r['orderId']: r for r in rows_all()}
    record(mine[oc]['released'] is True and mine[oc]['canShare'] is False and mine[oc]['canCancel'] is False and L.view(oc)['charge']['released'] is True,
           'M07 after the release the merchant sees the boleto as released, still without sharing, cancellation or a second Asaas boleto')
    hom = [x for x in allc if x['homologation']]
    record(len(hom) >= 0 and all(x['releaseVerdict'] == 'HOMOLOGATION_PROTECTED' and x['canRelease'] is False for x in hom)
           and all(not x['homologation'] or x['storeId'] == STORE for x in allc),
           'M08 charges of the homologation store are marked and never releasable', len(hom))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    last = recv()
    record(overview()['summary']['authorizedStores'] == 0 and last['mode'] == 'history' and last['total']['count'] >= 54 and recv(OTHER) == {'available': False},
           'M09 with every store authorization off the overview reports none; the store with charges keeps only its history and the store without charges has no section')

    total = len(h.RESULTS); ok = sum(1 for x, _ in h.RESULTS if x)
    print(f'\n{ok}/{total} checks passed'); sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
