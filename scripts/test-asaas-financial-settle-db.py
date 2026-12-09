"""Asaas Phase 6.2: focused checks of _settle_asaas_financial_event_by_snapshot (final adjustment of proposal 0100).
Disposable localhost PostgreSQL only, synthetic data, simulated official states. No hosted database, credential or
Asaas call. Reuses the replica and helpers of scripts/test-asaas-financial-webhook-db.py; applies nothing elsewhere.
"""
import hashlib, importlib.util, subprocess, sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('financial', ROOT / 'scripts/test-asaas-financial-webhook-db.py')
f = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(f)
h, record, su, st, ev, rec, snap, pay, refs, charge, pid = f.h, f.record, f.su, f.st, f.ev, f.rec, f.snap, f.pay, f.refs, f.charge, f.pid
OLD_T = '2020-01-01 10:00:00'
PENDING = 'received|RECONCILIATION_REQUIRED'
CLOSED = 'ignored|SUPERSEDED_BY_PROVIDER_STATE'
NONE = 'coalesce(refunded_value::text, $$none$$)'


def old(event_type, payment):
    """An event recorded before the official read and still pending (never processed by the normal matrix)."""
    r = rec(event_type, payment, created=OLD_T); assert r['state'] == 'recorded', r
    return r['eventRowId']


