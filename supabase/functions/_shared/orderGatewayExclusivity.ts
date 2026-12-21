// Asaas x existing gateways (migration 0103): per-order claim taken before an external send by the paths that
// have no checkout payment claim of their own (Mercado Pago boleto, InfinitePay link).
// Fail closed: only an explicit "clear" from the database allows the send. Nothing is logged here.
// The caller identity (signed-in user or the visitor capability hash bound to the order) is required by both paths:
// it is passed on and verified by the database inside the same claim. Without an identity nothing is asked.
export type LegacyGateway = 'mercadopago_boleto' | 'infinitepay';
type RpcClient = { rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> };

export type LegacyIdentity = { p_user_id: string | null; p_token_hash: string | null };

export const GATEWAY_CONFLICT_MESSAGE = 'Não foi possível iniciar o pagamento por este meio para este pedido. Nenhuma cobrança foi gerada.';

export const ORDER_NOT_AUTHORIZED_MESSAGE = 'Pedido não autorizado.';

// Answer for a visitor checkout page opened before the capability was required (it sends none): reload, the cart is kept.
export const CHECKOUT_REFRESH_CODE = 'checkout_refresh_required';
export const CHECKOUT_REFRESH_MESSAGE = 'Atualize esta página para concluir o pagamento. Seu carrinho será mantido e nenhuma cobrança foi gerada.';

export async function legacyGatewayIssueAllowed(db: RpcClient, orderId: string, gateway: LegacyGateway, identity: LegacyIdentity): Promise<boolean> {
  try {
    if (!identity || (!identity.p_user_id && !identity.p_token_hash)) return false;
    const { data, error } = await db.rpc('claim_order_legacy_gateway_issue', { p_order_id: orderId, p_user_id: identity.p_user_id ?? null, p_token_hash: identity.p_token_hash ?? null, p_gateway: gateway });
    return !error && typeof data === 'object' && data !== null && (data as { state?: unknown }).state === 'clear';
  } catch {
    return false;
  }
}
