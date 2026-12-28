"""Browser validation, Phase 6.4.4: cancellation, refund request and follow-up in the Boleto Asaas block of the order detail (proposed change, temporary copy on port 8093).
Mounts the real Orders page, order detail, edit modal and the proposed component with local fakes of the backend client.
Every non-GET or external request is aborted: no hosted backend, no Asaas, no account, order or charge. Desktop and mobile.
"""
import asyncio, json, re, sys
from pathlib import Path
from playwright.async_api import async_playwright, expect

ORIGIN = "http://localhost:8093"
OUT = Path("/tmp/browser/asaas-order-lifecycle/screenshots"); OUT.mkdir(parents=True, exist_ok=True)
expect.set_options(timeout=15_000)
A = "11111111-1111-4111-8111-111111111111"
K = "a0000000-0000-4000-8000-000000000001"
RESULTS = []
def ok(name): RESULTS.append(name); print("ok   " + name, flush=True)

MAIN = (
    "import '/src/index.css';import React from '@@REACT@@';"
    "import ReactDOMClient from '@@REACTDOM@@';const createRoot=ReactDOMClient.createRoot;"
    "import {BrowserRouter,Routes,Route} from '@@ROUTER@@';"
    "import {QueryClient,QueryClientProvider} from '@@RQ@@';"
    "import Orders from '/src/pages/dashboard/Orders.tsx';"
    "import {Toaster} from '/src/components/ui/toaster.tsx';"
    "const qc=new QueryClient({defaultOptions:{queries:{retry:false}}});"
    "const h=React.createElement;createRoot(document.getElementById('root')).render("
    "h(QueryClientProvider,{client:qc},h(BrowserRouter,null,h(Routes,null,"
    "h(Route,{path:'/lojista/orders',element:h(Orders)})),h(Toaster))));"
)
AUTH = f"""
const user={{id:'{A}',email:'merchant@example.invalid'}};
export const AuthProvider=({{children}})=>children;
export const useAuthContext=()=>({{user,session:{{user,access_token:'synthetic-not-real'}},loading:false,profileStatus:'complete',
 isMerchant:true,isTemplateProfile:false,storeSlug:'fixture-a',refreshProfile:async()=>{{}}}});
"""
LAYOUT = "export default function DashboardLayout({children}){return children}"
LINE = "23793381286000000012345678901234567890123456789"   # 47 synthetic digits
LIMITS = {"min": "2027-01-06", "max": "2027-03-06"}
def charge(stage, **extra):
    return dict({"stage": stage, "value": "140.00", "dueDate": "2027-01-10", "identificationField": LINE, "bankSlipUrl": "https://sandbox.asaas.example.invalid/b/pdf/synthetic",
                 "invoiceUrl": None, "confirmedAt": None, "settledAt": None, "orderSync": None}, **extra)
def view(number, total="140.00", **extra):
    return dict({"available": True, "eligibility": "eligible", "canIssue": True, "order": {"number": number, "total": total, "customerName": "Cliente Fictício"},
                 "buyer": {"documentRequired": False}, "dueDate": LIMITS, "charge": None}, **extra)
