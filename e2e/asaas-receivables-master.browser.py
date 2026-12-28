"""Browser validation, Phases 7, 9 and 10 (proposed screens, temporary copy on port 8094):
Contas a Receber of the merchant, sharing a boleto by WhatsApp and the Master management of Asaas BaaS.
Mounts the real pages and components with local fakes of the backend client. Every non-GET or external request is aborted:
no hosted backend, no Asaas, no WhatsApp, no account, order or charge. Desktop and mobile.
"""
import asyncio, json, re, sys
from pathlib import Path
from urllib.parse import unquote
from playwright.async_api import async_playwright, expect

ORIGIN = "http://localhost:8094"
OUT = Path("/tmp/browser/asaas-receivables-master/screenshots"); OUT.mkdir(parents=True, exist_ok=True)
expect.set_options(timeout=15_000)
A = "11111111-1111-4111-8111-111111111111"
RESULTS = []
def ok(name): RESULTS.append(name); print("ok   " + name, flush=True)

MAIN = (
    "import '/src/index.css';import React from '@@REACT@@';"
    "import ReactDOMClient from '@@REACTDOM@@';const createRoot=ReactDOMClient.createRoot;"
    "import {BrowserRouter,Routes,Route} from '@@ROUTER@@';"
    "import {QueryClient,QueryClientProvider} from '@@RQ@@';"
    "import Receivables from '/src/pages/dashboard/Receivables.tsx';"
    "import Orders from '/src/pages/dashboard/Orders.tsx';"
    "import AdminAsaas from '/src/pages/admin/AdminAsaas.tsx';"
    "import {Toaster} from '/src/components/ui/toaster.tsx';"
    "const qc=new QueryClient({defaultOptions:{queries:{retry:false}}});"
    "const h=React.createElement;createRoot(document.getElementById('root')).render("
    "h(QueryClientProvider,{client:qc},h(BrowserRouter,null,h(Routes,null,"
    "h(Route,{path:'/lojista/contas-a-receber',element:h(Receivables)}),"
    "h(Route,{path:'/lojista/orders',element:h(Orders)}),"
    "h(Route,{path:'/gestor/asaas',element:h(AdminAsaas)})),h(Toaster))));"
)
AUTH = f"""
const user={{id:'{A}',email:'merchant@example.invalid'}};
export const AuthProvider=({{children}})=>children;
export const useAuthContext=()=>({{user,session:{{user,access_token:'synthetic-not-real'}},loading:false,profileStatus:'complete',
 isMerchant:true,isTemplateProfile:false,storeSlug:'fixture-a',refreshProfile:async()=>{{}}}});
"""
LAYOUT = "export default function Layout({children}){return children}"
LINE = "23793381286000000012345678901234567890123456789"
LINK = "https://sandbox.asaas.example.invalid/b/pdf/synthetic"
LIMITS = {"min": "2027-01-06", "max": "2027-03-06"}
PHONE = "5592999990000"

def charge(stage, value="140.00", due="2027-01-10", **extra):
    return dict({"stage": stage, "value": value, "dueDate": due, "identificationField": LINE, "bankSlipUrl": LINK, "invoiceUrl": None, "confirmedAt": None,
                 "settledAt": None, "orderSync": None, "cancelledAt": None, "refundedAt": None, "released": False, "canCancel": False, "canRefund": False, "operation": None}, **extra)
def view(number, ch): return {"available": True, "eligibility": "charge_exists", "canIssue": False, "order": {"number": number, "total": ch["value"], "customerName": "Cliente Fictício"},
                              "buyer": {"documentRequired": False}, "dueDate": LIMITS, "charge": ch}
def row(oid, number, bucket, value, due, stage=None, **extra):
    return dict({"orderId": oid, "orderNumber": number, "customerName": "Cliente Fictício", "stage": stage or bucket, "bucket": bucket, "value": value, "dueDate": due, "paidValue": None,
                 "confirmedAt": None, "settledAt": None, "cancelledAt": None, "refundedAt": None, "orderSync": None, "released": False, "operationOpen": False,
                 "canCancel": False, "canRefund": False, "canShare": False}, **extra)
