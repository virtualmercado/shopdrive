-- ShopDrive + Asaas — Phase 6.1: structural hardening of public.store_charges.
-- PROPOSAL FOR REVIEW. Not applied. Complements 0092/0096/0097 without rewriting them.
-- Definitive text with compensating controls: the platform-managed maintenance roles keep the privileges the
-- platform gives them (this file never grants to, revokes from, alters or drops them); what they can effectively
-- do on the two financial tables and the two functions is refused by the structures themselves (sections 6b, 7, 8)
-- and proven by behaviour inside this same transaction (section 11).
-- Additive: no table, column or row is removed. Three superseded indexes/constraints are
-- replaced by strictly stronger ones (see "REPLACED" notes). No external call, no
-- operational authorization, no send claim, no transport.

-- 0. Precondition: this hardening was designed for the still-empty charges table.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM public.store_charges) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_REQUIRES_EMPTY_STORE_CHARGES' USING ERRCODE = '55000';
  END IF;
END $$;

-- 1. Referenced keys needed by the composite foreign keys (uniqueness only; no rule change).
CREATE UNIQUE INDEX IF NOT EXISTS orders_id_store_owner_key ON public.orders (id, store_owner_id);
ALTER TABLE public.store_asaas_customers
  ADD CONSTRAINT store_asaas_customers_id_tenant_account_key UNIQUE (id, store_id, environment, store_asaas_account_id);

-- 2. New columns (table is empty, so NOT NULL needs no backfill).
ALTER TABLE public.store_charges
  ADD COLUMN store_asaas_account_id uuid NOT NULL,
  ADD COLUMN reservation_state text NOT NULL DEFAULT 'reserved',
  ADD COLUMN attempt_token uuid,
  ADD COLUMN lease_expires_at timestamptz,
  ADD COLUMN send_started_at timestamptz,
  ADD COLUMN reserved_by uuid NOT NULL,
  ADD COLUMN original_value numeric NOT NULL,
  ADD COLUMN original_due_date date NOT NULL,
  ADD COLUMN currency text NOT NULL DEFAULT 'BRL';
ALTER TABLE public.store_charges ALTER COLUMN store_asaas_customer_id SET NOT NULL;

COMMENT ON COLUMN public.store_charges.reservation_state IS 'Internal operational state of the local reservation/attempt (reserved, sending, unknown, linked, blocked). Never derived from the provider.';
COMMENT ON COLUMN public.store_charges.status IS 'Financial situation projected from official provider status once linked; stays creating until then.';
COMMENT ON COLUMN public.store_charges.provider_status IS 'Official provider status text, stored as received.';
COMMENT ON COLUMN public.store_charges.original_value IS 'Amount authorized at reservation, taken by the backend from the order. Immutable.';
COMMENT ON COLUMN public.store_charges.original_due_date IS 'Due date authorized at reservation. Immutable.';

-- 3. Tenant integrity: store + environment + subaccount + payer + order.
-- REPLACED store_charges_order_id_fkey (order only) by an order+store key: same RESTRICT, plus tenant binding.
ALTER TABLE public.store_charges DROP CONSTRAINT store_charges_order_id_fkey;
ALTER TABLE public.store_charges
  ADD CONSTRAINT store_charges_order_store_fkey FOREIGN KEY (order_id, store_id)
    REFERENCES public.orders (id, store_owner_id) ON DELETE RESTRICT;
-- REPLACED store_charges_asaas_customer_tenant_fkey (payer+store+environment) by the same key plus subaccount.
ALTER TABLE public.store_charges DROP CONSTRAINT store_charges_asaas_customer_tenant_fkey;
ALTER TABLE public.store_charges
  ADD CONSTRAINT store_charges_payer_tenant_account_fkey
    FOREIGN KEY (store_asaas_customer_id, store_id, environment, store_asaas_account_id)
    REFERENCES public.store_asaas_customers (id, store_id, environment, store_asaas_account_id) ON DELETE RESTRICT,
  ADD CONSTRAINT store_charges_account_tenant_fkey
    FOREIGN KEY (store_asaas_account_id, store_id, environment)
    REFERENCES public.store_asaas_accounts (id, store_id, environment) ON DELETE RESTRICT;

-- 4. Exact money, lifecycle and attempt evidence.
ALTER TABLE public.store_charges
  ADD CONSTRAINT store_charges_value_exact_check CHECK (value BETWEEN 0.01 AND 99999999.99 AND value = round(value, 2)),
  ADD CONSTRAINT store_charges_original_value_exact_check CHECK (original_value BETWEEN 0.01 AND 99999999.99 AND original_value = round(original_value, 2)),
  ADD CONSTRAINT store_charges_net_value_exact_check CHECK (net_value IS NULL OR (net_value BETWEEN 0 AND 99999999.99 AND net_value = round(net_value, 2))),
  ADD CONSTRAINT store_charges_fee_amount_exact_check CHECK (fee_amount IS NULL OR (fee_amount BETWEEN 0 AND 99999999.99 AND fee_amount = round(fee_amount, 2))),
  ADD CONSTRAINT store_charges_split_value_exact_check CHECK (split_value IS NULL OR (split_value BETWEEN 0 AND 99999999.99 AND split_value = round(split_value, 2))),
  ADD CONSTRAINT store_charges_currency_check CHECK (currency = 'BRL'),
  -- No change of amount or due date exists in this phase; a future, specific and auditable mechanism must replace this rule.
  ADD CONSTRAINT store_charges_authorized_terms_check CHECK (value = original_value AND due_date = original_due_date),
  ADD CONSTRAINT store_charges_reservation_state_check CHECK (reservation_state IN ('reserved','sending','unknown','linked','blocked')),
  ADD CONSTRAINT store_charges_payment_id_format_check CHECK (asaas_payment_id IS NULL OR asaas_payment_id ~ '^pay_[A-Za-z0-9]{6,64}$'),
  ADD CONSTRAINT store_charges_lifecycle_check CHECK (
    (reservation_state = 'linked' AND asaas_payment_id IS NOT NULL AND send_started_at IS NOT NULL AND status NOT IN ('creating','failed'))
    OR (reservation_state IN ('reserved','sending','unknown','blocked') AND asaas_payment_id IS NULL AND status = 'creating')),
  ADD CONSTRAINT store_charges_attempt_check CHECK (
    reservation_state NOT IN ('reserved','sending','unknown') OR (attempt_token IS NOT NULL AND lease_expires_at IS NOT NULL)),
  ADD CONSTRAINT store_charges_send_check CHECK (
    (reservation_state NOT IN ('sending','unknown') OR send_started_at IS NOT NULL)
    AND (reservation_state <> 'reserved' OR send_started_at IS NULL)),
  ADD CONSTRAINT store_charges_error_check CHECK (
    last_error_code IS NULL OR last_error_code IN ('RESULT_UNKNOWN','IDENTITY_CONFLICT','MULTIPLE_MATCHES','NO_MATCH','PERSISTENCE_FAILED','PROVIDER_REJECTED'));