URL = "https://sandbox.asaas.com/refund/request/synthetic"
PAID = {"confirmedAt": "2027-01-08T12:00:00Z", "settledAt": "2027-01-09T12:00:00Z"}
def op(kind, state, url=None): return {"kind": kind, "state": state, "at": "2027-01-10T12:00:00Z", "payerUrl": url}
def has(stage, **extra): return view("#", canIssue=False, eligibility="charge_exists", charge=charge(stage, **dict({"released": False, "canCancel": False, "canRefund": False, "operation": None}, **extra)))
ORDERS = [  # id, number, panel reading
    ("o-active", "#000401", has("pending", canCancel=True)),
    ("o-overdue", "#000402", has("overdue", canCancel=True)),
    ("o-paidtry", "#000403", has("pending", canCancel=True)),
    ("o-settled", "#000404", has("settled", canRefund=True, **PAID)),
    ("o-refund", "#000405", has("settled", operation=op("refund", "requested", URL), **PAID)),
    ("o-cancelled", "#000406", has("cancelled", cancelledAt="2027-01-09T12:00:00Z", operation=op("cancel", "done"))),
    ("o-released", "#000407", has("not_issued", released=True, identificationField=None, bankSlipUrl=None)),
]
for _o, _n, _v in ORDERS: _v["order"]["number"] = _n
def order(id, num, n):
    created = f"2026-12-{20 - n:02d}T19:00:00Z"
    return {"id": id, "order_number": num, "customer_id": K, "customer_name": "Cliente Fictício", "customer_email": "k@example.invalid", "customer_phone": None,
            "customer_address": "Rua Fictícia, 1, Centro, Manaus - AM, CEP: 69000-000", "total_amount": 140, "subtotal": 140, "delivery_fee": 0,
            "delivery_method": None, "status": "pending", "payment_method": "boleto", "notes": None, "created_at": created, "updated_at": created,
            "order_source": "manual", "store_owner_id": A, "order_format_version": 2}
DB = {
    "orders": [order(o, num, n) for n, (o, num, _) in enumerate(ORDERS)],
    "order_items": [{"id": "i-" + o, "order_id": o, "item_position": 1, "product_id": "p-mel", "product_name": "Mel", "product_price": 70, "quantity": 2, "subtotal": 140,
                     "variant_sku": None, "variations": None, "variant_id": None, "created_at": "2026-12-01T10:00:00Z"} for o, _, _ in ORDERS],
    "customer_profiles": [{"id": K, "full_name": "Cliente Fictício", "email": "k@example.invalid", "phone": None, "cpf": None}],
    "store_customers": [{"id": "sc", "store_owner_id": A, "customer_id": K, "customer_code": "0001"}],
    "customer_addresses": [], "shipping_rules": [], "payment_settings": [],
    "products": [{"id": "p-mel", "user_id": A, "name": "Mel", "price": 70, "promotional_price": None, "stock": 10, "image_url": None, "inventory_mode": "simple"}],
    "profiles": [{"id": A, "store_name": "Loja Fixture", "store_slug": "fixture-a"}],
}
LOCKED = "Este pedido tem um boleto Asaas em andamento. A forma de pagamento não pode ser alterada."
FAKE = """
window.__log=[];const db=@@DB@@;const views=@@VIEWS@@;window.__views=views;window.__answers={};
function rows(t,f){return (db[t]||[]).filter(r=>f.every(([k,v,op])=>op==='in'?v.includes(r[k]):r[k]===v));}
const builder=t=>{const f=[];let one=false,write=null;
  const q=new Proxy({},{get(_,p){
   if(p==='then')return (res,rej)=>{window.__log.push({kind:write?'write':'read',name:t,write});
     if(write)return Promise.resolve({data:null,error:{message:'blocked in test'}}).then(res,rej);
     const r=rows(t,f).map(x=>({...x}));return Promise.resolve({data:one?(r[0]??null):r,error:null,count:r.length}).then(res,rej);};
   if(p==='eq')return (k,v)=>{f.push([k,v]);return q};
   if(p==='in')return (k,v)=>{f.push([k,v,'in']);return q};
   if(p==='single'||p==='maybeSingle')return ()=>{one=true;return q};
   if(['update','insert','delete','upsert'].includes(p))return v=>{write={op:p,v};return q};
   return ()=>q;}});
  return q;};
export const supabase={from:builder,
  rpc:async(name,args)=>{window.__log.push({kind:'rpc',name,args});
    if(name==='get_my_asaas_order_charge')return {data:JSON.parse(JSON.stringify(views[args.p_order_id]??{available:false})),error:null};
    if(name==='update_manual_order'&&views[args.p_order_id]?.charge)return {data:null,error:{message:@@LOCKED@@}};
    return {data:null,error:null};},
  functions:{invoke:async(name,opts)=>{const body=opts?.body??{};window.__log.push({kind:'function',name,body});
    const answer=window.__answers[body.orderId+':'+body.action]??{ok:false,state:'unexpected'};
    if(answer.next)views[body.orderId]={...views[body.orderId],canIssue:false,charge:answer.next};
    return {data:{ok:answer.ok,state:answer.state},error:null};}},
  channel:()=>{const c={on(){return c},subscribe(){return c}};return c},removeChannel:()=>{},
  auth:{getSession:async()=>({data:{session:null},error:null}),getUser:async()=>({data:{user:null},error:null}),onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}})},
  storage:{from:()=>({getPublicUrl:()=>({data:{publicUrl:''}})})},
};
""".replace("@@DB@@", json.dumps(DB)).replace("@@VIEWS@@", json.dumps({o: v for o, _, v in ORDERS})).replace("@@LOCKED@@", json.dumps(LOCKED))

