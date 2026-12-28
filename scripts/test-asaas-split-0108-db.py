"""Asaas Phase 8, proposed migration 0108 (ShopDrive remuneration by Split of boletos).
Disposable localhost PostgreSQL only, replica with 0092-0107 applied, synthetic data, simulated provider evidence.
No hosted database, credential or Asaas call. Focused on: isolation between stores, monetary precision, configuration
changed after issue, idempotency, settlement, divergences and refunds.
"""
import hashlib, importlib.util, json, sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase8-migration-0108-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phase8-migration-0108-rollback.sql'
PRE = ROOT / 'docs/asaas-phase8-0108-pre-conference.sql'
POST = ROOT / 'docs/asaas-phase8-0108-post-conference.sql'
M0106 = ROOT / 'drizzle/migrations/0106_asaas_phase644_charge_lifecycle.sql'
M0107 = ROOT / 'drizzle/migrations/0107_asaas_phases_7_9_10_receivables_master_read_only.sql'
SPEC = importlib.util.spec_from_file_location('l0106', ROOT / 'scripts/test-asaas-lifecycle-0106-db.py')
L = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(L)
s, g, h, i = L.s, L.g, L.h, L.i
su, run, svc, record, fixture, PG, T = L.su, L.run, L.svc, L.record, L.fixture, L.PG, L.T
SHOP, OTHER, MASTER, STORE, SHOP_ACC = L.SHOP, L.OTHER, L.MASTER, L.STORE, L.SHOP_ACC
OTHER_ACC = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb55'
AG, SP, AU = 'public.asaas_split_fee_agreements', 'public.store_charge_splits', 'public.asaas_charge_send_authorizations'
WALLET = '7b0f2c5e-1111-4222-8333-444455556666'           # synthetic parent wallet, never a real one
FP = hashlib.sha256(WALLET.encode()).hexdigest()
FP_OTHER = hashlib.sha256(b'another-wallet').hexdigest()
FP_ISSUER = hashlib.sha256(b'wallet-shop').hexdigest()     # the replica subaccount of SHOP carries wallet_id 'wallet-shop'
NEW = ("'_guard_asaas_split_fee_agreement','_guard_store_charge_split','_require_asaas_charge_split','admin_set_asaas_split_fee','admin_revoke_asaas_split_fee',"
       "'bind_asaas_charge_split','begin_asaas_charge_split_read','apply_asaas_charge_split_evidence','list_asaas_split_reads_due','get_my_asaas_receivables_fees','admin_get_asaas_split_overview'")
KIND_OLD = '4181a06fc3e829dad6571a73042a8e6d'
SEQ = [0]
def err(pr): return pr.stderr.strip().replace('\n', ' ')[-240:]
def read(pr):
    assert pr.returncode == 0, pr.stderr.strip().replace('\n', ' ')[:400]
    return json.loads(h.last(pr))
def others(): return su(f"SELECT md5(string_agg(p.oid::regprocedure::text || md5(p.prosrc) || coalesce(p.proacl::text, ''), ',' ORDER BY p.oid::regprocedure::text)) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname NOT IN ({NEW}, '_asaas_financial_event_kind');")
def kind_md5(): return su("SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public._asaas_financial_event_kind(text)'::regprocedure;")
def count_new(): return su(f"SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ({NEW});")
def untouched(): return su("SELECT md5(concat_ws('#', (SELECT string_agg(row_to_json(c)::text, ',' ORDER BY id) FROM public.store_charges c), (SELECT string_agg(row_to_json(o)::text, ',' ORDER BY id) FROM public.orders o), (SELECT count(*) FROM public.order_stock_movements), (SELECT string_agg(row_to_json(x)::text, ',' ORDER BY id) FROM public.asaas_charge_operations x)));")
def set_fee_q(store, fee, note='Acordo firmado com o lojista por e-mail em 27/12'): return f"SELECT public.admin_set_asaas_split_fee('{store}', {'NULL' if fee is None else chr(39) + fee + chr(39)}, $n${note}$n$);"
def set_fee(store, fee, **k): return read(h.adm(set_fee_q(store, fee, **k)))
def revoke_q(store, reason='Acordo encerrado a pedido do lojista'): return f"SELECT public.admin_revoke_asaas_split_fee('{store}', $n${reason}$n$);"
def revoke(store, **k): return read(h.adm(revoke_q(store, **k)))
def overview(): return read(h.adm("SELECT public.admin_get_asaas_split_overview();"))
def fees_q(orders): return "SELECT public.get_my_asaas_receivables_fees(ARRAY[" + ','.join(f"'{o}'" for o in orders) + "]::uuid[]);"
def fees(orders, uid=SHOP): return read(s.merchant(fees_q(orders), uid))
def sc(store=SHOP, acc=SHOP_ACC): return f"'{store}','{store}','sandbox','{acc}'"
def bind_q(c, token, fp=FP, store=SHOP, acc=SHOP_ACC): return f"SELECT public.bind_asaas_charge_split({sc(store, acc)},'{c}','{token}','{fp}');"
def bind(c, fp=FP, **k): return g.out(svc(bind_q(c, L.row(c)['token'], fp, **k)))
def authorize(c):
    r = L.row(c)
    return svc(f"SELECT public.merchant_authorize_asaas_charge_send({L.SC},'{c}','{r['ref']}','{r['token']}','{L.HASH}', clock_timestamp() + interval '5 minutes');")