-- 5. Exactly one Asaas charge per store, environment and order, whatever its financial situation.
-- REPLACED idx_store_charges_one_active_per_order: it ignored overdue/failed/cancelled/refunded and had no
-- store/environment. No re-issue is authorized in this phase, so the key has no state predicate at all;
-- any future replacement of charges needs its own specific implementation.
DROP INDEX public.idx_store_charges_one_active_per_order;
CREATE UNIQUE INDEX idx_store_charges_one_per_order
  ON public.store_charges (store_id, environment, order_id);
-- REPLACED idx_store_charges_asaas_payment_env by a global key: a provider payment id can never be
-- attached to a second row, in any environment.
DROP INDEX public.idx_store_charges_asaas_payment_env;
CREATE UNIQUE INDEX idx_store_charges_payment_id_global
  ON public.store_charges (asaas_payment_id) WHERE asaas_payment_id IS NOT NULL;
CREATE UNIQUE INDEX idx_store_charges_attempt
  ON public.store_charges (attempt_token) WHERE attempt_token IS NOT NULL;
-- Indexes serving the foreign keys (REPLACED idx_store_charges_order_history by a prefix-compatible one).
DROP INDEX public.idx_store_charges_order_history;
CREATE INDEX idx_store_charges_order_store_history ON public.store_charges (order_id, store_id, created_at DESC);
CREATE INDEX idx_store_charges_payer ON public.store_charges (store_asaas_customer_id, store_id, environment, store_asaas_account_id);
CREATE INDEX idx_store_charges_account ON public.store_charges (store_asaas_account_id, store_id, environment);
CREATE INDEX idx_store_charges_profile ON public.store_charges (customer_profile_id) WHERE customer_profile_id IS NOT NULL;

-- 5b. Explicit payer association for visitor orders (point 3 of the review).
-- A visitor order carries no fiscal identity, so "no customer" on both sides proves nothing. Such an order
-- can only be charged when an explicit, immutable association exists here. In this phase the table accepts
-- only the homologation store, Sandbox and the single homologation payer, and NOTHING can write to it:
-- no function exists and service_role holds no INSERT. It stays empty until a future, specific administrative
-- mechanism (validated Master identity, authoritative authorized_by) is implemented in its own phase.
CREATE TABLE public.asaas_order_payer_associations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL,
  environment text NOT NULL,
  store_asaas_account_id uuid NOT NULL,
  store_asaas_customer_id uuid NOT NULL,
  order_id uuid NOT NULL,
  authorized_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT asaas_order_payer_associations_order_key UNIQUE (store_id, environment, order_id),
  CONSTRAINT asaas_order_payer_associations_homologation_check CHECK (
    environment = 'sandbox'
    AND store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'::uuid
    AND store_asaas_customer_id = 'dc04f1b8-e19b-4695-95da-5336f4fb8650'::uuid),
  CONSTRAINT asaas_order_payer_associations_order_fkey FOREIGN KEY (order_id, store_id)
    REFERENCES public.orders (id, store_owner_id) ON DELETE RESTRICT,
  CONSTRAINT asaas_order_payer_associations_payer_fkey
    FOREIGN KEY (store_asaas_customer_id, store_id, environment, store_asaas_account_id)
    REFERENCES public.store_asaas_customers (id, store_id, environment, store_asaas_account_id) ON DELETE RESTRICT
);
-- service_role is revoked explicitly: the schema's default privileges would otherwise give it full access.
REVOKE ALL ON public.asaas_order_payer_associations FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.asaas_order_payer_associations TO service_role;
ALTER TABLE public.asaas_order_payer_associations ENABLE ROW LEVEL SECURITY;
CREATE INDEX idx_asaas_order_payer_associations_order ON public.asaas_order_payer_associations (order_id, store_id);
CREATE INDEX idx_asaas_order_payer_associations_payer
  ON public.asaas_order_payer_associations (store_asaas_customer_id, store_id, environment, store_asaas_account_id);

CREATE OR REPLACE FUNCTION public._guard_asaas_order_payer_association()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE o_customer uuid; c public.store_asaas_customers%ROWTYPE;
BEGIN
  IF TG_OP <> 'INSERT' THEN
    RAISE EXCEPTION 'ASAAS_ORDER_PAYER_ASSOCIATION_IMMUTABLE' USING ERRCODE = '42501';
  END IF;
  SELECT customer_id INTO o_customer FROM public.orders WHERE id = NEW.order_id AND store_owner_id = NEW.store_id FOR UPDATE;
  IF NOT FOUND OR o_customer IS NOT NULL THEN  -- only a visitor order of this store
    RAISE EXCEPTION 'ASAAS_ORDER_PAYER_ASSOCIATION_INVALID' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers WHERE id = NEW.store_asaas_customer_id FOR SHARE;
  IF NOT FOUND OR c.customer_profile_id IS NOT NULL  -- only a linked payer without commercial profile
     OR c.reservation_state <> 'linked' OR nullif(btrim(c.asaas_customer_id), '') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_ORDER_PAYER_ASSOCIATION_INVALID' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_asaas_order_payer_association() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER trg_asaas_order_payer_association
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_order_payer_associations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_order_payer_association();
CREATE OR REPLACE FUNCTION public._block_asaas_financial_truncate()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
  RAISE EXCEPTION 'ASAAS_FINANCIAL_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
END; $$;
REVOKE ALL ON FUNCTION public._block_asaas_financial_truncate() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER trg_asaas_order_payer_association_no_truncate
  BEFORE TRUNCATE ON public.asaas_order_payer_associations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- 6. Immutability, state transitions and history.