async def stamped_main(context):
    sources = ""
    for path in ["/src/main.tsx", "/src/App.tsx", "/src/pages/dashboard/Orders.tsx"]:
        sources += await (await context.request.get(ORIGIN + path)).text()
    def dep(pattern):
        found = re.search(r'from "([^"]*' + pattern + r'[^"]*)"', sources)
        assert found, pattern
        return found.group(1)
    return (MAIN.replace("@@REACT@@", dep(r"/react(__oj_named)?\.m?js")).replace("@@REACTDOM@@", dep(r"/react-dom_client"))
                .replace("@@ROUTER@@", dep(r"/react-router-dom")).replace("@@RQ@@", dep(r"tanstack_react-query")))

def order_row(page, number): return page.locator("div.p-4").filter(has_text=f"Pedido {number}")
async def calls(page, kind, name=None):
    return [e for e in await page.evaluate("window.__log") if e["kind"] == kind and (name is None or e["name"] == name)]
async def open_detail(page, number):
    await order_row(page, number).get_by_role("button", name="Ver").click()
    dlg = page.get_by_role("dialog").filter(has_text="Itens do Pedido")
    await expect(dlg.get_by_text("Método de Pagamento:")).to_be_visible()
    return dlg
async def close(page, dlg):
    await dlg.get_by_role("button", name="Close").click(); await expect(dlg).to_be_hidden()

