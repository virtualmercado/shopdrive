import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { useOrderDetails } from "@/hooks/useOrders";
import { Skeleton } from "@/components/ui/skeleton";
import { Separator } from "@/components/ui/separator";
import { format } from "date-fns";
import { ptBR } from "date-fns/locale";
import { useEffect, useState } from "react";
import { OrderItemSortSelect } from "@/components/orders/OrderItemSortSelect";
import { AsaasOrderBoleto } from "@/components/orders/AsaasOrderBoleto";
import {
  DEFAULT_ORDER_ITEM_SORT_MODE,
  isPositionedOrder,
  presentOrderItems,
  type OrderItemSortMode,
} from "@/lib/orderItemSort";

interface OrderDetailsDialogProps {
  orderId: string | null;
  open: boolean;
  onOpenChange: (open: boolean) => void;
}

export const OrderDetailsDialog = ({ orderId, open, onOpenChange }: OrderDetailsDialogProps) => {
  const { data: order, isLoading } = useOrderDetails(orderId || "");
  const [sortMode, setSortMode] = useState<OrderItemSortMode>(DEFAULT_ORDER_ITEM_SORT_MODE);
  useEffect(() => setSortMode(DEFAULT_ORDER_ITEM_SORT_MODE), [orderId]);

  if (!orderId) return null;
  const positioned = isPositionedOrder(order);
  const items = presentOrderItems(order, order?.order_items, sortMode);

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-2xl max-h-[80vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Detalhes do Pedido #{orderId.slice(0, 8)}</DialogTitle>
        </DialogHeader>

        {isLoading ? (
          <div className="space-y-4">
            <Skeleton className="h-20 w-full" />
            <Skeleton className="h-32 w-full" />
            <Skeleton className="h-24 w-full" />
          </div>
        ) : order ? (
          <div className="space-y-6">
            <div>
              <h3 className="font-semibold mb-3">Informações do Cliente</h3>
              <div className="space-y-2 text-sm">
                <p><span className="text-muted-foreground">Nome:</span> {order.customer_name}</p>
                {order.customer_email && <p><span className="text-muted-foreground">Email:</span> {order.customer_email}</p>}
                {order.customer_phone && (
                  <p><span className="text-muted-foreground">Telefone:</span> {order.customer_phone}</p>
                )}
                {order.customer_address && (
                  <p>
                    <span className="text-muted-foreground">
                      {!order.delivery_method && order.customer_address === "A combinar pelo WhatsApp"
                        ? "Forma de recebimento:"
                        : "Endereço:"}
                    </span>{" "}
                    {order.customer_address}
                  </p>
                )}
              </div>
            </div>

            <Separator />

            <div>
              <div className="flex flex-wrap items-center justify-between gap-2 mb-3">
                <h3 className="font-semibold">Itens do Pedido</h3>
                {positioned && <OrderItemSortSelect value={sortMode} onChange={setSortMode} id="order-details-item-sort" />}
              </div>
              <div className="space-y-3">
                {items.map((item: any) => {
                  const variations =
                    item.variations && typeof item.variations === "object" ? item.variations : null;
                  return (
                    <div key={item.id} className="flex justify-between items-start p-3 bg-muted/50 rounded-lg">
                      <div className="flex-1">
                        <p className="font-medium">{item.product_name}</p>
                        {variations && Object.keys(variations).length > 0 && (
                          <div className="text-xs text-muted-foreground mt-0.5 space-y-0.5">
                            {Object.entries(variations).map(([k, v]) => (
                              <p key={k}>{k}: {String(v)}</p>
                            ))}
                          </div>
                        )}
                        {item.variant_sku && (
                          <p className="text-xs text-muted-foreground">SKU: {item.variant_sku}</p>
                        )}
                        <p className="text-sm text-muted-foreground">
                          Quantidade: {item.quantity} × R$ {item.product_price.toFixed(2)}
                        </p>
                      </div>
                      <p className="font-semibold">R$ {item.subtotal.toFixed(2)}</p>
                    </div>
                  );
                })}
                {(!order.order_items || order.order_items.length === 0) && (
                  <p className="text-sm text-muted-foreground italic">
                    Este pedido não possui itens registrados.
                  </p>
                )}
              </div>
            </div>

            <Separator />

            <AsaasOrderBoleto orderId={order.id} />

            <div className="space-y-2">
              <div className="flex justify-between text-sm">
                <span className="text-muted-foreground">Método de Pagamento:</span>
                <span className="font-medium">{order.payment_method || "Não informado"}</span>
              </div>
              {order.notes && (
                <div className="text-sm">
                  <span className="text-muted-foreground">Observações:</span>
                  <p className="mt-1 p-2 bg-muted/50 rounded">{order.notes}</p>
                </div>
              )}
              <div className="flex justify-between text-sm">
                <span className="text-muted-foreground">Data do Pedido:</span>
                <span className="font-medium">
                  {format(new Date(order.created_at), "dd 'de' MMMM 'de' yyyy 'às' HH:mm", { locale: ptBR })}
                </span>
              </div>
              <Separator />
              <div className="flex justify-between text-lg font-bold pt-2">
                <span>Total:</span>
                <span className="text-primary">R$ {order.total_amount.toFixed(2)}</span>
              </div>
            </div>
          </div>
        ) : (
          <p className="text-center text-muted-foreground">Pedido não encontrado</p>
        )}
      </DialogContent>
    </Dialog>
  );
};
