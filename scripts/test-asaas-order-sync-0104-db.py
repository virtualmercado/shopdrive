"""Asaas Phases 6.4.2 and 6.4.3, proposed migration 0104 (order synchronization, order integrity, merchant issuing scope).
Disposable localhost PostgreSQL only, replica of the hosted roles with 0092-0103 applied, synthetic data, simulated provider evidence.
No hosted database, credential, Asaas call or real record. Nothing here applies the proposal anywhere else.
Focused on: synchronization by webhook and by official reconciliation, idempotency, no regression, divergences, stock untouched,
concurrency, order integrity, merchant authorization per store, preservation of the homologation path, reversal.
"""
import importlib.util, json, sys, threading, time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase642-643-migration-0104-proposal.sql'
ROLLBACK = ROOT / 'docs/asaas-phase642-643-migration-0104-rollback.sql'
PRE = ROOT / 'docs/asaas-phase642-643-0104-pre-conference.sql'
POST = ROOT / 'docs/asaas-phase642-643-0104-post-conference.sql'
SPEC = importlib.util.spec_from_file_location('g0103', ROOT / 'scripts/test-asaas-gateway-exclusivity-0103-db.py')
g = importlib.util.module_from_spec(SPEC); SPEC.loader.exec_module(g)
h, i, f, su, run, svc, record, fixture, js = g.h, g.i, g.i.f, g.su, g.run, g.svc, g.record, g.fixture, g.js
PG, STORE, MASTER, ACC, PAYER, T = g.PG, g.STORE, g.MASTER, g.ACC, g.PAYER, g.T
SHOP = '44444444-4444-4444-8444-444444444444'      # commercial store: its owner is the merchant actor
SHOP_ACC = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb44'
OTHER = '55555555-5555-4555-8555-555555555555'     # another store owner, without authorization
PROFILE = '66666666-6666-4666-8666-666666666666'   # registered customer of SHOP
HASH = 'c' * 64
SEVEN = ("'_apply_asaas_financial_event','_settle_asaas_financial_event_by_snapshot','apply_asaas_charge_provider_snapshot',"
         "'_lock_asaas_customer_scope','claim_asaas_charge_send','claim_asaas_customer_send','replace_manual_order_items'")
SEQ = [0]
def md5s(): return su(f"SELECT string_agg(proname || ':' || md5(prosrc), ',' ORDER BY proname) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ({SEVEN});")
def order_state(o, cols="status, payment_status"): return su(f"SELECT concat_ws('|', {cols}) FROM public.orders WHERE id = '{o}';")
def charge(c, cols="status, coalesce(order_sync_status, '-'), coalesce(order_sync_code, '-')"): return su(f"SELECT concat_ws('|', {cols}) FROM {T} WHERE id = '{c}';")
def moves(o): return su(f"SELECT count(*) FROM public.order_stock_movements WHERE order_id = '{o}';")
def call(q): return g.out(svc(q))
def err(pr): return pr.stderr.strip().replace('\n', ' ')[-260:]
def linked(total='10.00'):
    """Order of the homologation store with a linked Asaas boleto, built only through the real functions (Master path)."""
    o = g.order(total=total); r = g.reserve(o); assert r['state'] == 'reserved', r
    c = r['chargeId']; a = js(i.authorize(c)); assert i.claim(c, a['authorizationId'])['state'] == 'claimed'
    pay = i.payment(c, value=total); assert i.complete(c, 1, pay)['state'] == 'linked'
    return o, c, pay
def event_sql(kind, pay, status, minute=None, **over):
    SEQ[0] += 1
    body = i.event_payload(dict(pay, status=status)); body.update(over)
    return f.rec_sql(kind, body, account=i.PACC, evid=f'evt_sync&{SEQ[0]}', created=f'2027-01-06 10:{(minute if minute is not None else SEQ[0]) % 60:02d}:00')
def event(kind, pay, status, **k):
    r = js(svc(event_sql(kind, pay, status, **k))); assert r['state'] == 'recorded', r
    out = f.proc(r['eventRowId']); out['row'] = r['eventRowId']; return out
def snapshot(pay, status, **over):
    t = g.p2.begin(pay['id']); body = dict(i.event_payload(dict(pay, status=status)), officialRefunds=f.refs()); body.update(over)
    return g.p2.apply_snap(pay['id'], body, t.get('revision', 0))
def merchant(q, uid=SHOP): return run('authenticator', f"SET ROLE authenticated; SELECT set_config('request.jwt.claim.sub','{uid}',false); " + q)
def mscope(store=SHOP, acc=SHOP_ACC): return f"'{store}','sandbox','{acc}'"
def shop_order(customer=PROFILE, total='25.00', method='boleto'):
    return su(f"INSERT INTO public.orders(store_owner_id, customer_id, total_amount, subtotal, delivery_fee, status, payment_status, payment_method, customer_name, order_source) "
              f"VALUES('{SHOP}', {'NULL' if customer is None else chr(39) + customer + chr(39)}, {total}, {total}, 0, 'pending', 'pending', '{method}', 'Synthetic buyer', 'manual') RETURNING id;")
def items(o, n=1):
    for k in range(n):
        su(f"INSERT INTO public.order_items(order_id, product_id, product_name, product_price, quantity, subtotal) VALUES('{o}', gen_random_uuid(), 'Item {k}', 12.50, 2, 25.00);")
def payload(o): return su(f"SELECT coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'product_price', product_price, 'quantity', quantity)), '[]') FROM public.order_items WHERE order_id = '{o}';")


