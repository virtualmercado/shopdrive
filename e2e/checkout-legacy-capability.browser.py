"""Phase 6.4.1: the proposed checkout change (boleto and InfinitePay capability for visitors), in an isolated copy of the app.
Local fixtures only: every request outside the isolated dev server is aborted; no backend, provider, account, order or payment."""
import asyncio, json, re, sys
from pathlib import Path
from playwright.async_api import async_playwright, expect
ROOT = Path(__file__).resolve().parent.parent; ORIGIN = 'http://localhost:8091'; OUT = Path("/tmp/browser/checkout641/screenshots"); OUT.mkdir(parents=True, exist_ok=True)
expect.set_options(timeout=20_000)
fixture = re.search(r'const clientFixture = `([\s\S]*?)`;', (ROOT / 'e2e/public-store-runtime.fixture.ts').read_text()).group(1)
ids = {'STORE_A': '11111111-1111-4111-8111-111111111111', 'STORE_B': '22222222-2222-4222-8222-222222222222', 'PRODUCT_A': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'PRODUCT_B': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'ORDER_A': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'}
for k, v in ids.items(): fixture = fixture.replace('${' + k + '}', v)
TOKEN = 'a' * 64; EMAIL = 'visitante@example.com'; EMAIL_LABEL = 'E-mail para pagamento *'
def sub(old, new):
    global fixture
    assert fixture.count(old) == 1, old[:60]; fixture = fixture.replace(old, new)
sub("[{user_id:A,pix_enabled:false,credit_card_enabled:false,boleto_enabled:false}]", "[Object.assign({user_id:A},window.__pay||{})]")
sub("if(name==='create_checkout_order'){window.__createdOrder=args;return {data:order,error:null};}",
    "if(name==='begin_checkout_attempt'){sessionStorage.setItem('fixture-begin',String(Number(sessionStorage.getItem('fixture-begin')||0)+1));return {data:{attemptId:'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',guestPaymentToken:'a'.repeat(64),expiresAt:new Date(Date.now()+86400000).toISOString()},error:null};}"
    "if(name==='create_checkout_order_once'){sessionStorage.setItem('fixture-once',String(Number(sessionStorage.getItem('fixture-once')||0)+1));sessionStorage.setItem('fixture-order-email',args.p_order.p_customer_email);window.__createdOrder=args.p_order;order.payment_method=args.p_order.p_payment_method;return {data:order,error:null};}"
    "if(name==='create_checkout_order'){sessionStorage.setItem('fixture-plain',String(Number(sessionStorage.getItem('fixture-plain')||0)+1));window.__createdOrder=args;order.payment_method=args.p_payment_method;return {data:order,error:null};}")
sub("functions:{invoke:async()=>{throw new Error('Fixture forbids external functions');}}", '''functions:{invoke:async(name,opts)=>{
const L=JSON.parse(sessionStorage.getItem('fixture-log')||'{"fn":[]}');const n=L.fn.filter(f=>f.name===name).length;L.fn.push({name,body:opts.body});sessionStorage.setItem('fixture-log',JSON.stringify(L));const m=window.__mode;
if(name==='generate-boleto'){
 if(m==='boleto-fails-once'&&n===0)return {data:null,error:new Error('Edge Function returned a non-2xx status code')};
 if(m==='refresh-notice')return {data:{success:false,code:'checkout_refresh_required',error:'Atualize esta página para concluir o pagamento. Seu carrinho será mantido e nenhuma cobrança foi gerada.'},error:null};
 return {data:{success:true,boletoUrl:'/placeholder.svg'},error:null};}
if(name==='create-infinitepay-checkout'){
 if(m==='infinitepay-fails-once'&&n===0)return {data:null,error:new Error('Edge Function returned a non-2xx status code')};
 return {data:{checkout_url:location.origin+'/loja-a/pedido-confirmado/'+O+'?fixture-infinitepay=1'},error:null};}
if(name==='generate-pix')return {data:{success:true,status:'pending',qrCode:'fixture-pix-qr',qrCodeBase64:'',expiresAt:new Date(Date.now()+1800000).toISOString(),pixPaymentId:'dddddddd-dddd-4ddd-8ddd-dddddddddddd'},error:null};
if(name==='check-pix-status')return {data:{status:'pending'},error:null};
throw new Error('Fixture forbids external functions');
}}''')
sub("[{id:user.id,full_name:'Cliente Fictício',email:'fixture@example.invalid'}]", "[{id:user.id,full_name:'Cliente Fictício',email:'fixture@example.invalid',phone:'00000000000',cpf:'00000000191'}]")
BOLETO = {'boleto_enabled': True, 'mercadopago_enabled': True}
IP = {'pix_enabled': True, 'pix_provider': 'infinitepay', 'infinitepay_handle': 'fixture', 'infinitepay_enabled': True}
MP = {'pix_enabled': True, 'pix_provider': 'mercado_pago', 'mercadopago_enabled': True, 'mercadopago_accepts_pix': True, 'boleto_enabled': True}
DESK, MOB = {'width': 1280, 'height': 1800}, {'width': 390, 'height': 844}
# name, viewport, signed in, settings, method radio id, mode
SCEN = [
 ('visitor-boleto-desktop', DESK, False, BOLETO, 'boleto', ''), ('visitor-boleto-mobile', MOB, False, BOLETO, 'boleto', ''),
 ('visitor-infinitepay-desktop', DESK, False, IP, 'pix', ''), ('visitor-infinitepay-mobile', MOB, False, IP, 'pix', ''),
 ('customer-boleto-desktop', DESK, True, BOLETO, 'boleto', ''), ('customer-boleto-mobile', MOB, True, BOLETO, 'boleto', ''),
 ('customer-infinitepay-desktop', DESK, True, IP, 'pix', ''), ('customer-infinitepay-mobile', MOB, True, IP, 'pix', ''),
 ('visitor-boleto-retry-after-failure', DESK, False, BOLETO, 'boleto', 'boleto-fails-once'),
 ('visitor-infinitepay-retry-after-failure', MOB, False, IP, 'pix', 'infinitepay-fails-once'),
 ('visitor-boleto-failure-then-pix', DESK, False, MP, 'boleto', 'boleto-fails-once'),
 ('reload-notice-keeps-cart', MOB, False, BOLETO, 'boleto', 'refresh-notice'),
 ('visitor-boleto-email-required-desktop', DESK, False, BOLETO, 'boleto', 'email-check'), ('visitor-boleto-email-required-mobile', MOB, False, BOLETO, 'boleto', 'email-check'),
 ('visitor-pix-preserved', DESK, False, MP, 'pix', ''), ('visitor-whatsapp-preserved', MOB, False, MP, 'whatsapp', ''), ('customer-pix-preserved', MOB, True, MP, 'pix', ''),
]
only = sys.argv[1:]
async def run(browser, name, vp, signed, pay, method, mode):
    context = await browser.new_context(viewport=vp, is_mobile=vp is MOB, has_touch=vp is MOB); page = await context.new_page(); logs = []; errors = []; blocked = []
    page.on('console', lambda m: logs.append(m.text)); page.on('pageerror', lambda e: errors.append(str(e)))
    head = ("<head><script>localStorage.setItem('vm_cookie_consent','true');window.__pay=%s;window.__mode=%s;%s</script>"
            % (json.dumps(pay), json.dumps(mode), "sessionStorage.setItem('fixture-signed-in','true');" if signed else ''))
    async def handler(route):
        req = route.request; url = req.url
        if not url.startswith(ORIGIN + '/') or req.method not in ('GET', 'HEAD'):
            blocked.append(req.method + ' ' + url.split('?')[0]); await route.abort(); return
        path = url[len(ORIGIN):]
        if path.startswith('/src/integrations/supabase/client.ts'): await route.fulfill(content_type='application/javascript', body=fixture); return
        if path.startswith('/src/hooks/useStoreEvents.tsx'): await route.fulfill(content_type='application/javascript', body='export const trackStoreEvent=()=>{};export const useStoreEvents=()=>({});'); return
        if path.startswith('/src/lib/auditLog.ts'): await route.fulfill(content_type='application/javascript', body='export const logAuditEvent=()=>{};'); return
        resp = await page.request.get(url)
        if req.is_navigation_request(): await route.fulfill(response=resp, body=(await resp.text()).replace('<head>', head)); return
        await route.fulfill(response=resp)
    await context.route('**/*', handler)
    state = lambda: page.evaluate("()=>({fn:JSON.parse(sessionStorage.getItem('fixture-log')||'{\"fn\":[]}').fn,begin:Number(sessionStorage.getItem('fixture-begin')||0),once:Number(sessionStorage.getItem('fixture-once')||0),orderEmail:sessionStorage.getItem('fixture-order-email'),plain:Number(sessionStorage.getItem('fixture-plain')||0),attempt:Object.keys(sessionStorage).filter(k=>k.startsWith('shopdrive_checkout_attempt')).length,local:JSON.stringify({...localStorage}),cart:Object.entries(localStorage).filter(([k,v])=>v.includes('Produto A')).length})")
    finish = page.get_by_role('button', name='Finalizar compra', exact=True).filter(visible=True).first
    async def fill(m):
        if not signed:
            await page.get_by_label('Nome completo *', exact=True).fill('Cliente Fictício')
            await page.get_by_label('Telefone/WhatsApp *', exact=True).fill('00000000000')
        await page.locator('#' + m).click(); await expect(page.get_by_role('button', name='Alterar', exact=True)).to_be_visible()
        email = page.get_by_label(EMAIL_LABEL, exact=True)
        if signed or m != 'boleto': await expect(email).to_have_count(0); return
        # Visitor + boleto: the existing payment e-mail field is shown and required before anything is created or sent.
        await expect(email).to_be_visible()
        if mode == 'email-check':
            for bad in ('', 'visitante@', 'visitante example.com'):
                await email.fill(bad); await expect(finish).to_be_disabled()
            await page.screenshot(path=str(OUT / (name + '_0_email_refused.png')))
            st = await state(); assert st['once'] == 0 and st['plain'] == 0 and st['begin'] == 0 and st['fn'] == [], st
        await email.fill(EMAIL); await expect(finish).to_be_enabled()
    try:
        await page.goto(ORIGIN + '/loja-a/produto/' + ids['PRODUCT_A'], wait_until='domcontentloaded')
        await page.get_by_role('button', name='Adicionar ao Carrinho', exact=True).click()
        await page.get_by_role('button', name='Finalizar Compra', exact=True).click()
        await expect(finish).to_be_visible(); await fill(method)
        await page.screenshot(path=str(OUT / (name + '_1_form.png')))
        await finish.click()
        token_field = 'guestPaymentToken' if method == 'boleto' else 'guest_payment_token'; fn_name = 'generate-boleto' if method == 'boleto' else 'create-infinitepay-checkout'
        if name.endswith('-preserved'):
            if method == 'pix':
                await expect(page.get_by_text('Pagamento via PIX', exact=True)).to_be_visible(); st = await state()
                gp = [f for f in st['fn'] if f['name'] == 'generate-pix']
                assert len(gp) == 1 and gp[0]['body'].get('guestPaymentToken') == TOKEN and st['once'] == 1 and st['plain'] == 0 and st['begin'] == 1, st
            else:
                await page.wait_for_url('**/pedido-confirmado/' + ids['ORDER_A'] + '*'); st = await state()
                assert st['plain'] == 1 and st['once'] == 0 and st['begin'] == 0 and st['fn'] == [], st
        elif mode == 'refresh-notice':
            await expect(page.get_by_text('Atualize esta página para concluir o pagamento. Seu carrinho será mantido e nenhuma cobrança foi gerada.').first).to_be_visible()
            st = await state(); assert '/checkout' in page.url and st['cart'] >= 1 and st['attempt'] == 0, (page.url, st)
            await page.screenshot(path=str(OUT / (name + '_2_notice.png')))
            await page.reload(wait_until='domcontentloaded'); await expect(finish).to_be_visible()
            await expect(page.get_by_role('img', name='Produto A', exact=True).first).to_be_attached(); await expect(page.locator('body')).to_contain_text('R$ 10.00'); await page.screenshot(path=str(OUT / (name + '_3_after_reload.png'))); st = await state(); assert st['cart'] >= 1, st
        elif mode.endswith('fails-once'):
            await expect(page.get_by_text(re.compile('Erro ao gerar boleto|Não foi possível iniciar o pagamento pela InfinitePay')).first).to_be_visible()
            st = await state(); first = [f for f in st['fn'] if f['name'] == fn_name]
            assert (method != 'boleto' or first[0]['body']['customerEmail'] == EMAIL) and len(first) == 1 and first[0]['body'].get(token_field) == TOKEN and st['attempt'] == 0 and st['cart'] >= 1 and '/checkout' in page.url, st
            await page.screenshot(path=str(OUT / (name + '_2_failure.png')))
            await expect(finish).to_be_enabled()
            if name.endswith('then-pix'):
                await page.get_by_role('button', name='Alterar', exact=True).click(); await page.locator('#pix').click(); await expect(page.get_by_role('button', name='Alterar', exact=True)).to_be_visible(); await finish.click()
                await expect(page.get_by_text('Pagamento via PIX', exact=True)).to_be_visible(); st = await state()
                gp = [f for f in st['fn'] if f['name'] == 'generate-pix']
                assert len(gp) == 1 and gp[0]['body'].get('guestPaymentToken') == TOKEN and st['once'] == 2 and st['begin'] == 2, st
            else:
                await finish.click(); await page.wait_for_url('**/pedido-confirmado/' + ids['ORDER_A'] + '*'); st = await state()
                if st:
                    calls = [f for f in st['fn'] if f['name'] == fn_name]
                    assert len(calls) == 2 and all(c['body'].get(token_field) == TOKEN for c in calls) and st['once'] == 2 and st['begin'] == 2 and st['attempt'] == 0, st
        else:
            await page.wait_for_url('**/pedido-confirmado/' + ids['ORDER_A'] + ('?fixture-infinitepay=1' if method == 'pix' else ''))
            await expect(page.get_by_text('TESTE-001').first).to_be_visible()
            await page.screenshot(path=str(OUT / (name + '_2_done.png')))
        st = await state()
        if not name.endswith('-preserved') and mode in ('', 'email-check'):
            if True:
                calls = [f for f in st['fn'] if f['name'] == fn_name]; assert len(calls) == 1, st
                b = calls[0]['body']
                if signed: assert token_field not in b or b[token_field] is None, b; assert st['plain'] == 1 and st['once'] == 0 and st['begin'] == 0, st
                else: assert b.get(token_field) == TOKEN and st['once'] == 1 and st['plain'] == 0 and st['begin'] == 1, st
                if method == 'boleto': assert b['customerEmail'] == ('fixture@example.invalid' if signed else EMAIL), b
                if method == 'boleto' and not signed: assert st['orderEmail'] == EMAIL, st
                assert (b['orderId'] == ids['ORDER_A'] and b['storeOwnerId'] == ids['STORE_A']) if method == 'boleto' else (b['order_id'] == ids['ORDER_A'] and b['store_owner_id'] == ids['STORE_A']), b
            assert st['attempt'] == 0, st
        assert TOKEN not in st['local'] and TOKEN not in '\n'.join(logs) and TOKEN not in page.url, 'capability leaked'
        assert not errors, errors
        assert all(not b.startswith(('POST', 'PUT', 'PATCH', 'DELETE')) for b in blocked), blocked
        print('ok  ', name, json.dumps({'viewport': f"{vp['width']}x{vp['height']}", 'orders': st['once'] + st['plain'], 'functions': [f['name'] for f in st['fn']], 'blocked_external_requests': len(blocked)}))
    except Exception:
        print('FAILED', name, 'at', page.url); print((await page.locator('body').aria_snapshot())[:3000]); print(await state()); print(logs[-8:])
        await page.screenshot(path=str(OUT / (name + '_failure.png'))); raise
    finally:
        await context.close()
async def main():
    async with async_playwright() as p:
        browser = await p.chromium.launch(headless=True); n = 0
        for s in SCEN:
            if only and s[0] not in only: continue
            await run(browser, *s); n += 1
        await browser.close(); print(f'{n}/{n} scenarios passed')
asyncio.run(main())
