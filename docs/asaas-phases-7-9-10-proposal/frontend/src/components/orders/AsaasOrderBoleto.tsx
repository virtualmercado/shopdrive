import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Ban, Copy, ExternalLink, FileText, Loader2, RefreshCw, Undo2 } from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Separator } from "@/components/ui/separator";
import { toast } from "@/hooks/use-toast";
import { useMerchantStore } from "@/hooks/useMerchantStore";
import { AsaasBoletoShareButton } from "@/components/orders/AsaasBoletoShareButton";
import { canShareBoleto } from "@/lib/asaasBoletoShare";
import {
  INELIGIBLE_REASON, buyerDocument, closedNotice, defaultDueDate, dueDateAllowed, formatDay, formatDigitableLine, formatMoney, issueMessage,
  lifecycleMessage, operationNotice, operationOpen, stageLabel,
  type AsaasOrderBoletoView,
} from "@/lib/asaasOrderBoleto";

const FUNCTION_NAME = "asaas-manage-charge";

/** Asaas boleto of one order, on the merchant order detail. Renders nothing unless the server says the store may use it. */
export const AsaasOrderBoleto = ({ orderId }: { orderId: string }) => {
  const { storeId, client, delegated } = useMerchantStore();
  const queryClient = useQueryClient();
  const key = ["asaas-order-boleto", storeId, orderId];
  const [open, setOpen] = useState(false);
  const [dueDate, setDueDate] = useState("");
  const [document, setDocument] = useState("");
  const [buyerName, setBuyerName] = useState("");
  const [confirming, setConfirming] = useState<"cancel" | "refund" | null>(null);

  const { data: view } = useQuery({
    queryKey: key,
    enabled: !!storeId && !!orderId && !delegated,
    queryFn: async () => {
      const { data, error } = await (client as any).rpc("get_my_asaas_order_charge", { p_order_id: orderId });
      if (error) return { available: false } as AsaasOrderBoletoView;
      return (data ?? { available: false }) as AsaasOrderBoletoView;
    },
  });

  useEffect(() => {
    if (open && view?.dueDate) { setDueDate(defaultDueDate(view.dueDate)); setDocument(""); setBuyerName(view.order?.customerName ?? ""); }
  }, [open]); // eslint-disable-line react-hooks/exhaustive-deps

  const refresh = () => {
    queryClient.invalidateQueries({ queryKey: key });
    queryClient.invalidateQueries({ queryKey: ["orders", storeId] });
    queryClient.invalidateQueries({ queryKey: ["asaas-receivables", storeId] });
  };
  const request = useMutation({
    mutationFn: async (body: Record<string, unknown>) => {
      const { data, error } = await client.functions.invoke(FUNCTION_NAME, { body: { scope: "merchant", orderId, ...body } });
      let answer: any = data;
      if (error) {
        try { answer = await (error as any).context?.json?.(); } catch { answer = null; }
      }
      return (answer ?? {}) as { ok?: boolean; state?: string };
    },
    onSuccess: (answer) => {
      refresh();
      if (answer.ok) { setOpen(false); toast({ title: "Boleto Asaas", description: "Boleto emitido para este pedido." }); }
      else toast({ title: "Boleto Asaas", description: issueMessage(answer.state), variant: "destructive" });
      if (answer.state && !["buyer_document_required"].includes(answer.state)) setOpen(false);
    },
    onError: () => toast({ title: "Boleto Asaas", description: issueMessage(undefined), variant: "destructive" }),
  });

  // Cancellation, refund request and follow-up: the server answers the outcome; nothing is presumed on screen.
  const lifecycle = useMutation({
    mutationFn: async (action: "cancel" | "refund" | "check") => {
      const { data, error } = await client.functions.invoke(FUNCTION_NAME, { body: { scope: "merchant", orderId, action } });
      let answer: any = data;
      if (error) {
        try { answer = await (error as any).context?.json?.(); } catch { answer = null; }
      }
      return (answer ?? {}) as { ok?: boolean; state?: string };
    },
    onSuccess: (answer) => {
      refresh(); setConfirming(null);
      const message = lifecycleMessage(answer.state);
      toast({ title: "Boleto Asaas", description: message.text, variant: message.ok ? undefined : "destructive" });
    },
    onError: () => { setConfirming(null); toast({ title: "Boleto Asaas", description: lifecycleMessage(undefined).text, variant: "destructive" }); },
  });

  if (!view?.available) return null;
  const charge = view.charge ?? null;
  const needsDocument = !!view.buyer?.documentRequired;
  const validDocument = buyerDocument(document);
  const canConfirm = dueDateAllowed(dueDate, view.dueDate) && (!needsDocument || (!!validDocument && buyerName.trim().length > 1)) && !request.isPending;
  const notice = charge ? operationNotice(charge) : null;
  const closed = charge ? closedNotice(charge) : null;
  const pending = operationOpen(charge?.operation);
  const payerUrl = charge?.operation?.kind === "refund" && pending ? charge.operation.payerUrl : null;
  const copyPayerUrl = async () => {
    try { await navigator.clipboard.writeText(payerUrl ?? ""); toast({ title: "Link copiado" }); }
    catch { toast({ title: "Não foi possível copiar", description: "Selecione e copie o link.", variant: "destructive" }); }
  };
  const copyLine = async () => {
    try { await navigator.clipboard.writeText(charge?.identificationField ?? ""); toast({ title: "Linha digitável copiada" }); }
    catch { toast({ title: "Não foi possível copiar", description: "Selecione e copie a linha digitável.", variant: "destructive" }); }
  };

  return (
    <>
      <div data-testid="asaas-order-boleto">
        <div className="flex flex-wrap items-center justify-between gap-2 mb-3">
          <h3 className="font-semibold">Boleto Asaas</h3>
          {charge && <Badge variant={["confirmed", "settled"].includes(charge.stage) ? "default" : "secondary"}>{stageLabel(charge.stage)}</Badge>}
        </div>

        {!charge ? (
          <div className="space-y-2">
            <Button type="button" onClick={() => setOpen(true)} disabled={!view.canIssue} className="w-full sm:w-auto">
              <FileText className="h-4 w-4 mr-2" />
              Emitir boleto Asaas
            </Button>
            {!view.canIssue && (
              <p className="text-sm text-muted-foreground">{INELIGIBLE_REASON[view.eligibility ?? ""] ?? "Este pedido não pode receber boleto no momento."}</p>
            )}
          </div>
        ) : (
          <div className="space-y-2 text-sm">
            <div className="flex justify-between gap-4"><span className="text-muted-foreground">Valor:</span><span className="font-medium">{formatMoney(charge.value)}</span></div>
            <div className="flex justify-between gap-4"><span className="text-muted-foreground">Vencimento:</span><span className="font-medium">{formatDay(charge.dueDate)}</span></div>
            {charge.confirmedAt && (
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Pagamento confirmado em:</span><span className="font-medium">{formatDay(charge.confirmedAt)}</span></div>
            )}
            {["confirmed", "settled"].includes(charge.stage) && (
              <div className="flex justify-between gap-4">
                <span className="text-muted-foreground">Liquidação financeira:</span>
                <span className="font-medium">{charge.settledAt ? `Liquidado em ${formatDay(charge.settledAt)}` : "Aguardando liquidação"}</span>
              </div>
            )}
            {["confirmed", "settled"].includes(charge.stage) && charge.orderSync && charge.orderSync !== "applied" && (
              <p className="p-2 bg-muted/50 rounded text-muted-foreground">O pagamento foi recebido, mas a situação deste pedido precisa de revisão. A ShopDrive foi avisada.</p>
            )}
            {charge.identificationField && !["confirmed", "settled", "cancelled", "refunded"].includes(charge.stage) && (
              <div className="space-y-1">
                <span className="text-muted-foreground">Linha digitável:</span>
                <div className="flex items-start gap-2">
                  <p className="flex-1 p-2 bg-muted/50 rounded font-mono text-xs break-all" data-testid="asaas-boleto-line">{formatDigitableLine(charge.identificationField)}</p>
                  <Button type="button" variant="outline" size="sm" onClick={copyLine} aria-label="Copiar linha digitável"><Copy className="h-4 w-4" /></Button>
                </div>
              </div>
            )}
            {(charge.bankSlipUrl || charge.invoiceUrl) && !["cancelled", "refunded"].includes(charge.stage) && (
              <Button type="button" variant="outline" size="sm" asChild>
                <a href={charge.bankSlipUrl ?? charge.invoiceUrl ?? "#"} target="_blank" rel="noopener noreferrer">
                  <ExternalLink className="h-4 w-4 mr-2" />Abrir boleto
                </a>
              </Button>
            )}
            {canShareBoleto(charge) && <AsaasBoletoShareButton orderId={orderId} />}
            {["issuing", "verification_required"].includes(charge.stage) && (
              <div className="space-y-2">
                <p className="text-muted-foreground">A emissão ainda não foi concluída. Nenhum novo boleto é gerado: a verificação apenas consulta o que já foi enviado.</p>
                <Button type="button" variant="outline" size="sm" disabled={request.isPending}
                  onClick={() => request.mutate(charge.stage === "issuing" ? { action: "issue", dueDate: charge.dueDate } : { action: "reconcile" })}>
                  {request.isPending ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <RefreshCw className="h-4 w-4 mr-2" />}
                  {charge.stage === "issuing" ? "Concluir emissão" : "Verificar emissão"}
                </Button>
              </div>
            )}
            {charge.stage === "review_required" && <p className="text-muted-foreground">Esta emissão está em revisão pela ShopDrive. Nenhum novo boleto será gerado para este pedido.</p>}
            {charge.stage === "rejected" && <p className="text-muted-foreground">O Asaas recusou a emissão deste boleto.</p>}
            {charge.stage === "overdue" && <p className="text-muted-foreground">O boleto venceu, mas não foi cancelado: ele continua vinculado a este pedido até ser pago ou cancelado.</p>}
            {notice && <p className="p-2 bg-muted/50 rounded text-muted-foreground" data-testid="asaas-boleto-operation">{notice}</p>}
            {payerUrl && (
              <div className="space-y-1">
                <span className="text-muted-foreground">Link para o comprador:</span>
                <div className="flex items-start gap-2">
                  <p className="flex-1 p-2 bg-muted/50 rounded font-mono text-xs break-all" data-testid="asaas-boleto-refund-link">{payerUrl}</p>
                  <Button type="button" variant="outline" size="sm" onClick={copyPayerUrl} aria-label="Copiar link do estorno"><Copy className="h-4 w-4" /></Button>
                </div>
              </div>
            )}
            {closed && <p className="text-muted-foreground" data-testid="asaas-boleto-closed">{closed}</p>}
            {(charge.canCancel || charge.canRefund || pending) && (
              <div className="flex flex-wrap gap-2 pt-1">
                {charge.canCancel && (
                  <Button type="button" variant="outline" size="sm" disabled={lifecycle.isPending} onClick={() => setConfirming("cancel")}>
                    <Ban className="h-4 w-4 mr-2" />Cancelar boleto
                  </Button>
                )}
                {charge.canRefund && (
                  <Button type="button" variant="outline" size="sm" disabled={lifecycle.isPending} onClick={() => setConfirming("refund")}>
                    <Undo2 className="h-4 w-4 mr-2" />Solicitar estorno
                  </Button>
                )}
                {pending && (
                  <Button type="button" variant="outline" size="sm" disabled={lifecycle.isPending} onClick={() => lifecycle.mutate("check")}>
                    {lifecycle.isPending ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <RefreshCw className="h-4 w-4 mr-2" />}
                    Atualizar situação
                  </Button>
                )}
              </div>
            )}
          </div>
        )}
      </div>
      <Separator />

      <Dialog open={confirming !== null} onOpenChange={(next) => !lifecycle.isPending && !next && setConfirming(null)}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <DialogTitle>{confirming === "refund" ? "Solicitar estorno do boleto" : "Cancelar boleto Asaas"}</DialogTitle>
            <DialogDescription>
              {confirming === "refund"
                ? "O Asaas gera um link para o comprador informar os dados da devolução. O valor só é devolvido depois que o Asaas concluir o estorno. O pedido e o estoque não são alterados."
                : "O boleto deixa de poder ser pago depois que o Asaas confirmar o cancelamento. O pedido não é cancelado e continua vinculado a este boleto."}
            </DialogDescription>
          </DialogHeader>
          {charge && (
            <div className="rounded-lg bg-muted/50 p-3 space-y-1 text-sm" data-testid="asaas-boleto-lifecycle-summary">
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Pedido:</span><span>{view.order?.number ?? `#${orderId.slice(0, 8)}`}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Valor:</span><span className="font-semibold">{formatMoney(charge.value)}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Vencimento:</span><span>{formatDay(charge.dueDate)}</span></div>
            </div>
          )}
          <DialogFooter className="gap-2">
            <Button type="button" variant="outline" onClick={() => setConfirming(null)} disabled={lifecycle.isPending}>Voltar</Button>
            <Button type="button" variant={confirming === "refund" ? "default" : "destructive"} disabled={lifecycle.isPending || !confirming}
              onClick={() => confirming && lifecycle.mutate(confirming)}>
              {lifecycle.isPending && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}
              {confirming === "refund" ? "Confirmar pedido de estorno" : "Confirmar cancelamento"}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <Dialog open={open} onOpenChange={(next) => !request.isPending && setOpen(next)}>
        <DialogContent className="max-w-md max-h-[90vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Emitir boleto Asaas</DialogTitle>
            <DialogDescription>Confira os dados antes de confirmar. O valor é o total do pedido e não pode ser alterado aqui.</DialogDescription>
          </DialogHeader>
          <div className="space-y-4">
            <div className="space-y-2">
              <Label htmlFor="asaas-boleto-due-date">Vencimento</Label>
              <Input id="asaas-boleto-due-date" type="date" value={dueDate} min={view.dueDate?.min} max={view.dueDate?.max} onChange={(e) => setDueDate(e.target.value)} />
              {dueDate && !dueDateAllowed(dueDate, view.dueDate) && view.dueDate && (
                <p className="text-sm text-destructive">Escolha uma data entre {formatDay(view.dueDate.min)} e {formatDay(view.dueDate.max)}.</p>
              )}
            </div>
            {needsDocument && (
              <>
                <div className="space-y-2">
                  <Label htmlFor="asaas-boleto-buyer-name">Nome do comprador</Label>
                  <Input id="asaas-boleto-buyer-name" value={buyerName} maxLength={160} onChange={(e) => setBuyerName(e.target.value)} />
                </div>
                <div className="space-y-2">
                  <Label htmlFor="asaas-boleto-document">CPF ou CNPJ do comprador</Label>
                  <Input id="asaas-boleto-document" inputMode="numeric" value={document} maxLength={18} onChange={(e) => setDocument(e.target.value)} />
                  {document && !validDocument && <p className="text-sm text-destructive">Informe um CPF ou CNPJ válido.</p>}
                </div>
              </>
            )}
            <div className="rounded-lg bg-muted/50 p-3 space-y-1 text-sm" data-testid="asaas-boleto-summary">
              <p className="font-medium">Resumo</p>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Pedido:</span><span>{view.order?.number ?? `#${orderId.slice(0, 8)}`}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Comprador:</span><span className="text-right">{(needsDocument ? buyerName : view.order?.customerName) || "—"}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Valor:</span><span className="font-semibold">{formatMoney(view.order?.total ?? "0")}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Vencimento:</span><span>{dueDateAllowed(dueDate, view.dueDate) ? formatDay(dueDate) : "—"}</span></div>
            </div>
          </div>
          <DialogFooter className="gap-2">
            <Button type="button" variant="outline" onClick={() => setOpen(false)} disabled={request.isPending}>Cancelar</Button>
            <Button type="button" disabled={!canConfirm}
              onClick={() => request.mutate({ action: "issue", dueDate, ...(needsDocument && validDocument ? { buyer: { cpfCnpj: validDocument, name: buyerName.trim() } } : {}) })}>
              {request.isPending && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}
              Confirmar emissão
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
};