CREATE OR REPLACE FUNCTION public._guard_store_charge_integrity()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE o_store uuid; o_customer uuid; c public.store_asaas_customers%ROWTYPE;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.provider IS DISTINCT FROM 'asaas' OR NEW.reservation_state <> 'reserved' OR NEW.status <> 'creating'
       OR NEW.value IS DISTINCT FROM NEW.original_value OR NEW.due_date IS DISTINCT FROM NEW.original_due_date
       OR NEW.provider_status IS NOT NULL OR NEW.confirmed_at IS NOT NULL OR NEW.settled_at IS NOT NULL OR NEW.cancelled_at IS NOT NULL
       OR NEW.net_value IS NOT NULL OR NEW.fee_amount IS NOT NULL OR NEW.split_value IS NOT NULL
       OR NEW.lease_expires_at IS NULL OR NEW.lease_expires_at <= clock_timestamp()
       -- Complements the Phase 1 trigger: a supplied reference must be this row's own opaque reference.
       OR (NEW.external_reference IS NOT NULL AND NEW.external_reference <> 'sd_charge_' || NEW.id::text) THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_RESERVATION' USING ERRCODE = '22023';
    END IF;
    SELECT store_owner_id, customer_id INTO o_store, o_customer FROM public.orders WHERE id = NEW.order_id FOR UPDATE;
    IF NOT FOUND OR o_store IS DISTINCT FROM NEW.store_id THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO c FROM public.store_asaas_customers WHERE id = NEW.store_asaas_customer_id FOR SHARE;
    IF NOT FOUND OR c.store_id IS DISTINCT FROM NEW.store_id OR c.environment IS DISTINCT FROM NEW.environment
       OR c.store_asaas_account_id IS DISTINCT FROM NEW.store_asaas_account_id THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_PAYER_SCOPE_BLOCKED' USING ERRCODE = '42501';
    END IF;
    IF c.reservation_state <> 'linked' OR nullif(btrim(c.asaas_customer_id), '') IS NULL THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_PAYER_NOT_LINKED' USING ERRCODE = '42501';
    END IF;
    -- The payer must be the identity the order itself carries; nothing sent by a browser is evidence.
    IF o_customer IS DISTINCT FROM c.customer_profile_id OR NEW.customer_profile_id IS DISTINCT FROM o_customer THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_PAYER_ORDER_MISMATCH' USING ERRCODE = '42501';
    END IF;
    -- A visitor order proves no identity by itself: it needs its explicit association to this exact payer.
    IF o_customer IS NULL AND NOT EXISTS (
         SELECT 1 FROM public.asaas_order_payer_associations a
         WHERE a.store_id = NEW.store_id AND a.environment = NEW.environment AND a.order_id = NEW.order_id
           AND a.store_asaas_customer_id = NEW.store_asaas_customer_id
           AND a.store_asaas_account_id = NEW.store_asaas_account_id) THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_GUEST_IDENTITY_NOT_PROVEN' USING ERRCODE = '42501';
    END IF;
    -- No re-issue in this phase (message for the caller; the unique key above is the structural guarantee).
    IF EXISTS (SELECT 1 FROM public.store_charges
               WHERE store_id = NEW.store_id AND environment = NEW.environment AND order_id = NEW.order_id) THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_REPLACEMENT_NOT_AVAILABLE' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  IF ROW(NEW.id, NEW.store_id, NEW.environment, NEW.store_asaas_account_id, NEW.store_asaas_customer_id, NEW.order_id,
         NEW.provider, NEW.billing_type, NEW.original_value, NEW.original_due_date, NEW.currency, NEW.reserved_by, NEW.created_at)
     IS DISTINCT FROM
     ROW(OLD.id, OLD.store_id, OLD.environment, OLD.store_asaas_account_id, OLD.store_asaas_customer_id, OLD.order_id,
         OLD.provider, OLD.billing_type, OLD.original_value, OLD.original_due_date, OLD.currency, OLD.reserved_by, OLD.created_at)
     OR (OLD.asaas_payment_id IS NOT NULL AND NEW.asaas_payment_id IS DISTINCT FROM OLD.asaas_payment_id)
     OR (OLD.send_started_at IS NOT NULL AND (NEW.send_started_at IS DISTINCT FROM OLD.send_started_at
                                              OR NEW.attempt_token IS DISTINCT FROM OLD.attempt_token))
     OR (OLD.confirmed_at IS NOT NULL AND NEW.confirmed_at IS DISTINCT FROM OLD.confirmed_at)
     OR (OLD.settled_at IS NOT NULL AND NEW.settled_at IS DISTINCT FROM OLD.settled_at)
     OR (OLD.cancelled_at IS NOT NULL AND NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_IDENTITY_IMMUTABLE' USING ERRCODE = '22023';
  END IF;

  IF NEW.customer_profile_id IS DISTINCT FROM OLD.customer_profile_id THEN
    -- Only the legitimate ON DELETE SET NULL of a deleted commercial profile.
    IF OLD.customer_profile_id IS NULL OR NEW.customer_profile_id IS NOT NULL
       OR EXISTS (SELECT 1 FROM public.customer_profiles WHERE id = OLD.customer_profile_id) THEN
      RAISE EXCEPTION 'ASAAS_CHARGE_PROFILE_REASSIGNMENT_BLOCKED' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.reservation_state <> OLD.reservation_state AND NOT (
       (OLD.reservation_state = 'reserved' AND NEW.reservation_state IN ('sending','blocked'))
    OR (OLD.reservation_state = 'sending'  AND NEW.reservation_state IN ('unknown','linked','blocked'))
    OR (OLD.reservation_state = 'unknown'  AND NEW.reservation_state IN ('linked','blocked'))) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_TRANSITION' USING ERRCODE = '22023';
  END IF;
  IF OLD.send_started_at IS NULL AND NEW.send_started_at IS NOT NULL AND NOT (
       OLD.reservation_state = 'reserved' AND NEW.reservation_state = 'sending'
       AND NEW.attempt_token IS NOT DISTINCT FROM OLD.attempt_token
       AND OLD.lease_expires_at > clock_timestamp()) THEN
    -- A stale or expired reservation can never start a send.
    RAISE EXCEPTION 'ASAAS_CHARGE_STALE_ATTEMPT' USING ERRCODE = '22023';
  END IF;
  -- Amount and due date never change, before, at or after linking (also enforced by store_charges_authorized_terms_check).
  IF NEW.value IS DISTINCT FROM OLD.value OR NEW.due_date IS DISTINCT FROM OLD.due_date
     OR NEW.value IS DISTINCT FROM OLD.original_value OR NEW.due_date IS DISTINCT FROM OLD.original_due_date THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_AUTHORIZED_TERMS_IMMUTABLE' USING ERRCODE = '22023';
  END IF;

  IF NEW.status <> OLD.status AND NOT (
       (OLD.status = 'creating'  AND NEW.status IN ('pending','viewed','overdue','confirmed','settled','cancelled'))
    OR (OLD.status = 'pending'   AND NEW.status IN ('viewed','overdue','confirmed','settled','cancelled'))
    OR (OLD.status = 'viewed'    AND NEW.status IN ('overdue','confirmed','settled','cancelled'))
    OR (OLD.status = 'overdue'   AND NEW.status IN ('confirmed','settled','cancelled'))
    OR (OLD.status = 'confirmed' AND NEW.status IN ('settled','refunded'))
    OR (OLD.status = 'settled'   AND NEW.status = 'refunded')
    -- The provider can restore a removed charge; it is still the order's only charge.
    OR (OLD.status = 'cancelled' AND NEW.status IN ('pending','overdue','confirmed','settled'))) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_TRANSITION' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_store_charge_integrity() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_store_charge_integrity
  BEFORE INSERT OR UPDATE OR DELETE ON public.store_charges
  FOR EACH ROW EXECUTE FUNCTION public._guard_store_charge_integrity();
CREATE TRIGGER trg_store_charges_no_truncate
  BEFORE TRUNCATE ON public.store_charges
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- 6b. Compensating controls: who is really executing.
-- Identity comes only from three things a session cannot forge:
--   current_user : the role whose privileges run the statement (the function owner inside SECURITY DEFINER);
--   session_user : the login role of the connection (only a superuser can change it);
--   role setting : the role installed by SET ROLE / set_config('role', ...), which PostgreSQL accepts only when
--                  the login role is a member of that role, and which SECURITY DEFINER does not change.
--   origin       : the installed role when there is one, otherwise session_user.
-- Accepted origins: (a) the API path, login role authenticator switched to service_role; (b) the administrative
-- exceptions, the owner of the tables or a superuser, either directly or acting as service_role.
-- Function arguments, request headers, JWT claims and custom settings are never read.

-- Control A. Direct writes on the two financial tables. SECURITY INVOKER on purpose: current_user must be the real
-- executor. A write proceeds only with the privileges of the table owner (inside one of the owner's functions, or
-- the owner/superuser itself) and from an accepted origin, whatever grant or RLS bypass the session holds.
CREATE OR REPLACE FUNCTION public._guard_asaas_financial_writer()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_owner name; v_role text; v_origin name;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_catalog.pg_class c JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
    WHERE c.oid = TG_RELID;
  IF v_owner IS NULL OR (current_user <> v_owner
       AND NOT coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = current_user), false)) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  IF TG_LEVEL = 'ROW' AND TG_OP = 'UPDATE' AND TG_RELID = 'public.store_charges'::regclass THEN
    -- The owner-run ON DELETE SET NULL of a deleted commercial profile, whoever legitimately deleted the profile:
    -- only that column changes, to NULL, and the profile no longer exists.
    IF OLD.customer_profile_id IS NOT NULL AND NEW.customer_profile_id IS NULL
       AND (to_jsonb(NEW) - 'customer_profile_id') = (to_jsonb(OLD) - 'customer_profile_id')
       AND NOT EXISTS (SELECT 1 FROM public.customer_profiles p WHERE p.id = OLD.customer_profile_id) THEN
      RETURN NEW;
    END IF;
  END IF;
  v_role := current_setting('role', true);
  v_origin := CASE WHEN coalesce(v_role, '') IN ('', 'none') THEN session_user ELSE v_role::name END;
  IF NOT (v_origin = v_owner
          OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = v_origin), false)
          OR (v_origin = 'service_role' AND (session_user = 'authenticator' OR session_user = v_owner
              OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  IF TG_LEVEL = 'STATEMENT' THEN RETURN NULL; END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public._guard_asaas_financial_writer() FROM PUBLIC, anon, authenticated;
-- Trigger names sort before every other trigger of the two tables, so the guard fires first (statement-level
-- triggers before row-level ones, each level in name order). Rows written by INSERT, UPDATE, DELETE and COPY are
-- covered per row; INSERT, DELETE and TRUNCATE also per statement. store_charges has no statement-level UPDATE
-- guard because the referential action above has no row to inspect at that level (an UPDATE of no row writes nothing).
CREATE TRIGGER a00_asaas_financial_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.store_charges
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER a00_asaas_financial_writer_stmt
  BEFORE INSERT OR DELETE OR TRUNCATE ON public.store_charges
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER a00_asaas_financial_writer_row
  BEFORE INSERT OR UPDATE OR DELETE ON public.asaas_order_payer_associations
  FOR EACH ROW EXECUTE FUNCTION public._guard_asaas_financial_writer();
CREATE TRIGGER a00_asaas_financial_writer_stmt
  BEFORE INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.asaas_order_payer_associations
  FOR EACH STATEMENT EXECUTE FUNCTION public._guard_asaas_financial_writer();

-- Control B. Operational execution of the two functions: holding EXECUTE is not enough. Called as the first
-- statement of each function, where current_user is the function owner; session_user, current_user and the
-- installed role are validated together.
CREATE OR REPLACE FUNCTION public._assert_asaas_financial_executor()
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_owner name; v_role text; v_origin name;
BEGIN
  SELECT r.rolname INTO v_owner FROM pg_catalog.pg_class c JOIN pg_catalog.pg_roles r ON r.oid = c.relowner
    WHERE c.oid = 'public.store_charges'::regclass;
  v_role := current_setting('role', true);
  v_origin := CASE WHEN coalesce(v_role, '') IN ('', 'none') THEN session_user ELSE v_role::name END;
  IF v_owner IS NULL OR current_user <> v_owner
     OR NOT (v_origin = v_owner
             OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = v_origin), false)
             OR (v_origin = 'service_role' AND (session_user = 'authenticator' OR session_user = v_owner
                 OR coalesce((SELECT r.rolsuper FROM pg_catalog.pg_roles r WHERE r.rolname = session_user), false)))) THEN
    RAISE EXCEPTION 'ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED' USING ERRCODE = '42501';
  END IF;
