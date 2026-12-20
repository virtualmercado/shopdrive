"""Asaas Phase 6.4.1, migration 0103: targeted checks for two points only.
1. claim_order_legacy_gateway_issue is executable by the backend alone (executor assertion as its first statement).
2. The manual reversal is refused while an open boleto/InfinitePay order would lose its protection against expiration.
Disposable localhost PostgreSQL only (same replica as test-asaas-gateway-exclusivity-0103-db.py), synthetic data, nothing hosted.
"""
import importlib.util, sys, threading, time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('g0103', ROOT / 'scripts/test-asaas-gateway-exclusivity-0103-db.py')
g = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(g)
h, su, run, svc, record, fixture = g.h, g.su, g.run, g.svc, g.record, g.fixture
SX, SX2 = 'sandbox_' + 'exec', 'sandbox_' + 'exec_' + 'nkoogfznnqlnragbauez'   # platform maintenance roles of the replica
SIG = 'public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)'
NEW = 'dd8080a106c7eed3ee6004b30faf4b3b'   # expiration body of 0103
REFUSED = 'ASAAS_0103_ROLLBACK_WOULD_EXPIRE_LEGACY_GATEWAY_ORDERS'
def expire_md5(): return su("SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.expire_abandoned_checkout_attempts(integer)'::regprocedure;")
def state(o): return su(f"SELECT status || '|' || payment_status FROM public.orders WHERE id = '{o}';")
def checkout_order(method='boleto'):
    """Order created by the checkout: its attempt carries the purchase intent, still in the initial situation."""
    o = g.order(method=method, guest=True, assoc=False); g.attempt(o, 'ready', g.hashlib.sha256(o.encode()).hexdigest())
    fixture(f"UPDATE {g.AT} SET intent = '{{}}'::jsonb WHERE order_id = '{o}';"); return o
def rollback(): return h.runtext(g.PG, g.ROLLBACK.read_text())


