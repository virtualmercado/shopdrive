import type { StorageHealth } from "@/lib/safeStorage";

/**
 * Guidance shown at checkout when the browser is not keeping this site's data.
 * "local" holds the cart; "session" holds the payment attempt that prevents a
 * duplicate order, so without it the order cannot be submitted.
 */
export const checkoutStorageNotice = (health: StorageHealth): string | null => {
  if (health === "ok") return null;
  const cart = "Seu carrinho não está sendo salvo neste navegador e será perdido se você recarregar ou fechar esta página.";
  const order = "A finalização do pedido pode ficar indisponível.";
  const fix = "Libere o armazenamento de dados deste site nas configurações do navegador, ou saia do modo de navegação restrita, e tente novamente.";
  if (health === "local") return `${cart} ${fix}`;
  if (health === "session") return `${order} ${fix}`;
  return `${cart} ${order} ${fix}`;
};
