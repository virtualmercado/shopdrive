import asyncio,json,base64,os,re
from pathlib import Path
from playwright.async_api import async_playwright,expect
ORIGIN=os.environ.get('CHECK_ORIGIN','http://localhost:8080')
UID='11111111-1111-4111-8111-111111111111'
user={'id':UID,'email':'master-fixture@example.invalid','aud':'authenticated','role':'authenticated'}
b64=lambda x:base64.urlsafe_b64encode(json.dumps(x).encode()).decode().rstrip('=')
token=b64({'alg':'HS256'})+'.'+b64({'sub':UID,'exp':4102444800,'role':'authenticated'})+'.synthetic'
session={'access_token':token,'refresh_token':'synthetic-no-network','token_type':'bearer','expires_at':4102444800,'expires_in':9999999,'user':user}
rows=[{'id':f'{k:08d}-1111-4111-8111-111111111111','invoice_id':f'inv_{k:05d}','profiles':{'store_name':name,'email':'fixture@example.invalid'},'status':'pending','display_status':'reconciliation','amount':29.97,'due_date':'2026-03-02T01:10:00Z','paid_at':None,'created_at':'2026-03-02T01:10:00Z'} for k,name in [(2,'Aroma fixture'),(3,'Aroma fixture'),(24,'Origem fixture')]]
async def main():
 async with async_playwright() as p:
  browser=await p.chromium.launch(headless=True)
  for width,height in [(1280,1800),(390,844)]:
   context=await browser.new_context(viewport={'width':width,'height':height})
   page=await context.new_page(); errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
   state={'fail':False}
   await page.add_init_script("if(location.origin==="+json.dumps(ORIGIN)+"){localStorage.setItem('sb-nkoogfznnqlnragbauez-auth-token',"+json.dumps(json.dumps(session))+");}")
   async def route(r):
    url=r.request.url
    if '/rest/v1/' in url or '/auth/v1/' in url:
     data=[]
     if '/auth/v1/user' in url:data=user
     elif '/rpc/admin_get_invoice_indicators' in url:
      if state['fail']:
       await r.fulfill(status=500,json={'message':'Controlled test query failure'});return
      args=json.loads(r.request.post_data or '{}');s=args.get('p_status','all')
      selected=rows if s in ['all','reconciliation'] else []
      data={'invoices':selected,'totalInvoices':len(selected),'totalMRR':29.97,'totalReceived':29.97,'paidCount':1,'pendingCount':0,'overdueCount':0,'reconciliationCount':3}
     elif '/rpc/admin_list_subscribers' in url:
      data={'total':1,'counts_all':1,'counts':{'pending':1},'rows':[{'id':UID,'store_name':'Invictas fixture','full_name':'Test','store_slug':'fixture','plan_code':'pro','subscription_status':'past_due','filter_status':'pending','account_email':'fixture@example.invalid','created_at':'2026-11-21T00:00:00Z','product_count':0}]}
     elif '/user_roles' in url:data=[{'role':'admin'}]
     elif '/profiles' in url:data={'id':UID,'store_name':'Master fixture','store_slug':'fixture','is_template_profile':False}
     await r.fulfill(json=data,headers={'content-range':'0-0/1'});return
    if not url.startswith(ORIGIN+'/'):
     await r.abort();return
    if r.request.method not in ('GET','HEAD'):
     await r.abort();return  # Block published-site telemetry as well as all other writes.
    await r.continue_()
   await context.route('**/*',route)
   try:
    await page.goto(ORIGIN+'/gestor/faturas',wait_until='domcontentloaded')
    await page.get_by_role('button',name='Configurar',exact=True).click()
    await page.get_by_role('button',name='Rejeitar Não Essenciais',exact=True).click()
    if width<768: await page.get_by_role('complementary').get_by_role('button',name='',exact=True).click()
    await expect(page.get_by_text('inv_00002',exact=True)).to_be_visible()
    await expect(page.get_by_text('inv_00003',exact=True)).to_be_visible()
    await expect(page.get_by_text('inv_00024',exact=True)).to_be_visible()
    await expect(page.get_by_text('Faturas Pagas no Mês',exact=True)).to_be_visible()
    await page.get_by_role('combobox').click()
    await page.get_by_role('option',name='Atrasadas',exact=True).click()
    await expect(page.get_by_text('Nenhuma fatura encontrada',exact=True)).to_be_visible()
    await page.get_by_role('combobox').click()
    await page.get_by_role('option',name='Reconciliação necessária',exact=True).click()
    await expect(page.get_by_text('inv_00024',exact=True)).to_be_visible()
    await page.screenshot(path=str(Path('/tmp/browser/master-financial')/f'invoices-{width}.png'))
    state['fail']=True
    await page.get_by_role('button',name='Atualizar',exact=True).click()
    await expect(page.get_by_role('alert')).to_contain_text('Não foi possível carregar os indicadores financeiros')
    await expect(page.get_by_text('Indisponível',exact=True)).to_have_count(6)
    await expect(page.get_by_text('Listagem indisponível. Atualize para tentar novamente.',exact=True)).to_be_visible()
    await page.goto(ORIGIN+'/gestor/assinantes',wait_until='domcontentloaded')
    await expect(page.get_by_text('Invictas fixture',exact=True)).to_be_visible()
    await expect(page.get_by_text('Inadimplente',exact=True)).to_be_visible()
    assert not errors,errors
    print(f'PASS {ORIGIN} {width}: históricos, filtro, erro sem zero, Invictas past_due; sem chamadas reais')
   except:
    print('FAILED',page.url);print(await page.locator('body').aria_snapshot());raise
   finally:await context.close()
  await browser.close()
asyncio.run(main())