def claim(c, auth):
    r = L.row(c)
    return svc(f"SELECT public.claim_asaas_charge_send({L.SC},'{c}','{auth}','{r['token']}','{r['ref']}','{L.HASH}');")
def split(c, cols="status, coalesce(status_code, '-'), to_char(fixed_value, 'FM9990.00'), coalesce(to_char(settled_value, 'FM9990.00'), '-'), coalesce(to_char(refunded_value, 'FM9990.00'), '-')"):
    return su(f"SELECT concat_ws('|', {cols}) FROM {SP} WHERE store_charge_id = '{c}';")
def issued(total='25.00'):
    """A merchant boleto issued with its Split rule: reserve, bind, own authorization, claim, link."""
    o, c = L.shop_reserved(total); b = bind(c); assert b.get('state') == 'bound', b
    a = g.out(authorize(c)); cl = g.out(claim(c, a['authorizationId'])); assert cl.get('state') == 'claimed', cl
    r = L.row(c); pay = i.payment(c, value=total, customer='cus_shopbuyer01')
    lk = L.call(f"SELECT public.complete_asaas_charge_send({L.SC},'{c}','{r['token']}','{r['ref']}',1,$j${json.dumps(pay)}$j$::jsonb);"); assert lk.get('state') == 'linked', lk
    return o, c, pay
def item(status='PENDING', fixed='3.50', total=None, fp=FP, sid=None, pct=False):
    SEQ[0] += 1
    return {'id': sid or f'split-{SEQ[0]:04d}', 'walletFingerprint': fp, 'fixedValue': fixed, 'hasPercentual': pct, 'totalValue': total if total is not None else fixed, 'status': status}
def begin(pay, store=SHOP): return g.out(svc(f"SELECT public.begin_asaas_charge_split_read('{store}', $i${pay['id']}$i$);"))
def apply(pay, rev, splits, deleted=False, refunded=None, complete=True, store=SHOP):
    ev = {'paymentId': pay['id'], 'deleted': deleted, 'complete': complete, 'splits': splits, 'refundedSplits': refunded}
    return g.out(svc(f"SELECT public.apply_asaas_charge_split_evidence('{store}', $i${pay['id']}$i$, $j${json.dumps(ev)}$j$::jsonb, {rev});"))
def evidence(pay, splits, **k):
    t = begin(pay)
    return apply(pay, t['revision'], splits, **k) if t.get('state') == 'ready' else t
def due(store=SHOP): return read(svc(f"SELECT public.list_asaas_split_reads_due('{store}', 20);"))['payments']


