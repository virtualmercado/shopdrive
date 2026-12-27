CREATE OR REPLACE FUNCTION public.admin_list_subscribers(p_search text DEFAULT NULL::text, p_plan text DEFAULT 'all'::text, p_status text DEFAULT 'all'::text, p_contact text DEFAULT 'all'::text, p_date_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_date_to timestamp with time zone DEFAULT NULL::timestamp with time zone, p_products text DEFAULT 'all'::text, p_setup text DEFAULT 'all'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_search text := nullif(btrim(coalesce(p_search,'')),'');
  v_digits text := regexp_replace(coalesce(p_search,''), '\D', '', 'g');
  v_result jsonb;
BEGIN
  PERFORM public.assert_caller_is_admin();
  p_limit := least(greatest(coalesce(p_limit,50),1), 5000);
  p_offset := greatest(coalesce(p_offset,0),0);

  WITH base AS (
    SELECT p.id, p.store_name, p.full_name, p.store_slug, p.account_status, p.created_at,
           p.cpf_cnpj, p.address, p.address_number, p.address_complement, p.address_neighborhood,
           p.address_city, p.address_state, p.address_zip_code,
           nullif(btrim(u.email::text),'') AS account_email,
           nullif(btrim(p.email),'') AS profile_email,
           nullif(btrim(p.phone),'') AS phone,
           nullif(btrim(p.whatsapp_number),'') AS whatsapp,
           ms.plan_id AS ms_plan, ms.status AS ms_status, ms.downgrade_reason AS ms_reason,
           inv.status AS inv_status, inv.plan AS inv_plan,
           (SELECT count(*) FROM products pr WHERE pr.user_id = p.id) AS product_count,
           sos.classification, sos.progress_percent
    FROM profiles p
    LEFT JOIN auth.users u ON u.id = p.id
    LEFT JOIN LATERAL (SELECT plan_id, status, downgrade_reason FROM master_subscriptions m
                       WHERE m.user_id = p.id ORDER BY created_at DESC LIMIT 1) ms ON true
    LEFT JOIN LATERAL (SELECT status, plan FROM invoices i
                       WHERE i.subscriber_id = p.id ORDER BY created_at DESC LIMIT 1) inv ON true
    LEFT JOIN store_onboarding_state sos ON sos.store_id = p.id
    WHERE p.store_slug IS NOT NULL
  ), derived AS (
    SELECT b.*,
      CASE
        WHEN b.ms_plan IS NULL OR b.ms_plan = 'gratis'
             OR (b.ms_status = 'cancelled' AND b.ms_reason = 'payment_failed') THEN 'free'
        WHEN b.ms_status = 'active' THEN 'active'
        WHEN b.ms_status = 'past_due' THEN 'past_due'
        WHEN b.ms_status = 'pending' THEN 'pending'
        ELSE 'inactive' END AS sub0,
      CASE
        WHEN b.ms_plan IS NULL OR b.ms_plan = 'gratis'
             OR (b.ms_status = 'cancelled' AND b.ms_reason = 'payment_failed') THEN 'gratis'
        ELSE b.ms_plan END AS plan0
    FROM base b
  ), derived2 AS (
    SELECT d.*,
      CASE WHEN d.inv_status = 'paid' AND d.sub0 NOT IN ('active','pending','past_due') THEN 'active'
           WHEN d.inv_status = 'pending' AND d.sub0 IN ('inactive','free') THEN 'pending'
           ELSE d.sub0 END AS subscription_status,
      CASE WHEN d.inv_status = 'paid' AND d.sub0 NOT IN ('active','pending','past_due') AND d.inv_plan IS NOT NULL THEN d.inv_plan
           ELSE d.plan0 END AS plan_code,
      coalesce(d.account_email, d.profile_email) IS NOT NULL AS has_email,
      coalesce(d.whatsapp, d.phone) IS NOT NULL AS has_phone,
      CASE WHEN d.classification IS NULL THEN NULL
           WHEN d.classification = 'STORE_READY' THEN 'ready' ELSE 'incomplete' END AS setup_status
    FROM derived d
  ), final AS (
    SELECT x.*,
      CASE WHEN x.account_status IN ('excluida','exclusao_solicitada','bloqueado','suspenso') THEN x.account_status
           WHEN x.subscription_status IN ('pending','past_due') THEN 'pending'
           WHEN x.subscription_status = 'active' THEN 'active'
           ELSE 'inactive' END AS filter_status
    FROM derived2 x
  ), pre AS (
    SELECT * FROM final f
    WHERE (v_search IS NULL
           OR f.store_name ILIKE '%'||v_search||'%'
           OR f.full_name ILIKE '%'||v_search||'%'
           OR f.store_slug ILIKE '%'||v_search||'%'
           OR f.account_email ILIKE '%'||v_search||'%'
           OR f.profile_email ILIKE '%'||v_search||'%'
           OR (length(v_digits) >= 4 AND (
                regexp_replace(coalesce(f.phone,''),'\D','','g') LIKE '%'||v_digits||'%'
             OR regexp_replace(coalesce(f.whatsapp,''),'\D','','g') LIKE '%'||v_digits||'%')))
      AND (coalesce(p_plan,'all') = 'all' OR f.plan_code = p_plan)
      AND (p_date_from IS NULL OR f.created_at >= p_date_from)
      AND (p_date_to IS NULL OR f.created_at <= p_date_to)
      AND (CASE coalesce(p_contact,'all')
             WHEN 'with_email' THEN f.has_email
             WHEN 'without_email' THEN NOT f.has_email
             WHEN 'with_phone' THEN f.has_phone
             WHEN 'without_phone' THEN NOT f.has_phone
             WHEN 'with_both' THEN f.has_email AND f.has_phone
             ELSE true END)
      AND (CASE coalesce(p_products,'all')
             WHEN 'none' THEN f.product_count = 0
             WHEN '1_20' THEN f.product_count BETWEEN 1 AND 20
             WHEN '21_150' THEN f.product_count BETWEEN 21 AND 150
             WHEN 'over_150' THEN f.product_count > 150
             ELSE true END)
      AND (CASE coalesce(p_setup,'all')
             WHEN 'ready' THEN f.setup_status = 'ready'
             WHEN 'incomplete' THEN f.setup_status = 'incomplete'
             ELSE true END)
  ), filtered AS (
    SELECT * FROM pre WHERE coalesce(p_status,'all') = 'all' OR filter_status = p_status
  )
  SELECT jsonb_build_object(
    'total', (SELECT count(*) FROM filtered),
    'counts', (SELECT coalesce(jsonb_object_agg(filter_status, c), '{}'::jsonb)
               FROM (SELECT filter_status, count(*) c FROM pre GROUP BY 1) s),
    'counts_all', (SELECT count(*) FROM pre),
    'rows', coalesce((SELECT jsonb_agg(to_jsonb(r)) FROM (
       SELECT id, store_name, full_name, store_slug, account_status, created_at, cpf_cnpj,
              address, address_number, address_complement, address_neighborhood,
              address_city, address_state, address_zip_code,
              account_email, profile_email, phone, whatsapp,
              plan_code, subscription_status, filter_status, product_count,
              setup_status, progress_percent
       FROM filtered ORDER BY created_at DESC, id DESC
       LIMIT p_limit OFFSET p_offset) r), '[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END;
$function$;

-- Read-only Master projection: no financial status is persisted or changed.
CREATE OR REPLACE FUNCTION public.admin_invoice_indicator_status(
 p_status text, p_due timestamptz, p_collectible boolean, p_now timestamptz
) RETURNS text LANGUAGE sql IMMUTABLE SET search_path=public AS $$
 SELECT CASE WHEN p_status NOT IN ('pending','overdue') THEN p_status
   WHEN NOT coalesce(p_collectible,false) OR p_due IS NULL THEN 'reconciliation'
   WHEN p_due < p_now THEN 'overdue' ELSE 'pending' END
$$;
REVOKE ALL ON FUNCTION public.admin_invoice_indicator_status(text,timestamptz,boolean,timestamptz) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_invoice_indicator_status(text,timestamptz,boolean,timestamptz) TO authenticated,service_role;

CREATE OR REPLACE FUNCTION public.admin_get_invoice_indicators(
 p_status text DEFAULT 'all', p_search text DEFAULT NULL,
 p_month_start timestamptz DEFAULT date_trunc('month',now()),
 p_month_end timestamptz DEFAULT date_trunc('month',now())+interval '1 month',
 p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $$
DECLARE v_result jsonb;
BEGIN
 IF NOT (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'financeiro')) THEN
   RAISE EXCEPTION 'Access denied' USING ERRCODE='42501';
 END IF;
 WITH classified AS (
 SELECT i.*, jsonb_build_object('store_name',p.store_name,'email',p.email) AS profiles,
 public.admin_invoice_indicator_status(i.status,i.due_date,
   m.id IS NOT NULL AND m.user_id=i.subscriber_id AND m.plan_id=i.plan
   AND m.status IN ('active','pending','past_due') AND NOT coalesce(m.no_charge,false)
   AND m.id=(SELECT x.id FROM master_subscriptions x WHERE x.user_id=i.subscriber_id ORDER BY x.created_at DESC,x.id DESC LIMIT 1)
   AND nullif(btrim(i.mp_payment_id),'') IS NOT NULL AND i.amount>0
   AND i.reference_period_end IS NOT NULL AND m.current_period_start IS NOT NULL
   AND i.reference_period_end > (m.current_period_start AT TIME ZONE 'UTC')::date
   AND NOT EXISTS(SELECT 1 FROM master_subscription_payments pay WHERE pay.user_id=i.subscriber_id
      AND pay.gateway_payment_id=i.mp_payment_id AND pay.status IN ('paid','approved','refunded')),
   now()) AS display_status
 FROM invoices i LEFT JOIN profiles p ON p.id=i.subscriber_id
 LEFT JOIN master_subscriptions m ON m.id=i.subscription_id
 ), filtered AS (
 SELECT * FROM classified c WHERE
 (coalesce(p_status,'all')='all' OR (c.display_status=p_status AND (p_status<>'paid' OR (c.paid_at>=p_month_start AND c.paid_at<=p_month_end))))
 AND (nullif(btrim(p_search),'') IS NULL OR c.profiles->>'store_name' ILIKE '%'||btrim(p_search)||'%'
 OR c.profiles->>'email' ILIKE '%'||btrim(p_search)||'%')
 )
 SELECT jsonb_build_object(
 'invoices',coalesce((SELECT jsonb_agg(to_jsonb(r)) FROM (SELECT * FROM filtered ORDER BY created_at DESC,id DESC LIMIT least(greatest(coalesce(p_limit,50),1),5000) OFFSET greatest(coalesce(p_offset,0),0)) r),'[]'::jsonb),
 'totalInvoices',(SELECT count(*) FROM filtered),
 'totalMRR',(SELECT coalesce(sum(amount),0) FROM classified WHERE status='paid' AND created_at>=p_month_start AND created_at<=p_month_end),
 'totalReceived',(SELECT coalesce(sum(amount),0) FROM classified WHERE status='paid' AND paid_at>=p_month_start AND paid_at<=p_month_end),
 'paidCount',(SELECT count(*) FROM classified WHERE status='paid' AND paid_at>=p_month_start AND paid_at<=p_month_end),
 'pendingCount',(SELECT count(*) FROM classified WHERE display_status='pending'),
 'overdueCount',(SELECT count(*) FROM classified WHERE display_status='overdue'),
 'reconciliationCount',(SELECT count(*) FROM classified WHERE display_status='reconciliation')
 ) INTO v_result;
 RETURN v_result;
END $$;
REVOKE ALL ON FUNCTION public.admin_get_invoice_indicators(text,text,timestamptz,timestamptz,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_get_invoice_indicators(text,text,timestamptz,timestamptz,integer,integer) TO authenticated,service_role;