def setup():
    g.setup()
    pr = h.runtext(PG, g.SQL.read_text()); assert pr.returncode == 0, pr.stderr          # migration 0103, exactly as applied
    owner = su("SELECT relowner::regrole FROM pg_class WHERE oid = 'public.store_charges'::regclass;")
    rb = ROLLBACK.read_text(); a = rb.index('CREATE OR REPLACE FUNCTION public.replace_manual_order_items('); hosted_items = rb[a:rb.index('$function$;', a) + 11]
    # The commercial side of the hosted schema that the functions under test read or write. Bodies marked "hosted" were read on the hosted database.
    su(f"""ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS order_number text, ADD COLUMN IF NOT EXISTS order_format_version smallint DEFAULT 2,
        ADD COLUMN IF NOT EXISTS customer_address text, ADD COLUMN IF NOT EXISTS delivery_method text;
      ALTER TABLE public.order_items ADD COLUMN product_id uuid, ADD COLUMN variant_id uuid, ADD COLUMN product_name text, ADD COLUMN product_price numeric,
        ADD COLUMN quantity integer, ADD COLUMN subtotal numeric, ADD COLUMN item_position integer;
      ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY; ALTER TABLE public.order_items OWNER TO {owner};
      ALTER TABLE public.customer_profiles ADD COLUMN cpf_normalized text;
      ALTER TABLE public.order_stock_movements ADD COLUMN IF NOT EXISTS reason text;
      CREATE FUNCTION public.merchant_request_store_id() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
      CREATE FUNCTION public.is_legacy_stock_order(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT false $$;
      CREATE FUNCTION public.restore_order_variant_stock(p_order uuid, p_reason text) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public
        AS $$ INSERT INTO public.order_stock_movements(order_id, kind, reason) VALUES(p_order, 'restore', p_reason) $$;
      CREATE FUNCTION public.insert_order_items_secure(p_order uuid, p_items jsonb) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public
        AS $$ INSERT INTO public.order_items(order_id, product_id, product_price, quantity, subtotal)
              SELECT p_order, (e->>'product_id')::uuid, (e->>'product_price')::numeric, (e->>'quantity')::int, (e->>'product_price')::numeric * (e->>'quantity')::int FROM jsonb_array_elements(p_items) e $$;
      -- hosted
      CREATE FUNCTION public.order_items_unchanged(p_order_id uuid, p_items jsonb) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $fn$
  WITH cur AS (
    SELECT product_id::text pid, COALESCE(variant_id::text,'') vid, quantity q, product_price::numeric pr, count(*) n
      FROM public.order_items WHERE order_id = p_order_id GROUP BY 1,2,3,4),
  nw AS (
    SELECT NULLIF(e->>'product_id','') pid, COALESCE(NULLIF(e->>'variant_id',''),'') vid, (e->>'quantity')::int q, (e->>'product_price')::numeric pr, count(*) n
      FROM jsonb_array_elements(p_items) e GROUP BY 1,2,3,4)
  SELECT NOT EXISTS ((SELECT * FROM cur EXCEPT SELECT * FROM nw) UNION ALL (SELECT * FROM nw EXCEPT SELECT * FROM cur));
$fn$;
      {hosted_items}
      -- hosted
      CREATE FUNCTION public.update_manual_order(p_order_id uuid, p_order jsonb, p_items jsonb) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $fn$
DECLARE v_owner uuid;
BEGIN
  SELECT store_owner_id INTO v_owner FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_owner IS NULL OR v_owner IS DISTINCT FROM public.merchant_request_store_id() THEN RAISE EXCEPTION 'Pedido não encontrado para esta loja'; END IF;
  UPDATE public.orders SET
    customer_id = NULLIF(p_order->>'customer_id','')::uuid,
    customer_name = COALESCE(p_order->>'customer_name', customer_name),
    payment_method = p_order->>'payment_method',
    delivery_fee = COALESCE((p_order->>'delivery_fee')::numeric, 0),
    subtotal = COALESCE((p_order->>'subtotal')::numeric, 0),
    total_amount = COALESCE((p_order->>'total_amount')::numeric, 0),
    notes = p_order->>'notes'
  WHERE id = p_order_id;
  PERFORM public.replace_manual_order_items(p_order_id, p_items);
END $fn$;
      -- hosted
      CREATE FUNCTION public.trg_orders_restore_variant_stock() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $fn$
DECLARE
  v_bad_status text[] := ARRAY['cancelled','canceled','cancelado','expired','expirado','refused','rejected','recusado','invalid','invalidated','invalido'];
  v_bad_pay text[] := ARRAY['cancelled','canceled','expired','refused','rejected','refunded','chargeback','invalid'];
BEGIN
  IF (lower(COALESCE(NEW.status,'')) = ANY(v_bad_status) AND lower(COALESCE(OLD.status,'')) IS DISTINCT FROM lower(COALESCE(NEW.status,'')))
     OR (lower(COALESCE(NEW.payment_status,'')) = ANY(v_bad_pay) AND lower(COALESCE(OLD.payment_status,'')) IS DISTINCT FROM lower(COALESCE(NEW.payment_status,''))) THEN
    PERFORM public.restore_order_variant_stock(NEW.id, 'status:' || COALESCE(NEW.status,'') || '/' || COALESCE(NEW.payment_status,''));
  END IF;
  RETURN NEW;
END $fn$;
      CREATE TRIGGER orders_restore_variant_stock AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW EXECUTE FUNCTION public.trg_orders_restore_variant_stock();
      CREATE POLICY replica_owner_orders ON public.orders FOR ALL TO authenticated USING (store_owner_id = public.merchant_request_store_id()) WITH CHECK (store_owner_id = public.merchant_request_store_id());
      GRANT SELECT, INSERT, UPDATE, DELETE ON public.orders TO authenticated;
      DO $$ DECLARE r record; BEGIN
        FOR r IN SELECT p.oid::regprocedure AS sig FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
                 AND p.proname IN ('merchant_request_store_id','is_legacy_stock_order','restore_order_variant_stock','insert_order_items_secure','order_items_unchanged',
                                   'replace_manual_order_items','update_manual_order','trg_orders_restore_variant_stock') LOOP
          EXECUTE format('ALTER FUNCTION %s OWNER TO {owner}', r.sig); END LOOP; END $$;
      REVOKE ALL ON FUNCTION public.replace_manual_order_items(uuid, jsonb), public.update_manual_order(uuid, jsonb, jsonb) FROM PUBLIC;
      GRANT EXECUTE ON FUNCTION public.replace_manual_order_items(uuid, jsonb), public.update_manual_order(uuid, jsonb, jsonb) TO authenticated, service_role;
      ALTER TABLE public.order_stock_movements OWNER TO {owner};
      INSERT INTO auth.users VALUES('{SHOP}'), ('{OTHER}') ON CONFLICT DO NOTHING;
      INSERT INTO public.profiles(id, account_status) VALUES('{SHOP}', 'active'), ('{OTHER}', 'active') ON CONFLICT (id) DO UPDATE SET account_status = 'active';
      INSERT INTO public.customer_profiles(id, cpf_normalized) VALUES('{PROFILE}', '11144477735');
      INSERT INTO public.store_customers(store_owner_id, customer_id) VALUES('{SHOP}', '{PROFILE}');""")
    fixture(f"""INSERT INTO public.store_asaas_accounts(id, store_id, environment, status, asaas_account_id, wallet_id, encrypted_api_key, api_key_fingerprint, webhook_token_hash,
        commercial_status, bank_account_status, document_status, general_approval_status)
      VALUES('{SHOP_ACC}','{SHOP}','sandbox','active','acc-synthetic-shop','wallet-shop','enc-shop','sha256:{'4'*64}','{'4'*64}','APPROVED','APPROVED','APPROVED','APPROVED');""")