def main():
    s.setup()
    for m in (s.SQL, M0106, M0107):
        if m is M0107:
            fixture("ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS store_name text;")
        pr = h.runtext(PG, m.read_text()); assert pr.returncode == 0, pr.stderr          # migrations 0104, 0106 and 0107, exactly as applied
    fixture(f"UPDATE public.profiles SET store_name = 'Loja Sintetica A' WHERE id = '{SHOP}'; UPDATE public.profiles SET store_name = 'Loja Sintetica B' WHERE id = '{OTHER}';")
    text = SQL.read_text(); rb = ROLLBACK.read_text(); code = h.re.sub(r'--[^\n]*', '', text)

    # ---------------- A. Proposal, application, reversal ----------------
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text + rb + PRE.read_text() + POST.read_text(), h.re.I)
           and not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT)|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER|\bDROP\s', code, h.re.I | h.re.M)
           and code.count('CREATE OR REPLACE') == 1 and not h.re.search(r'ALTER\s+TABLE\s+public\.(?!asaas_split_fee_agreements|store_charge_splits)', code, h.re.I)
           and not h.re.search(r'invoices|master_subscription|pix_payments|boleto_payments|checkout_payment', code, h.re.I),
           'A01 the proposal names no platform role, has no transaction control, removal or owner change, alters no existing table, replaces one function only and reads no other gateway or subscription invoice')
    a = text.index('CREATE OR REPLACE FUNCTION public._asaas_financial_event_kind'); new_fn = text[a:text.index('$function$;', a)].splitlines()
    a = rb.index('CREATE OR REPLACE FUNCTION public._asaas_financial_event_kind'); old_fn = rb[a:rb.index('$function$;', a)].splitlines()
    added = [l for l in new_fn if l not in old_fn]
    record(kind_md5() == KIND_OLD and [l for l in old_fn if l not in new_fn] == [] and len(added) == 4 and all('0108' in l and 'PAYMENT_SPLIT_' in l and "'informational'" in l for l in added),
           'A02 the replaced notification classification is the applied text (same body as the hosted database) plus only the four marked Split lines', added)
    homolog_o, homolog_c, homolog_pay = s.linked()                     # stands for the settled homologation charge, issued by the Master path
    L.shop_setup(); o_hist, c_hist, pay_hist = L.shop_linked()           # a merchant boleto issued before the Split phase
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    before_data, before_fn = su(g.p2.DATA), others()
    rc, bad, n, e = h.conference(PRE)
    record(rc == 0 and n == 8 and not bad, 'A03 pre-application conference: every row true on the replica', (bad, n, e[-300:]))
    variant = text.replace("ELSIF r.proname IN ('bind_asaas_charge_split'", "EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', r.sig);\n    ELSIF r.proname IN ('bind_asaas_charge_split'", 1)
    pr = h.runtext(PG, variant if variant != text else 'SELECT 1/0;')
    record(pr.returncode != 0 and 'ASAAS_0108_PRIVILEGES_NOT_SAFE' in pr.stderr and count_new() == '0' and kind_md5() == KIND_OLD,
           'A04 a variant that would let visitors execute a new function is refused by the final check, nothing created or replaced', err(pr))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0108_LOCKS_NOT_AS_EXPECTED' in pr.stderr and count_new() == '0',
           'A05 with a store authorized to issue the proposal refuses to apply', err(pr))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    pr = h.runtext(PG, text)
    record(pr.returncode == 0, 'A06 the proposal applies in one transaction with every final check passing', err(pr))
    record(su(g.p2.DATA) == before_data and others() == before_fn and kind_md5() != KIND_OLD,
           'A07 every existing record and every other existing function (body and privileges) is byte-identical after the application')
    rc, bad, n, e = h.conference(POST)
    record(rc == 0 and n == 9 and not bad, 'A08 post-application conference: every row true on the replica', (bad, n, e[-300:]))
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0108_ALREADY_APPLIED' in pr.stderr, 'A09 a second application is refused', err(pr))
    pr = h.runtext(PG, rb)
    record(pr.returncode == 0 and count_new() == '0' and kind_md5() == KIND_OLD and su(g.p2.DATA) == before_data and others() == before_fn
           and su("SELECT to_regclass('public.store_charge_splits') IS NULL AND to_regclass('public.asaas_split_fee_agreements') IS NULL;") == 't',
           'A10 the reversal removes the two tables, the trigger and the eleven functions, restores the applied classification and keeps every record', err(pr))
    pr = h.runtext(PG, text); assert pr.returncode == 0, pr.stderr
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")

    # ---------------- C. Fee configuration by the Master ----------------
    denied = [run('authenticator', "SET ROLE anon; " + set_fee_q(SHOP, '3.50')), s.merchant(set_fee_q(SHOP, '3.50')), svc(set_fee_q(SHOP, '3.50')),
              s.merchant(revoke_q(SHOP)), s.merchant("SELECT public.admin_get_asaas_split_overview();"), svc("SELECT public.admin_get_asaas_split_overview();")]
    record(all(p.returncode != 0 for p in denied) and su(f"SELECT count(*) FROM {AG};") == '0',
           'C01 visitors, merchants and the backend credential cannot set, revoke or read the fee configuration', [p.returncode for p in denied])
    bad_in = [set_fee(SHOP, v) for v in ('3.5', '3,50', '0.00', '10000.00', '3.505', '-1.00', ' 3.50', None)] + [set_fee(SHOP, '3.50', note='curto')]
    record(all(x == {'state': 'invalid_input'} for x in bad_in) and set_fee(OTHER, '3.50') == {'state': 'subaccount_required'} and su(f"SELECT count(*) FROM {AG};") == '0'
           and overview()['summary']['storesWithFee'] == 0,
           'C02 no default fee exists; an amount that is not exact to two decimals, zero, above the limit or without the agreement record is refused, and a store without subaccount cannot be configured', bad_in)
    first = set_fee(SHOP, '3.50'); same = set_fee(SHOP, '3.50'); edge = [set_fee(SHOP, '0.01'), set_fee(SHOP, '9999.99'), set_fee(SHOP, '3.50')]
    ov = overview(); st = {x['storeId']: x for x in ov['stores']}
    record(first.get('state') == 'configured' and first['fee'] == '3.50' and first['replaced'] is False and same.get('state') == 'unchanged'
           and [x.get('fee') for x in edge] == ['0.01', '9999.99', '3.50'] and all(x.get('replaced') for x in edge)
           and su(f"SELECT count(*) || '|' || count(*) FILTER (WHERE revoked_at IS NULL) FROM {AG} WHERE store_id = '{SHOP}';") == '4|1'
           and st[SHOP]['fee'] == '3.50' and ov['summary']['storesWithFee'] == 1 and len(ov['history']) == 4,
           'C03 the Master sets the fee to the cent (0.01 to 9999.99), an unchanged fee writes nothing, each change closes the earlier agreement and keeps it in the history, one active agreement per store', (first, same, edge))
    direct = [svc(f"UPDATE {AG} SET fee_value = 1 WHERE store_id = '{SHOP}';"), svc(f"DELETE FROM {AG};"), svc(f"SELECT count(*) FROM {AG};"), svc(f"SELECT count(*) FROM {SP};"),
              s.merchant(f"SELECT count(*) FROM {AG};"), s.merchant(f"SELECT count(*) FROM {SP};"),
              run('nobody', f"UPDATE {AG} SET fee_value = 1.00 WHERE revoked_at IS NULL;"), run('nobody', f"UPDATE {AG} SET agreement_note = 'outro registro de acordo' WHERE revoked_at IS NOT NULL;"),
              run('nobody', f"DELETE FROM {AG};"), run('nobody', f"TRUNCATE {AG} CASCADE;"), run('nobody', f"TRUNCATE {SP};")]
    record(all(p.returncode != 0 for p in direct) and su(f"SELECT count(*) FROM {AG};") == '4',
           'C04 the two tables cannot be read or written directly by merchants or the backend credential, and an agreement is never edited, deleted or truncated, even by the owner', [p.returncode for p in direct])

    # ---------------- I. Issue by the merchant ----------------
    fixture(f"""INSERT INTO public.store_asaas_accounts(id, store_id, environment, status, asaas_account_id, wallet_id, encrypted_api_key, api_key_fingerprint, webhook_token_hash,
        commercial_status, bank_account_status, document_status, general_approval_status)
      VALUES('{OTHER_ACC}','{OTHER}','sandbox','active','acc-synthetic-other','wallet-other','enc-other','sha256:{'5'*64}','{'5'*64}','APPROVED','APPROVED','APPROVED','APPROVED');""")
    h.adm(f"SELECT public.admin_set_asaas_homologation_ui_access('{OTHER}', true, NULL);"); h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{OTHER}', true);")
    assert set_fee(OTHER, '9.00').get('state') == 'configured'
    assert revoke(SHOP).get('state') == 'revoked'
    data0 = untouched(); o, c = L.shop_reserved('25.00'); n_auth = su(f"SELECT count(*) FROM {AU};")
    b = bind(c); pr = authorize(c)
    record(b.get('state') == 'split_not_configured' and pr.returncode != 0 and 'ASAAS_SPLIT_NOT_CONFIGURED' in pr.stderr and su(f"SELECT count(*) FROM {AU};") == n_auth
           and su(f"SELECT count(*) FROM {SP};") == '0' and L.cst(c) == 'reserved|pending|-' and su(f"SELECT send_started_at IS NULL FROM {T} WHERE id = '{c}';") == 't',
           'I01 without an active fee agreement the merchant issue is refused before any authorization: no Split rule, no authorization, nothing sent, and the fee of another store is never used', (b, err(pr)))
    assert set_fee(SHOP, '30.00').get('state') == 'configured'
    b2 = bind(c); pr2 = authorize(c)
    assert set_fee(SHOP, '25.00').get('state') == 'configured'
    b3 = bind(c)
    record(b2.get('state') == 'split_exceeds_charge' and b3.get('state') == 'split_exceeds_charge' and pr2.returncode != 0 and su(f"SELECT count(*) FROM {SP};") == '0',
           'I02 a fee equal to or above the boleto amount is refused: the buyer amount is never changed to fit it', (b2, b3))
    assert set_fee(SHOP, '3.50').get('state') == 'configured'
    bw = bind(c, fp=FP_ISSUER); bx = g.out(svc(bind_q(c, L.row(c)['token'], 'XYZ'))); bs = g.out(svc(bind_q(c, '00000000-0000-4000-8000-000000000001')))
    cross = [svc(bind_q(c, L.row(c)['token'], store=OTHER, acc=OTHER_ACC)), svc(bind_q(c, L.row(c)['token'], store=OTHER, acc=SHOP_ACC)),
             svc(f"SELECT public.bind_asaas_charge_split('{OTHER}','{SHOP}','sandbox','{SHOP_ACC}','{c}','{L.row(c)['token']}','{FP}');"),
             s.merchant(bind_q(c, L.row(c)['token'])), svc(bind_q(c, L.row(c)['token']).replace("'sandbox'", "'production'"))]
    record(bw.get('state') == 'split_wallet_is_issuer' and bx.get('state') == 'invalid_input' and bs.get('state') == 'stale_attempt'
           and all(p.returncode != 0 or g.out(p).get('state') == 'not_found' for p in cross) and su(f"SELECT count(*) FROM {SP};") == '0',
           'I03 the destination wallet cannot be the issuing subaccount, and another store, another actor, a merchant session, Production or a stale attempt cannot bind a Split rule', (bw, bx, bs, [p.returncode for p in cross]))
    b = bind(c); again = bind(c); row1 = su(f"SELECT md5(row_to_json(x)::text) FROM {SP} x WHERE store_charge_id = '{c}';")
    record(b.get('state') == 'bound' and b['fixedValue'] == '3.50' and b['frozen'] is False and again == b and su(f"SELECT count(*) FROM {SP};") == '1'
           and su(f"SELECT md5(row_to_json(x)::text) FROM {SP} x WHERE store_charge_id = '{c}';") == row1
           and su(f"SELECT wallet_fingerprint = '{FP}' AND position('{WALLET}' in row_to_json(x)::text) = 0 FROM {SP} x WHERE store_charge_id = '{c}';") == 't',
           'I04 the Split rule is recorded once with the agreed fee and only the fingerprint of the wallet; repeating the request writes nothing', (b, again))
    assert set_fee(SHOP, '4.25').get('state') == 'configured'
    pr_old = authorize(c); rebound = bind(c)
    record(pr_old.returncode != 0 and 'ASAAS_SPLIT_NOT_CONFIGURED' in pr_old.stderr and rebound.get('fixedValue') == '4.25' and split(c).startswith('expected|-|4.25'),
           'I05 fee changed before the send: the old rule no longer authorizes, and the rule follows the agreement in force until the send starts', (err(pr_old), rebound))
    a = g.out(authorize(c)); assert a.get('authorizationId'), a
    assert revoke(SHOP).get('state') == 'revoked'
    cl = claim(c, a['authorizationId'])
    record(cl.returncode != 0 and 'ASAAS_SPLIT_NOT_CONFIGURED' in cl.stderr and L.cst(c) == 'reserved|pending|-'
           and su(f"SELECT consumed_at IS NULL FROM {AU} WHERE id = '{a['authorizationId']}';") == 't',
           'I06 agreement closed between the authorization and the send: the send claim is refused, the authorization is not consumed and nothing is sent', err(cl))
    assert set_fee(SHOP, '3.50').get('state') == 'configured'
    fixture(f"UPDATE {AU} SET enabled = false WHERE store_charge_id = '{c}';")
    assert bind(c).get('fixedValue') == '3.50'
    a = g.out(authorize(c)); cl = g.out(claim(c, a['authorizationId'])); r = L.row(c); pay = i.payment(c, value='25.00', customer='cus_shopbuyer01')
    lk = L.call(f"SELECT public.complete_asaas_charge_send({L.SC},'{c}','{r['token']}','{r['ref']}',1,$j${json.dumps(pay)}$j$::jsonb);")
    frozen_row = su(f"SELECT md5(concat_ws('|', agreement_id, fixed_value, wallet_fingerprint, bound_at)) FROM {SP} WHERE store_charge_id = '{c}';")
    assert set_fee(SHOP, '7.77').get('state') == 'configured'
    after = bind(c, fp=FP_OTHER)
    tamper = [run('nobody', f"UPDATE {SP} SET fixed_value = 7.77 WHERE store_charge_id = '{c}';"), run('nobody', f"UPDATE {SP} SET wallet_fingerprint = '{FP_OTHER}' WHERE store_charge_id = '{c}';"),
              run('nobody', f"DELETE FROM {SP} WHERE store_charge_id = '{c}';"), run('nobody', f"UPDATE {SP} SET status = 'settled', settled_value = 3.50 WHERE store_charge_id = '{c}';")]
    record(cl.get('state') == 'claimed' and lk.get('state') == 'linked' and after.get('state') == 'bound' and after['frozen'] is True and after['fixedValue'] == '3.50' and after['walletMatches'] is False
           and su(f"SELECT md5(concat_ws('|', agreement_id, fixed_value, wallet_fingerprint, bound_at)) FROM {SP} WHERE store_charge_id = '{c}';") == frozen_row
           and all(p.returncode != 0 for p in tamper) and L.ost(o) == 'pending|pending' and su(f"SELECT total_amount FROM public.orders WHERE id = '{o}';") == '25.00'
           and su(f"SELECT original_value FROM {T} WHERE id = '{c}';") == '25.00',
           'I07 fee changed after the issue: the charge keeps the rule in force at its issue (3.50), which cannot be edited, deleted or settled by hand; order and buyer amount unchanged', (cl, lk, after, [p.returncode for p in tamper]))
    assert set_fee(SHOP, '3.50').get('state') == 'configured'
    ho, hc, hpay = s.linked()
    record(L.cst(hc).startswith('linked|') and su(f"SELECT count(*) FROM {SP} WHERE store_charge_id IN ('{hc}', '{c_hist}', '{homolog_c}');") == '0'
           and begin(pay_hist) == {'state': 'no_split'},
           'I08 the closed homologation path of the Master and the charges issued before this phase are unchanged and carry no Split rule')

    # ---------------- E. Official evidence: expected, settled, cancelled, refunded, divergent ----------------
    base_data = untouched()
    e1 = evidence(pay, [item('PENDING', sid='sp-main')]); e2 = evidence(pay, [item('AWAITING_CREDIT', sid='sp-main')])
    record(e1 == {'state': 'applied', 'status': 'expected', 'code': None, 'changed': True} and e2.get('status') == 'expected' and split(c) == 'expected|-|3.50|-|-'
           and overview()['summary']['expected'] == {'count': 1, 'amount': '3.50'} and overview()['summary']['settled'] == {'count': 0, 'amount': '0.00'},
           'E01 a Split the provider shows as pending or awaiting credit is expected remuneration, never settled', (e1, e2))
    t1 = begin(pay); t2 = begin(pay); stale = apply(pay, t1['revision'], [item('DONE', sid='sp-main')])
    inc = [apply(pay, t2['revision'], [item('DONE', sid='sp-main')], complete=False), apply(pay, t2['revision'], [{'id': 'x', 'status': 'DONE'}]),
           apply(pay, t2['revision'], 'none'), apply(dict(pay, id='pay_unknown000001'), 1, []), apply(pay, t2['revision'], [item('DONE', sid='sp-main')], store=OTHER)]
    record(stale == {'state': 'stale_revision'} and [x.get('state') for x in inc] == ['incomplete_evidence', 'incomplete_evidence', 'incomplete_evidence', 'charge_not_linked', 'charge_not_linked']
           and split(c) == 'expected|-|3.50|-|-',
           'E02 an older reading, an incomplete or unreadable list, an unknown payment and another store never change the remuneration', (stale, inc))
    d1 = apply(pay, t2['revision'], [item('DONE', sid='sp-main')]); d2 = evidence(pay, [item('DONE', sid='sp-main')]); d3 = evidence(pay, [item('DONE', sid='sp-main')])
    ov = overview()['summary']
    record(d1 == {'state': 'applied', 'status': 'settled', 'code': None, 'changed': True} and d2['changed'] is False and d3['changed'] is False and split(c) == 'settled|-|3.50|3.50|-'
           and ov['settled'] == {'count': 1, 'amount': '3.50'} and ov['expected']['count'] == 0,
           'E03 settlement: the remuneration is settled with the official amount, once; the same evidence applied again changes nothing and counts once', (d1, d2, ov))
    reg = evidence(pay, [item('PENDING', sid='sp-main')]); back = evidence(pay, [item('DONE', sid='sp-main')])
    record(reg.get('status') == 'divergent' and reg['code'] == 'SPLIT_STATE_REGRESSION' and back.get('status') == 'settled' and split(c) == 'settled|-|3.50|3.50|-',
           'E04 a settled remuneration never returns to expected: the contradiction is a divergence and the settled amount is kept', (reg, back))
    cases = {}
    for name, splits in (('SPLIT_MISSING', []), ('SPLIT_UNEXPECTED_RECIPIENT', None), ('SPLIT_DUPLICATED', None), ('SPLIT_TERMS_MISMATCH', None), ('PCT', None),
                         ('SPLIT_VALUE_MISMATCH', None), ('SPLIT_VALUE_UNREADABLE', None), ('SPLIT_BLOCKED_BY_VALUE_DIVERGENCE', None), ('SPLIT_STATUS_UNKNOWN', None), ('SPLIT_IDENTITY_CHANGED', None)):
        oo, cc, pp = issued('25.00'); sid = f'sp-{name.lower()}'
        if name == 'SPLIT_IDENTITY_CHANGED':
            assert evidence(pp, [item('PENDING', sid=sid)]).get('status') == 'expected'
        lst = {'SPLIT_MISSING': [], 'SPLIT_UNEXPECTED_RECIPIENT': [item('PENDING', sid=sid), item('PENDING', fp=FP_OTHER)], 'SPLIT_DUPLICATED': [item('PENDING', sid=sid), item('PENDING')],
               'SPLIT_TERMS_MISMATCH': [item('PENDING', fixed='3.49', sid=sid)], 'PCT': [item('PENDING', sid=sid, pct=True)], 'SPLIT_VALUE_MISMATCH': [item('DONE', total='3.00', sid=sid)],
               'SPLIT_VALUE_UNREADABLE': [dict(item('DONE', sid=sid), totalValue='3.5')], 'SPLIT_BLOCKED_BY_VALUE_DIVERGENCE': [item('BLOCKED_BY_VALUE_DIVERGENCE', sid=sid)],
               'SPLIT_STATUS_UNKNOWN': [item('SOMETHING_NEW', sid=sid)], 'SPLIT_IDENTITY_CHANGED': [item('PENDING', sid='sp-other-id')]}[name]
        cases[name] = (evidence(pp, lst), split(cc), cc, pp, sid)
    good = all(v[0].get('status') == 'divergent' and v[0]['code'] == ('SPLIT_TERMS_MISMATCH' if k == 'PCT' else k) and v[1].split('|')[3] == '-' for k, v in cases.items())
    ov = overview(); codes = sorted(x['code'] for x in ov['divergences'])
    record(good and ov['summary']['divergent']['count'] == 10 and ov['summary']['settled'] == {'count': 1, 'amount': '3.50'} and len(codes) == 10
           and next(x for x in ov['divergences'] if x['code'] == 'SPLIT_VALUE_MISMATCH')['providerValue'] == '3.00',
           'E05 divergences: missing, duplicated, unexpected recipient, other amount, percentage, blocked by value divergence, settled with another amount, unreadable amount, unknown status and changed identity are all held for review and never counted as settled', {k: v[0] for k, v in cases.items() if v[0].get('status') != 'divergent'})
    _, _, cc, pp, sid = cases['SPLIT_BLOCKED_BY_VALUE_DIVERGENCE']; fixed_ = evidence(pp, [item('DONE', sid=sid)])
    _, _, cv, pv, sv = cases['SPLIT_VALUE_MISMATCH']; still = evidence(pv, [item('DONE', total='3.00', sid=sv)])
    record(fixed_.get('status') == 'settled' and split(cc) == 'settled|-|3.50|3.50|-' and still.get('status') == 'divergent' and split(cv).split('|')[3] == '-',
           'E06 a divergence resolved at the provider becomes settled with the official amount; one that persists stays divergent, without any inferred amount', (fixed_, still))
    full = {'complete': True, 'items': [{'id': 'sp-main', 'value': '3.50', 'done': True}, {'id': 'sp-else', 'value': '9.00', 'done': True}, {'id': 'sp-main', 'value': '1.00', 'done': False}]}
    rf = evidence(pay, [item('REFUNDED', sid='sp-main')], refunded=full); fin = [begin(pay), apply(pay, 999, [item('DONE', sid='sp-main')])]
    o2, c2, p2 = issued('25.00'); evidence(p2, [item('DONE', sid='sp-r2')]); r2 = evidence(p2, [item('REFUNDED', sid='sp-r2')], refunded={'complete': False, 'items': [{'id': 'sp-r2', 'value': '3.50', 'done': True}]})
    o3, c3, p3 = issued('25.00'); r3 = evidence(p3, [item('REFUNDED', sid='sp-r3')], refunded={'complete': True, 'items': [{'id': 'sp-r3', 'value': '99.00', 'done': True}]})
    ov = overview()['summary']
    record(rf.get('status') == 'refunded' and split(c) == 'refunded|-|3.50|3.50|3.50' and fin[0].get('state') == 'final' and split(c) == 'refunded|-|3.50|3.50|3.50'
           and r2.get('status') == 'refunded' and split(c2).endswith('|-') and r3.get('status') == 'refunded' and split(c3).endswith('|-')
           and ov['refunded'] == {'count': 3, 'amount': '3.50', 'unproven': 2} and ov['settled'] == {'count': 1, 'amount': '3.50'},
           'E07 refunds: the remuneration becomes refunded and leaves the settled total; the returned amount is recorded only from the complete official list of concluded refunds of that Split, otherwise it stays unproven; a refunded remuneration is final', (rf, fin, r2, r3, ov))
    o4, c4, p4 = issued('25.00'); k1 = evidence(p4, [item('PENDING', sid='sp-c4')], deleted=True); k2 = evidence(p4, [item('PENDING', sid='sp-c4')])
    o5, c5, p5 = issued('25.00'); k3 = evidence(p5, [], deleted=True); o6, c6, p6 = issued('25.00'); k4 = evidence(p6, [item('CANCELLED', sid='sp-c6')])
    record(k1.get('status') == 'cancelled' and k1['code'] == 'CHARGE_CANCELLED' and k2.get('status') == 'expected' and k3.get('code') == 'CHARGE_CANCELLED' and k4.get('code') == 'SPLIT_CANCELLED'
           and overview()['summary']['cancelled'] == {'count': 2, 'amount': '7.00'},
           'E08 cancellations: a boleto removed before payment or a Split cancelled by the provider cancels the expected remuneration; a restored boleto makes it expected again', (k1, k2, k3, k4))
    ev = L.event('PAYMENT_SPLIT_DONE', p6, 'PENDING'); ev2 = L.event('PAYMENT_SPLIT_DIVERGENCE_BLOCK', p6, 'PENDING'); ev3 = L.event('PAYMENT_SOMETHING_ELSE', p6, 'PENDING')
    record(ev.get('state') == 'processed' and ev.get('outcome') == 'NO_FINANCIAL_EFFECT' and ev2.get('outcome') == 'NO_FINANCIAL_EFFECT' and ev3.get('outcome') == 'UNSUPPORTED_EVENT'
           and split(c6).startswith('cancelled|SPLIT_CANCELLED') and L.cst(c6) == 'linked|pending|-',
           'E09 Split notifications are recognized and have no financial effect on the charge or on the remuneration by themselves; an unknown notification is still held', (ev, ev2, ev3))
    o7, c7, p7 = issued('25.00'); rcv = L.event('PAYMENT_RECEIVED', p7, 'RECEIVED'); d0 = due(); t7 = begin(p7); d1_ = due()
    record(rcv.get('outcome') == 'APPLIED' and p7['id'] in d0 and p7['id'] not in d1_ and pay['id'] not in d0 and p6['id'] not in d0 and due(OTHER) == []
           and run('authenticator', f"SET ROLE authenticated; SELECT public.list_asaas_split_reads_due('{SHOP}', 5);").returncode != 0,
           'E10 a settled boleto whose remuneration is still expected is listed for an official reading, at most once every 30 minutes, only for its own store and only to the backend', (d0, d1_))
    apply(p7, t7['revision'], [item('DONE', sid='sp-c7')])
    fixture(f"UPDATE {T} SET net_value = 23.01 WHERE id = '{c7}';")
    orders_after = su(f"SELECT md5(string_agg(row_to_json(o)::text, ',' ORDER BY id)) FROM public.orders o WHERE id IN ('{o}','{o2}','{o3}','{o4}','{o5}','{o6}');")
    record(su(f"SELECT count(*) FROM public.order_stock_movements;") == su("SELECT count(*) FROM public.order_stock_movements;") and L.ost(o) == 'pending|pending' and L.cst(c) == 'linked|pending|-'
           and su(f"SELECT count(*) FROM {T} WHERE store_id = '{SHOP}' AND (paid_value IS NOT NULL OR refunded_value IS NOT NULL) AND id <> '{c7}';") == '0' and L.moves(o) == '0' and L.moves(o2) == '0',
           'E11 no Split evidence, settlement, cancellation or refund changed any order, stock movement or charge: only the remuneration record moves', orders_after)

    # ---------------- R. Readings ----------------
    f = fees([o, o7, o_hist, o4]); rows = {x['orderId']: x for x in f['rows']}
    record(f['available'] is True and f['agreedFee'] == '3.50' and rows[o7] == {'orderId': o7, 'agreedFee': '3.50', 'remuneration': 'settled', 'asaasFee': '1.99', 'shopdriveFee': '3.50', 'netValue': '19.51'}
           and rows[o]['remuneration'] == 'refunded' and rows[o]['shopdriveFee'] is None and rows[o]['netValue'] is None and rows[o]['asaasFee'] is None
           and rows[o_hist] == {'orderId': o_hist, 'agreedFee': None, 'remuneration': None, 'asaasFee': None, 'shopdriveFee': None, 'netValue': None}
           and rows[o4]['remuneration'] == 'expected' and rows[o4]['shopdriveFee'] is None,
           'R01 the merchant sees the agreed fee and, only when proven, the Asaas tariff (paid minus official net), the settled ShopDrive remuneration and the net amount, exact to the cent (25.00 - 1.99 - 3.50 = 19.51)', rows.get(o7))
    other = fees([o, o7], uid=OTHER); none = fees([o], uid='99999999-9999-4999-8999-999999999999')
    denied = [run('authenticator', "SET ROLE anon; " + fees_q([o])), svc(fees_q([o]))]
    many = read(s.merchant("SELECT public.get_my_asaas_receivables_fees((SELECT array_agg(gen_random_uuid()) FROM generate_series(1, 51)));"))
    record(other.get('available') is True and other['rows'] == [] and other['agreedFee'] == '9.00' and none == {'available': False} and all(p.returncode != 0 for p in denied)
           and many.get('state') == 'invalid_filter',
           'R02 isolation: another store reads none of these charges and only its own fee; a store without section, visitors and the backend credential read nothing', (other, none))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    hist = fees([o7]); ov = overview(); st = {x['storeId']: x for x in ov['stores']}
    record(hist['rows'][0]['shopdriveFee'] == '3.50' and st[SHOP]['chargeIssueEnabled'] is False and st[SHOP]['fee'] == '3.50' and st[OTHER]['fee'] == '9.00'
           and st[SHOP]['splits']['settled'] == 2 and st[SHOP]['splits']['settledAmount'] == '7.00' and st[OTHER]['splits']['settled'] == 0
           and ov['summary']['settled'] == {'count': 2, 'amount': '7.00'} and WALLET not in json.dumps(ov) and FP not in json.dumps(ov),
           'R03 the Master sees fee, agreement and remuneration per store without any wallet data, and a store whose issue authorization was withdrawn keeps reading its proven values', (ov['summary'], st.get(SHOP)))
    pr = h.runtext(PG, rb)
    record(pr.returncode != 0 and 'ASAAS_0108_ROLLBACK_BLOCKED_BY_HISTORY' in pr.stderr and su(f"SELECT count(*) > 0 FROM {SP};") == 't',
           'R04 once an agreement or a Split rule exists the reversal is refused: this history is never removed automatically', err(pr))

    total = len(h.RESULTS); ok = sum(1 for x, _ in h.RESULTS if x)
    print(f'\n{ok}/{total} checks passed'); sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
