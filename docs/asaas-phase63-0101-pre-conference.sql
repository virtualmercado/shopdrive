-- ASAAS FASE 6.3 - MIGRATION 0101 - CONFERENCIA EXTERNA ANTERIOR A APLICACAO. Somente leitura (um unico SELECT).
-- Executar pelo mecanismo de consulta somente leitura imediatamente antes de aplicar a migration.
-- Resultado exigido: 8 linhas, todas ok = true. Qualquer false: nao aplicar.
WITH owner AS (SELECT relowner AS oid FROM pg_class WHERE oid = 'public.store_charges'::regclass),
shared(sig, src_md5, secdef) AS (VALUES
    ('public._guard_asaas_financial_writer()', '577b298757ad8e20a959ccbb646d12ca', false),
    ('public._assert_asaas_financial_executor()', 'a2247a174d50bbc1588bf4f79d6f582a', false),
    ('public._block_asaas_financial_truncate()', '5c8d781a22072e8e27f69edc620f17b8', false),
    ('public._guard_store_charge_integrity()', '19f52adb1e76675558281b5911bb1a6a', false),
    ('public._guard_asaas_core_writer()', '75dfe4ee16d228e014b5f431a876dd0b', false),
    ('public._assert_asaas_admin_executor()', '673a7118ec2e51728ee4a22bc0ae7d31', false),
    ('public._guard_store_charge_financial_projection()', 'c6a99c0c4ecd780847007bd7eafe1446', false),
    ('public._guard_asaas_order_payer_association()', '8517e18482deafe7acc1c2a1f94d301f', false),
    ('public._lock_asaas_customer_scope(uuid,uuid,text,uuid)', '67dd7f3a1c627cb4f309139b20bda341', true),
    ('public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'f553768beea2b8da801b66ddb745bc81', true))
SELECT c.id, c.ok FROM (VALUES
  ('P01 protecoes e funcoes das migrations 0098, 0099 e 0100 presentes, com o corpo homologado e o mesmo dono',
    (SELECT NOT EXISTS (SELECT 1 FROM shared e WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig)
        AND md5(p.prosrc) = e.src_md5 AND p.prosecdef = e.secdef AND p.proowner = (SELECT oid FROM owner))))),
  ('P02 nenhum objeto da migration 0101 existe (tabela e nove funcoes)',
    (SELECT to_regclass('public.asaas_charge_send_authorizations') IS NULL
        AND NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN (
              '_guard_asaas_charge_send_auth','prepare_asaas_homologation_order','admin_authorize_asaas_charge_send',
              'recover_asaas_charge_reservation','claim_asaas_charge_send','record_asaas_charge_unknown','record_asaas_charge_rejected',
              'complete_asaas_charge_send','record_asaas_charge_bank_slip')))),
  ('P03 um unico dono: cobrancas, associacoes, eventos financeiros, subcontas e pedidos',
    (SELECT NOT EXISTS (SELECT 1 FROM pg_class WHERE relowner <> (SELECT oid FROM owner) AND oid IN ('public.orders'::regclass,
        'public.store_asaas_accounts'::regclass, 'public.asaas_order_payer_associations'::regclass, 'public.asaas_financial_webhook_events'::regclass)))),
  ('P04 gatilhos das fases anteriores ativos e na quantidade homologada (7, 4 e 4)',
    (SELECT (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.store_charges'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 7
        AND (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_order_payer_associations'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 4
        AND (SELECT count(*) FROM pg_trigger g WHERE g.tgrelid = 'public.asaas_financial_webhook_events'::regclass AND NOT g.tgisinternal AND g.tgenabled = 'O') = 4)),
  ('P05 pedidos aceitam o pedido sintetico: colunas usadas existem e o nome vazio e permitido',
    (SELECT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'orders'
               AND column_name IN ('store_owner_id','customer_name','total_amount','subtotal','delivery_fee','status','payment_status','order_source','is_guest_order','notes','customer_id')) = 11
        AND NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.orders'::regclass AND contype = 'c' AND pg_get_constraintdef(oid) ~ 'customer_name'))),
  ('P06 pagador de homologacao vinculado, sem perfil comercial, na subconta Sandbox ativa da loja de homologacao',
    (SELECT EXISTS (SELECT 1 FROM public.store_asaas_customers c JOIN public.store_asaas_accounts a ON a.id = c.store_asaas_account_id
        WHERE c.id = 'dc04f1b8-e19b-4695-95da-5336f4fb8650' AND c.store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0' AND c.environment = 'sandbox'
          AND c.reservation_state = 'linked' AND c.asaas_customer_id ~ '^cus_[A-Za-z0-9]+$' AND c.customer_profile_id IS NULL
          AND a.status = 'active' AND a.environment = 'sandbox' AND a.asaas_account_id = '111ce0e7-8dd0-4348-97bd-4b25add64fb0'))),
  ('P07 contagens operacionais: 0 cobrancas, 0 associacoes, 0 eventos financeiros, 0 autorizacoes de pagador disponiveis',
    (SELECT (SELECT count(*) FROM public.store_charges) = 0 AND (SELECT count(*) FROM public.asaas_order_payer_associations) = 0
        AND (SELECT count(*) FROM public.asaas_financial_webhook_events) = 0
        AND (SELECT count(*) FROM public.asaas_customer_send_authorizations WHERE enabled AND consumed_at IS NULL AND expires_at > now()) = 0)),
  ('P08 caminho da API: authenticator assume service_role e authenticated; nenhum e superusuario',
    (SELECT pg_has_role('authenticator', 'service_role', 'SET') AND pg_has_role('authenticator', 'authenticated', 'SET')
        AND NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname IN ('authenticator','service_role','authenticated') AND rolsuper)))
) c(id, ok) ORDER BY c.id;
