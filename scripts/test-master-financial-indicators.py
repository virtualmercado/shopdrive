"""Focused real SQL regression in disposable localhost PostgreSQL; no hosted data or credentials."""
import subprocess, os, json
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
BIN=next(Path('/nix/store').glob('*postgresql-18*/bin/initdb')).parent
BASE=Path('/tmp/master-indicator-pg'); DATA=BASE/'data'
BASE.mkdir(exist_ok=True); os.chown(BASE,65534,65534)
def pg(cmd,*args):
 return subprocess.run(['runuser','-u','nobody','--',str(BIN/cmd),*map(str,args)],capture_output=True,text=True)
def sql(s):
 r=pg('psql','-h',BASE,'-p','55439','-U','nobody','-d','postgres','-v','ON_ERROR_STOP=1','-At','-c',s)
 if r.returncode: raise RuntimeError(r.stderr)
 return r.stdout.strip()
if DATA.exists():
 import shutil; shutil.rmtree(DATA)
r=pg('initdb','-D',DATA,'-U','nobody','--auth=trust'); assert r.returncode==0,r.stderr
r=pg('pg_ctl','-D',DATA,'-l',BASE/'server.log','-w','-o',f'-k {BASE} -p 55439 -h 127.0.0.1','start'); assert r.returncode==0,r.stderr
try:
 sql('''CREATE ROLE authenticated; CREATE ROLE anon; CREATE ROLE service_role; CREATE SCHEMA auth;
 CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$SELECT '11111111-1111-4111-8111-111111111111'::uuid$$;
 CREATE FUNCTION has_role(uuid,text) RETURNS boolean LANGUAGE sql AS $$ SELECT coalesce(current_setting('test.admin',true),'yes')='yes' $$;
 CREATE FUNCTION assert_caller_is_admin() RETURNS void LANGUAGE plpgsql AS $$BEGIN IF NOT has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'denied'; END IF; END$$;
 CREATE TABLE profiles(id uuid PRIMARY KEY,store_name text,full_name text,store_slug text,account_status text,created_at timestamptz,cpf_cnpj text,address text,address_number text,address_complement text,address_neighborhood text,address_city text,address_state text,address_zip_code text,email text,phone text,whatsapp_number text);
 CREATE TABLE auth.users(id uuid,email text);
 CREATE TABLE products(id uuid,user_id uuid);
 CREATE TABLE store_onboarding_state(store_id uuid,classification text,progress_percent int);
 CREATE TABLE master_subscriptions(id uuid,user_id uuid,plan_id text,status text,downgrade_reason text,created_at timestamptz,no_charge boolean,current_period_start timestamptz,current_period_end timestamptz);
 CREATE TABLE invoices(id uuid,subscriber_id uuid,subscription_id uuid,status text,plan text,amount numeric,due_date timestamptz,paid_at timestamptz,created_at timestamptz,reference_period_end date,mp_payment_id text);
 CREATE TABLE master_subscription_payments(user_id uuid,gateway_payment_id text,status text);
 ''')
 sql((ROOT/'docs/master-financial-indicators-migration.sql').read_text())
 n=0
 def check(q,expected,label):
  global n
  actual=sql(q); assert actual==expected,(label,actual,expected)
  n+=1;print(f'{n:02d} PASS {label}')
 for state,proof,due,want in [('pending',True,'2026-12-26','overdue'),('pending',True,'2026-12-28','pending'),('pending',False,'2026-03-02','reconciliation'),('overdue',False,'2026-03-02','reconciliation'),('paid',True,'2026-01-01','paid'),('cancelled',True,'2026-01-01','cancelled'),('expired',True,'2026-01-01','expired'),('rejected',False,'2026-01-01','rejected')]:
  check(f"SELECT admin_invoice_indicator_status('{state}','{due}',{str(proof).lower()},'2026-12-27')",want,f'classificação {state}/{proof}')
 check("SELECT admin_invoice_indicator_status('pending',NULL,true,now())",'reconciliation','vencimento ausente')
 sql("INSERT INTO profiles(id,store_name,store_slug,created_at) VALUES ('11111111-1111-4111-8111-111111111111','Invictas fixture','invictas',now()); INSERT INTO master_subscriptions VALUES ('22222222-2222-4222-8222-222222222222','11111111-1111-4111-8111-111111111111','pro','past_due',NULL,now(),false,date_trunc('day',now())-interval '1 day',now()+interval '29 days'); INSERT INTO invoices VALUES ('33333333-3333-4333-8333-333333333333','11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222','paid','pro',29.97,now()-interval '30 days',now(),now(),current_date+29,'old-paid');")
 check("SELECT admin_list_subscribers()->'rows'->0->>'subscription_status'",'past_due','past_due prevalece sobre fatura paga anterior')
 check("SELECT admin_list_subscribers()->'counts'->>'pending'",'1','indicador pendente')
 check("SELECT admin_list_subscribers(p_status=>'pending')->>'total'",'1','filtro pendente idêntico')
 check("SELECT admin_list_subscribers(p_status=>'active')->>'total'",'0','sem dupla contagem')
 sql("UPDATE master_subscriptions SET status='pending';")
 check("SELECT admin_list_subscribers()->'counts'->>'pending'",'1','assinatura pending')
 sql("UPDATE master_subscriptions SET status='active';")
 check("SELECT admin_list_subscribers()->'counts'->>'active'",'1','assinatura active')
 sql("UPDATE profiles SET account_status='suspenso';")
 check("SELECT admin_list_subscribers()->'counts'->>'suspenso'",'1','precedência administrativa preservada')
 sql("INSERT INTO invoices VALUES ('44444444-4444-4444-8444-444444444444','11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222','pending','pro',29.97,now()-interval '1 hour',NULL,now(),current_date+29,'new-unpaid');")
 check("SELECT admin_get_invoice_indicators()->>'overdueCount'",'1','fatura emitida exigível vencida')
 check("SELECT admin_get_invoice_indicators(p_status=>'overdue')->>'totalInvoices'",'1','indicador filtro e lista iguais')
 check("SELECT admin_get_invoice_indicators()->>'paidCount'",'1','pagas no mês')
 sql("UPDATE invoices SET mp_payment_id=NULL WHERE status='pending';")
 check("SELECT admin_get_invoice_indicators()->>'reconciliationCount'",'1','sem emissão comprovada: reconciliação')
 check("SELECT admin_get_invoice_indicators()->>'overdueCount'",'0','não inventa dívida')
 check("SELECT has_function_privilege('anon','admin_get_invoice_indicators(text,text,timestamptz,timestamptz,integer,integer)','EXECUTE')::text",'false','anon sem acesso')
 check("SELECT has_function_privilege('authenticated','admin_get_invoice_indicators(text,text,timestamptz,timestamptz,integer,integer)','EXECUTE')::text",'true','acesso autenticado preservado')
 try:sql("SET test.admin='no'; SELECT admin_get_invoice_indicators();")
 except RuntimeError as e: assert 'Access denied' in str(e);n+=1; print(f'{n:02d} PASS não Master recusado')
 else:raise AssertionError('missing access guard')
 sql((ROOT/'docs/master-financial-indicators-rollback.sql').read_text())
 check("SELECT admin_list_subscribers()->'rows'->0->>'subscription_status'",'active','rollback recompõe RPC original')
 print(f'{n}/{n} PASS; dados exclusivamente sintéticos; PostgreSQL local encerrado')
finally: pg('pg_ctl','-D',DATA,'-m','fast','-w','stop')