END; $$;
REVOKE ALL ON FUNCTION public._assert_asaas_financial_executor() FROM PUBLIC, anon, authenticated;

-- 7. Atomic local reservation (no provider call, no authorization, no send claim).
-- Reuses the validated Phase 5 scope helper: validated Master, homologation store, Sandbox,
-- approved subaccount. Lock order is always subaccount -> order -> payer -> charge; commercial
-- flows never lock the subaccount, so the two paths cannot deadlock each other.
CREATE OR REPLACE FUNCTION public.reserve_asaas_charge(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_order_id uuid, p_due_date date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE o public.orders%ROWTYPE;
  c public.store_asaas_customers%ROWTYPE; ch public.store_charges%ROWTYPE; v_today date;
BEGIN
  -- Control B: before any read, lock or write.
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);

  -- FOR UPDATE: amount, customer and financial situation cannot change while the reservation is decided,
  -- and legacy payment rows (which reference the order) cannot be inserted concurrently.
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.store_owner_id IS DISTINCT FROM p_store_id THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_ORDER_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.store_asaas_customers WHERE id = p_customer_id FOR SHARE;
  IF NOT FOUND OR c.store_id IS DISTINCT FROM p_store_id OR c.environment IS DISTINCT FROM p_environment
     OR c.store_asaas_account_id IS DISTINCT FROM p_account_id THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_PAYER_SCOPE_BLOCKED' USING ERRCODE = '42501';
  END IF;

  -- An existing charge of this order is only reported (never re-issued), whatever the order became.
  SELECT * INTO ch FROM public.store_charges
    WHERE store_id = p_store_id AND environment = p_environment AND order_id = p_order_id FOR UPDATE;
  IF FOUND THEN
    IF ch.store_asaas_customer_id IS DISTINCT FROM p_customer_id OR ch.store_asaas_account_id IS DISTINCT FROM p_account_id THEN
      RETURN jsonb_build_object('state', 'identity_conflict');
    END IF;
    RETURN jsonb_build_object(
      'state', CASE
        WHEN ch.reservation_state = 'blocked' THEN 'blocked'
        WHEN ch.reservation_state IN ('sending','unknown') THEN 'reconciliation_required'
        WHEN ch.reservation_state = 'reserved' AND ch.lease_expires_at <= clock_timestamp() THEN 'reservation_expired'
        WHEN ch.reservation_state = 'reserved' THEN 'reservation_exists'
        WHEN ch.status = 'overdue' THEN 'existing_overdue'
        WHEN ch.status IN ('confirmed','settled') THEN 'existing_paid'
        WHEN ch.status IN ('cancelled','refunded') THEN 'replacement_not_available'
        ELSE 'existing' END,
      'chargeId', ch.id, 'externalReference', ch.external_reference,
      'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date);
  END IF;

  IF c.reservation_state <> 'linked' OR nullif(btrim(c.asaas_customer_id), '') IS NULL THEN
    RETURN jsonb_build_object('state', 'payer_not_linked');
  END IF;

  -- Financial eligibility, using only the situations the orders table really uses: an open order
  -- (status pending) awaiting payment (payment_status pending). Paid, confirmed, delivered, cancelled,
  -- approved, expired or "to be arranged" orders are not charged. "To be arranged" is recognized by both
  -- real markers: payment_status 'aguardando_combinar' and payment_method 'whatsapp' (older orders of that
  -- kind were recorded with payment_status 'pending').
  IF o.status IS DISTINCT FROM 'pending' OR o.payment_status IS DISTINCT FROM 'pending'
     OR o.payment_method IS NOT DISTINCT FROM 'whatsapp' THEN
    RETURN jsonb_build_object('state', 'order_not_eligible');
  END IF;
  -- Conflicts with the existing payment means (read only; the gateways are not modified).
  -- The order lock protects this decision only until commit: it does not, by itself, keep another gateway
  -- from taking a payment afterwards. That exclusivity must be validated before the first charge POST.
  IF o.pix_payment_id IS NOT NULL OR coalesce(o.pix_payment_status, 'pending') <> 'pending'
     OR o.boleto_payment_id IS NOT NULL OR o.boleto_payment_status IS NOT NULL
     OR o.card_payment_id IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.pix_payments x WHERE x.order_id = p_order_id AND x.status IN ('pending','approved'))
     OR EXISTS (SELECT 1 FROM public.boleto_payments b WHERE b.order_id = p_order_id)
     OR EXISTS (SELECT 1 FROM public.checkout_payment_attempts t WHERE t.order_id = p_order_id
                AND t.state IN ('ready','submitting','unknown','pending','approved')) THEN
    RETURN jsonb_build_object('state', 'payment_conflict');
  END IF;

  -- Identity: a registered customer must be the payer's own commercial profile; a visitor order needs
  -- its explicit association to this exact payer (NULL on both sides proves nothing).
  IF o.customer_id IS DISTINCT FROM c.customer_profile_id THEN
    RETURN jsonb_build_object('state', 'payer_order_mismatch');
  END IF;
  IF o.customer_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.asaas_order_payer_associations a
       WHERE a.store_id = p_store_id AND a.environment = p_environment AND a.order_id = p_order_id
         AND a.store_asaas_customer_id = p_customer_id AND a.store_asaas_account_id = p_account_id) THEN
    RETURN jsonb_build_object('state', 'guest_identity_not_proven');
  END IF;

  -- Amount comes only from the order; excessive precision is rejected, never rounded.
  -- R$ 5.00 minimum, 60-day due window and 15-minute lease are provisional homologation policies.
  IF o.total_amount IS NULL OR NOT (o.total_amount BETWEEN 5.00 AND 99999999.99) OR o.total_amount <> round(o.total_amount, 2) THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_AMOUNT' USING ERRCODE = '22023';
  END IF;
  v_today := (clock_timestamp() AT TIME ZONE 'America/Sao_Paulo')::date;
  IF p_due_date IS NULL OR p_due_date < v_today OR p_due_date > v_today + 60 THEN
    RAISE EXCEPTION 'ASAAS_CHARGE_INVALID_DUE_DATE' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.store_charges(store_id, environment, store_asaas_account_id, store_asaas_customer_id, order_id,
    customer_profile_id, provider, billing_type, value, original_value, due_date, original_due_date, currency,
    reservation_state, status, attempt_token, lease_expires_at, reserved_by)
  VALUES(p_store_id, p_environment, p_account_id, p_customer_id, p_order_id, o.customer_id, 'asaas', 'BOLETO',
    o.total_amount, o.total_amount, p_due_date, p_due_date, 'BRL', 'reserved', 'creating', gen_random_uuid(),
    clock_timestamp() + interval '15 minutes', p_actor)
  RETURNING * INTO ch;
  RETURN jsonb_build_object('state', 'reserved', 'chargeId', ch.id, 'externalReference', ch.external_reference,
    'attemptToken', ch.attempt_token, 'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date);
END; $$;
REVOKE ALL ON FUNCTION public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date) TO service_role;

