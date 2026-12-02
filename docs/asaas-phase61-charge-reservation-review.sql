-- ShopDrive + Asaas — Phase 6.1: structural hardening of public.store_charges.
-- PROPOSAL FOR REVIEW. Not applied. Complements 0092/0096/0097 without rewriting them.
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
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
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
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  RAISE EXCEPTION 'ASAAS_FINANCIAL_HISTORY_IMMUTABLE' USING ERRCODE = '42501';
END; $$;
REVOKE ALL ON FUNCTION public._block_asaas_financial_truncate() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER trg_asaas_order_payer_association_no_truncate
  BEFORE TRUNCATE ON public.asaas_order_payer_associations
  FOR EACH STATEMENT EXECUTE FUNCTION public._block_asaas_financial_truncate();

-- 6. Immutability, state transitions and history.
CREATE OR REPLACE FUNCTION public._guard_store_charge_integrity()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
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

-- 7. Atomic local reservation (no provider call, no authorization, no send claim).
-- Reuses the validated Phase 5 scope helper: validated Master, homologation store, Sandbox,
-- approved subaccount. Lock order is always subaccount -> order -> payer -> charge; commercial
-- flows never lock the subaccount, so the two paths cannot deadlock each other.
CREATE OR REPLACE FUNCTION public.reserve_asaas_charge(
  p_actor uuid, p_store_id uuid, p_environment text, p_account_id uuid,
  p_customer_id uuid, p_order_id uuid, p_due_date date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE o public.orders%ROWTYPE;
  c public.store_asaas_customers%ROWTYPE; ch public.store_charges%ROWTYPE; v_today date;
BEGIN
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
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE ch public.store_charges%ROWTYPE;
BEGIN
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
-- and SELECT on every new table through the schema's default privileges, as direct grants (they are members of
-- no other role). Only their direct writes on these two tables are withdrawn; reading is kept. Default
-- privileges, role attributes, memberships, ownership and every other table stay untouched.
DO $$
DECLARE v_role text;
BEGIN
  FOR v_role IN SELECT rolname FROM pg_roles
      WHERE rolname IN ('sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez') LOOP
    EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.store_charges, public.asaas_order_payer_associations FROM %I', v_role);
  END LOOP;
END $$;

-- Execution. The schema's default privileges give EXECUTE on every new function to service_role and to the
-- internal maintenance role sandbox_exec_nkoogfznnqlnragbauez. The two RPCs stay callable by service_role only
-- (besides their owner and superusers); the three trigger functions are internal and need no caller at all
-- (a trigger fires whatever EXECUTE privilege the session holds). Only these five functions are touched.
REVOKE EXECUTE ON FUNCTION public._guard_asaas_order_payer_association(),
  public._block_asaas_financial_truncate(), public._guard_store_charge_integrity() FROM service_role;
DO $$
DECLARE v_role text;
BEGIN
  FOR v_role IN SELECT rolname FROM pg_roles
      WHERE rolname IN ('sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez') LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date), '
      'public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid), public._guard_asaas_order_payer_association(), '
      'public._block_asaas_financial_truncate(), public._guard_store_charge_integrity() FROM %I', v_role);
  END LOOP;
END $$;

-- 10. Fail closed: the migration is refused unless the privileges are exactly the intended ones.
DO $$
DECLARE v_owner oid; v_priv text; v_role text; v_table text;
BEGIN
  SELECT proowner INTO v_owner FROM pg_proc
    WHERE oid = 'public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'::regprocedure;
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
  -- superusers, no role may write directly to the two tables.
  FOREACH v_table IN ARRAY ARRAY['public.store_charges','public.asaas_order_payer_associations'] LOOP
    FOR v_role IN SELECT r.rolname FROM pg_roles r
        WHERE NOT r.rolsuper AND r.rolname !~ '^pg_'
          AND r.oid <> (SELECT relowner FROM pg_class WHERE oid = v_table::regclass) LOOP
      FOREACH v_priv IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE'] LOOP
        IF has_table_privilege(v_role, v_table, v_priv) THEN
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
END $$;

-- 10b. Joint check of every privilege (direct, inherited or received by default) on the two tables and the
-- five functions created or modified by this phase. Any undue operational privilege refuses the migration.
DO $$
DECLARE v_table regclass; v_fn oid; v_owner oid;
  v_readers name[] := ARRAY['service_role', 'sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez'];
  v_rpcs oid[] := ARRAY['public.reserve_asaas_charge(uuid,uuid,text,uuid,uuid,uuid,date)'::regprocedure::oid,
                        'public.get_asaas_charge_reservation(uuid,uuid,text,uuid,uuid)'::regprocedure::oid];
  v_internal oid[] := ARRAY['public._guard_asaas_order_payer_association()'::regprocedure::oid,
                            'public._block_asaas_financial_truncate()'::regprocedure::oid,
                            'public._guard_store_charge_integrity()'::regprocedure::oid];
BEGIN
  FOREACH v_table IN ARRAY ARRAY['public.store_charges'::regclass, 'public.asaas_order_payer_associations'::regclass] LOOP
    SELECT relowner INTO v_owner FROM pg_class WHERE oid = v_table;
    -- Direct grants: the owner, plus SELECT alone for service_role and the two maintenance roles. Nothing for
    -- PUBLIC, anon, authenticated or any other role, and no column-level grant.
    IF (SELECT relacl IS NULL FROM pg_class WHERE oid = v_table)
       OR EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
                  WHERE c.oid = v_table AND a.grantee <> v_owner
                    AND NOT (a.privilege_type = 'SELECT' AND NOT a.is_grantable
                             AND a.grantee IN (SELECT oid FROM pg_roles WHERE rolname = ANY (v_readers))))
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
    -- Direct grants: the owner, plus service_role on the two RPCs only. Effective: no other role, by any path.
    IF (SELECT proacl IS NULL FROM pg_proc WHERE oid = v_fn)
       OR EXISTS (SELECT 1 FROM pg_proc p, aclexplode(p.proacl) a
                  WHERE p.oid = v_fn AND a.grantee <> v_owner
                    AND NOT (v_fn = ANY (v_rpcs) AND NOT a.is_grantable AND a.grantee = 'service_role'::regrole))
       OR EXISTS (SELECT 1 FROM pg_roles r
                  WHERE NOT r.rolsuper AND r.rolname !~ '^pg_' AND r.oid <> v_owner
                    AND has_function_privilege(r.oid, v_fn, 'EXECUTE')
                    AND NOT (v_fn = ANY (v_rpcs) AND r.rolname = 'service_role')) THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_UNEXPECTED_FUNCTION_PRIVILEGE' USING ERRCODE = '42501';
    END IF;
    IF v_fn = ANY (v_rpcs) AND NOT has_function_privilege('service_role', v_fn, 'EXECUTE') THEN
      RAISE EXCEPTION 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING' USING ERRCODE = '42501';
    END IF;
  END LOOP;
END $$;