def main():
    h.setup()
    p = h.apply(); assert p.returncode == 0, p.stderr
    p = h.runtext(f.PG, f.SQL.read_text())
    record(p.returncode == 0, 'S00 the definitive proposal applies in one transaction with every structural check passing', p.stderr[-400:])
    rc, bad, n, err = h.conference(f.POST)
    record(rc == 0 and n == 19 and not bad, 'S00.1 the updated read-only post-application conference is 19 of 19 true', (bad, n, err[-300:]))
    for sig in ('_settle_asaas_financial_event_by_snapshot(uuid,uuid,boolean)', 'apply_asaas_charge_provider_snapshot(uuid,text,jsonb,bigint)', '_apply_asaas_financial_event(uuid)'):
        print('body md5', sig, su(f"SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.{sig}'::regprocedure;"))
    f.fixture(f"""INSERT INTO public.store_asaas_accounts(id, store_id, environment, status, asaas_account_id, wallet_id, encrypted_api_key, api_key_fingerprint, webhook_token_hash,
        commercial_status, bank_account_status, document_status, general_approval_status)
      VALUES('{f.ACC1}','{f.STORE}','sandbox','active','{f.PACC1}','wallet-one','enc-one','sha256:{'1'*64}','{f.H1}','APPROVED','APPROVED','APPROVED','APPROVED');
      INSERT INTO public.store_asaas_customers(id, store_id, environment, store_asaas_account_id, cpf_cnpj_normalized, asaas_customer_id, name, reservation_state, external_reference)
      VALUES('{f.PAYER1}','{f.STORE}','sandbox','{f.ACC1}','52998224725','{f.CUS1}','Synthetic payer one','linked','sd_customer_{f.PAYER1}');""")

    # ---- Payment received versus confirmed / settled ----
    c = charge(1)
    e = old('PAYMENT_RECEIVED', pay(c, status='RECEIVED'))
    b = snap(c, pay(c, status='CONFIRMED'))
    record(b['state'] == 'reconciled' and st(c, 'status, paid_value, (settled_at IS NULL)') == 'confirmed|150.50|t' and ev(e) == PENDING,
           'S01 PAYMENT_RECEIVED is NOT closed by an official state that is only confirmed: the charge is confirmed (not settled) and the event stays pending', (b, st(c), ev(e)))
    after = f.recover(force=True)
    record(pid(c) in after.get('reconcile', []) and st(c) == 'confirmed' and ev(e) == PENDING,
           'S02 that event stays recoverable: recovery asks for the official state again and never settles the charge by itself', after)
    b = snap(c, pay(c, status='RECEIVED'))
    record(b['state'] == 'reconciled' and st(c, 'status, (settled_at IS NOT NULL)') == 'settled|t' and ev(e) == CLOSED,
           'S03 once the official state shows the settlement, the same event is closed', (b, ev(e)))
    c = charge(2)
    e = old('PAYMENT_CONFIRMED', pay(c, status='CONFIRMED'))
    b = snap(c, pay(c, status='CONFIRMED'))
    record(st(c) == 'confirmed' and ev(e) == CLOSED, 'S04 PAYMENT_CONFIRMED is closed by an official confirmed state with the same paid amount', (b, ev(e)))
    c = charge(3)
    e = old('PAYMENT_RECEIVED', pay(c, status='RECEIVED', value='155.00', originalValue='150.50'))
    b = snap(c, pay(c, status='RECEIVED'))
    record(st(c, 'status, paid_value') == 'settled|150.50' and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE',
           'S05 PAYMENT_RECEIVED declaring another paid amount (155.00) than the official one (150.50) is not closed: held, paid amount untouched', (b, ev(e)))
    c = charge(4)
    e = old('PAYMENT_RECEIVED', pay(c, status='RECEIVED'))
    b = snap(c, pay(c, status='PENDING'))
    record(st(c, 'status, coalesce(paid_value::text, $$none$$)') == 'pending|none' and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE',
           'S06 PAYMENT_RECEIVED against an official state still pending stays held as before; no payment is written', (b, ev(e)))
    c = charge(5, status='confirmed')
    e = old('PAYMENT_RECEIVED', pay(c, status='RECEIVED'))
    b = snap(c, dict(pay(c, status='REFUNDED'), officialRefunds=refs('150.50', 1)))
    record(st(c, 'status, refunded_value, (settled_at IS NULL)') == 'refunded|150.50|t' and ev(e) == PENDING,
           'S07 a charge refunded straight from confirmed never proves a settlement: PAYMENT_RECEIVED stays pending', (b, st(c, 'status, settled_at'), ev(e)))
    c = charge(6)
    e = old('PAYMENT_RECEIVED', pay(c, status='RECEIVED'))
    b = snap(c, dict(pay(c, status='REFUNDED'), officialRefunds=refs('150.50', 1)))
    record(st(c, 'status, refunded_value, paid_value, (confirmed_at IS NOT NULL), (settled_at IS NULL)') == 'refunded|150.50|150.50|t|t' and ev(e) == PENDING,
           'S08 an official full refund of a charge whose payment was never recorded locally records the payment only: no bank settlement is presumed and PAYMENT_RECEIVED stays pending', (b, st(c, 'status, settled_at'), ev(e)))

    # ---- Partial refund ----
    c = charge(7, status='settled')
    paid = pay(c, status='RECEIVED')
    e = old('PAYMENT_PARTIALLY_REFUNDED', paid)
    b = snap(c, dict(paid, officialRefunds=refs(None, 0)))
    record(b['state'] == 'reconciled' and b['refundsComplete'] and st(c, 'status, ' + NONE) == 'settled|none' and ev(e) == PENDING,
           'S09 PAYMENT_PARTIALLY_REFUNDED is NOT closed by a complete official list without any returned amount: event pending, charge untouched', (b, ev(e)))
    b = snap(c, paid)
    record(not b['refundsComplete'] and st(c, 'status, ' + NONE) == 'settled|none' and ev(e) == PENDING,
           'S10 without the complete official list it also stays pending', (b, ev(e)))
    e1 = old('PAYMENT_PARTIALLY_REFUNDED', dict(paid, embeddedRefunds=refs('10.00', 1)))
    b = snap(c, dict(paid, officialRefunds=refs('10.00', 1)))
    record(st(c, 'status, refunded_value') == 'settled|10.00' and ev(e1) == CLOSED and ev(e) == PENDING,
           'S11 the complete list closes the notification that declares that amount; the one declaring no amount stays pending; the charge stays settled', (b, ev(e1), ev(e)))
    e2 = old('PAYMENT_PARTIALLY_REFUNDED', dict(paid, embeddedRefunds=refs('25.50', 2)))
    b = snap(c, dict(paid, officialRefunds=refs('10.00', 1)))
    record(st(c, 'refunded_value') == '10.00' and ev(e2) == PENDING and ev(e) == PENDING,
           'S11.1 an earlier partial refund (10.00) is not proof of a second one: the second notification (25.50) and the one without amount stay pending', (b, ev(e2), ev(e)))
    after = f.recover(force=True)
    record(pid(c) in after.get('reconcile', []) and st(c, 'status, refunded_value') == 'settled|10.00' and ev(e2) == PENDING and ev(e) == PENDING,
           'S11.2 both stay recoverable: recovery asks for the official state again and writes nothing', after)
    b = snap(c, dict(paid, officialRefunds=refs('25.50', 2)))
    record(st(c, 'status, refunded_value') == 'settled|25.50' and ev(e2) == CLOSED and ev(e) == PENDING,
           'S11.3 the second notification is closed once the official list reaches 25.50; the one without amount still is not', (b, ev(e2), ev(e)))
    b = snap(c, dict(pay(c, status='REFUNDED'), officialRefunds=refs('150.50', 3)))
    record(st(c, 'status, refunded_value') == 'refunded|150.50' and ev(e) == CLOSED,
           'S11.4 only the proven return of the whole paid amount closes the notification without amount', (b, ev(e)))
    c = charge(71, status='settled')
    paid = pay(c, status='RECEIVED')
    b = snap(c, dict(paid, officialRefunds=refs('10.00', 1)))
    record(st(c, 'status, refunded_value') == 'settled|10.00' and ev(e) == CLOSED,
           'S11.5 the complete list with a returned amount (10.00 of 150.50) closes it; the charge stays settled', (b, ev(e)))
    c = charge(8, status='settled')
    paid = pay(c, status='RECEIVED')
    e = old('PAYMENT_PARTIALLY_REFUNDED', dict(paid, embeddedRefunds=refs('30.00', 2)))
    b = snap(c, dict(paid, officialRefunds=refs('10.00', 1)))
    record(st(c, 'status, refunded_value') == 'settled|10.00' and ev(e) == PENDING,
           'S12 a notification declaring 30.00 returned is not closed while the official list proves only 10.00; 30.00 is never written', (b, st(c, 'refunded_value'), ev(e)))
    b = snap(c, dict(paid, officialRefunds=refs('30.00', 2)))
    record(st(c, 'status, refunded_value') == 'settled|30.00' and ev(e) == CLOSED, 'S13 it is closed when the official list reaches that amount', (b, ev(e)))
    c = charge(9, status='settled')
    paid = pay(c, status='RECEIVED')
    e = old('PAYMENT_PARTIALLY_REFUNDED', paid)
    b = snap(c, dict(paid, officialRefunds=refs('150.50', 1)))
    record(st(c, 'status, refunded_value') == 'settled|150.50' and ev(e) == PENDING,
           'S14 everything returned while the official state does not declare the full refund: the partial refund stays pending', (b, ev(e)))
    c = charge(10)
    e = old('PAYMENT_PARTIALLY_REFUNDED', pay(c, status='RECEIVED'))
    b = snap(c, pay(c, status='PENDING'))
    record(st(c) == 'pending' and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE', 'S15 a partial refund against an unpaid official state stays held as before', (b, ev(e)))

    # ---- Full refund declared versus amount actually returned ----
    c = charge(11, status='settled')
    full = pay(c, status='REFUNDED')
    e = old('PAYMENT_REFUNDED', full)
    e2 = old('PAYMENT_PARTIALLY_REFUNDED', pay(c, status='RECEIVED'))
    b = snap(c, dict(full, officialRefunds=refs('100.00', 1)))
    record(b.get('state') == 'refund_evidence_required' and b.get('outcome') == 'REFUND_BELOW_PAID_VALUE' and st(c, 'status, ' + NONE + ', (refunded_at IS NULL)') == 'settled|none|t'
           and ev(e, 'processing_status') == 'received' and ev(e2, 'processing_status') == 'received',
           'S16 an official full refund with only 100.00 of 150.50 returned does NOT mark the charge refunded: charge untouched, no amount written, both refund events still pending', (b, st(c, 'status, refunded_value'), ev(e), ev(e2)))
    after = f.recover(force=True)
    record(pid(c) in after.get('reconcile', []) and st(c, 'status, ' + NONE) == 'settled|none' and ev(e) == PENDING,
           'S16.1 they stay recoverable: recovery asks for the official state again', (after, ev(e), ev(e2)))
    b = snap(c, dict(full, officialRefunds=refs('150.50', 2)))
    record(st(c, 'status, refunded_value, paid_value') == 'refunded|150.50|150.50' and ev(e) == CLOSED and ev(e2) == CLOSED,
           'S16.2 once the whole paid amount is proven returned the charge is refunded and both events are closed', (b, ev(e), ev(e2)))
    c = charge(14)
    b = snap(c, dict(pay(c, status='REFUNDED'), officialRefunds=refs('100.00', 1)))
    record(b.get('state') == 'refund_evidence_required' and st(c, 'status, coalesce(paid_value::text, $$none$$), ' + NONE + ', (confirmed_at IS NULL), (settled_at IS NULL)') == 'pending|none|none|t|t',
           'S16.3 the same partial evidence on a charge with no recorded payment changes nothing at all (no payment, settlement or refund is presumed)', (b, st(c, 'status, paid_value, refunded_value')))
    c = charge(12, status='settled')
    full = pay(c, status='REFUNDED')
    e = old('PAYMENT_REFUNDED', full)
    e2 = old('PAYMENT_PARTIALLY_REFUNDED', pay(c, status='RECEIVED'))
    b = snap(c, full)
    record(b['state'] == 'refund_evidence_required' and st(c, 'status, ' + NONE) == 'settled|none' and ev(e, 'processing_status') == 'received',
           'S17 a full refund without the complete official list changes nothing and closes nothing', (b, ev(e)))
    b = snap(c, dict(full, officialRefunds=refs('150.50', 2)))
    record(st(c, 'status, refunded_value, paid_value') == 'refunded|150.50|150.50' and ev(e) == CLOSED and ev(e2) == CLOSED,
           'S18 the full refund with the amount actually returned equal to the paid amount closes the full and the earlier partial refund events', (b, ev(e), ev(e2)))
    c = charge(13, status='settled')
    e = old('PAYMENT_REFUNDED', pay(c, status='REFUNDED'))
    b = snap(c, dict(pay(c, status='RECEIVED'), officialRefunds=refs('150.50', 1)))
    record(st(c) == 'settled' and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE', 'S19 a full refund the official state does not declare stays held as before', (b, ev(e)))

    # ---- Manual reprocessing keeps the evidence and authority of the reconciliation ----
    HELD = "SELECT string_agg(processing_status || '|' || outcome_code, ',' ORDER BY id) FROM " + f.T + " WHERE id IN ('{}');"
    c = charge(15)
    e = rec('PAYMENT_CONFIRMED', pay(c, status='CONFIRMED'), created=None)['eventRowId']
    e2 = rec('PAYMENT_RECEIVED', pay(c, status='RECEIVED'), created=None)['eventRowId']
    b = snap(c, pay(c, status='OVERDUE'))
    record(st(c) == 'overdue' and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE' and ev(e2) == 'held|CONTRADICTS_PROVIDER_STATE', 'S20 undated payment events contradicted by the official state (overdue) are held', (b, ev(e), ev(e2)))
    after = f.recover(held=True, force=True)
    record(st(c, 'status, coalesce(paid_value::text, $$none$$), (confirmed_at IS NULL), (settled_at IS NULL)') == 'overdue|none|t|t'
           and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE' and ev(e2) == 'held|CONTRADICTS_PROVIDER_STATE',
           'S21 manual reprocessing of those held events never confirms or settles the charge through the normal matrix: still held, charge untouched', (after, st(c), ev(e), ev(e2)))
    b = snap(c, pay(c, status='RECEIVED'))
    after = f.recover(held=True, force=True)
    record(st(c) == 'settled' and ev(e) == CLOSED and ev(e2) == CLOSED,
           'S22 after the official state shows the settlement, manual reprocessing closes them by the official evidence', (b, after, ev(e), ev(e2)))
    c = charge(16, status='settled')
    e = old('PAYMENT_REFUNDED', pay(c, status='REFUNDED'))
    e2 = old('PAYMENT_PARTIALLY_REFUNDED', dict(pay(c, status='RECEIVED'), embeddedRefunds=refs('10.00', 1)))
    b = snap(c, dict(pay(c, status='RECEIVED'), officialRefunds=refs('10.00', 1)))
    record(st(c, 'status, refunded_value') == 'settled|10.00' and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE' and ev(e2) == CLOSED, 'S23 a full refund the official state does not declare is held', (b, ev(e), ev(e2)))
    after = f.recover(held=True, force=True)
    record(st(c, 'status, refunded_value') == 'settled|10.00' and ev(e) == 'held|CONTRADICTS_PROVIDER_STATE',
           'S24 manual reprocessing keeps it held and does not ask the matrix: the charge is not refunded', (after, ev(e)))
    c = charge(17, status='settled')
    e = old('PAYMENT_PARTIALLY_REFUNDED', pay(c, status='RECEIVED'))
    b = snap(c, dict(pay(c, status='RECEIVED'), officialRefunds=refs('10.00', 1)))
    after = f.recover(held=True, force=True)
    record(ev(e) == PENDING and pid(c) in after.get('reconcile', []) and st(c, 'status, refunded_value') == 'settled|10.00',
           'S25 reprocessing a pending partial refund already covered by an official read asks for a new official read; it is not closed by the earlier total', (after, ev(e)))
    c = charge(18)
    a = f.send('PAYMENT_BANK_SLIP_VIEWED', pay(c))
    b = snap(c, pay(c, status='PENDING'))
    a2 = f.send('PAYMENT_OVERDUE', pay(c, status='OVERDUE'), created='2027-03-01 10:00:00')
    record(a.get('outcome') == 'APPLIED' and a2.get('outcome') == 'APPLIED' and st(c) == 'overdue',
           'S26 events received after the last official read still follow the normal matrix unchanged', (a, b, a2, st(c)))

    failed = [nm for g, nm in h.RESULTS if not g]
    print(f'\n{len(h.RESULTS) - len(failed)} of {len(h.RESULTS)} checks passed. Proposal sha256 {hashlib.sha256(f.SQL.read_bytes()).hexdigest()}')
    subprocess.run(['pkill', '-u', 'nobody', '-f', str(f.base.DATA)], capture_output=True)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