-- 8. Read-only check of a reservation (sanitized: no token, no credential, no provider payload).
CREATE OR REPLACE FUNCTION public.get_asaas_charge_reservation(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid, p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE ch public.store_charges%ROWTYPE;
BEGIN
  -- Control B: before any read or lock.
  PERFORM public._assert_asaas_financial_executor();
  PERFORM public._lock_asaas_customer_scope(p_actor, p_store_id, p_environment, p_account_id);
  SELECT * INTO ch FROM public.store_charges
    WHERE store_id = p_store_id AND environment = p_environment AND order_id = p_order_id
      AND store_asaas_account_id = p_account_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('state', 'none'); END IF;
  RETURN jsonb_build_object('state', 'found', 'chargeId', ch.id, 'externalReference', ch.external_reference,
    'reservationState', ch.reservation_state, 'status', ch.status, 'providerStatus', ch.provider_status,
    'value', to_char(ch.original_value, 'FM99999990.00'), 'dueDate', ch.original_due_date, 'currency', ch.currency,
    'sendStarted', ch.send_started_at IS NOT NULL, 'leaseExpired', coalesce(ch.lease_expires_at <= clock_timestamp(), false),
    'lastErrorCode', ch.last_error_code);
END; $$;
REVOKE ALL ON FUNCTION public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid) TO service_role;

