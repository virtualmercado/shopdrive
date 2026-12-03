-- ShopDrive + Asaas — Phase 6.1: FEASIBILITY PROOF ONLY (not a migration, never applied to the real database).
-- Compensating controls for the two platform-managed maintenance login roles, whose privileges a migration
-- may not change. This file names those roles in comments only: it has no statement that grants to, revokes
-- from, alters or drops them.
--
-- Identity rule used everywhere below (nothing a session can forge):
--   current_user  = role whose privileges the statement runs with (the function owner inside SECURITY DEFINER);
--   session_user  = login role of the connection (cannot be changed without superuser);
--   role setting  = value installed by SET ROLE / set_config('role', ...), accepted by PostgreSQL only when the
--                   login role is a member of the target role; unchanged by SECURITY DEFINER.
--   origin        = the role setting when one is installed, otherwise session_user.
-- Request headers, JWT claims and any other custom setting are never read.

CREATE TABLE public.poc_charges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE,
  value numeric NOT NULL,
  reserved_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON public.poc_charges FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.poc_charges TO service_role;
ALTER TABLE public.poc_charges ENABLE ROW LEVEL SECURITY;

-- Origin of the running statement. Internal: only ever reached with the owner's privileges.
CREATE FUNCTION public._asaas_financial_origin() RETURNS name
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT CASE WHEN coalesce(current_setting('role', true), '') IN ('', 'none')
              THEN session_user ELSE current_setting('role', true)::name END
$$;
REVOKE ALL ON FUNCTION public._asaas_financial_origin() FROM PUBLIC, anon, authenticated, service_role;

-- 1. Direct writes: the statement must run with the table owner's privileges (i.e. inside one of the owner's
--    SECURITY DEFINER functions, or the owner itself) AND originate from service_role, the owner or a superuser.
CREATE FUNCTION public._guard_asaas_financial_writer() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, public AS $$
DECLARE v_owner name; v_origin name;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_class c JOIN pg_roles r ON r.oid = c.relowner WHERE c.oid = TG_RELID;
  IF current_user <> v_owner THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  v_origin := public._asaas_financial_origin();
  IF v_origin <> 'service_role' AND v_origin <> v_owner
     AND NOT coalesce((SELECT rolsuper FROM pg_roles WHERE rolname = v_origin), false) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  IF TG_LEVEL = 'STATEMENT' THEN RETURN NULL; END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_asaas_financial_writer() FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER trg_poc_charges_writer_row BEFORE INSERT OR UPDATE OR DELETE ON public.poc_charges
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER trg_poc_charges_writer_stmt BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.poc_charges
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_financial_writer();

-- 2. Operational execution: holding EXECUTE is not enough; the origin must be service_role (or the owner/superuser).
CREATE FUNCTION public._assert_asaas_financial_executor() RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, public AS $$
DECLARE v_origin name := public._asaas_financial_origin();
BEGIN
  IF v_origin <> 'service_role' AND v_origin <> current_user
     AND NOT coalesce((SELECT rolsuper FROM pg_roles WHERE rolname = v_origin), false) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED' USING ERRCODE = '42501';
  END IF;
END; $$;
REVOKE ALL ON FUNCTION public._assert_asaas_financial_executor() FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.poc_reserve_charge(p_actor uuid, p_order_id uuid, p_value numeric) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_id uuid;
BEGIN
  PERFORM public._assert_asaas_financial_executor();  -- current_user here is the function owner
  INSERT INTO public.poc_charges(order_id, value, reserved_by) VALUES (p_order_id, p_value, p_actor) RETURNING id INTO v_id;
  RETURN jsonb_build_object('state', 'reserved', 'chargeId', v_id);
END; $$;
REVOKE ALL ON FUNCTION public.poc_reserve_charge(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.poc_reserve_charge(uuid, uuid, numeric) TO service_role;

CREATE FUNCTION public.poc_get_charge(p_order_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  PERFORM public._assert_asaas_financial_executor();
  RETURN coalesce((SELECT jsonb_build_object('state', 'found', 'chargeId', id) FROM public.poc_charges WHERE order_id = p_order_id),
                  jsonb_build_object('state', 'none'));
END; $$;
REVOKE ALL ON FUNCTION public.poc_get_charge(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.poc_get_charge(uuid) TO service_role;

-- 3. Fail closed inside the same transaction, by behaviour instead of by grant: the migration owner assumes each
--    maintenance role that exists (it is a member of both; the roles themselves are not modified) and the
--    migration is refused unless a direct write and both operational calls are denied.
DO $$
DECLARE v_role name; v_ok boolean;
BEGIN
  FOR v_role IN SELECT rolname FROM pg_roles WHERE rolname ~ '^sandbox_exec(_[a-z0-9]+)?$'
                  AND pg_has_role(current_user, oid, 'SET') LOOP
    EXECUTE format('SET LOCAL ROLE %I', v_role);
    BEGIN
      v_ok := false;
      BEGIN
        INSERT INTO public.poc_charges(order_id, value, reserved_by) VALUES (gen_random_uuid(), 10, gen_random_uuid());
      EXCEPTION WHEN insufficient_privilege THEN v_ok := true; END;
      IF NOT v_ok THEN RAISE EXCEPTION 'ASAAS_PHASE61_MAINTENANCE_WRITE_NOT_BLOCKED' USING ERRCODE = '55000'; END IF;
      v_ok := false;
      BEGIN
        PERFORM public.poc_reserve_charge(gen_random_uuid(), gen_random_uuid(), 10);
      EXCEPTION WHEN insufficient_privilege THEN v_ok := true; END;
      IF NOT v_ok THEN RAISE EXCEPTION 'ASAAS_PHASE61_MAINTENANCE_EXECUTION_NOT_BLOCKED' USING ERRCODE = '55000'; END IF;
      v_ok := false;
      BEGIN
        PERFORM public.poc_get_charge(gen_random_uuid());
      EXCEPTION WHEN insufficient_privilege THEN v_ok := true; END;
      IF NOT v_ok THEN RAISE EXCEPTION 'ASAAS_PHASE61_MAINTENANCE_EXECUTION_NOT_BLOCKED' USING ERRCODE = '55000'; END IF;
    EXCEPTION WHEN OTHERS THEN
      RESET ROLE; RAISE;
    END;
    RESET ROLE;
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.poc_charges) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_MAINTENANCE_WRITE_NOT_BLOCKED' USING ERRCODE = '55000';
  END IF;
END $$;
