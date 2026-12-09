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
    record(rc == 0 and n == 17 and not bad, 'S00.1 the updated read-only post-application conference is 17 of 17 true', (bad, n, err[-300:]))
    print('settle body md5', su("SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public._settle_asaas_financial_event_by_snapshot(uuid,uuid,boolean)'::regprocedure;"))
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
    record(st(c, 'status, (settled_at IS NOT NULL)') == 'refunded|t' and ev(e) == CLOSED,
           'S08 a refund projected through a recorded settlement closes PAYMENT_RECEIVED', (b, ev(e)))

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
    b = snap(c, dict(paid, officialRefunds=refs('10.00', 1)))
    record(st(c, 'status, refunded_value') == 'settled|10.00' and ev(e) == CLOSED,
           'S11 the complete list with a returned amount (10.00 of 150.50) closes it; the charge stays settled', (b, ev(e)))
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
    record(st(c, 'refunded_value, paid_value') == '100.00|150.50' and ev(e) == 'held|REFUND_EVIDENCE_INCONSISTENT' and ev(e2) == 'held|REFUND_EVIDENCE_INCONSISTENT',
           'S16 a declared full refund with only 100.00 of 150.50 returned is not closed: both refund events are held, no amount is assumed', (b, st(c, 'status, refunded_value'), ev(e), ev(e2)))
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

    failed = [nm for g, nm in h.RESULTS if not g]
    print(f'\n{len(h.RESULTS) - len(failed)} of {len(h.RESULTS)} checks passed. Proposal sha256 {hashlib.sha256(f.SQL.read_bytes()).hexdigest()}')
    subprocess.run(['pkill', '-u', 'nobody', '-f', str(f.base.DATA)], capture_output=True)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