-- 9. Minimum privileges (RLS remains enabled with no policy). service_role only reads; it holds no direct
-- INSERT, UPDATE, DELETE or TRUNCATE. Reservations happen only through reserve_asaas_charge (SECURITY DEFINER,
-- running with its owner's privileges). Later financial changes need their own specific, authorized and
-- auditable functions, in their own phases.
ALTER TABLE public.store_charges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_charges FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.store_charges TO service_role;
-- The platform's internal maintenance roles (sandbox_exec and sandbox_exec_nkoogfznnqlnragbauez) receive INSERT
-- and SELECT on every table, and the second one EXECUTE on every function, through the schema's default
-- privileges. A migration may not change the privileges of those roles, so they are left exactly as the platform
-- gives them: the formal grant stays, the effective capability is refused by Controls A and B (section 6b), whose
-- conditions section 11 (Control C1) checks. Default privileges, role attributes, memberships and ownership stay untouched.

-- Execution. The two RPCs stay callable by service_role only among the application roles; the five trigger and
-- guard functions are internal and need no caller at all (a trigger fires whatever EXECUTE privilege the session
-- holds, and the executor check runs with the privileges of the function that calls it).
REVOKE EXECUTE ON FUNCTION public._guard_asaas_order_payer_association(),
  public._block_asaas_financial_truncate(), public._guard_store_charge_integrity(),
  public._guard_asaas_financial_writer(), public._assert_asaas_financial_executor() FROM service_role;

-- 10. Fail closed: the migration is refused unless the privileges are exactly the intended ones.
DO $$
DECLARE v_owner oid; v_priv text; v_role text; v_table text;
  v_maint name[] := ARRAY['sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez'];
BEGIN
  SELECT proowner INTO v_owner FROM pg_proc
    WHERE oid = 'public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'::regprocedure;
  -- Controls A and B compare the executor with the owner of the tables: tables and functions share one owner.
  IF EXISTS (SELECT 1 FROM pg_class WHERE oid IN ('public.store_charges'::regclass, 'public.asaas_order_payer_associations'::regclass)
               AND relowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_proc WHERE proowner <> v_owner AND oid IN (
               'public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)'::regprocedure,
               'public._guard_asaas_financial_writer()'::regprocedure,
               'public._assert_asaas_financial_executor()'::regprocedure)) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;
  -- The owner of the reservation function must be able to lock, read and insert everything it uses.
  IF NOT (has_table_privilege(v_owner, 'public.store_charges', 'SELECT')
      AND has_table_privilege(v_owner, 'public.store_charges', 'INSERT')
      AND has_table_privilege(v_owner, 'public.store_charges', 'UPDATE')
      AND has_table_privilege(v_owner, 'public.orders', 'SELECT')
      AND has_table_privilege(v_owner, 'public.orders', 'UPDATE')
      AND has_table_privilege(v_owner, 'public.store_asaas_customers', 'SELECT')
      AND has_table_privilege(v_owner, 'public.store_asaas_customers', 'UPDATE')
      AND has_table_privilege(v_owner, 'public.asaas_order_payer_associations', 'SELECT')
      AND has_table_privilege(v_owner, 'public.pix_payments', 'SELECT')
      AND has_table_privilege(v_owner, 'public.boleto_payments', 'SELECT')
      AND has_table_privilege(v_owner, 'public.checkout_payment_attempts', 'SELECT')) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_OWNER_PRIVILEGES_MISSING' USING ERRCODE = '42501';
  END IF;
  FOREACH v_priv IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE'] LOOP
    IF has_table_privilege('service_role', 'public.store_charges', v_priv)
       OR has_table_privilege('service_role', 'public.asaas_order_payer_associations', v_priv) THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
    END IF;
  END LOOP;
  IF NOT (has_table_privilege('service_role', 'public.store_charges', 'SELECT')
      AND has_function_privilege('service_role', 'public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)', 'EXECUTE')) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
  END IF;
  -- Effective privileges (direct or inherited through any membership): apart from each table's owner and
  -- superusers, no role may hold a direct write on the two tables. Single exception, formal only: the INSERT the
  -- platform gives its two maintenance roles by default, which this migration may not withdraw and Control A refuses.
  FOREACH v_table IN ARRAY ARRAY['public.store_charges','public.asaas_order_payer_associations'] LOOP
    FOR v_role IN SELECT r.rolname FROM pg_roles r
        WHERE NOT r.rolsuper AND r.rolname !~ '^pg_'
          AND r.oid <> (SELECT relowner FROM pg_class WHERE oid = v_table::regclass) LOOP
      FOREACH v_priv IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE'] LOOP
        IF has_table_privilege(v_role, v_table, v_priv) AND NOT (v_priv = 'INSERT' AND v_role = ANY (v_maint)) THEN
          RAISE EXCEPTION 'ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED' USING ERRCODE = '42501';
        END IF;
      END LOOP;
    END LOOP;
    -- The maintenance roles keep the reading they already had.
    FOR v_role IN SELECT rolname FROM pg_roles
        WHERE rolname IN ('sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez') LOOP
      IF NOT has_table_privilege(v_role, v_table, 'SELECT') THEN
        RAISE EXCEPTION 'ASAAS_PHASE61_MAINTENANCE_READ_MISSING' USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
  -- Controls A and B rely on these facts about the maintenance roles: member of no role (so they can install no
  -- other role), not superuser, and unable to switch triggers off for their session.
  IF EXISTS (SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid = m.member WHERE r.rolname = ANY (v_maint))
     OR EXISTS (SELECT 1 FROM pg_roles r WHERE r.rolname = ANY (v_maint)
                  AND (r.rolsuper OR has_parameter_privilege(r.oid, 'session_replication_role', 'SET'))) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_UNEXPECTED_MAINTENANCE_CAPABILITY' USING ERRCODE = '42501';
  END IF;
END $$;

-- 10b. Joint check of every privilege (direct, inherited or received by default) on the two tables and the
-- seven functions created by this phase. Any undue privilege refuses the migration. The only grants accepted
-- beyond the intended matrix are the platform's own defaults for its two maintenance roles (INSERT on the tables,
-- EXECUTE on the functions), never grantable and never inherited by another role.
DO $$
DECLARE v_table regclass; v_fn oid; v_owner oid;
  v_readers name[] := ARRAY['service_role', 'sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez'];
  v_maint name[] := ARRAY['sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez'];
  v_rpcs oid[] := ARRAY['public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'::regprocedure::oid,
                        'public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)'::regprocedure::oid];
  v_internal oid[] := ARRAY['public._guard_asaas_order_payer_association()'::regprocedure::oid,
                            'public._block_asaas_financial_truncate()'::regprocedure::oid,
                            'public._guard_store_charge_integrity()'::regprocedure::oid,
                            'public._guard_asaas_financial_writer()'::regprocedure::oid,
                            'public._assert_asaas_financial_executor()'::regprocedure::oid];
