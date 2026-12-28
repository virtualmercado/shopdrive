-- ============================================================================
-- ASAAS FASE 6.4.4 - REVERSAO DE REFERENCIA DA MIGRATION 0106
-- Nunca executada automaticamente. Somente com aprovacao expressa, em transacao unica, e somente depois de a tela
-- e as funcoes (asaas-manage-charge) terem voltado a versao anterior: a versao nova da funcao chama funcoes que
-- esta reversao remove.
-- Recusa quando existe qualquer operacao registrada (cancelamento, estorno ou liberacao) ou qualquer reserva liberada:
-- desfazer apagaria historico e voltaria a prender ou a soltar pedidos sem registro.
-- ============================================================================
DO $$
DECLARE v_owner oid; v_bad text;
BEGIN
  SELECT relowner INTO v_owner FROM pg_class WHERE oid = 'public.store_charges'::regclass;
  IF to_regclass('public.asaas_charge_operations') IS NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_NOT_APPLIED' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.asaas_charge_operations)
     OR EXISTS (SELECT 1 FROM public.store_charges WHERE last_error_code = 'RELEASED_BEFORE_SEND') THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_WOULD_LOSE_HISTORY' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
--@@NEW_MD5@@) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5 AND p.proowner = v_owner);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_NOT_AS_EXPECTED: %', v_bad USING ERRCODE = '55000';
  END IF;
END $$;

DROP TRIGGER zz_asaas_refund_event_tracking ON public.asaas_financial_webhook_events;
DROP TRIGGER zz_asaas_charge_operations_sync ON public.store_charges;

-- Texto aplicado antes da 0106 (0103 e 0104).
--@@claim_checkout_payment@@

--@@claim_order_legacy_gateway_issue@@

--@@_asaas_order_binding_charge@@

--@@_sync_order_from_asaas_charge@@

--@@get_my_asaas_order_charge@@

DROP FUNCTION public.admin_list_asaas_charge_lifecycle();
DROP FUNCTION public.admin_release_asaas_order_charge(uuid, uuid, text);
DROP FUNCTION public.settle_asaas_charge_operation(uuid, uuid, text, uuid, uuid, jsonb);
DROP FUNCTION public.record_asaas_charge_operation_result(uuid, uuid, text, uuid, uuid, uuid, text, integer, text);
DROP FUNCTION public.begin_asaas_charge_operation(uuid, uuid, text, uuid, uuid, text);
DROP FUNCTION public._track_asaas_refund_events();
DROP FUNCTION public._sync_asaas_charge_operations();
DROP FUNCTION public._asaas_charge_release_verdict(uuid);
DROP FUNCTION public._asaas_charge_has_pending_events(uuid);
DROP FUNCTION public._asaas_order_gateway_locked(uuid);
DROP FUNCTION public._asaas_charge_closed(text, text, text);
DROP FUNCTION public._asaas_charge_released(uuid);
DROP TABLE public.asaas_charge_operations;
DROP FUNCTION public._guard_asaas_charge_operation();

ALTER TABLE public.store_charges
  DROP CONSTRAINT store_charges_error_check,
  ADD CONSTRAINT store_charges_error_check CHECK (last_error_code IS NULL OR last_error_code IN (
    'RESULT_UNKNOWN', 'IDENTITY_CONFLICT', 'MULTIPLE_MATCHES', 'NO_MATCH', 'PERSISTENCE_FAILED', 'PROVIDER_REJECTED'));

DO $$
DECLARE v_bad text;
BEGIN
  SELECT string_agg(e.sig, ', ') INTO v_bad FROM (VALUES
--@@OLD_MD5@@) e(sig, src_md5)
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig) AND md5(p.prosrc) = e.src_md5
                        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE'));
  IF v_bad IS NOT NULL OR to_regclass('public.asaas_charge_operations') IS NOT NULL THEN
    RAISE EXCEPTION 'ASAAS_0106_ROLLBACK_RESULT_NOT_AS_EXPECTED: %', coalesce(v_bad, 'table') USING ERRCODE = '55000';
  END IF;
END $$;