PAID = {"confirmedAt": "2027-01-08T12:00:00Z", "settledAt": "2027-01-09T12:00:00Z"}
ROWS = [
    row("o1", "#000501", "pending", "140.00", "2027-01-10", canShare=True, canCancel=True),
    row("o7", "#000507", "pending", "10.00", "2027-01-09", canShare=True, canCancel=True),      # the list is stale: the server now says cancelled
    row("o3", "#000503", "confirmed", "60.00", "2027-01-08", paidValue="60.00", confirmedAt=PAID["confirmedAt"]),
    row("o4", "#000504", "settled", "50.00", "2027-01-07", paidValue="50.00", canRefund=True, **PAID),
    row("o5", "#000505", "cancelled", "30.00", "2027-01-06", cancelledAt="2027-01-05T12:00:00Z"),
    row("o6", "#000506", "refunded", "20.00", "2027-01-05", paidValue="20.00", refundedAt="2027-01-06T12:00:00Z", **PAID),
    row("o2", "#000502", "overdue", "80.00", "2026-12-20", canShare=True, canCancel=True),
] + [row(f"p{n:02d}", f"#0006{n:02d}", "in_progress", "7.00", "2026-12-01", stage="issuing") for n in range(46)]
VIEWS = {
    "o1": view("#000501", charge("pending", canCancel=True)),
    "o2": view("#000502", charge("overdue", "80.00", "2026-12-20", canCancel=True)),
    "o7": view("#000507", charge("cancelled", "10.00", "2027-01-09", cancelledAt="2027-01-09T12:00:00Z")),
    "o4": view("#000504", charge("settled", "50.00", "2027-01-07", canRefund=True, **PAID)),
    "o5": view("#000505", charge("cancelled", "30.00", "2027-01-06", cancelledAt="2027-01-05T12:00:00Z")),
}
def order(oid, num, n):
    created = f"2026-12-{20 - n:02d}T19:00:00Z"
    return {"id": oid, "order_number": num, "customer_id": None, "customer_name": "Cliente Fictício", "customer_email": "k@example.invalid", "customer_phone": PHONE,
            "customer_address": "Rua Fictícia, 1, Centro, Manaus - AM, CEP: 69000-000", "total_amount": 140, "subtotal": 140, "delivery_fee": 0,
            "delivery_method": None, "status": "pending", "payment_method": "boleto", "notes": None, "created_at": created, "updated_at": created,
            "order_source": "manual", "store_owner_id": A, "order_format_version": 2}
DB = {
    "orders": [order(o, v["order"]["number"], n) for n, (o, v) in enumerate(VIEWS.items())],
    "order_items": [{"id": "i-" + o, "order_id": o, "item_position": 1, "product_id": "p-mel", "product_name": "Mel", "product_price": 70, "quantity": 2, "subtotal": 140,
                     "variant_sku": None, "variations": None, "variant_id": None, "created_at": "2026-12-01T10:00:00Z"} for o in VIEWS],
    "customer_profiles": [], "store_customers": [], "customer_addresses": [], "shipping_rules": [], "payment_settings": [],
    "products": [{"id": "p-mel", "user_id": A, "name": "Mel", "price": 70, "promotional_price": None, "stock": 10, "image_url": None, "inventory_mode": "simple"}],
    "profiles": [{"id": A, "store_name": "Loja Fixture", "store_slug": "fixture-a"}],
}
ACCOUNT = {"status": "active", "commercial": "APPROVED", "bankAccount": "APPROVED", "documents": "APPROVED", "general": "APPROVED", "credentialStored": True,
           "creationPending": False, "lastSyncAt": None, "lastErrorCode": None, "createdAt": "2026-12-01T00:00:00Z"}
def hook(**k): return dict({"tokenConfigured": True, "events": 3, "lastEventAt": "2026-12-27T12:00:00Z", "lastProcessedAt": "2026-12-27T12:00:00Z", "pending": 0, "errors": 0, "held": 0, "conflicts": 0, "nextAttemptAt": None}, **k)
OVERVIEW = {
    "summary": {"subaccounts": 2, "activeSubaccounts": 2, "productionSubaccounts": 0, "visualAccessStores": 2, "authorizedStores": 0, "charges": 4, "divergences": 1,
                "pendingEvents": 1, "heldEvents": 0, "openOperations": 0, "releases": 0, "recoverySchedules": 0},
    "stores": [
        {"storeId": "s-a", "storeName": "Loja Sintética A", "homologation": False, "visualAccess": True, "chargeIssueEnabled": False, "accessUpdatedAt": None, "account": ACCOUNT,
         "webhook": hook(pending=1), "charges": {"total": 3, "open": 0, "paid": 2, "inProgress": 0, "review": 1}},
        {"storeId": "s-b", "storeName": "Loja Sintética B", "homologation": False, "visualAccess": False, "chargeIssueEnabled": False, "accessUpdatedAt": None, "account": None,
         "webhook": None, "charges": {"total": 0, "open": 0, "paid": 0, "inProgress": 0, "review": 0}},
        {"storeId": "s-h", "storeName": "Loja de Homologação", "homologation": True, "visualAccess": True, "chargeIssueEnabled": False, "accessUpdatedAt": None, "account": ACCOUNT,
         "webhook": hook(), "charges": {"total": 1, "open": 0, "paid": 1, "inProgress": 0, "review": 0}},
    ],
    "pendingEvents": [{"eventRowId": "e1", "storeId": "s-a", "storeName": "Loja Sintética A", "eventType": "PAYMENT_RECEIVED", "status": "received", "outcomeCode": None,
                       "attempts": 1, "nextAttemptAt": None, "receivedAt": "2026-12-27T12:00:00Z", "linkedToCharge": True}],
}
def mcharge(cid, store, number, stage, value, verdict, **extra):
    return dict({"chargeId": cid, "storeId": "s-a", "storeName": store, "homologation": False, "orderId": "ord-" + cid, "orderNumber": number, "stage": stage, "value": value,
                 "paidValue": None, "refundedValue": None, "dueDate": "2027-01-06", "updatedAt": "2026-12-27T12:00:00Z", "syncStatus": None, "syncCode": None,
                 "releaseVerdict": verdict, "canRelease": verdict in ("NEVER_SENT", "PROVIDER_REJECTED", "OFFICIAL_CANCELLED", "FULLY_REFUNDED"), "openOperation": None, "release": None}, **extra)