BEGIN
  FOREACH v_table IN ARRAY ARRAY['public.store_charges'::regclass, 'public.asaas_order_payer_associations'::regclass] LOOP
    SELECT relowner INTO v_owner FROM pg_class WHERE oid = v_table;
    -- Direct grants: the owner, plus SELECT alone for service_role and the two maintenance roles, plus the default
    -- INSERT of the two maintenance roles. Nothing for PUBLIC, anon, authenticated or any other role, and no
    -- column-level grant.
    IF (SELECT relacl IS NULL FROM pg_class WHERE oid = v_table)
       OR EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
                  WHERE c.oid = v_table AND a.grantee <> v_owner
                    AND NOT (a.privilege_type = 'SELECT' AND NOT a.is_grantable
                             AND a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_readers)))
                    AND NOT (a.privilege_type = 'INSERT' AND NOT a.is_grantable
                             AND a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_maint))))
       OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = v_table AND attacl IS NOT NULL) THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_UNEXPECTED_TABLE_PRIVILEGE' USING ERRCODE = '42501';
    END IF;
    -- Effective privileges of every role (through any membership). Reading is limited to the three roles above
    -- and to holders of the platform's global read-only role, which this migration does not manage.
    IF EXISTS (SELECT 1 FROM pg_roles r
               WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> v_owner
                 AND (has_table_privilege(r.oid, v_table, 'REFERENCES') OR has_table_privilege(r.oid, v_table, 'TRIGGER')
                      OR (has_table_privilege(r.oid, v_table, 'SELECT') AND r.rolname <> ALL (v_readers)
                          AND NOT pg_has_role(r.oid, 'pg_read_all_data', 'USAGE')))) THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_UNEXPECTED_TABLE_PRIVILEGE' USING ERRCODE = '42501';
    END IF;
    IF NOT has_table_privilege('service_role', v_table, 'SELECT') THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;

  FOREACH v_fn IN ARRAY v_rpcs || v_internal LOOP
    SELECT proowner INTO v_owner FROM pg_proc WHERE oid = v_fn;
    -- Direct grants: the owner, plus service_role on the two RPCs only, plus the default EXECUTE of the maintenance
    -- roles. Effective: no other role, by any path.
    IF (SELECT proacl IS NULL FROM pg_proc WHERE oid = v_fn)
       OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a
                  WHERE p.oid = v_fn AND a.grantee <> v_owner
                    AND NOT (v_fn = ANY (v_rpcs) AND NOT a.is_grantable AND a.grantee = 'service_role'::regrole)
                    AND NOT (NOT a.is_grantable AND a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_maint))))
       OR EXISTS (SELECT 1 FROM pg_roles r
                  WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> v_owner
                    AND has_function_privilege(r.oid, v_fn, 'EXECUTE')
                    AND NOT (v_fn = ANY (v_rpcs) AND r.rolname = 'service_role')
                    AND r.rolname <> ALL (v_maint)) THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_UNEXPECTED_FUNCTION_PRIVILEGE' USING ERRCODE = '42501';
    END IF;
    IF v_fn = ANY (v_rpcs) AND NOT has_function_privilege('service_role', v_fn, 'EXECUTE') THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;
END $$;

-- 11. Control C1. Fail closed by structure, in this same transaction. No role is assumed and no role, membership,
-- attribute or protected privilege is changed: on the hosted database the owner administers the two maintenance
-- roles but may neither inherit nor assume them. Every condition Controls A and B depend on is read from the
-- catalogs, and any deviation refuses the whole migration. This section proves structure, not behaviour: behaviour
-- is validated after application by the separate procedure of Control C2
-- (docs/asaas-phase61-post-application-validation.md).
DO $$
DECLARE v_owner oid; v_bad text; v_role record;
  v_maint constant name[] := ARRAY['sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez'];
  v_tables constant regclass[] := ARRAY['public.store_charges'::regclass, 'public.asaas_order_payer_associations'::regclass];
  v_guard constant regprocedure := 'public._guard_asaas_financial_writer()'::regprocedure;
  v_assert constant regprocedure := 'public._assert_asaas_financial_executor()'::regprocedure;
  v_rpcs constant oid[] := ARRAY['public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'::regprocedure::oid,
                                 'public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)'::regprocedure::oid];
  v_fns constant oid[] := v_rpcs || ARRAY[v_guard::oid, v_assert::oid,
                                 'public._guard_asaas_order_payer_association()'::regprocedure::oid,
                                 'public._block_asaas_financial_truncate()'::regprocedure::oid,
                                 'public._guard_store_charge_integrity()'::regprocedure::oid];
  v_first constant text := 'a00_asaas_financial_writer_';
