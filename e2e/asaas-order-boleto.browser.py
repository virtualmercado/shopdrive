"""Browser validation, Phases 6.4.2/6.4.3: Asaas boleto on the merchant order detail (proposed change, temporary copy on port 8092).
Mounts the real Orders page, order detail, edit modal and the proposed component with local fakes of the backend client.
Every non-GET or external request is aborted: no hosted backend, no Asaas, no account, order or charge. Desktop and mobile.
"""
import asyncio, json, re, sys
from pathlib import Path
from playwright.async_api import async_playwright, expect

ORIGIN = "http://localhost:8092"
OUT = Path("/tmp/browser/asaas-order-boleto/screenshots"); OUT.mkdir(parents=True, exist_ok=True)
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
ORDERS = [  # id, number, panel reading
    ("o-none", "#000300", {"available": False}),
    ("o-issue", "#000301", view("#000301")),
    ("o-doc", "#000302", view("#000302", buyer={"documentRequired": True})),
    ("o-arrange", "#000303", view("#000303", eligibility="awaiting_arrangement", canIssue=False)),
    ("o-verify", "#000304", view("#000304", canIssue=False, charge=charge("verification_required", identificationField=None, bankSlipUrl=None))),
    ("o-paid", "#000305", view("#000305", canIssue=False, charge=charge("confirmed", confirmedAt="2027-01-08T12:00:00Z"))),
    ("o-review", "#000306", view("#000306", canIssue=False, charge=charge("settled", confirmedAt="2027-01-08T12:00:00Z", settledAt="2027-01-09T12:00:00Z", orderSync="divergent"))),
    ("o-active", "#000307", view("#000307", canIssue=False, charge=charge("pending"))),
]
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
    try:
        await page.goto(f"{ORIGIN}/lojista/orders", wait_until="domcontentloaded")
        await expect(page.get_by_text("Pedido #000301")).to_be_visible(timeout=30_000)

        dlg = await open_detail(page, "#000300")
        await expect(dlg.get_by_test_id("asaas-order-boleto")).to_have_count(0)
        await expect(dlg.get_by_text("Boleto Asaas")).to_have_count(0)
        ok(f"{label}: store without the authorization: the order detail shows no Asaas section at all")
        await close(page, dlg)

        dlg = await open_detail(page, "#000303")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_role("button", name="Emitir boleto Asaas")).to_be_disabled()
        await expect(box.get_by_text("Pedidos com pagamento a combinar não recebem boleto.")).to_be_visible()
        ok(f"{label}: order with payment to be arranged: issue button disabled with the reason")
        await close(page, dlg)

        # Issue with the buyer document already on file.
        dlg = await open_detail(page, "#000301")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await box.get_by_role("button", name="Emitir boleto Asaas").click()
        form = page.get_by_role("dialog").filter(has_text="Confira os dados antes de confirmar")
        summary = form.get_by_test_id("asaas-boleto-summary")
        await expect(summary).to_contain_text("#000301"); await expect(summary).to_contain_text("R$ 140,00"); await expect(summary).to_contain_text("Cliente Fictício")
        await expect(form.get_by_label("Vencimento")).to_have_value("2027-01-09")
        await expect(form.get_by_label("CPF ou CNPJ do comprador")).to_have_count(0)
        confirm = form.get_by_role("button", name="Confirmar emissão")
        await form.get_by_label("Vencimento").fill("2027-06-01")
        await expect(form.get_by_text("Escolha uma data entre 06/01/2027 e 06/03/2027.")).to_be_visible()
        await expect(confirm).to_be_disabled()
        await form.get_by_label("Vencimento").fill("2027-01-15")
        await expect(confirm).to_be_enabled()
        await expect(form).to_have_css("opacity", "1")
        await page.wait_for_function("() => document.getAnimations().every(a => a.playState !== 'running')")
        await shot("1_confirmation")
        assert not await calls(page, "function"), "nothing is sent before the confirmation"
        await page.evaluate("next => { window.__answers['o-issue:issue'] = {ok:true,state:'linked',next}; }", charge("pending", dueDate="2027-01-15"))
        await confirm.click()
        await expect(form).to_be_hidden()
        await expect(box.get_by_text("Aguardando pagamento")).to_be_visible()
        await expect(box.get_by_test_id("asaas-boleto-line")).to_have_text("23793.38128 60000.000123 45678.901234 5 67890123456789")
        await expect(box.get_by_role("link", name="Abrir boleto")).to_have_attribute("href", "https://sandbox.asaas.example.invalid/b/pdf/synthetic")
        await expect(box.get_by_role("link", name="Abrir boleto")).to_have_attribute("target", "_blank")
        await expect(box.get_by_role("button", name="Emitir boleto Asaas")).to_have_count(0)
        await expect(box.get_by_text("R$ 140,00")).to_be_visible(); await expect(box.get_by_text("15/01/2027")).to_be_visible()
        sent = await calls(page, "function")
        assert [(e["name"], e["body"]) for e in sent] == [("asaas-manage-charge", {"scope": "merchant", "orderId": "o-issue", "action": "issue", "dueDate": "2027-01-15"})], sent
        assert await box.evaluate("e => e.scrollWidth <= e.clientWidth + 1"), "the section fits its width"
        await box.screenshot(path=str(OUT / f"{label}_2_issued.png"))
        ok(f"{label}: issue: confirmation shows order, buyer, amount and due date; out-of-range date refused; one request without amount; then situation, line, link and no second issue button")
        await close(page, dlg)

        # Issue for an order without registered customer: document asked and validated before sending.
        dlg = await open_detail(page, "#000302")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await box.get_by_role("button", name="Emitir boleto Asaas").click()
        form = page.get_by_role("dialog").filter(has_text="Confira os dados antes de confirmar")
        confirm = form.get_by_role("button", name="Confirmar emissão")
        await expect(confirm).to_be_disabled()
        await form.get_by_label("CPF ou CNPJ do comprador").fill("111.111.111-11")
        await expect(form.get_by_text("Informe um CPF ou CNPJ válido.")).to_be_visible(); await expect(confirm).to_be_disabled()
        await form.get_by_label("CPF ou CNPJ do comprador").fill("111.444.777-35")
        await expect(confirm).to_be_enabled()
        await page.evaluate("() => { window.__answers['o-doc:issue'] = {ok:false,state:'other_payment_in_progress'}; }")
        await confirm.click()
        await expect(page.get_by_text("Este pedido já tem outro meio de pagamento em andamento.", exact=True).filter(visible=True)).to_be_visible()
        last = (await calls(page, "function"))[-1]["body"]
        assert last["buyer"] == {"cpfCnpj": "11144477735", "name": "Cliente Fictício"} and last["action"] == "issue" and "value" not in last, last
        await expect(box.get_by_role("button", name="Emitir boleto Asaas")).to_be_visible()
        ok(f"{label}: buyer document: invalid CPF refused on screen, valid one sent as digits; a refusal by another payment in progress is shown in plain words and no boleto appears")
        await expect(form).to_be_hidden()
        await close(page, dlg)

        # Inconclusive send: only verification, never a new issue.
        dlg = await open_detail(page, "#000304")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_text("Emissão em verificação")).to_be_visible()
        await expect(box.get_by_role("button", name="Emitir boleto Asaas")).to_have_count(0)
        await page.evaluate("() => { window.__answers['o-verify:reconcile'] = {ok:false,state:'verification_unavailable'}; }")
        await box.get_by_role("button", name="Verificar emissão").click()
        await expect(page.get_by_text("Não foi possível falar com o Asaas agora. Nenhum boleto foi gerado em duplicidade; tente verificar em instantes.", exact=True).filter(visible=True)).to_be_visible()
        mine = [e["body"] for e in await calls(page, "function") if e["body"]["orderId"] == "o-verify"]
        assert mine == [{"scope": "merchant", "orderId": "o-verify", "action": "reconcile"}], mine
        ok(f"{label}: inconclusive issue: only \"Verificar emissão\" is offered, it sends a verification (never a new issue) and explains that no duplicate was created")
        await close(page, dlg)

        dlg = await open_detail(page, "#000305")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_text("Pagamento confirmado", exact=True)).to_be_visible()
        await expect(box.get_by_text("08/01/2027")).to_be_visible(); await expect(box.get_by_text("Aguardando liquidação")).to_be_visible()
        await expect(box.get_by_test_id("asaas-boleto-line")).to_have_count(0)
        await expect(box.get_by_text("precisa de revisão")).to_have_count(0)
        await box.screenshot(path=str(OUT / f"{label}_3_paid.png"))
        await close(page, dlg)
        dlg = await open_detail(page, "#000306")
        box = dlg.get_by_test_id("asaas-order-boleto")
        await expect(box.get_by_text("Liquidado em 09/01/2027")).to_be_visible()
        await expect(box.get_by_text("O pagamento foi recebido, mas a situação deste pedido precisa de revisão. A ShopDrive foi avisada.")).to_be_visible()
        ok(f"{label}: paid boleto: confirmation date, settlement shown separately, payable line hidden; a divergence is told to the merchant as a review")
        await close(page, dlg)

        # Order with an active boleto: the refusal of the database (payment method locked) reaches the merchant in plain words.
        await order_row(page, "#000307").get_by_title("Editar pedido").click()
        modal = page.get_by_role("dialog").filter(has_text="Editar Pedido")
        await expect(modal.get_by_text("Mel", exact=False).first).to_be_visible()
        await modal.get_by_role("button", name="Atualizar Pedido").click()
        await expect(page.get_by_text(LOCKED, exact=True).filter(visible=True)).to_be_visible()
        await expect(modal).to_be_visible()
        await shot("4_payment_method_locked")
        ok(f"{label}: order with an active boleto: the refused edit keeps the form open and shows the message about the payment method")

        log = await page.evaluate("window.__log")
        assert not [e for e in log if e["kind"] == "write"], "no direct table writes"
        assert all(e["name"] == "asaas-manage-charge" and e["body"].get("scope") == "merchant" for e in log if e["kind"] == "function")
        assert not errors, errors
        # Aborted, never served: only the two static page assets of index.html. Nothing to a backend or to Asaas, nothing but GET.
        assert set(blocked) <= {"GET https://fonts.googleapis.com/css2", "GET https://sdk.mercadopago.com/js/v2"}, blocked
        ok(f"{label}: no page error, no direct table write, no request reached a backend or Asaas")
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