C1 = "c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1"; C4 = "c4c4c4c4-c4c4-4c4c-8c4c-c4c4c4c4c4c4"
CHARGES = [
    mcharge(C1, "Loja Sintética A", "#000505", "cancelled", "30.00", "OFFICIAL_CANCELLED"),
    mcharge("c2", "Loja Sintética A", "#000504", "settled", "50.00", "CHARGE_PAID", syncStatus="review", syncCode="PAID_AFTER_RELEASE"),
    mcharge("c3", "Loja de Homologação", "#000001", "settled", "10.00", "HOMOLOGATION_PROTECTED", homologation=True, storeId="s-h"),
    mcharge(C4, "Loja Sintética A", "#000510", "cancelled", "15.00", "OFFICIAL_CANCELLED"),          # stale: the server will refuse
]
FAKE = """
window.__log=[];window.__opened=[];const cfg=window.__cfg||{};
const db=@@DB@@;const views=@@VIEWS@@;const rowsAll=@@ROWS@@;const overview=@@OVERVIEW@@;const charges=@@CHARGES@@;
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
function receivables(a){
  if(cfg.receivables==='unavailable')return {available:false};
  const base=rowsAll.filter(r=>(!a.p_from||r.dueDate>=a.p_from)&&(!a.p_to||r.dueDate<=a.p_to)&&(!a.p_search||(r.orderNumber+' '+r.customerName).toLowerCase().includes(a.p_search.toLowerCase())));
  const ind={};for(const k of ['pending','overdue','confirmed','settled','cancelled','refunded','in_progress']){const s=base.filter(r=>r.bucket===k);ind[k]={count:s.length,amount:s.reduce((t,r)=>t+Number(r.value),0).toFixed(2)};}
  const f=base.filter(r=>!a.p_status||r.bucket===a.p_status);const page=a.p_page||1;
  const hist=cfg.receivables==='history';
  return {available:true,state:'listed',mode:hist?'history':'full',page,pageSize:50,indicators:ind,total:{count:f.length,amount:f.reduce((t,r)=>t+Number(r.value),0).toFixed(2)},rows:f.slice((page-1)*50,page*50).map(r=>hist?{...r,canCancel:false,canRefund:false,canShare:false}:r)};}
function adminCharges(a){const f=charges.filter(c=>a.p_view==='releasable'?c.canRelease:a.p_view==='released'?!!c.release:a.p_view==='paid'?['confirmed','settled'].includes(c.stage):true)
  .filter(c=>!a.p_search||(c.storeName+' '+c.orderNumber).toLowerCase().includes(a.p_search.toLowerCase()));
  return {state:'listed',page:a.p_page||1,pageSize:50,total:f.length,rows:JSON.parse(JSON.stringify(f))};}
export const supabase={from:builder,
  rpc:async(name,args)=>{window.__log.push({kind:'rpc',name,args});
    if(name==='get_my_asaas_receivables_access')return {data:cfg.receivables!=='unavailable',error:null};
    if(name==='get_my_asaas_receivables')return cfg.receivables==='error'?{data:null,error:{message:'synthetic failure'}}:{data:receivables(args),error:null};
    if(name==='get_my_asaas_order_charge')return {data:cfg.receivables==='history'?{available:false}:JSON.parse(JSON.stringify(views[args.p_order_id]??{available:false})),error:null};
    if(name==='admin_get_asaas_baas_overview')return cfg.master==='error'?{data:null,error:{message:'synthetic failure'}}:{data:JSON.parse(JSON.stringify(overview)),error:null};
    if(name==='admin_list_asaas_charges')return cfg.master==='error'?{data:null,error:{message:'synthetic failure'}}:{data:adminCharges(args),error:null};
    return {data:null,error:null};},
  functions:{invoke:async(name,opts)=>{const body=opts?.body??{};window.__log.push({kind:'function',name,body});
    if(body.scope==='master'){const c=charges.find(x=>x.chargeId===body.chargeId);
      if(c&&c.chargeId==='@@C1@@'){c.release={at:'2026-12-28T02:00:00Z',code:'OFFICIAL_CANCELLED',reason:body.reason};c.canRelease=false;c.releaseVerdict='ALREADY_RELEASED';overview.summary.releases=1;
        return {data:{ok:true,environment:'sandbox',state:'released',code:'OFFICIAL_CANCELLED'},error:null};}
      return {data:null,error:{context:{json:async()=>({ok:false,error:'ASAAS_CHARGE_NOT_RELEASABLE',state:'not_eligible',code:'CHARGE_PAID'})}}};}
    return {data:{ok:false,state:'unexpected'},error:null};}},
  channel:()=>{const c={on(){return c},subscribe(){return c}};return c},removeChannel:()=>{},
  auth:{getSession:async()=>({data:{session:null},error:null}),getUser:async()=>({data:{user:null},error:null}),onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}})},
  storage:{from:()=>({getPublicUrl:()=>({data:{publicUrl:''}})})},
};
""".replace("@@DB@@", json.dumps(DB)).replace("@@VIEWS@@", json.dumps(VIEWS)).replace("@@ROWS@@", json.dumps(ROWS)).replace("@@OVERVIEW@@", json.dumps(OVERVIEW)).replace("@@CHARGES@@", json.dumps(CHARGES)).replace("@@C1@@", C1)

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