def main():
    setup()
    text = SQL.read_text(); rb = ROLLBACK.read_text()

    # ---------------- A. Proposal, preconditions, application ----------------
    hosted = dict(l.split(':') for l in md5s().split(','))
    expected = dict(x.split(':') for x in ("_apply_asaas_financial_event:8844429e2ed62cc084e716d977ef1865,_settle_asaas_financial_event_by_snapshot:b1f35d0e763e31393479381bd876688d,"
        "apply_asaas_charge_provider_snapshot:e3b85e33840229fddaf912da4aa1d320,_lock_asaas_customer_scope:67dd7f3a1c627cb4f309139b20bda341,"
        "claim_asaas_charge_send:3bf2cf574b6d71664ec8ae8a5d88c1b1,claim_asaas_customer_send:667fc3d3cba4621e4aa6468b4c8cae5e,replace_manual_order_items:1ddf642322575fbed85427d2aca29f60").split(','))
    record(hosted == expected, 'A01 the seven replica functions to be replaced have the exact bodies read on the hosted database', hosted)
    record(not h.re.search(r'sandbox_exec|nkoogfznnqlnragbauez', text + rb + PRE.read_text() + POST.read_text(), h.re.I)
           and not h.re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+(DATABASE|SYSTEM|ROLE|DEFAULT)|\bOWNER\s+TO\b|SET\s+(LOCAL\s+)?ROLE\s|SESSION\s+AUTHORIZATION|DISABLE\s+TRIGGER', h.re.sub(r'--[^\n]*', '', text), h.re.I | h.re.M),
           'A02 no platform role named, no transaction control, no role, owner, default-privilege or trigger-disabling statement')
    same = True
    for name in expected:
        a = rb.index(f'CREATE OR REPLACE FUNCTION public.{name}('); old = rb[a:rb.index('$function$;', a)].splitlines()
        a = text.index(f'CREATE OR REPLACE FUNCTION public.{name}('); new = text[a:text.index('$function$;', a)].splitlines()
        removed = [l for l in old if l not in new]; added = [l for l in new if l not in old]
        same = same and len(removed) <= 6 and len(added) <= 16 and any('0104' in l for l in added)
    record(same, 'A03 each replaced function is the hosted text plus only the marked 0104 lines')
    homolog_o, homolog_c, homolog_pay = linked()                       # stands for the settled homologation charge and its synthetic order
    fixture(f"UPDATE {T} SET status = 'settled', paid_value = 10.00, net_value = 9.01, confirmed_at = now(), settled_at = now() WHERE id = '{homolog_c}';")
    before_data = su(g.p2.DATA)
    drift = rb[rb.index('CREATE OR REPLACE FUNCTION public.claim_asaas_charge_send('):]; drift = drift[:drift.index('$function$;') + 11]
    h.runtext(PG, drift.replace('BEGIN\n', 'BEGIN\n  -- drift\n', 1))
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0104_PRECONDITION_FAILED' in pr.stderr, 'A04 a function that differs from the homologated body: proposal refused, nothing changed', err(pr))
    h.runtext(PG, drift)
    pr = h.runtext(PG, text.replace("    IF r.proname LIKE 'merchant", "    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', r.sig);\n    IF r.proname LIKE 'merchant", 1))
    record(pr.returncode != 0 and 'ASAAS_0104_NEW_FUNCTION_NOT_SAFE' in pr.stderr and su("SELECT to_regprocedure('public._sync_order_from_asaas_charge()') IS NULL;") == 't',
           'A05 a variant that would let visitors execute the new functions is refused by the final check, full rollback', err(pr))
    rc, bad, n, e = h.conference(PRE)
    record(rc == 0 and n == 9 and not bad, 'A06 pre-application conference: every row true on the replica', (bad, n, e[-300:]))
    pr = h.runtext(PG, text)
    record(pr.returncode == 0, 'A07 the proposal applies in one transaction with every final check passing', err(pr))
    record(charge(homolog_c) == 'settled|-|-' and order_state(homolog_o) == 'pending|pending' and su("SELECT count(*) FROM public.asaas_baas_ui_access WHERE charge_issue_enabled;") == '0',
           'A08 the already settled homologation charge and its order are untouched (order still pending, no synchronization mark) and no store is authorized to issue')
    rc, bad, n, e = h.conference(POST)
    record(rc == 0 and n == 12 and not bad, 'A09 post-application conference: every row true on the replica', (bad, n, e[-300:]))
    pr = h.runtext(PG, text)
    record(pr.returncode != 0 and 'ASAAS_0104_PRECONDITION_FAILED' in pr.stderr, 'A10 a second application is refused', err(pr))

    # ---------------- S. Synchronization ----------------
    o, c, pay = linked()
    r = event('PAYMENT_CONFIRMED', pay, 'CONFIRMED')
    record(r.get('outcome') == 'APPLIED' and charge(c) == 'confirmed|applied|-' and order_state(o) == 'confirmed|approved' and moves(o) == '0',
           'S01 PAYMENT_CONFIRMED: charge confirmed, order payment approved and order confirmed, in the same transaction, no stock movement', (r, charge(c), order_state(o)))
    r = event('PAYMENT_RECEIVED', pay, 'RECEIVED')
    record(r.get('outcome') == 'APPLIED' and charge(c, 'status, order_sync_status, settled_at IS NOT NULL, confirmed_at IS NOT NULL') == 'settled|applied|t|t' and order_state(o) == 'confirmed|approved' and moves(o) == '0',
           'S02 later PAYMENT_RECEIVED: the charge becomes settled (distinct from confirmed) and the order is not changed again', (r, charge(c)))
    upd = su(f"SELECT updated_at FROM public.orders WHERE id = '{o}';") if su("SELECT count(*) FROM information_schema.columns WHERE table_name='orders' AND column_name='updated_at';") == '1' else ''
    r2 = js(svc(event_sql('PAYMENT_RECEIVED', pay, 'RECEIVED'))); out = f.proc(r2['eventRowId'])
    record(out.get('changed') in (False, None) and charge(c) == 'settled|applied|-' and order_state(o) == 'confirmed|approved',
           'S03 a repeated notification changes neither the charge nor the order (idempotent)', out)
    o, c, pay = linked()
    r = event('PAYMENT_RECEIVED', pay, 'RECEIVED')
    record(charge(c) == 'settled|applied|-' and order_state(o) == 'confirmed|approved' and moves(o) == '0', 'S04 direct settlement (PAYMENT_RECEIVED without a previous confirmation) approves the order', (r, charge(c)))
    o, c, pay = linked()
    r = snapshot(pay, 'CONFIRMED')
    record(r.get('state') == 'reconciled' and charge(c) == 'confirmed|applied|-' and order_state(o) == 'confirmed|approved' and moves(o) == '0',
           'S05 official reconciliation (confirmed state read from the provider) applies the same synchronization', (r, charge(c), order_state(o)))
    r = snapshot(pay, 'RECEIVED')
    record(r.get('state') == 'reconciled' and charge(c) == 'settled|applied|-' and order_state(o) == 'confirmed|approved', 'S06 official reconciliation of the settlement: charge settled, order not changed again', r)
    o, c, pay = linked(); fixture(f"UPDATE public.orders SET status = 'shipped' WHERE id = '{o}';")
    event('PAYMENT_CONFIRMED', pay, 'CONFIRMED')
    record(order_state(o) == 'shipped|approved' and charge(c) == 'confirmed|applied|-', 'S07 a more advanced commercial situation is preserved: only the payment becomes approved', order_state(o))
    o, c, pay = linked(); fixture(f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{o}';")
    event('PAYMENT_CONFIRMED', pay, 'CONFIRMED')
    record(order_state(o) == 'cancelled|pending' and charge(c, "status, order_sync_status, order_sync_code, paid_value") == 'confirmed|divergent|ORDER_CLOSED|10.00' and moves(o) == '0',
           'S08 payment of a cancelled order: the charge keeps the true financial situation, the order is not reopened, divergence recorded, no stock movement', (order_state(o), charge(c)))
    o, c, pay = linked(); fixture(f"UPDATE public.orders SET total_amount = 12.00 WHERE id = '{o}';")
    event('PAYMENT_CONFIRMED', pay, 'CONFIRMED')
    record(order_state(o) == 'pending|pending' and charge(c) == 'confirmed|divergent|ORDER_VALUE_MISMATCH', 'S09 order total different from the authorized amount: divergence, order untouched', charge(c))
    event('PAYMENT_RECEIVED', pay, 'RECEIVED')
    record(order_state(o) == 'pending|pending' and charge(c) == 'settled|divergent|ORDER_VALUE_MISMATCH', 'S10 the divergence persists at settlement and never approves the order', charge(c))
    o, c, pay = linked(); fixture(f"DELETE FROM public.asaas_order_payer_associations WHERE order_id = '{o}';")
    event('PAYMENT_CONFIRMED', pay, 'CONFIRMED')
    record(order_state(o) == 'pending|pending' and charge(c) == 'confirmed|divergent|PAYER_MISMATCH', 'S11 payer no longer proven for the order: divergence, order untouched', charge(c))
    o, c, pay = linked(); fixture(f"UPDATE public.orders SET payment_status = 'approved', status = 'paid' WHERE id = '{o}';")
    event('PAYMENT_CONFIRMED', pay, 'CONFIRMED')
    record(order_state(o) == 'paid|approved' and charge(c) == 'confirmed|review|ORDER_APPROVED_BEFORE_PAYMENT', 'S12 order already approved by other means: nothing changes and the case is registered for review', charge(c))
    o, c, pay = linked()
    r = event('PAYMENT_CONFIRMED', pay, 'CONFIRMED', value='9.00')
    record(order_state(o) == 'pending|pending' and charge(c, 'status') == 'pending' and r.get('state') == 'held', 'S13 a notification with other terms is held by the existing verdicts: neither charge nor order changes', r)
    o, c, pay = linked()
    event('PAYMENT_OVERDUE', pay, 'OVERDUE'); event('PAYMENT_BANK_SLIP_VIEWED', pay, 'PENDING')
    record(order_state(o) == 'pending|pending' and charge(c, 'status, coalesce(order_sync_status, $$-$$)') == 'overdue|-', 'S14 overdue and viewed notifications never touch the order', charge(c))
    event('PAYMENT_RECEIVED', pay, 'RECEIVED')
    record(order_state(o) == 'confirmed|approved' and charge(c) == 'settled|applied|-', 'S15 an overdue boleto paid later approves the order', charge(c))
    rv = adm_reviews = h.adm("SELECT public.admin_list_asaas_order_sync_reviews();")
    lst = json.loads(h.last(rv)) if rv.returncode == 0 else []
    record(rv.returncode == 0 and sorted(x['code'] for x in lst) == ['ORDER_APPROVED_BEFORE_PAYMENT', 'ORDER_CLOSED', 'ORDER_VALUE_MISMATCH', 'PAYER_MISMATCH']
           and merchant("SELECT public.admin_list_asaas_order_sync_reviews();").returncode != 0,
           'S16 the Master lists exactly the divergences for review; a merchant cannot', (lst, err(rv)))
    o, c, pay = linked(); event('PAYMENT_CONFIRMED', pay, 'CONFIRMED')
    r = snapshot(pay, 'REFUNDED', officialRefunds=f.refs(total='10.00', done=1))
    record(charge(c) == 'refunded|review|CHARGE_REFUNDED_AFTER_ORDER_APPROVAL' and order_state(o) == 'confirmed|approved' and moves(o) == '0',
           'S17 a full refund after approval is only registered for review: the order and the stock are not touched (Phase 6.4.4)', (r, charge(c)))

    # ---------------- C. Concurrency ----------------
    o, c, pay = linked(); res = {}
    def hold(): res['hold'] = svc(f"BEGIN; SELECT pg_advisory_xact_lock(hashtextextended('{o}', 0)); SELECT pg_sleep(1.5); COMMIT;")
    rec_row = js(svc(event_sql('PAYMENT_CONFIRMED', pay, 'CONFIRMED')))['eventRowId']
    t = threading.Thread(target=hold); t.start(); time.sleep(0.5); t0 = time.time(); out = f.proc(rec_row); waited = time.time() - t0; t.join()
    record(waited > 0.7 and out.get('outcome') == 'APPLIED' and order_state(o) == 'confirmed|approved',
           'C01 a notification arriving while another operation holds the order (issue, checkout) waits for it and then applies: same lock order, no deadlock', (round(waited, 2), out))
    o, c, pay = linked()
    rows = [js(svc(event_sql(k, pay, s, minute=m)))['eventRowId'] for k, s, m in (('PAYMENT_CONFIRMED', 'CONFIRMED', 1), ('PAYMENT_RECEIVED', 'RECEIVED', 2))]
    out = g.race([f"SELECT public.process_asaas_financial_webhook_event('{STORE}','{r}');" for r in rows])
    f.recover()
    record(order_state(o) == 'confirmed|approved' and charge(c) == 'settled|applied|-' and moves(o) == '0'
           and su(f"SELECT count(*) FROM public.asaas_financial_webhook_events WHERE id IN ('{rows[0]}','{rows[1]}') AND processing_status IN ('processed','ignored');") == '2',
           'C02 confirmation and settlement processed at the same time: one approval of the order, charge settled, both notifications concluded', (out, charge(c)))
    o, c, pay = linked(); res = {}
    def hold2(): res['hold'] = svc(f"BEGIN; SELECT pg_advisory_xact_lock(hashtextextended('{o}', 0)); SELECT pg_sleep(1.2); COMMIT;")
    t = threading.Thread(target=hold2); t.start(); time.sleep(0.4)
    pr = run(PG, f"UPDATE {T} SET status = 'confirmed', paid_value = 10.00, confirmed_at = now() WHERE id = '{c}';"); t.join()
    record(pr.returncode != 0 and 'ASAAS_ORDER_SYNC_LOCK_ORDER' in pr.stderr and charge(c, 'status') == 'pending' and order_state(o) == 'pending|pending',
           'C03 safety net: a charge change that did not take the order lock first never waits holding the charge; it is undone and nothing is half applied', err(pr))
    o, c, pay = linked()
    out = g.race([f"SELECT public.process_asaas_financial_webhook_event('{STORE}','{js(svc(event_sql('PAYMENT_RECEIVED', pay, 'RECEIVED')))['eventRowId']}');", g.reserve_q(o), g.claim_q(o)])
    record(order_state(o) == 'confirmed|approved' and g.charges(o) == '1' and g.attempts(o) == '0',
           'C04 settlement racing a second issue click and a checkout attempt on the same order: order approved once, still one charge, no checkout attempt (0103 preserved)', [x[0].get('state', x[0]) for x in out])

    # ---------------- I. Order integrity ----------------
    shop_plain = shop_order(); items(shop_plain)
    pr = merchant(f"UPDATE public.orders SET total_amount = 30.00, subtotal = 30.00, notes = 'x' WHERE id = '{shop_plain}'; SELECT public.update_manual_order('{shop_plain}', "
                  f"'{{\"customer_id\":\"{PROFILE}\",\"total_amount\":40,\"subtotal\":40,\"payment_method\":\"pix\"}}'::jsonb, '[{{\"product_id\":\"{PROFILE}\",\"product_price\":20,\"quantity\":2}}]'::jsonb);")
    record(pr.returncode == 0 and order_state(shop_plain, 'total_amount, payment_method') == '40|pix' and su(f"SELECT count(*) FROM public.order_items WHERE order_id = '{shop_plain}';") == '1',
           'I01 an order without Asaas charge is edited exactly as before (values, items, payment method)', err(pr))
    pr = merchant(f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{shop_plain}'; DELETE FROM public.orders WHERE id = '{shop_plain}';")
    record(pr.returncode == 0 and su(f"SELECT count(*) FROM public.orders WHERE id = '{shop_plain}';") == '0', 'I02 an order without Asaas charge is cancelled and deleted exactly as before', err(pr))
    for label, state in (('reserved', 'reserved'), ('inconclusive', 'unknown'), ('active (linked)', 'linked'), ('paid', 'settled')):
        o, c = g.charge_in(state)
        if state == 'settled': fixture(f"UPDATE public.orders SET payment_status = 'approved', status = 'confirmed' WHERE id = '{o}';")
        fixture(f"INSERT INTO public.order_items(order_id, product_id, product_price, quantity, subtotal) VALUES('{o}', gen_random_uuid(), 5, 2, 10);")
        tries = {'total': f"UPDATE public.orders SET total_amount = 11.00 WHERE id = '{o}';", 'freight': f"UPDATE public.orders SET delivery_fee = 3 WHERE id = '{o}';",
                 'customer': f"UPDATE public.orders SET customer_id = '{PROFILE}' WHERE id = '{o}';", 'item quantity': f"UPDATE public.order_items SET quantity = 3 WHERE order_id = '{o}';",
                 'item price': f"UPDATE public.order_items SET product_price = 6 WHERE order_id = '{o}';", 'item removal': f"DELETE FROM public.order_items WHERE order_id = '{o}';",
                 'new item': f"INSERT INTO public.order_items(order_id, product_id, product_price, quantity, subtotal) VALUES('{o}', gen_random_uuid(), 1, 1, 1);",
                 'cancel': f"UPDATE public.orders SET status = 'cancelled' WHERE id = '{o}';", 'payment cancel': f"UPDATE public.orders SET payment_status = 'cancelled' WHERE id = '{o}';",
                 'delete': f"DELETE FROM public.orders WHERE id = '{o}';"}
        got = {k: run(PG, q) for k, q in tries.items()}
        ok = all(p.returncode != 0 and 'boleto Asaas' in p.stderr for p in got.values()) and moves(o) == '0'
        free = run(PG, f"UPDATE public.orders SET notes = 'observação', customer_name = 'Outro nome', payment_method = 'boleto' WHERE id = '{o}'; UPDATE public.order_items SET item_position = 9, product_name = 'x' WHERE order_id = '{o}';")
        record(ok and free.returncode == 0, f'I03 charge {label}: items, quantities, prices, freight, total, customer, cancellation and deletion refused; notes, names and item order still editable; no stock movement',
               {k: err(p) for k, p in got.items() if not (p.returncode != 0 and 'boleto Asaas' in p.stderr)} or err(free))
    o, c = g.charge_in('linked'); fixture(f"UPDATE public.orders SET subtotal = 10 WHERE id = '{o}';")
    fixture(f"INSERT INTO public.order_items(order_id, product_id, product_price, quantity, subtotal) VALUES('{o}', gen_random_uuid(), 5, 2, 10);")
    same_items = payload(o); base = f'{{"total_amount":10,"subtotal":10,"payment_method":"boleto","notes":"nota nova","customer_name":"Synthetic buyer"}}'
    pr = merchant(f"SELECT public.update_manual_order('{o}', '{base}'::jsonb, '{same_items}'::jsonb);", uid=STORE)
    record(pr.returncode == 0 and order_state(o, 'notes') == 'nota nova' and moves(o) == '0',
           'I04 the panel edit of an order with an active boleto that keeps items and values is accepted (notes saved), without touching items or stock', err(pr))
    pr = merchant(f"SELECT public.update_manual_order('{o}', '{base}'::jsonb, '[{{\"product_id\":\"{PROFILE}\",\"product_price\":5,\"quantity\":2}}]'::jsonb);", uid=STORE)
    record(pr.returncode != 0 and 'boleto Asaas' in pr.stderr and moves(o) == '0' and su(f"SELECT count(*) FROM public.order_items WHERE order_id = '{o}';") == '1',
           'I05 the same edit with different items is refused as a whole: items kept, stock not returned', err(pr))
    pr = run(PG, f"UPDATE public.orders SET status = 'shipped' WHERE id = '{o}';")
    record(pr.returncode == 0, 'I06 commercial progress (shipped, delivered) of an order with an active boleto is still allowed', err(pr))
    for label, state, extra in (('provider refusal proven', 'reserved', None), ('charge cancelled', 'linked', "status = 'cancelled', cancelled_at = now()"), ('charge fully refunded', 'refunded', None)):
        o, c = g.charge_in(state)
        if label.startswith('provider'):
            a = js(i.authorize(c)); i.claim(c, a['authorizationId']); assert i.rejected(c)['state'] == 'provider_rejected'
        if extra: fixture(f"UPDATE {T} SET {extra} WHERE id = '{c}';")
        pr = run(PG, f"UPDATE public.orders SET total_amount = 11.00 WHERE id = '{o}'; UPDATE public.orders SET status = 'cancelled' WHERE id = '{o}';")
        dl = run(PG, f"DELETE FROM public.orders WHERE id = '{o}';")
        record(pr.returncode == 0 and dl.returncode != 0 and 'boleto Asaas' in dl.stderr, f'I07 {label}: the order can be edited and cancelled again; deletion stays refused (financial history)', err(pr) or err(dl))

    # Payment method (final adjustment): locked while the Asaas charge binds the order; only the change to boleto is accepted.
    LOCK = 'ASAAS_ORDER_PAYMENT_METHOD_LOCKED'
    for label, state in (('reserved', 'reserved'), ('being sent', 'sending'), ('inconclusive', 'unknown'), ('active (linked)', 'linked'), ('paid', 'settled')):
        o, c = g.charge_in(state)                                   # the order was created with payment method pix
        got = {m: run(PG, f"UPDATE public.orders SET payment_method = {m} WHERE id = '{o}';") for m in ("'whatsapp'", "'cartao_credito'", "'dinheiro'", "'cartao_debito'", "NULL")}
        got['to be arranged'] = run(PG, f"UPDATE public.orders SET payment_status = 'aguardando_combinar' WHERE id = '{o}';")
        refused = all(x.returncode != 0 and 'boleto Asaas' in x.stderr and LOCK in x.stderr for x in got.values())
        same = run(PG, f"UPDATE public.orders SET payment_method = 'pix', notes = 'mesma forma' WHERE id = '{o}';")
        boleto = run(PG, f"UPDATE public.orders SET payment_method = 'boleto' WHERE id = '{o}';")
        back = run(PG, f"UPDATE public.orders SET payment_method = 'pix' WHERE id = '{o}';")
        record(refused and same.returncode == 0 and boleto.returncode == 0 and back.returncode != 0 and LOCK in back.stderr
               and order_state(o, 'payment_method') == 'boleto' and g.charges(o) == '1' and moves(o) == '0',
               f'I08 charge {label}: change to another payment method, to none or to "to be arranged" refused; unchanged method and change to boleto accepted; charge and stock untouched',
               {k: err(x) for k, x in got.items() if not (x.returncode != 0 and LOCK in x.stderr)} or err(same) or err(boleto) or err(back))
    o, c = g.charge_in('linked'); fixture(f"UPDATE public.orders SET subtotal = 10 WHERE id = '{o}';")
    fixture(f"INSERT INTO public.order_items(order_id, product_id, product_price, quantity, subtotal) VALUES('{o}', gen_random_uuid(), 5, 2, 10);")
    pr = merchant(f"SELECT public.update_manual_order('{o}', '{{\"total_amount\":10,\"subtotal\":10,\"payment_method\":\"cartao_credito\",\"notes\":\"nao salva\",\"customer_name\":\"Synthetic buyer\"}}'::jsonb, '{payload(o)}'::jsonb);", uid=STORE)
    record(pr.returncode != 0 and LOCK in pr.stderr and 'boleto Asaas' in pr.stderr and order_state(o, "payment_method, coalesce(notes, '-')") == 'pix|-' and moves(o) == '0',
           'I09 the panel edit that only changes the payment method of an order with an active boleto is refused as a whole (nothing saved, message shown by the panel)', err(pr))
    g1, g2, ck = g.gate(o), g.gate(o, 'infinitepay'), g.claim(o)
    record(all(x.get('state') not in ('clear', 'ready') and x.get('charge') is not True for x in (g1, g2, ck)) and g.attempts(o) == '0' and g.charges(o) == '1',
           'I10 the 0103 exclusivity is unchanged on that order: legacy boleto, InfinitePay and checkout claims are still refused, no attempt recorded', (g1, g2, ck))
    for label, state, extra in (('provider refusal proven', 'reserved', None), ('charge cancelled', 'linked', "status = 'cancelled', cancelled_at = now()"), ('charge fully refunded', 'refunded', None)):
        o, c = g.charge_in(state)
        if label.startswith('provider'):
            a = js(i.authorize(c)); i.claim(c, a['authorizationId']); assert i.rejected(c)['state'] == 'provider_rejected'
        if extra: fixture(f"UPDATE {T} SET {extra} WHERE id = '{c}';")
        pr = run(PG, f"UPDATE public.orders SET payment_method = 'dinheiro' WHERE id = '{o}';")
        record(pr.returncode == 0 and order_state(o, 'payment_method') == 'dinheiro' and g.gate(o).get('state') != 'clear',
               f'I11 {label}: the payment method can be changed again, as the other terms; the order still does not go back to the legacy gateways (release is Phase 6.4.4)', err(pr) or g.gate(o))
    plain = shop_order(method='pix')
    pr = merchant(f"UPDATE public.orders SET payment_method = 'whatsapp', payment_status = 'aguardando_combinar' WHERE id = '{plain}'; UPDATE public.orders SET payment_method = 'dinheiro' WHERE id = '{plain}';")
    record(pr.returncode == 0 and order_state(plain, 'payment_method, payment_status') == 'dinheiro|aguardando_combinar',
           'I12 an order without Asaas charge changes payment method and goes to "to be arranged" exactly as before', err(pr))

    # ---------------- W. Financial webhook scope (which Sandbox subaccounts may have charge notifications received) ----------------
    scope = lambda store=None, hash_=None: call(f"SELECT public.resolve_asaas_financial_webhook_scope({'NULL' if store is None else chr(39) + store + chr(39)}, {'NULL' if hash_ is None else chr(39) + hash_ + chr(39)});")
    hh = su(f"SELECT webhook_token_hash FROM public.store_asaas_accounts WHERE id = '{ACC}';")
    a, b = scope(store=STORE), scope(hash_=hh)
    record(a == b and a.get('state') == 'allowed' and a['storeId'] == STORE and a['environment'] == 'sandbox' and a['asaasAccountId'] == '111ce0e7-8dd0-4348-97bd-4b25add64fb0' and a['webhookTokenHash'] == hh,
           'W01 homologation store: recognised by store and by token hash, bound to its own subaccount, Sandbox', (a, b))
    a, b, n = scope(store=SHOP), scope(hash_='4' * 64), scope(store=OTHER)
    record(a == b == n == {'state': 'forbidden'}, 'W02 commercial store with an approved subaccount but without the Master authorization, and a store without subaccount: refused, nothing disclosed', (a, b, n))
    bad = [scope(), scope(store=STORE, hash_=hh), scope(hash_='4' * 63), scope(hash_='4' * 63 + 'G'), scope(hash_='A' * 64), scope(hash_='4' * 65), scope(hash_='0' * 64)]
    record(all(x == {'state': 'forbidden'} for x in bad), 'W03 no identifier, both identifiers, malformed hash and unknown token: refused', bad)
    denied = [merchant(f"SELECT public.resolve_asaas_financial_webhook_scope('{STORE}', NULL);"), run('authenticator', f"SET ROLE anon; SELECT public.resolve_asaas_financial_webhook_scope('{STORE}', NULL);"),
              h.adm(f"SELECT public.resolve_asaas_financial_webhook_scope('{STORE}', NULL);")]
    record(all(x.returncode != 0 and 'permission denied' in x.stderr for x in denied), 'W04 visitors, merchants and the Master session cannot ask the scope: backend only', [err(x) for x in denied])
    fixture(f"UPDATE public.store_asaas_accounts SET asaas_account_id = 'acc-swapped' WHERE id = '{ACC}';"); a = scope(store=STORE)
    fixture(f"UPDATE public.store_asaas_accounts SET asaas_account_id = '111ce0e7-8dd0-4348-97bd-4b25add64fb0' WHERE id = '{ACC}';")
    fixture(f"UPDATE public.store_asaas_accounts SET environment = 'production' WHERE id = '{SHOP_ACC}';"); fixture(f"UPDATE public.asaas_baas_ui_access SET charge_issue_enabled = true WHERE store_id = '{SHOP}';")
    b = (scope(store=SHOP), scope(hash_='4' * 64), su(f"SELECT count(*) FROM public.asaas_baas_ui_access WHERE store_id = '{SHOP}' AND charge_issue_enabled;"))
    fixture(f"UPDATE public.asaas_baas_ui_access SET charge_issue_enabled = false WHERE store_id = '{SHOP}';"); fixture(f"UPDATE public.store_asaas_accounts SET environment = 'sandbox' WHERE id = '{SHOP_ACC}';")
    record(a == {'state': 'forbidden'} and b[0] == b[1] == {'state': 'forbidden'} and scope(store=STORE).get('state') == 'allowed',
           'W05 the homologation store with any other subaccount is refused, and a Production subaccount is never recognised, authorized or not', (a, b))

    # ---------------- M. Merchant issuing scope ----------------
    so = shop_order(); view = merchant(f"SELECT public.get_my_asaas_order_charge('{so}');")
    record(view.returncode == 0 and json.loads(h.last(view)) == {'available': False}, 'M01 without the individual authorization the panel reading answers "not available" and nothing else', h.last(view))
    reserve_payer = lambda actor=SHOP, store=SHOP, acc=SHOP_ACC, doc='11144477735', profile=PROFILE: svc(
        f"SELECT public.reserve_asaas_customer('{actor}',{mscope(store, acc)},'{doc}','Synthetic buyer',{'NULL' if profile is None else chr(39) + profile + chr(39)});")
    pr = reserve_payer()
    record(pr.returncode != 0 and 'ASAAS_CUSTOMER_FORBIDDEN' in pr.stderr, 'M02 a store owner without the individual authorization cannot use the Asaas scope (payer, charge)', err(pr))
    pr = h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")
    record(pr.returncode != 0 and 'ASAAS_MERCHANT_ISSUE_UI_ACCESS_REQUIRED' in pr.stderr, 'M03 the Master cannot authorize a store that does not have the visual access enabled', err(pr))
    h.adm(f"SELECT public.admin_set_asaas_homologation_ui_access('{SHOP}', true, NULL);")
    bad = merchant(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")
    pr = h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")
    record(bad.returncode != 0 and pr.returncode == 0 and su(f"SELECT charge_issue_enabled FROM public.asaas_baas_ui_access WHERE store_id = '{SHOP}';") == 't',
           'M04 only the Master grants the individual authorization (a merchant cannot grant it to himself)', err(pr) or err(bad))
    a, b, n = scope(store=SHOP), scope(hash_='4' * 64), scope(store=STORE)
    record(a == b and a == {'state': 'allowed', 'storeId': SHOP, 'environment': 'sandbox', 'asaasAccountId': 'acc-synthetic-shop', 'webhookTokenHash': '4' * 64} and n['storeId'] == STORE,
           'W06 after the individual authorization the commercial subaccount is recognised by store and by token, each store with its own subaccount', (a, b))
    v = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{so}');")))
    record(v.get('available') and v.get('canIssue') and v['eligibility'] == 'eligible' and v['buyer'] == {'documentRequired': False} and v['order']['total'] == '25.00' and v['charge'] is None,
           'M05 authorized owner: the reading shows an eligible order, amount from the order, buyer document already on file', v)
    other = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{so}');", uid=OTHER)))
    guest = shop_order(customer=None); vg = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{guest}');")))
    wa = shop_order(method='whatsapp'); vw = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{wa}');")))
    small = shop_order(total='4.99'); vs = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{small}');")))
    record(other == {'available': False} and vg['buyer'] == {'documentRequired': True} and vw['eligibility'] == 'awaiting_arrangement' and not vw['canIssue'] and vs['eligibility'] == 'amount_not_supported',
           'M06 another store owner sees nothing; an order without registered customer asks for the document; "to be arranged" and below-minimum orders are not eligible', (other, vg, vw, vs))
    blocked = [reserve_payer(actor=OTHER), reserve_payer(actor=OTHER, store=OTHER), reserve_payer(actor=SHOP, store=STORE, acc=ACC),
               svc(f"SELECT public.reserve_asaas_customer('{SHOP}','{SHOP}','production','{SHOP_ACC}','11144477735','x',NULL);"),
               svc(f"SELECT public.reserve_asaas_customer('{MASTER}',{mscope()},'11144477735','x',NULL);")]
    record(all(p.returncode != 0 and ('ASAAS_CUSTOMER_FORBIDDEN' in p.stderr or 'ASAAS_CUSTOMER_SCOPE_BLOCKED' in p.stderr) for p in blocked),
           'M07 isolation: another owner on this store, an owner on his unauthorized store, this owner on another store, Production, and the Master outside the homologation store are all refused',
           [err(p)[-60:] for p in blocked])
    rp = js(reserve_payer()); cust = rp.get('customerId')
    row = json.loads(su(f"SELECT jsonb_build_object('ref', external_reference, 'token', attempt_token) FROM public.store_asaas_customers WHERE id = '{cust}';"))
    auth_c = lambda actor=SHOP: svc(f"SELECT public.merchant_authorize_asaas_customer_send('{actor}',{mscope()},'{cust}','11144477735','{row['ref']}','{row['token']}','{HASH}', clock_timestamp() + interval '5 minutes');")
    bad = [auth_c(OTHER), merchant(f"SELECT public.merchant_authorize_asaas_customer_send('{SHOP}',{mscope()},'{cust}','11144477735','{row['ref']}','{row['token']}','{HASH}', clock_timestamp() + interval '5 minutes');")]
    ac = js(auth_c())
    cl = call(f"SELECT public.claim_asaas_customer_send('{SHOP}',{mscope()},'{cust}','{ac['authorizationId']}','{row['token']}','11144477735','{row['ref']}','{HASH}');")
    done = call(f"SELECT public.complete_asaas_customer_reservation('{SHOP}',{mscope()},'{cust}','{row['token']}','{row['ref']}','11144477735','cus_shopbuyer01',1);")
    record(rp['state'] == 'reserved' and all(p.returncode != 0 for p in bad) and cl.get('state') == 'claimed' and done.get('state') == 'linked',
           'M08 buyer registered as payer by the authorized owner through the existing functions (reserve, own confirmation, single send claim, link); other callers refused', (rp, cl, done, [err(p)[-70:] for p in bad]))
    res_q = lambda order, actor=SHOP, payer=None: f"SELECT public.reserve_asaas_charge('{actor}',{mscope()},'{payer or cust}','{order}',current_date + 7);"
    rc_ = call(res_q(so)); ch = rc_.get('chargeId')
    crow = json.loads(su(f"SELECT jsonb_build_object('ref', external_reference, 'token', attempt_token) FROM {T} WHERE id = '{ch}';")) if ch else {}
    auth_q = lambda actor=SHOP, digest=HASH: f"SELECT public.merchant_authorize_asaas_charge_send('{actor}',{mscope()},'{ch}','{crow.get('ref')}','{crow.get('token')}','{digest}', clock_timestamp() + interval '5 minutes');"
    bad = [svc(auth_q(OTHER)), merchant(auth_q()), run('authenticator', 'SET ROLE anon; ' + auth_q())]
    am = g.out(svc(auth_q()))
    claim_q = lambda digest=HASH: f"SELECT public.claim_asaas_charge_send('{SHOP}',{mscope()},'{ch}','{am.get('authorizationId')}','{crow.get('token')}','{crow.get('ref')}','{digest}');"
    wrong = call(claim_q('d' * 64)); two = g.race([claim_q(), claim_q()])
    record(rc_.get('state') == 'reserved' and rc_.get('value') == '25.00' and all(p.returncode != 0 for p in bad) and wrong.get('state') == 'send_not_authorized'
           and sorted(x[0].get('state') for x in two) == ['claimed', 'reconciliation_required'],
           'M09 charge of a commercial order: amount from the order, owner confirmation bound to the exact content, other content refused, two simultaneous confirmations yield a single send', (rc_, wrong, [x[0] for x in two], [err(p)[-70:] for p in bad]))
    again = call(res_q(so))
    pay = i.payment(ch, value='25.00', customer='cus_shopbuyer01')
    lk = call(f"SELECT public.complete_asaas_charge_send('{SHOP}',{mscope()},'{ch}','{crow['token']}','{crow['ref']}',1,$j${json.dumps(pay)}$j$::jsonb);")
    call(f"SELECT public.record_asaas_charge_bank_slip('{SHOP}',{mscope()},'{ch}','{pay['id']}','{'1' * 47}','{'2' * 44}','{pay['invoiceUrl']}','{pay['bankSlipUrl']}');")
    v = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{so}');")))
    record(again.get('state') == 'reconciliation_required' and lk.get('state') == 'linked' and v['charge']['stage'] == 'pending' and v['charge']['identificationField'] == '1' * 47
           and v['charge']['bankSlipUrl'] == pay['bankSlipUrl'] and not v['canIssue'] and v['eligibility'] == 'charge_exists' and 'pay_' not in json.dumps(v),
           'M10 a second issue click during the send is answered "reconcile" (never a new charge); once linked the panel shows situation, amount, due date, line and link, without provider ids', (again, lk, v))
    fixture(f"INSERT INTO public.asaas_financial_webhook_events(environment, store_id, store_asaas_account_id, asaas_account_id, event_id, event_type, payment_id, payload_hash, payload_sanitized, event_created_at) "
            f"VALUES('sandbox','{SHOP}','{SHOP_ACC}','acc-synthetic-shop','evt_shop_1','PAYMENT_RECEIVED','{pay['id']}','{'e' * 64}', $j${json.dumps({'payment': i.event_payload(dict(pay, status='RECEIVED'))})}$j$::jsonb, now());")
    ev = su("SELECT id FROM public.asaas_financial_webhook_events WHERE event_id = 'evt_shop_1';")
    out = js(svc(f"SELECT public.process_asaas_financial_webhook_event('{SHOP}','{ev}');"))
    v = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{so}');")))
    record(out.get('outcome') == 'APPLIED' and order_state(so) == 'confirmed|approved' and v['charge']['stage'] == 'settled' and v['charge']['confirmedAt'] and v['charge']['settledAt'] and v['charge']['orderSync'] == 'applied' and moves(so) == '0',
           'M11 payment of the commercial boleto: order approved and confirmed, the panel shows confirmation and settlement dates, stock untouched', (out, v['charge']))
    gp = js(reserve_payer(doc='52998224725', profile=None)); gcust = gp['customerId']
    fixture(f"UPDATE public.store_asaas_customers SET reservation_state = 'linked', asaas_customer_id = 'cus_shopguest01', send_started_at = now(), lease_expires_at = NULL WHERE id = '{gcust}';")
    assoc = lambda order, actor=SHOP, payer=gcust: svc(f"SELECT public.merchant_associate_asaas_order_payer('{actor}',{mscope()},'{payer}','{order}');")
    before = call(res_q(guest, payer=gcust)); bad = [assoc(guest, OTHER), merchant(f"SELECT public.merchant_associate_asaas_order_payer('{SHOP}',{mscope()},'{gcust}','{guest}');")]
    a1, a2, a3, a4 = g.out(assoc(guest)), g.out(assoc(guest)), g.out(assoc(guest, payer=cust)), g.out(assoc(so))
    after = call(res_q(guest, payer=gcust))
    record(before.get('state') == 'guest_identity_not_proven' and all(p.returncode != 0 for p in bad) and [a1['state'], a2['state'], a3['state'], a4['state']] == ['associated', 'existing', 'identity_conflict', 'not_guest_order']
           and after.get('state') == 'reserved', 'M12 order without registered customer: charge refused until the owner associates the informed payer (once, immutable); then it is reserved', (before, a1, a2, a3, a4, after))
    adm_o, adm_c = g.charge_in('sending')
    record(i.ch(adm_c) == 'sending|creating' and order_state(adm_o) == 'pending|pending', 'M13 the homologation (Master) path still reserves, authorizes and claims exactly as before', (i.ch(adm_c), order_state(adm_o)))
    gch = after.get('chargeId'); grow = json.loads(su(f"SELECT jsonb_build_object('ref', external_reference, 'token', attempt_token) FROM {T} WHERE id = '{gch}';"))
    ga = g.out(svc(f"SELECT public.merchant_authorize_asaas_charge_send('{SHOP}',{mscope()},'{gch}','{grow['ref']}','{grow['token']}','{HASH}', clock_timestamp() + interval '5 minutes');"))
    assert call(f"SELECT public.claim_asaas_charge_send('{SHOP}',{mscope()},'{gch}','{ga['authorizationId']}','{grow['token']}','{grow['ref']}','{HASH}');")['state'] == 'claimed'
    off = h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);"); pr = svc(res_q(shop_order()))
    v = json.loads(h.last(merchant(f"SELECT public.get_my_asaas_order_charge('{so}');")))
    record(off.returncode == 0 and pr.returncode != 0 and 'ASAAS_CUSTOMER_FORBIDDEN' in pr.stderr and v == {'available': False}, 'M14 withdrawing the individual authorization closes the scope and the panel reading immediately', err(pr))
    a = scope(hash_='4' * 64); sent = su(f"SELECT count(*) FROM {T} WHERE store_id = '{SHOP}' AND reservation_state IN ('sending','unknown','linked');")
    h.adm(f"SELECT public.admin_set_asaas_homologation_ui_access('{OTHER}', true, NULL);")
    fixture(f"""INSERT INTO public.store_asaas_accounts(id, store_id, environment, status, asaas_account_id, wallet_id, encrypted_api_key, api_key_fingerprint, webhook_token_hash,
        commercial_status, bank_account_status, document_status, general_approval_status)
      VALUES('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb55','{OTHER}','sandbox','active','acc-synthetic-other','wallet-other','enc-other','sha256:{'5'*64}','{'5'*64}','APPROVED','APPROVED','APPROVED','APPROVED');""")
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{OTHER}', true);"); on = scope(hash_='5' * 64)
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{OTHER}', false);"); off2 = scope(hash_='5' * 64)
    record(int(sent) > 0 and a.get('state') == 'allowed' and a.get('storeId') == SHOP and on.get('storeId') == OTHER and off2 == {'state': 'forbidden'},
           'W07 authorization withdrawn: a store that already sent a boleto keeps having its payment notifications received; a store that never issued is closed again', (sent, a, on, off2))

    # ---------------- R. Reversal ----------------
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', true);")
    pr = h.runtext(PG, rb)
    record(pr.returncode != 0 and 'ASAAS_0104_ROLLBACK_MERCHANT_ISSUE_STILL_ENABLED' in pr.stderr and su("SELECT to_regprocedure('public._sync_order_from_asaas_charge()') IS NOT NULL;") == 't',
           'R01 the reversal is refused while a store is authorized to issue', err(pr))
    h.adm(f"SELECT public.admin_set_asaas_merchant_charge_issue('{SHOP}', false);")
    pr = h.runtext(PG, rb)
    record(pr.returncode != 0 and 'ASAAS_0104_ROLLBACK_MERCHANT_CHARGE_INCONCLUSIVE' in pr.stderr, 'R02 the reversal is refused while a merchant charge is still in the middle of a send', err(pr))
    fixture(f"UPDATE {T} SET reservation_state = 'blocked', last_error_code = 'PROVIDER_REJECTED' WHERE reservation_state IN ('sending','unknown') AND store_id = '{SHOP}';")
    keep = su(f"SELECT md5(string_agg(c::text, ',' ORDER BY id)) FROM {T} c;") + su("SELECT md5(string_agg(o::text, ',' ORDER BY id)) FROM public.orders o;")
    pr = h.runtext(PG, rb)
    live = dict(l.split(':') for l in md5s().split(','))
    record(pr.returncode == 0 and live == expected and su("SELECT to_regprocedure('public._sync_order_from_asaas_charge()') IS NULL AND to_regprocedure('public.resolve_asaas_financial_webhook_scope(uuid,text)') IS NULL;") == 't'
           and keep == su(f"SELECT md5(string_agg(c::text, ',' ORDER BY id)) FROM {T} c;") + su("SELECT md5(string_agg(o::text, ',' ORDER BY id)) FROM public.orders o;"),
           'R03 the reversal then restores the seven homologated bodies and removes triggers and new functions, keeping every charge, order and synchronization record', err(pr) or live)

    total = len(h.RESULTS); ok = sum(1 for x, _ in h.RESULTS if x)
    print(f'\n{ok}/{total} checks passed'); sys.exit(0 if ok == total else 1)


if __name__ == '__main__':
    main()
