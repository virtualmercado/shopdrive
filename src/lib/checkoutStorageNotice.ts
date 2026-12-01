import type { StorageHealth } from "@/lib/safeStorage";

const CART_LOST = "Seu carrinho não está sendo salvo neste navegador e será perdido se você recarregar ou fechar esta página.";
const CART_STALE =
  "Alterações feitas agora podem não ser preservadas, e itens salvos anteriormente podem reaparecer depois que o armazenamento for liberado e a página recarregada.";
const REVIEW = "Confira os itens antes de finalizar a compra.";
const ORDER = "A finalização do pedido pode ficar indisponível.";
const FIX = "Libere o armazenamento de dados deste site nas configurações do navegador, ou saia do modo de navegação restrita, e tente novamente.";

/**
 * Guidance shown in the cart when the browser is not keeping it ("local" holds
 * the cart). Null when the cart is being saved normally.
 */
export const cartStorageNotice = (health: StorageHealth): string | null =>
  health === "local" || health === "both" ? `${CART_LOST} ${CART_STALE} ${REVIEW}` : null;

/**
 * Guidance shown at checkout when the browser is not keeping this site's data.
 * "local" holds the cart; "session" holds the payment attempt that prevents a
 * duplicate order, so without it the order cannot be submitted.
 */
export const checkoutStorageNotice = (health: StorageHealth): string | null => {
  if (health === "ok") return null;
  if (health === "local") return `${CART_LOST} ${CART_STALE} ${REVIEW} ${FIX}`;
  if (health === "session") return `${ORDER} ${REVIEW} ${FIX}`;
  return `${CART_LOST} ${CART_STALE} ${REVIEW} ${ORDER} ${FIX}`;
};
