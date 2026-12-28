import { useState } from "react";
import { Loader2, MessageSquare } from "lucide-react";
import { Button } from "@/components/ui/button";
import { toast } from "@/hooks/use-toast";
import { useMerchantStore } from "@/hooks/useMerchantStore";
import { WhatsAppOrderModal } from "@/components/orders/WhatsAppOrderModal";
import { SHARE_BLOCKED_MESSAGE, buildBoletoShareMessage } from "@/lib/asaasBoletoShare";
import type { AsaasOrderBoletoView } from "@/lib/asaasOrderBoleto";

interface ShareState { message: string; order: { id: string; order_number: string | null; customer_name: string; customer_phone: string | null; total_amount: number }; storeName: string }

/**
 * "Compartilhar boleto pelo WhatsApp". Started by the merchant, through the same WhatsApp window used for orders.
 * The boleto is read again at the moment of sharing, so a boleto that was just paid, cancelled or refunded is not shared.
 */
export const AsaasBoletoShareButton = ({ orderId, compact = false }: { orderId: string; compact?: boolean }) => {
  const { storeId, client, delegated } = useMerchantStore();
  const [loading, setLoading] = useState(false);
  const [share, setShare] = useState<ShareState | null>(null);

  const start = async () => {
    if (!storeId || delegated || loading) return;
    setLoading(true);
    try {
      const { data, error } = await (client as any).rpc("get_my_asaas_order_charge", { p_order_id: orderId });
      const view = (error ? null : data) as AsaasOrderBoletoView | null;
      const charge = view?.available ? view.charge ?? null : null;
      const [{ data: store }, { data: order }] = await Promise.all([
        client.from("profiles").select("store_name").eq("id", storeId).maybeSingle(),
        client.from("orders").select("customer_phone").eq("id", orderId).maybeSingle(),
      ]);
      const storeName = ((store as any)?.store_name ?? "").trim() || "Nossa Loja";
      const message = charge ? buildBoletoShareMessage({ storeName, orderNumber: view?.order?.number, charge }) : null;
      if (!charge || !message) { toast({ title: "Boleto Asaas", description: SHARE_BLOCKED_MESSAGE, variant: "destructive" }); return; }
      setShare({ message, storeName, order: { id: orderId, order_number: view?.order?.number ?? null, customer_name: view?.order?.customerName ?? "",
        customer_phone: (order as any)?.customer_phone ?? null, total_amount: Number(charge.value) } });
    } catch {
      toast({ title: "Boleto Asaas", description: "Não foi possível preparar o compartilhamento agora. Tente novamente em instantes.", variant: "destructive" });
    } finally { setLoading(false); }
  };

  return (
    <>
      <Button type="button" variant="outline" size="sm" onClick={start} disabled={loading} aria-label="Compartilhar boleto pelo WhatsApp">
        {loading ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <MessageSquare className="h-4 w-4 mr-2 text-green-600" />}
        {compact ? "WhatsApp" : "Compartilhar boleto pelo WhatsApp"}
      </Button>
      {/* Mounted only for a boleto that was just read again: each sharing starts with its own message, never a previous one. */}
      {share && (
        <WhatsAppOrderModal open onOpenChange={(next) => !next && setShare(null)} order={share.order} storeName={share.storeName}
          messageOverride={share.message}
          description={`Envie o boleto do pedido ${share.order.order_number ?? ""} ao comprador pelo WhatsApp. Nada é enviado automaticamente.`} />
      )}
    </>
  );
};