def main():
    g.setup()
    text = g.SQL.read_text()

    # ---------------- 1. Executor of the new function ----------------
    line = '  PERFORM public._assert_asaas_financial_executor();\n'
    a = text.index('CREATE FUNCTION public.claim_order_legacy_gateway_issue('); body = text[a:text.index('END; $$;', a)]
    first = body[body.index('\nBEGIN\n') + 7:]
    first = '\n'.join(l for l in first.splitlines() if not l.strip().startswith('--'))
    record(first.startswith(line.rstrip('\n')), 'X01 the executor assertion is the first statement of the new function')
    pr = h.runtext(g.PG, text[:a] + text[a:].replace(line, '', 1))
    record(pr.returncode != 0 and 'ASAAS_0103_GATE_FUNCTION_NOT_SAFE' in pr.stderr and su(f"SELECT to_regprocedure('{SIG}') IS NULL;") == 't',
           'X02 a variant of the migration without the assertion in the new function is refused by its own final check, full rollback', pr.stderr[-200:])
    pr = h.runtext(g.PG, text)
    record(pr.returncode == 0, 'X03 the migration applies on the replica (preconditions incl. the homologated assertion body, final checks)', pr.stderr[-300:])
    privs = su(f"SELECT concat_ws('|', has_function_privilege('{SX2}', '{SIG}', 'EXECUTE'), has_function_privilege('anon', '{SIG}', 'EXECUTE'), "
               f"has_function_privilege('authenticated', '{SIG}', 'EXECUTE'), has_function_privilege('service_role', '{SIG}', 'EXECUTE'));")
    record(privs == 't|f|f|t', 'X04 as on the hosted database, the schema default privileges leave EXECUTE on the new function with a platform maintenance role (the revoke alone is not enough); visitors and signed-in users have none', privs)
    o = checkout_order(); before = g.attempts(o, "state || '|' || coalesce(gateway, '-')")
    tries = {r: run(r, g.gate_q(o)) for r in (SX2, SX)}
    tries['authenticator'] = run('authenticator', g.gate_q(o))
    record(all(p.returncode != 0 and ('ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED' in p.stderr or 'permission denied' in p.stderr) for p in tries.values())
           and 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED' in tries[SX2].stderr and g.attempts(o, "state || '|' || coalesce(gateway, '-')") == before == 'ready|-',
           'X05 direct execution by the platform maintenance roles or by the bare login role is refused before anything is read or written',
           {k: v.stderr.strip()[-90:] for k, v in tries.items()})
    bad = [run('authenticator', 'SET ROLE anon; ' + g.gate_q(o)), run('authenticator', 'SET ROLE authenticated; ' + g.gate_q(o))]
    record(all(p.returncode != 0 and 'permission denied' in p.stderr for p in bad), 'X06 visitors and signed-in users still cannot execute it')
    r = [g.gate(o), g.gate(o, 'asaas'), g.gate('00000000-0000-4000-8000-000000000000'), g.gate(o, user=None, token='0' * 64)]
    record([x.get('state') for x in r] == ['clear', 'invalid_input', 'not_found', 'not_authorized'] and g.attempts(o, "state || '|' || gateway") == 'ready|mercadopago_boleto',
           'X07 the backend path is preserved: authorized claim, invalid input, unknown order and unauthorized caller answer as before', r)

    # ---------------- 2. Reversal refused while protection would be lost ----------------
    past = checkout_order('infinitepay'); g.gate(past, 'infinitepay'); fixture(f"UPDATE {g.AT} SET expires_at = now() - interval '1 hour' WHERE order_id IN ('{o}','{past}');")
    n = su('SELECT public.expire_abandoned_checkout_attempts(200);')
    record(n == '0' and state(o) == state(past) == 'pending|pending', 'R01 with 0103 the hourly job leaves the open boleto and InfinitePay orders alone after 24 hours')
    pr = rollback()
    record(pr.returncode != 0 and REFUSED in pr.stderr and expire_md5() == NEW and su(f"SELECT to_regprocedure('{SIG}') IS NOT NULL;") == 't',
           'R02 reversal refused while such orders exist (already past 24 hours); nothing changed', pr.stderr[-200:])
    fixture(f"UPDATE {g.AT} SET expires_at = now() + interval '20 hours' WHERE order_id IN ('{o}','{past}');")
    pr = rollback()
    record(pr.returncode != 0 and REFUSED in pr.stderr and expire_md5() == NEW, 'R03 reversal also refused when the 24 hours have not passed yet (the protection would be lost later)', pr.stderr[-200:])
    # In-flight claim: the reversal waits for it and then sees its row.
    fixture(f"UPDATE public.orders SET status = 'cancelled' WHERE id IN ('{o}','{past}');")
    fly = checkout_order(); res = {}
    def claim(): res['claim'] = svc('BEGIN; ' + g.gate_q(fly) + ' SELECT pg_sleep(1.5); COMMIT;')
    t = threading.Thread(target=claim); t.start(); time.sleep(0.5); t0 = time.time(); pr = rollback(); waited = time.time() - t0; t.join()
    record(res['claim'].returncode == 0 and '"clear"' in res['claim'].stdout and pr.returncode != 0 and REFUSED in pr.stderr and waited > 0.7 and expire_md5() == NEW,
           'R04 a claim still in progress when the reversal starts: the reversal waits for it, then is refused', (round(waited, 2), pr.stderr[-200:], res['claim'].stderr[-200:]))
    # Records that the previous job would never touch do not hold the reversal.
    fixture(f"UPDATE public.orders SET payment_status = 'paid' WHERE id = '{fly}';")
    no_intent = g.order(method='boleto', assoc=False); g.gate(no_intent)                      # created by the claim itself: no purchase intent
    sent = checkout_order('pix'); g.claim(sent, user=None, token=g.hashlib.sha256(sent.encode()).hexdigest())   # PIX already sent
    fixture(f"UPDATE {g.AT} SET expires_at = now() - interval '1 hour' WHERE order_id IN ('{o}','{past}','{fly}','{no_intent}','{sent}');")
    keep = su(f"SELECT string_agg(id::text || status || payment_status, ',' ORDER BY id) FROM public.orders;")
    pr = rollback()
    record(pr.returncode == 0 and expire_md5() == g.HOSTED['expire_abandoned_checkout_attempts'] and su(f"SELECT to_regprocedure('{SIG}') IS NULL;") == 't',
           'R05 once those orders are paid or closed the reversal proceeds: homologated functions back, new function removed', pr.stderr[-300:])
    n = su('SELECT public.expire_abandoned_checkout_attempts(200);')
    record(n == '0' and su(f"SELECT string_agg(id::text || status || payment_status, ',' ORDER BY id) FROM public.orders;") == keep,
           'R06 after the reversal the previous hourly job cancels none of the remaining boleto/InfinitePay orders (paid, closed, or without purchase intent)', n)

    total = len(h.RESULTS); ok = sum(1 for x, _ in h.RESULTS if x)
    print(f'\n{ok}/{total} checks passed'); sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