async def scenario(browser, label, viewport):
    context = await browser.new_context(viewport=viewport)
    overrides = {"/src/main.tsx": await stamped_main(context), "/src/contexts/AuthContext.tsx": AUTH,
                 "/src/integrations/supabase/client.ts": FAKE, "/src/components/layout/DashboardLayout.tsx": LAYOUT}
    blocked = []
    async def intercept(route):
        r = route.request
        if not r.url.startswith(ORIGIN + "/") or r.method not in ("GET", "HEAD"):
            blocked.append(r.method + " " + r.url.split("?")[0]); await route.abort(); return
        path = r.url[len(ORIGIN):].split("?")[0]
        if path in overrides:
            await route.fulfill(content_type="application/javascript", body=overrides[path]); return
        await route.fulfill(response=await context.request.get(r.url))
    await context.route("**/*", intercept)
    page = await context.new_page()
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    shot = lambda name: page.screenshot(path=str(OUT / f"{label}_{name}.png"))
    toast = lambda text: page.locator("ol").get_by_text(text, exact=True).filter(visible=True)
    async def answer(key, state, ok_, nxt): await page.evaluate("a => { window.__answers[a.key] = {ok:a.ok,state:a.state,next:a.next}; }", {"key": key, "state": state, "ok": ok_, "next": nxt})
    async def sent(order_id): return [e["body"] for e in await calls(page, "function") if e["body"]["orderId"] == order_id]
    async def settled_page(): await page.wait_for_function("() => document.getAnimations().every(a => a.playState !== 'running')")
    try:
        await page.goto(f"{ORIGIN}/lojista/orders", wait_until="domcontentloaded")
        await expect(page.get_by_text("Pedido #000401")).to_be_visible(timeout=30_000)

        # Cancellation of an unpaid boleto: confirmation first, one request with nothing but the order, result from the server.
        dlg = await open_detail(page, "#000401")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_role("button", name="Solicitar estorno")).to_have_count(0)
        await box.get_by_role("button", name="Cancelar boleto").click()
        confirm = page.get_by_role("dialog").filter(has_text="O pedido não é cancelado e continua vinculado a este boleto.")
        summary = confirm.get_by_test_id("asaas-boleto-lifecycle-summary")
        await expect(summary).to_contain_text("#000401"); await expect(summary).to_contain_text("R$ 140,00"); await expect(summary).to_contain_text("10/01/2027")
        await settled_page(); await shot("1_cancel_confirmation")
        await confirm.get_by_role("button", name="Voltar").click()
        await expect(confirm).to_be_hidden()
        assert not await calls(page, "function"), "nothing is sent before the confirmation"
        await expect(box.get_by_text("Aguardando pagamento")).to_be_visible()
        await box.get_by_role("button", name="Cancelar boleto").click()
        await answer("o-active:cancel", "cancelled", True, charge("cancelled", cancelledAt="2027-01-10T12:00:00Z", released=False, canCancel=False, canRefund=False, operation=op("cancel", "done")))
        await confirm.get_by_role("button", name="Confirmar cancelamento").click()
        await expect(confirm).to_be_hidden()
        await expect(toast("Boleto cancelado. O pedido não foi cancelado.")).to_be_visible()
        await expect(box.get_by_text("Cancelado", exact=True)).to_be_visible()
        await expect(box.get_by_test_id("asaas-boleto-closed")).to_have_text("Boleto cancelado em 10/01/2027. Para receber este pedido por outro meio de pagamento, solicite a liberação à ShopDrive.")
        for name in ("Cancelar boleto", "Solicitar estorno", "Atualizar situação", "Emitir boleto Asaas"): await expect(box.get_by_role("button", name=name)).to_have_count(0)
        await expect(box.get_by_test_id("asaas-boleto-line")).to_have_count(0); await expect(box.get_by_role("link", name="Abrir boleto")).to_have_count(0)
        assert await sent("o-active") == [{"scope": "merchant", "orderId": "o-active", "action": "cancel"}], await sent("o-active")
        assert await box.evaluate("e => e.scrollWidth <= e.clientWidth + 1"), "the section fits its width"
        await box.screenshot(path=str(OUT / f"{label}_2_cancelled.png"))
        ok(f"{label}: cancellation: confirmation with order, amount and due date; going back sends nothing; one request with only the order; then cancelled, not payable, order not cancelled, release explained")
        await close(page, dlg)

        # Overdue boleto and an inconclusive cancellation: never shown as cancelled; only a follow-up is offered.
        dlg = await open_detail(page, "#000402")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_text("Vencido", exact=True)).to_be_visible()
        await expect(box.get_by_text("O boleto venceu, mas não foi cancelado: ele continua vinculado a este pedido até ser pago ou cancelado.")).to_be_visible()
        await box.get_by_role("button", name="Cancelar boleto").click()
        await answer("o-overdue:cancel", "cancel_verification_required", False, charge("overdue", released=False, canCancel=False, canRefund=False, operation=op("cancel", "unknown")))
        await page.get_by_role("button", name="Confirmar cancelamento").click()
        await expect(toast("O cancelamento está em verificação. O boleto continua válido até a confirmação do Asaas; use \"Atualizar situação\".")).to_be_visible()
        await expect(box.get_by_test_id("asaas-boleto-operation")).to_have_text("O cancelamento está em verificação. Enquanto o Asaas não confirmar, o boleto continua válido e pode ser pago.")
        await expect(box.get_by_text("Vencido", exact=True)).to_be_visible(); await expect(box.get_by_text("Cancelado", exact=True)).to_have_count(0)
        await expect(box.get_by_role("button", name="Cancelar boleto")).to_have_count(0)
        await expect(box.get_by_test_id("asaas-boleto-line")).to_be_visible()
        await box.screenshot(path=str(OUT / f"{label}_3_cancel_in_verification.png"))
        await answer("o-overdue:check", "cancel_not_applied", False, charge("overdue", released=False, canCancel=True, canRefund=False, operation=op("cancel", "not_applied")))
        await box.get_by_role("button", name="Atualizar situação").click()
        await expect(toast("O cancelamento não foi concluído. O boleto continua válido.")).to_be_visible()
        await expect(box.get_by_role("button", name="Cancelar boleto")).to_be_visible()
        assert [b["action"] for b in await sent("o-overdue")] == ["cancel", "check"], await sent("o-overdue")
        ok(f"{label}: overdue boleto is shown as still linked; an inconclusive cancellation keeps the boleto valid on screen and offers only the follow-up, which never sends a second cancellation")
        await close(page, dlg)

        # The boleto was paid meanwhile: the cancellation is refused and the payment is shown.
        dlg = await open_detail(page, "#000403")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await box.get_by_role("button", name="Cancelar boleto").click()
        await answer("o-paidtry:cancel", "charge_paid", False, charge("confirmed", confirmedAt="2027-01-10T12:00:00Z", released=False, canCancel=False, canRefund=False, operation=None))
        await page.get_by_role("button", name="Confirmar cancelamento").click()
        await expect(toast("Este boleto já foi pago e não pode ser cancelado.")).to_be_visible()
        await expect(box.get_by_text("Pagamento confirmado", exact=True)).to_be_visible()
        for name in ("Cancelar boleto", "Solicitar estorno"): await expect(box.get_by_role("button", name=name)).to_have_count(0)
        ok(f"{label}: a boleto paid before the cancellation: refusal in plain words, payment shown, no cancel and no refund button while it is only confirmed")
        await close(page, dlg)

        # Refund request of a settled boleto: requested is not refunded.
        dlg = await open_detail(page, "#000404")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_role("button", name="Cancelar boleto")).to_have_count(0)
        await box.get_by_role("button", name="Solicitar estorno").click()
        confirm = page.get_by_role("dialog").filter(has_text="O valor só é devolvido depois que o Asaas concluir o estorno.")
        await expect(confirm.get_by_test_id("asaas-boleto-lifecycle-summary")).to_contain_text("R$ 140,00")
        await settled_page(); await shot("4_refund_confirmation")
        await answer("o-settled:refund", "refund_requested", True, charge("settled", released=False, canCancel=False, canRefund=False, operation=op("refund", "requested", URL), **PAID))
        await confirm.get_by_role("button", name="Confirmar pedido de estorno").click()
        await expect(confirm).to_be_hidden()
        await expect(toast("Estorno solicitado. Envie o link ao comprador; o valor ainda não foi devolvido.")).to_be_visible()
        await expect(box.get_by_text("Pagamento confirmado", exact=True)).to_be_visible(); await expect(box.get_by_text("Estornado", exact=True)).to_have_count(0)
        await expect(box.get_by_test_id("asaas-boleto-operation")).to_contain_text("O valor ainda não foi devolvido.")
        await expect(box.get_by_test_id("asaas-boleto-refund-link")).to_have_text(URL)
        await expect(box.get_by_role("button", name="Solicitar estorno")).to_have_count(0)
        assert await sent("o-settled") == [{"scope": "merchant", "orderId": "o-settled", "action": "refund"}], await sent("o-settled")
        assert await box.evaluate("e => e.scrollWidth <= e.clientWidth + 1"), "the section fits its width"
        await box.screenshot(path=str(OUT / f"{label}_5_refund_requested.png"))
        ok(f"{label}: refund request: confirmation explains that money returns only after the Asaas concludes; one request without amount; then the payment stays confirmed, the payer link is shown and no second request is offered")
        await close(page, dlg)

        # Follow-up of a refund: processing, then concluded.
        dlg = await open_detail(page, "#000405")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await answer("o-refund:check", "refund_processing", True, charge("settled", released=False, canCancel=False, canRefund=False, operation=op("refund", "processing", URL), **PAID))
        await box.get_by_role("button", name="Atualizar situação").click()
        await expect(box.get_by_test_id("asaas-boleto-operation")).to_have_text("Estorno em processamento pelo Asaas. O valor ainda não foi devolvido.")
        await expect(box.get_by_text("Pagamento confirmado", exact=True)).to_be_visible()
        await answer("o-refund:check", "refunded", True, charge("refunded", refundedAt="2027-01-20T12:00:00Z", released=False, canCancel=False, canRefund=False, operation=op("refund", "done"), **PAID))
        await box.get_by_role("button", name="Atualizar situação").click()
        await expect(toast("Estorno concluído: o valor foi devolvido ao comprador.")).to_be_visible()
        await expect(box.get_by_text("Estornado", exact=True)).to_be_visible()
        await expect(box.get_by_test_id("asaas-boleto-closed")).to_contain_text("Valor devolvido ao comprador em 20/01/2027. O pedido e o estoque não foram alterados.")
        await expect(box.get_by_test_id("asaas-boleto-refund-link")).to_have_count(0); await expect(box.get_by_role("button", name="Atualizar situação")).to_have_count(0)
        assert [b["action"] for b in await sent("o-refund")] == ["check", "check"], await sent("o-refund")
        ok(f"{label}: refund follow-up: processing is not refunded; concluded only after the official answer, with the notice that order and stock were not changed")
        await close(page, dlg)

        dlg = await open_detail(page, "#000406")
        await expect(dlg.get_by_test_id("asaas-boleto-closed")).to_contain_text("solicite a liberação à ShopDrive")
        await close(page, dlg)
        dlg = await open_detail(page, "#000407")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_text("Não emitido", exact=True)).to_be_visible()
        await expect(box.get_by_test_id("asaas-boleto-closed")).to_have_text("Este pedido foi liberado pela ShopDrive e pode receber por outro meio de pagamento.")
        await expect(box.get_by_role("button")).to_have_count(0)
        ok(f"{label}: closed boletos: without the release the merchant is told to ask for it; after the release the order is shown as free for another payment method, with no Asaas action left")
        await close(page, dlg)

        log = await page.evaluate("window.__log")
        assert not [e for e in log if e["kind"] == "write"], "no direct table writes"
        assert all(e["name"] == "asaas-manage-charge" and set(e["body"]) == {"scope", "orderId", "action"} and e["body"]["scope"] == "merchant" for e in log if e["kind"] == "function")
        assert not errors, errors
        assert set(blocked) <= {"GET https://fonts.googleapis.com/css2", "GET https://sdk.mercadopago.com/js/v2"}, blocked
        ok(f"{label}: no page error, no direct table write, every request carries only the order and the action, nothing reached a backend or Asaas")
    except Exception:
        print("FAILED at", page.url, "| page errors:", errors[:3], "| blocked:", blocked[:5])
        print(await page.locator("body").aria_snapshot())
        await page.screenshot(path=str(OUT / f"{label}_failure.png"))
        raise
    await context.close()

async def main():
    async with async_playwright() as p:
        browser = await p.chromium.launch(headless=True)
        await scenario(browser, "desktop", {"width": 1280, "height": 1800})
        await scenario(browser, "mobile", {"width": 390, "height": 844})
        await browser.close()
    print(f"\n{len(RESULTS)}/{len(RESULTS)} checks passed")

asyncio.run(main())