BEGIN
  -- 11.1 Ownership. Controls A and B compare the executor with the owner of the tables: the two tables and the
  -- seven functions share one owner, which is not a maintenance role.
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF v_owner IS NULL
     OR EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND relowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_fns) AND proowner <> v_owner)
     OR EXISTS (SELECT 1 FROM pg_roles WHERE oid = v_owner AND rolname = ANY (v_maint)) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_OWNER_MISMATCH' USING ERRCODE = '42501';
  END IF;

  -- 11.2 Functions. The two guards run with the privileges of the real executor (never SECURITY DEFINER) and
  -- still contain their refusal; the two RPCs run as their owner and call the executor check before anything
  -- else; all seven are PL/pgSQL with the safe search_path as their only setting.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad FROM pg_proc p
    WHERE p.oid = ANY (v_fns)
      AND (p.prolang <> (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
           OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog, public, pg_temp']
           OR p.prosecdef <> (p.oid = ANY (v_rpcs))
           OR (p.oid = ANY (v_rpcs) AND regexp_replace(p.prosrc, '^.*?\mBEGIN\M', '')
                 !~ '^\s*(--[^\n]*\s*)*PERFORM public\._assert_asaas_financial_executor\(\);')
           OR (p.oid = v_guard AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED''%')
           OR (p.oid = v_assert AND p.prosrc NOT LIKE '%RAISE EXCEPTION ''ASAAS_FINANCIAL_EXECUTOR_NOT_AUTHORIZED''%'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_FUNCTION_NOT_SAFE' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 11.3 Row-level security stays enabled on both tables, with no policy.
  IF EXISTS (SELECT 1 FROM pg_class WHERE oid = ANY (v_tables) AND NOT relrowsecurity)
     OR EXISTS (SELECT 1 FROM pg_policy WHERE polrelid = ANY (v_tables)) THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_RLS_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;

  -- 11.4 Triggers. Each protection trigger exists exactly as created: table, function, level, timing, events,
  -- enabled, with no condition and no column list. tgtype bits: 1 row, 2 before, 4 insert, 8 delete, 16 update,
  -- 32 truncate.
  SELECT string_agg(e.rel::text || '.' || e.name, ', ') INTO v_bad
    FROM (VALUES
      ('public.store_charges'::regclass, v_first || 'row', v_guard::oid, 31),
      ('public.store_charges'::regclass, v_first || 'stmt', v_guard::oid, 46),
      ('public.asaas_order_payer_associations'::regclass, v_first || 'row', v_guard::oid, 31),
      ('public.asaas_order_payer_associations'::regclass, v_first || 'stmt', v_guard::oid, 62),
      ('public.store_charges'::regclass, 'trg_store_charge_integrity', 'public._guard_store_charge_integrity()'::regprocedure::oid, 31),
      ('public.store_charges'::regclass, 'trg_store_charges_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure::oid, 34),
      ('public.asaas_order_payer_associations'::regclass, 'trg_asaas_order_payer_association', 'public._guard_asaas_order_payer_association()'::regprocedure::oid, 31),
      ('public.asaas_order_payer_associations'::regclass, 'trg_asaas_order_payer_association_no_truncate', 'public._block_asaas_financial_truncate()'::regprocedure::oid, 34)
    ) e(rel, name, fn, typ)
    WHERE NOT EXISTS (SELECT 1 FROM pg_trigger g
      WHERE g.tgrelid = e.rel AND g.tgname = e.name AND g.tgfoid = e.fn AND g.tgtype = e.typ
        AND g.tgenabled = 'O' AND NOT g.tgisinternal AND g.tgqual IS NULL AND g.tgattr::text = ''
        AND g.tgconstraint = 0 AND g.tgparentid = 0);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_PROTECTION_TRIGGER_NOT_AS_EXPECTED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  -- No trigger of the two tables is switched off or limited to replica mode.
  SELECT string_agg(g.tgrelid::regclass::text || '.' || g.tgname, ', ') INTO v_bad FROM pg_trigger g
    WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal AND g.tgenabled NOT IN ('O', 'A');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_TRIGGER_DISABLED' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;
  -- The guard fires first: every other trigger of the two tables sorts after both guard triggers (statement-level
  -- triggers fire before row-level ones, each level in name order).
  SELECT string_agg(g.tgrelid::regclass::text || '.' || g.tgname, ', ') INTO v_bad FROM pg_trigger g
    WHERE g.tgrelid = ANY (v_tables) AND NOT g.tgisinternal
      AND g.tgname NOT IN (v_first || 'row', v_first || 'stmt')
      AND g.tgname::text COLLATE "C" < (v_first || 'stmt') COLLATE "C";
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_GUARD_NOT_FIRST' USING ERRCODE = '55000', DETAIL = v_bad;
  END IF;

  -- 11.5 Maintenance roles, exactly as read from the hosted database: not superuser, cannot create roles, no
  -- replication, member of no role by any path (so they can assume no other role, privileged or not, and inherit
  -- nothing), unable to switch triggers off for their session, owner of nothing these controls rely on, and
  -- unable to create objects in the schema the functions resolve names in.
  FOR v_role IN SELECT r.oid, r.rolname, r.rolsuper, r.rolcreaterole, r.rolreplication FROM pg_roles r
      WHERE r.rolname = ANY (v_maint) LOOP
    v_bad := CASE
      WHEN v_role.rolsuper THEN 'superuser'
      WHEN v_role.rolcreaterole THEN 'can create roles'
      WHEN v_role.rolreplication THEN 'replication'
      WHEN EXISTS (SELECT 1 FROM pg_auth_members m WHERE m.member = v_role.oid) THEN 'member of a role'
      WHEN EXISTS (SELECT 1 FROM pg_roles x WHERE x.oid <> v_role.oid
                     AND (pg_has_role(v_role.oid, x.oid, 'MEMBER') OR pg_has_role(v_role.oid, x.oid, 'USAGE')
                          OR pg_has_role(v_role.oid, x.oid, 'SET'))) THEN 'can use or assume ' ||
           (SELECT string_agg(x.rolname, ', ') FROM pg_roles x WHERE x.oid <> v_role.oid
              AND (pg_has_role(v_role.oid, x.oid, 'MEMBER') OR pg_has_role(v_role.oid, x.oid, 'USAGE')
                   OR pg_has_role(v_role.oid, x.oid, 'SET')))
      WHEN has_parameter_privilege(v_role.oid, 'session_replication_role', 'SET') THEN 'can switch triggers off'
      WHEN EXISTS (SELECT 1 FROM pg_namespace n WHERE n.nspname = 'public' AND n.nspowner = v_role.oid)
        OR EXISTS (SELECT 1 FROM pg_database d WHERE d.datname = current_database() AND d.datdba = v_role.oid)
        THEN 'owns the schema or the database'
      WHEN has_schema_privilege(v_role.oid, 'public', 'CREATE') THEN 'can create objects in schema public'
      WHEN EXISTS (SELECT 1 FROM unnest(v_tables) t(rel) WHERE has_table_privilege(v_role.oid, t.rel, 'TRIGGER'))
        THEN 'can create triggers on the financial tables'
    END;
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_UNEXPECTED_MAINTENANCE_CAPABILITY' USING ERRCODE = '42501',
        DETAIL = v_role.rolname || ': ' || v_bad;
    END IF;
  END LOOP;

  -- 11.6 The only operational origin the controls accept: login role authenticator switched to service_role.
  -- Neither role may be a superuser (a superuser is an administrative exception of the controls).
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role' AND NOT rolsuper)
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator' AND rolcanlogin AND NOT rolsuper)
     OR NOT pg_has_role('authenticator', 'service_role', 'SET') THEN
    RAISE EXCEPTION 'ASAAS_PHASE61_API_PATH_NOT_AS_EXPECTED' USING ERRCODE = '55000';
  END IF;
END $$;