async def calls(page, kind, name=None):
    return [e for e in await page.evaluate("window.__log") if e["kind"] == kind and (name is None or e["name"] == name)]

async def new_page(browser, viewport, cfg=None, real_layout=False):
    context = await browser.new_context(viewport=viewport)
    overrides = {"/src/main.tsx": await stamped_main(context), "/src/contexts/AuthContext.tsx": AUTH, "/src/integrations/supabase/client.ts": FAKE,
                 "/src/components/layout/DashboardLayout.tsx": LAYOUT, "/src/components/layout/AdminLayout.tsx": LAYOUT}
    if real_layout: del overrides["/src/components/layout/DashboardLayout.tsx"]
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
    await context.add_init_script("window.__cfg = " + json.dumps(cfg or {}) + "; window.open = (u) => { (window.__opened = window.__opened || []).push(String(u)); return null; };"
        # Records whether the message field of the WhatsApp window was ever in the page while empty.
        " window.__emptyShare = false; new MutationObserver(() => { const f = document.querySelector('[role=dialog] textarea'); if (f && f.value === '') window.__emptyShare = true; })"
        ".observe(document, {childList: true, subtree: true});")
    page = await context.new_page()
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    return context, page, blocked, errors

async def shot_to(page, name): await page.screenshot(path=str(OUT / f"{name}.png"))

