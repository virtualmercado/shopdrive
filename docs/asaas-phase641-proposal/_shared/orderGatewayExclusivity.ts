// Asaas x existing gateways (migration 0103): per-order claim taken before an external send by the paths that
// have no checkout payment claim of their own (Mercado Pago boleto, InfinitePay link).
// Fail closed: only an explicit "clear" from the database allows the send. Nothing is logged here.
export type LegacyGateway = 'mercadopago_boleto' | 'infinitepay';
type RpcClient = { rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> };

export const GATEWAY_CONFLICT_MESSAGE = 'Não foi possível iniciar o pagamento por este meio para este pedido. Nenhuma cobrança foi gerada.';

export async function legacyGatewayIssueAllowed(db: RpcClient, orderId: string, gateway: LegacyGateway): Promise<boolean> {
  try {
    const { data, error } = await db.rpc('claim_order_legacy_gateway_issue', { p_order_id: orderId, p_gateway: gateway });
    return !error && typeof data === 'object' && data !== null && (data as { state?: unknown }).state === 'clear';
  } catch {
    return false;
  }
}
