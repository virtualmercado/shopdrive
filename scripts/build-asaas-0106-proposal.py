import hashlib, re, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parent.parent
m103 = (ROOT / 'drizzle/migrations/0103_asaas_phase641_gateway_exclusivity.sql').read_text()
m104 = (ROOT / 'drizzle/migrations/0104_asaas_phase642_643_order_sync_merchant_scope.sql').read_text()
md5 = lambda s: hashlib.md5(s.encode()).hexdigest()

def fn(text, name, kw='CREATE'):
    """(header, body, tail) of a function whose body is delimited by $$."""
    a = text.index(f'{kw} FUNCTION public.{name}(')
    b = text.index('$$', a); c = text.index('$$', b + 2)
    end = text.index(';', c)
    return text[a:b], text[b + 2:c], text[c + 2:end + 1]

HOSTED = {'claim_checkout_payment': 'afa0709d56b3ca5c7fe34532ef889e35', 'claim_order_legacy_gateway_issue': 'e3384d25028f507c81d4f9d26aa42a20',
          '_asaas_order_binding_charge': 'a08c5ecb27cccba78527bf12bbee0114', '_sync_order_from_asaas_charge': '7bba88a922c0bfb963903c372db0ca46',
          'get_my_asaas_order_charge': 'ee0629c9f7212f42bec3b2f5b25e2a39'}
SRC = {'claim_checkout_payment': (m103, 'CREATE OR REPLACE'), 'claim_order_legacy_gateway_issue': (m103, 'CREATE'),
       '_asaas_order_binding_charge': (m104, 'CREATE'), '_sync_order_from_asaas_charge': (m104, 'CREATE'), 'get_my_asaas_order_charge': (m104, 'CREATE')}
OLD = {}
for name, (text, kw) in SRC.items():
    head, body, tail = fn(text, name, kw)
    assert md5(body) == HOSTED[name], (name, md5(body))
    OLD[name] = (head.replace('CREATE FUNCTION', 'CREATE OR REPLACE FUNCTION'), body)

def edit(body, pairs):
    for old, new in pairs:
        assert body.count(old) == 1, old
        body = body.replace(old, new)
    return body

NEW = {}
NEW['claim_checkout_payment'] = edit(OLD['claim_checkout_payment'][1], [(
 " IF a.state='ready' AND EXISTS(SELECT 1 FROM public.store_charges c WHERE c.order_id=p_order_id) THEN\n",
 " -- 0106: uma cobranca encerrada e liberada pelo Master deixa de impedir; qualquer outra continua impedindo.\n"
 " IF a.state='ready' AND public._asaas_order_gateway_locked(p_order_id) THEN\n")])
NEW['claim_order_legacy_gateway_issue'] = edit(OLD['claim_order_legacy_gateway_issue'][1], [(
 "  IF EXISTS (SELECT 1 FROM public.store_charges c WHERE c.order_id = p_order_id) THEN\n",
 "  -- 0106: uma cobranca encerrada e liberada pelo Master deixa de impedir; qualquer outra continua impedindo.\n"
 "  IF public._asaas_order_gateway_locked(p_order_id) THEN\n")])
NEW['_asaas_order_binding_charge'] = edit(OLD['_asaas_order_binding_charge'][1], [(
 "    AND NOT ((c.reservation_state = 'blocked' AND c.last_error_code = 'PROVIDER_REJECTED')\n",
 "    -- 0106: a reserva nunca enviada e liberada pelo Master tambem deixa de prender.\n"
 "    AND NOT ((c.reservation_state = 'blocked' AND c.last_error_code IN ('PROVIDER_REJECTED', 'RELEASED_BEFORE_SEND'))\n")])
NEW['_sync_order_from_asaas_charge'] = edit(OLD['_sync_order_from_asaas_charge'][1], [(
 "  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;\n",
 "  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;\n"
 "  -- 0106: cobranca liberada pelo Master que volta a ficar ativa ou e paga depois. A situacao financeira verdadeira\n"
 "  -- fica na cobranca; o pedido nao e tocado (pode ja ter sido pago por outro meio) e o caso segue para revisao.\n"
 "  IF NEW.status NOT IN ('cancelled', 'refunded') AND public._asaas_charge_released(NEW.id) THEN\n"
 "    NEW.order_sync_status := 'review';\n"
 "    NEW.order_sync_code := CASE WHEN NEW.status IN ('confirmed', 'settled') THEN 'PAID_AFTER_RELEASE' ELSE 'REACTIVATED_AFTER_RELEASE' END;\n"
 "    NEW.order_synced_at := clock_timestamp();\n"
 "    RETURN NEW;\n"
 "  END IF;\n")])