async def scenario(browser, label, viewport):
    mobile = viewport["width"] < 768
    context, page, blocked, errors = await new_page(browser, viewport)
    shot = lambda name: page.screenshot(path=str(OUT / f"{label}_{name}.png"))
    toast = lambda text: page.locator("ol").get_by_text(text, exact=True).filter(visible=True)
    items = page.get_by_test_id("asaas-receivables-card" if mobile else "asaas-receivables-row")
    def item(number): return items.filter(has_text=number)
    async def last_args(): return (await calls(page, "rpc", "get_my_asaas_receivables"))[-1]["args"]
    try:
        # ---------------- Phase 7: Contas a Receber ----------------
        await page.goto(f"{ORIGIN}/lojista/contas-a-receber", wait_until="domcontentloaded")
        box = page.get_by_test_id("asaas-receivables")
        await expect(box.get_by_role("heading", name="Contas a Receber")).to_be_visible(timeout=30_000)
        ind = page.get_by_test_id("asaas-receivables-indicators")
        for key, amount, count in (("pending", "R$ 150,00", "2 boletos"), ("overdue", "R$ 80,00", "1 boleto"), ("confirmed", "R$ 60,00", "1 boleto"),
                                   ("settled", "R$ 50,00", "1 boleto"), ("cancelled", "R$ 30,00", "1 boleto"), ("refunded", "R$ 20,00", "1 boleto")):
            card = ind.get_by_test_id(f"asaas-receivables-indicator-{key}")
            await expect(card).to_contain_text(amount); await expect(card).to_contain_text(count)
        await expect(ind.locator("[data-testid^='asaas-receivables-indicator-']")).to_have_count(6)
        await expect(page.get_by_test_id("asaas-receivables-total")).to_contain_text("Total geral: 53 boletos · R$ 712,00 emitidos")
        await expect(box.get_by_text("As faturas da sua assinatura ShopDrive ficam em Financeiro.")).to_be_visible()
        await shot("1_receivables")
        ok(f"{label}: six indicators, each situation once, and the grand total of every charge")

        await expect(items).to_have_count(50)
        first = item("#000501")
        for text in ("Cliente Fictício", "R$ 140,00", "10/01/2027", "Aguardando pagamento"): await expect(first).to_contain_text(text)
        await expect(item("#000503")).to_contain_text("Aguardando liquidação"); await expect(item("#000504")).to_contain_text("09/01/2027")
        await page.get_by_role("button", name="Próxima página").click()
        await expect(items).to_have_count(3)
        assert (await last_args())["p_page"] == 2 and "pagina=2" in page.url, page.url
        ok(f"{label}: 50 charges per page with order, buyer, amount, due date, situation, confirmation and settlement; page 2 holds the rest")

        await page.goto(f"{ORIGIN}/lojista/contas-a-receber", wait_until="domcontentloaded")
        await expect(items).to_have_count(50)
        await ind.get_by_test_id("asaas-receivables-indicator-overdue").click()
        await expect(items).to_have_count(1); await expect(item("#000502")).to_contain_text("Vencido")
        assert (await last_args())["p_status"] == "overdue" and "situacao=overdue" in page.url
        await expect(page.get_by_test_id("asaas-receivables-total")).to_contain_text("Total geral: 1 boleto · R$ 80,00 emitidos")
        await expect(ind.get_by_test_id("asaas-receivables-indicator-pending")).to_contain_text("R$ 150,00")
        await ind.get_by_test_id("asaas-receivables-indicator-overdue").click()
        await expect(items).to_have_count(50)
        await page.get_by_label("Buscar").fill("#000505"); await page.get_by_role("button", name="Buscar", exact=True).click()
        await expect(items).to_have_count(1); await expect(item("#000505")).to_contain_text("Cancelado")
        assert (await last_args())["p_search"] == "#000505"
        await page.get_by_role("button", name="Limpar").click(); await expect(items).to_have_count(50)
        await page.get_by_label("Vencimento de").fill("2027-01-08"); await page.get_by_label("Vencimento até").fill("2027-01-10")
        await expect(items).to_have_count(3)
        args = await last_args(); assert (args["p_from"], args["p_to"]) == ("2027-01-08", "2027-01-10"), args
        n = len(await calls(page, "rpc", "get_my_asaas_receivables"))
        await page.get_by_label("Vencimento até").fill("2027-01-01")
        await expect(page.get_by_text("A data inicial deve ser anterior ou igual à data final.")).to_be_visible()
        assert len(await calls(page, "rpc", "get_my_asaas_receivables")) == n, "an inverted period is not sent"
        ok(f"{label}: filters by situation, search and due-date period reach the server; the indicators keep the whole period; an inverted period is not sent")

        # ---------------- Phase 9: sharing by WhatsApp from Contas a Receber ----------------
        await page.goto(f"{ORIGIN}/lojista/contas-a-receber", wait_until="domcontentloaded")
        await expect(items).to_have_count(50)
        share_name = "Compartilhar boleto pelo WhatsApp"
        for number, shareable in (("#000501", True), ("#000502", True), ("#000503", False), ("#000504", False), ("#000505", False), ("#000506", False), ("#000600", False)):
            await expect(item(number).get_by_role("button", name=share_name)).to_have_count(1 if shareable else 0)
        await item("#000501").get_by_role("button", name=share_name).click()
        modal = page.get_by_role("dialog").filter(has_text="Enviar por WhatsApp")
        await expect(modal.get_by_text("Nada é enviado automaticamente.")).to_be_visible()
        expected = "\n".join(["*Loja Fixture*", "Boleto do pedido #000501", "", "Valor: R$ 140,00", "Vencimento: 10/01/2027", "", "Link do boleto:", LINK, "",
                              "Linha digitável:", "23793.38128 60000.000123 45678.901234 5 67890123456789"])
        await expect(modal.get_by_label("Mensagem")).to_have_value(expected)
        assert "Cliente" not in expected and "@" not in expected, "no buyer data in the message"
        await expect(modal.get_by_label("WhatsApp")).to_have_value(PHONE)
        assert await page.evaluate("window.__opened.length") == 0 and not await calls(page, "function"), "nothing is sent before the merchant acts"
        await page.wait_for_function("() => document.getAnimations().every(a => a.playState !== 'running')"); await shot("2_share")
        await modal.get_by_role("button", name="Abrir WhatsApp").click()
        await expect(modal).to_be_hidden()
        opened = await page.evaluate("window.__opened")
        assert len(opened) == 1 and re.match(r"https://(wa\.me/|web\.whatsapp\.com/send\?)", opened[0]) and PHONE in opened[0] and unquote(opened[0].split("text=")[1]) == expected, opened
        assert not await calls(page, "function") and not await calls(page, "write"), "sharing calls no backend function and writes nothing"
        ok(f"{label}: the merchant shares the boleto through the existing WhatsApp window: store, order, amount, due date, official link and digitable line, and nothing is sent automatically")

        await item("#000507").get_by_role("button", name=share_name).click()
        await expect(toast("Este boleto não pode ser compartilhado: ele foi pago, cancelado, estornado ou ainda não está vinculado ao pedido.")).to_be_visible()
        await expect(modal).to_have_count(0)
        assert len(await page.evaluate("window.__opened")) == 1
        ok(f"{label}: a boleto cancelled after the list was loaded is refused at the moment of sharing")

        await item("#000501").get_by_role("button", name="Ver boleto").click()
        detail = page.get_by_role("dialog").filter(has_text="Pedido #000501")
        block = detail.get_by_test_id("asaas-order-boleto")
        await expect(block.get_by_text("Aguardando pagamento")).to_be_visible()
        for name in ("Cancelar boleto", share_name): await expect(block.get_by_role("button", name=name)).to_be_visible()
        await expect(block.get_by_test_id("asaas-boleto-line")).to_be_visible()
        await detail.get_by_role("button", name="Close").click(); await expect(detail).to_be_hidden()
        await item("#000505").get_by_role("button", name="Ver boleto").click()
        detail = page.get_by_role("dialog").filter(has_text="Pedido #000505")
        block = detail.get_by_test_id("asaas-order-boleto")
        await expect(block.get_by_test_id("asaas-boleto-closed")).to_be_visible()
        for name in ("Cancelar boleto", share_name, "Emitir boleto Asaas"): await expect(block.get_by_role("button", name=name)).to_have_count(0)
        await detail.get_by_role("button", name="Close").click(); await expect(detail).to_be_hidden()
        assert await page.evaluate("document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"), "the page fits its width"
        ok(f"{label}: the actions are the existing boleto block of the order (no second charge system); a cancelled boleto offers no cancellation, sharing or new boleto")

        # ---------------- Phase 9: sharing from the order detail ----------------
        await page.goto(f"{ORIGIN}/lojista/orders", wait_until="domcontentloaded")
        await expect(page.get_by_text("Pedido #000501")).to_be_visible(timeout=30_000)
        await page.locator("div.p-4").filter(has_text="Pedido #000501").get_by_role("button", name="Ver").click()
        dlg = page.get_by_role("dialog").filter(has_text="Itens do Pedido")
        block = dlg.get_by_test_id("asaas-order-boleto")
        await block.get_by_role("button", name=share_name).click()
        modal = page.get_by_role("dialog").filter(has_text="Enviar por WhatsApp")
        await expect(modal.get_by_label("Mensagem")).to_have_value(expected)
        await expect(modal.get_by_label("WhatsApp")).to_have_value(PHONE)
        # The window opens already holding the boleto message: it is never shown empty, not even for one frame.
        assert await page.evaluate("window.__emptyShare") is False, "the sharing window appeared with an empty message"
        await modal.get_by_role("button", name="Cancelar").click(); await expect(modal).to_be_hidden()
        await dlg.get_by_role("button", name="Close").click(); await expect(dlg).to_be_hidden()
        await page.locator("div.p-4").filter(has_text="Pedido #000505").get_by_role("button", name="Ver").click()
        await expect(block.get_by_test_id("asaas-boleto-closed")).to_be_visible()
        await expect(block.get_by_role("button", name=share_name)).to_have_count(0)
        assert not await calls(page, "function") and await page.evaluate("window.__opened.length") == 0
        ok(f"{label}: the order detail shares the same message, and a cancelled boleto has no sharing")

        # ---------------- Phase 10: Master management ----------------
        await page.goto(f"{ORIGIN}/gestor/asaas", wait_until="domcontentloaded")
        admin = page.get_by_test_id("admin-asaas")
        await expect(admin.get_by_role("heading", name="Asaas BaaS")).to_be_visible(timeout=30_000)
        health = page.get_by_test_id("admin-asaas-health")
        for text in ("Produção desligada: nenhuma subconta fora do Sandbox.", "Emissão desligada: nenhuma loja autorizada a emitir.", "1 notificação(ões) financeira(s) pendente(s).",
                     "1 cobrança(s) em divergência ou revisão.", "Recuperação programada de notificações: Preparada, não ativada: nenhum agendamento existe."):
            await expect(health.get_by_text(text)).to_be_visible()
        await expect(page.get_by_test_id("admin-asaas-indicators")).to_contain_text("Lojas autorizadas a emitir")
        await shot("3_master_overview")
        await admin.get_by_role("tab", name="Lojas e subcontas").click()
        stores = page.get_by_test_id("admin-asaas-store")
        await expect(stores).to_have_count(3)
        await expect(stores.filter(has_text="Loja Sintética A")).to_contain_text("1 pendentes"); await expect(stores.filter(has_text="Loja Sintética B")).to_contain_text("Sem subconta")
        await expect(stores.filter(has_text="Loja de Homologação")).to_contain_text("Em dia")
        switches = admin.get_by_role("switch")
        await expect(switches).to_have_count(3)
        for n in range(3):
            await expect(switches.nth(n)).to_be_disabled(); await expect(switches.nth(n)).not_to_be_checked()
        await switches.first.click(force=True)
        assert not await calls(page, "rpc", "admin_set_asaas_merchant_charge_issue") and not await calls(page, "function")
        ok(f"{label}: Master overview, subaccounts, notification state per subaccount and per-store issue authorization, every one disabled and unchangeable")

        await admin.get_by_role("tab", name="Eventos pendentes").click()
        event = page.get_by_test_id("admin-asaas-event")
        await expect(event).to_have_count(1); await expect(event).to_contain_text("PAYMENT_RECEIVED"); await expect(event).to_contain_text("Aguardando processamento")
        await expect(admin.get_by_text("Nenhuma recuperação é disparada por esta tela.")).to_be_visible()
        assert not await calls(page, "function"), "no recovery is triggered"
        await admin.get_by_role("tab", name="Cobranças").click()
        rows = page.get_by_test_id("admin-asaas-charge-card" if viewport["width"] < 1024 else "admin-asaas-charge")
        await expect(rows).to_have_count(4)
        await expect(rows.filter(has_text="#000504")).to_contain_text("Boleto liberado foi pago depois"); await expect(rows.filter(has_text="#000504")).to_contain_text("Boleto pago")
        await expect(rows.filter(has_text="#000001")).to_contain_text("Loja de homologação: nunca liberada")
        for number, releasable in (("#000505", True), ("#000504", False), ("#000001", False), ("#000510", True)):
            await expect(rows.filter(has_text=number).get_by_role("button", name="Liberar")).to_have_count(1 if releasable else 0)
        await admin.get_by_label("Situação").click(); await page.get_by_role("option", name="Liberáveis").click()
        await expect(rows).to_have_count(2)
        assert (await calls(page, "rpc", "admin_list_asaas_charges"))[-1]["args"]["p_view"] == "releasable" and "visao=releasable" in page.url
        ok(f"{label}: pending events without contents and with no recovery trigger; charges with financial situation, divergences and release verdict; only proven closed charges offer the release")

        await rows.filter(has_text="#000505").get_by_role("button", name="Liberar").click()
        rel = page.get_by_role("dialog").filter(has_text="Liberar cobrança encerrada")
        summary = rel.get_by_test_id("admin-asaas-release-summary")
        for text in ("Loja Sintética A", "#000505", "R$ 30,00", "Boleto cancelado, com comprovação oficial"): await expect(summary).to_contain_text(text)
        confirm = rel.get_by_role("button", name="Confirmar liberação")
        await expect(confirm).to_be_disabled()
        await rel.get_by_label("Motivo da liberação (obrigatório)").fill("curto")
        await expect(rel.get_by_text("Informe um motivo com 10 a 500 caracteres.")).to_be_visible(); await expect(confirm).to_be_disabled()
        assert not await calls(page, "function"), "nothing is sent without a valid reason"
        reason = "Boleto cancelado com comprovação oficial; pedido segue por outro meio"
        await rel.get_by_label("Motivo da liberação (obrigatório)").fill("  " + reason + "  ")
        await page.wait_for_function("() => document.getAnimations().every(a => a.playState !== 'running')"); await shot("4_master_release")
        await confirm.click()
        await expect(rel).to_be_hidden()
        await expect(toast("Cobrança liberada. O pedido e o estoque não foram alterados.")).to_be_visible()
        sent = [e["body"] for e in await calls(page, "function")]
        assert sent == [{"scope": "master", "action": "release", "environment": "sandbox", "chargeId": C1, "reason": reason}], sent
        await expect(rows).to_have_count(1); await expect(rows.filter(has_text="#000505")).to_have_count(0)
        await rows.filter(has_text="#000510").get_by_role("button", name="Liberar").click()
        await rel.get_by_label("Motivo da liberação (obrigatório)").fill("Tentativa de liberar cobrança que mudou de situação")
        await confirm.click()
        await expect(toast("Não liberada: boleto pago.")).to_be_visible()
        await admin.get_by_label("Situação").click(); await page.get_by_role("option", name="Liberadas").click()
        await expect(rows).to_have_count(1)
        await expect(rows.first).to_contain_text("Liberada em"); await expect(rows.first).to_contain_text("Motivo: " + reason)
        await expect(rows.first.get_by_role("button", name="Liberar")).to_have_count(0)
        assert not await calls(page, "write"), "the screen writes nothing directly"
        assert await page.evaluate("document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"), "the page fits its width"
        ok(f"{label}: administrative release with confirmation and mandatory reason through the existing backend function; a refusal by the server is shown as refused; the audited release appears with its reason")

        # Static assets the page template asks from other hosts (fonts, a payment SDK script) are aborted like everything else.
        # What must never appear is a write or a call to a backend, to Asaas or to WhatsApp.
        unexpected = [b for b in blocked if not re.match(r"GET https://(fonts\.googleapis\.com|fonts\.gstatic\.com|sdk\.mercadopago\.com)/", b)]
        assert not unexpected, unexpected
        assert not errors, errors
        ok(f"{label}: every outside request was aborted, none of them a write or a backend, Asaas or WhatsApp call, and no page error")
    finally:
        await context.close()

    # ---------------- Closed and failed readings ----------------
    for cfg, path, testid, absent in (({"receivables": "unavailable"}, "/lojista/contas-a-receber", "asaas-receivables-unavailable", "asaas-receivables-indicators"),
                                      ({"receivables": "error"}, "/lojista/contas-a-receber", "asaas-receivables-error", "asaas-receivables-indicators"),
                                      ({"master": "error"}, "/gestor/asaas", "admin-asaas-unavailable", "admin-asaas-indicators")):
        context, page, blocked, errors = await new_page(browser, viewport, cfg)
        try:
            await page.goto(ORIGIN + path, wait_until="domcontentloaded")
            await expect(page.get_by_test_id(testid)).to_be_visible(timeout=30_000)
            await expect(page.get_by_test_id(absent)).to_have_count(0)
            assert not await calls(page, "function") and not errors and not [b for b in blocked if not b.startswith('GET https://')], (blocked, errors)
        finally:
            await context.close()
    ok(f"{label}: a store without the section, a failed reading and a failed Master reading show a clear state and no numbers")

    # ---------------- History only: no issue authorization, earlier charges ----------------
    context, page, blocked, errors = await new_page(browser, viewport, {"receivables": "history"})
    try:
        await page.goto(f"{ORIGIN}/lojista/contas-a-receber", wait_until="domcontentloaded")
        items = page.get_by_test_id("asaas-receivables-card" if mobile else "asaas-receivables-row")
        await expect(items).to_have_count(50, timeout=30_000)
        await expect(page.get_by_test_id("asaas-receivables-history-only")).to_contain_text("A emissão de boletos Asaas não está habilitada para esta loja.")
        await expect(page.get_by_test_id("asaas-receivables-indicator-pending")).to_contain_text("R$ 150,00")
        await expect(page.get_by_test_id("asaas-receivables-total")).to_contain_text("Total geral: 53 boletos · R$ 712,00 emitidos")
        for text in ("Cliente Fictício", "R$ 140,00", "10/01/2027", "Aguardando pagamento"): await expect(items.filter(has_text="#000501")).to_contain_text(text)
        box = page.get_by_test_id("asaas-receivables")
        for name in ("Compartilhar boleto pelo WhatsApp", "Ver boleto", "Cancelar boleto", "Solicitar estorno", "Emitir boleto Asaas"):
            await expect(box.get_by_role("button", name=name)).to_have_count(0)
        await page.get_by_test_id("asaas-receivables-indicator-cancelled").click()
        await expect(items).to_have_count(1); await expect(items).to_contain_text("#000505")
        assert not await calls(page, "function") and not await calls(page, "write") and not await calls(page, "rpc", "get_my_asaas_order_charge") and not errors, errors
        assert await page.evaluate("document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"), "the page fits its width"
        await shot_to(page, f"{label}_5_history")
    finally:
        await context.close()
    ok(f"{label}: a store without issue authorization but with earlier boletos consults its list, indicators, total and filters, with a notice and no boleto action at all")

    # ---------------- Merchant menu (the real dashboard layout) ----------------
    for cfg, visible in (({}, True), ({"receivables": "history"}, True), ({"receivables": "unavailable"}, False)):
        context, page, blocked, errors = await new_page(browser, viewport, cfg, real_layout=True)
        try:
            await page.goto(f"{ORIGIN}/lojista/orders", wait_until="domcontentloaded")
            nav = page.locator("aside nav")
            await expect(page.get_by_text("Pedido #000501")).to_be_visible(timeout=30_000)
            if mobile: await page.locator("button.fixed.top-4.left-4").click()
            await expect(nav.get_by_role("link", name="Gateway de Pagamento")).to_be_visible()
            link = nav.get_by_role("link", name="Contas a Receber")
            if not visible:
                assert await calls(page, "rpc", "get_my_asaas_receivables_access"), "the menu asked the server"
                await expect(link).to_have_count(0)
                continue
            await expect(link).to_be_visible()
            if cfg == {}: await shot_to(page, f"{label}_6_menu")
            await link.click()
            await expect(page.get_by_test_id("asaas-receivables").get_by_role("heading", name="Contas a Receber")).to_be_visible()
            assert page.url.endswith("/lojista/contas-a-receber"), page.url
            await expect(page.get_by_test_id("asaas-receivables-total")).to_contain_text("Total geral: 53 boletos")
            await expect(page.get_by_test_id("asaas-receivables-history-only")).to_have_count(1 if cfg else 0)
            assert not await calls(page, "function") and not await calls(page, "write"), "the menu and the page write nothing"
        finally:
            await context.close()
    ok(f"{label}: the merchant menu shows Contas a Receber for an authorized store and for a store with earlier boletos, opens the page, and hides it for a store with neither")

async def main():
    async with async_playwright() as p:
        browser = await p.chromium.launch(headless=True)
        try:
            await scenario(browser, "desktop", {"width": 1280, "height": 1800})
            await scenario(browser, "mobile", {"width": 390, "height": 844})
        finally:
            await browser.close()
    print(f"\n{len(RESULTS)}/{len(RESULTS)} browser checks passed")

if __name__ == "__main__":
    try:
        asyncio.run(main())
    except Exception as exc:
        print(f"FAIL after {len(RESULTS)} checks: {str(exc)[:3000]}", file=sys.stderr); sys.exit(1)