NEW['get_my_asaas_order_charge'] = edit(OLD['get_my_asaas_order_charge'][1], [
 ("  v_has_charge boolean; v_account boolean;", "  op public.asaas_charge_operations%ROWTYPE; v_op boolean := false; v_open boolean := false; v_released boolean := false; -- 0106\n  v_has_charge boolean; v_account boolean;"),
 ("  v_has_charge := FOUND;\n",
  "  v_has_charge := FOUND;\n"
  "  IF v_has_charge THEN\n"
  "    -- 0106: ultima operacao de cancelamento ou estorno e a liberacao administrativa desta cobranca.\n"
  "    SELECT * INTO op FROM public.asaas_charge_operations WHERE store_charge_id = ch.id AND kind IN ('cancel', 'refund') ORDER BY created_at DESC, id DESC LIMIT 1;\n"
  "    v_op := FOUND;\n"
  "    v_open := v_op AND op.state IN ('claimed', 'unknown', 'requested', 'processing');\n"
  "    v_released := public._asaas_charge_released(ch.id);\n"
  "  END IF;\n"),
 ("                    WHEN ch.reservation_state = 'blocked' THEN 'review_required'\n",
  "                    WHEN ch.reservation_state = 'blocked' AND ch.last_error_code = 'RELEASED_BEFORE_SEND' THEN 'not_issued' -- 0106\n"
  "                    WHEN ch.reservation_state = 'blocked' THEN 'review_required'\n"),
 ("      'orderSync', ch.order_sync_status) END);\n",
  "      'orderSync', ch.order_sync_status,\n"
  "      -- 0106: ciclo de vida. Nenhum identificador do provedor; o link do estorno e o que o proprio Asaas devolve para o pagador.\n"
  "      'cancelledAt', ch.cancelled_at, 'refundedAt', ch.refunded_at, 'released', v_released,\n"
  "      'canCancel', ch.reservation_state = 'linked' AND ch.status IN ('pending', 'viewed', 'overdue') AND NOT v_open AND NOT v_released,\n"
  "      'canRefund', ch.reservation_state = 'linked' AND ch.status = 'settled' AND ch.refunded_value IS NULL AND NOT v_open,\n"
  "      'operation', CASE WHEN v_op THEN jsonb_build_object('kind', op.kind, 'state', op.state, 'at', op.created_at,\n"
  "        'payerUrl', CASE WHEN op.state IN ('requested', 'processing') THEN op.payer_action_url END) END) END);\n")])

def create(name, body):
    return OLD[name][0] + '$$' + body + '$$;'

FIVE = ['claim_checkout_payment', 'claim_order_legacy_gateway_issue', '_asaas_order_binding_charge', '_sync_order_from_asaas_charge', 'get_my_asaas_order_charge']
SIG = {'claim_checkout_payment': 'public.claim_checkout_payment(uuid,uuid,text,text,text,boolean)', 'claim_order_legacy_gateway_issue': 'public.claim_order_legacy_gateway_issue(uuid,uuid,text,text)',
       '_asaas_order_binding_charge': 'public._asaas_order_binding_charge(uuid)', '_sync_order_from_asaas_charge': 'public._sync_order_from_asaas_charge()',
       'get_my_asaas_order_charge': 'public.get_my_asaas_order_charge(uuid)'}
tpl = (ROOT / 'docs/asaas-phase644-proposal/sql/migration.tpl.sql').read_text()
out = tpl
for name in FIVE:
    out = out.replace('--@@' + name + '@@', create(name, NEW[name]))
out = out.replace('--@@PRE_MD5@@', ',\n'.join(f"      ('{SIG[n]}', '{HOSTED[n]}')" for n in FIVE))
out = out.replace('--@@POST_MD5@@', ',\n'.join(f"      ('{SIG[n]}', '{md5(NEW[n])}')" for n in FIVE))
assert '--@@' not in out, re.findall(r'--@@\w+@@', out)
(ROOT / 'docs/asaas-phase644-migration-0106-proposal.sql').write_text(out)
rb = (ROOT / 'docs/asaas-phase644-proposal/sql/rollback.tpl.sql').read_text()
for name in FIVE:
    rb = rb.replace('--@@' + name + '@@', create(name, OLD[name][1]))
rb = rb.replace('--@@OLD_MD5@@', ',\n'.join(f"      ('{SIG[n]}', '{HOSTED[n]}')" for n in FIVE))
rb = rb.replace('--@@NEW_MD5@@', ',\n'.join(f"      ('{SIG[n]}', '{md5(NEW[n])}')" for n in FIVE))
assert '--@@' not in rb
(ROOT / 'docs/asaas-phase644-migration-0106-rollback.sql').write_text(rb)
import json
(lambda s: None)(json.dumps({'old': HOSTED, 'new': {n: md5(NEW[n]) for n in FIVE}}))
print('ok', {n: md5(NEW[n]) for n in FIVE})
