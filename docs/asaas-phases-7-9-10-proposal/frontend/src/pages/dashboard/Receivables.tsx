import { useEffect, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { useSearchParams } from "react-router-dom";
import { FileText, Loader2, RefreshCw, Search, X } from "lucide-react";
import DashboardLayout from "@/components/layout/DashboardLayout";
import { AdminPagination } from "@/components/admin/AdminPagination";
import { AsaasBoletoShareButton } from "@/components/orders/AsaasBoletoShareButton";
import { AsaasOrderBoleto } from "@/components/orders/AsaasOrderBoleto";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useMerchantStore } from "@/hooks/useMerchantStore";
import { cn } from "@/lib/utils";
import { formatDay, formatMoney, stageLabel } from "@/lib/asaasOrderBoleto";
import {
  HISTORY_ONLY_NOTICE, RECEIVABLE_INDICATORS, RECEIVABLE_STATUS_OPTIONS, confirmationLabel, parseReceivables, periodValid, receivableDay, receivableStatus, settlementLabel,
  type ReceivableRow,
} from "@/lib/asaasReceivables";

const PAGE_SIZE = 50;
const ALL = "all";

/** Contas a Receber: Asaas boletos of the store's own sales orders. Subscription invoices of ShopDrive are not shown here. */
const Receivables = () => {
  const { storeId, client, delegated, loading: storeLoading } = useMerchantStore();
  const [params, setParams] = useSearchParams();
  const search = (params.get("q") ?? "").slice(0, 80);
  const status = receivableStatus(params.get("situacao"));
  const from = receivableDay(params.get("de"));
  const to = receivableDay(params.get("ate"));
  const page = Math.max(1, Number.parseInt(params.get("pagina") ?? "1", 10) || 1);
  const [typed, setTyped] = useState(search);
  const [selected, setSelected] = useState<ReceivableRow | null>(null);
  useEffect(() => setTyped(search), [search]);

  const update = (changes: Record<string, string | null>) => setParams((previous) => {
    const next = new URLSearchParams(previous);
    for (const [key, value] of Object.entries(changes)) { if (value) next.set(key, value); else next.delete(key); }
    if (!("pagina" in changes)) next.delete("pagina");
    return next;
  });
  const validPeriod = periodValid(from, to);

  const { data: view, isLoading, isError, isFetching, refetch } = useQuery({
    queryKey: ["asaas-receivables", storeId, search, status, from, to, page],
    enabled: !!storeId && !delegated && !storeLoading && validPeriod,
    queryFn: async () => {
      const { data, error } = await (client as any).rpc("get_my_asaas_receivables", { p_search: search || null, p_status: status, p_from: from, p_to: to, p_page: page });
      if (error) throw error;
      return parseReceivables(data);
    },
  });

  const rows = view?.rows ?? [];
  const filtered = !!(search || status || from || to);
  // Consultation of the history (no issue authorization): the list is shown, and no boleto action is offered.
  const historyOnly = view?.mode !== "full";
  const actions = (row: ReceivableRow) => (
    <div className="flex flex-wrap gap-2 justify-end">
      {row.canShare && <AsaasBoletoShareButton orderId={row.orderId} compact />}
      <Button type="button" variant="outline" size="sm" onClick={() => setSelected(row)} aria-label={`Ver boleto do pedido ${row.orderNumber ?? ""}`}>
        <FileText className="h-4 w-4 mr-2" />Ver boleto
      </Button>
    </div>
  );
  const badge = (row: ReceivableRow) => (
    <Badge variant={["confirmed", "settled"].includes(row.bucket) ? "default" : row.bucket === "overdue" ? "destructive" : "secondary"}>{stageLabel(row.stage)}</Badge>
  );

  return (
    <DashboardLayout>
      <div className="space-y-6" data-testid="asaas-receivables">
        <div>
          <h1 className="text-2xl font-bold">Contas a Receber</h1>
          <p className="text-muted-foreground">Boletos Asaas dos seus pedidos de venda. As faturas da sua assinatura ShopDrive ficam em Financeiro.</p>
        </div>

        {(storeLoading || isLoading) && validPeriod && !delegated ? (
          <div className="flex items-center gap-2 text-muted-foreground py-12 justify-center"><Loader2 className="h-5 w-5 animate-spin" />Carregando...</div>
        ) : delegated || (view && !view.available) ? (
          <Card><CardContent className="py-10 text-center text-muted-foreground" data-testid="asaas-receivables-unavailable">
            Contas a Receber ainda não está disponível para esta loja.
          </CardContent></Card>
        ) : isError ? (
          <Card><CardContent className="py-10 text-center space-y-3" data-testid="asaas-receivables-error">
            <p className="text-muted-foreground">Não foi possível carregar as contas a receber. Nenhum valor é exibido para não mostrar um total incorreto.</p>
            <Button type="button" variant="outline" onClick={() => refetch()}><RefreshCw className="h-4 w-4 mr-2" />Tentar novamente</Button>
          </CardContent></Card>
        ) : (
          <>
            {historyOnly && (
              <div className="rounded-lg border bg-muted/50 p-4 text-sm text-muted-foreground" role="status" data-testid="asaas-receivables-history-only">{HISTORY_ONLY_NOTICE}</div>
            )}
            <div className="grid gap-3 grid-cols-2 lg:grid-cols-3 xl:grid-cols-6" data-testid="asaas-receivables-indicators">
              {RECEIVABLE_INDICATORS.map(({ key, label, hint }) => {
                const value = view?.indicators?.[key];
                return (
                  <Card key={key} role="button" tabIndex={0} aria-pressed={status === key} data-testid={`asaas-receivables-indicator-${key}`}
                    onClick={() => update({ situacao: status === key ? null : key })}
                    onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); update({ situacao: status === key ? null : key }); } }}
                    className={cn("cursor-pointer transition-colors hover:bg-muted/50", status === key && "ring-2 ring-primary")}>
                    <CardHeader className="pb-1 p-4"><CardTitle className="text-sm font-medium">{label}</CardTitle></CardHeader>
                    <CardContent className="p-4 pt-0">
                      <div className="text-lg font-bold">{value ? formatMoney(value.amount) : "—"}</div>
                      <p className="text-xs text-muted-foreground">{value ? `${value.count} ${value.count === 1 ? "boleto" : "boletos"}` : hint}</p>
                    </CardContent>
                  </Card>
                );
              })}
            </div>

            <Card>
              <CardContent className="p-4">
                <form className="grid gap-3 md:grid-cols-[1fr_200px_160px_160px_auto] md:items-end" onSubmit={(e) => { e.preventDefault(); update({ q: typed.trim() || null }); }}>
                  <div className="space-y-1">
                    <Label htmlFor="receivables-search">Buscar</Label>
                    <div className="relative">
                      <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
                      <Input id="receivables-search" className="pl-9" placeholder="Número do pedido ou comprador" maxLength={80} value={typed}
                        onChange={(e) => setTyped(e.target.value)} onBlur={() => typed.trim() !== search && update({ q: typed.trim() || null })} />
                    </div>
                  </div>
                  <div className="space-y-1">
                    <Label htmlFor="receivables-status">Situação</Label>
                    <Select value={status ?? ALL} onValueChange={(value) => update({ situacao: value === ALL ? null : value })}>
                      <SelectTrigger id="receivables-status"><SelectValue /></SelectTrigger>
                      <SelectContent>
                        <SelectItem value={ALL}>Todas</SelectItem>
                        {RECEIVABLE_STATUS_OPTIONS.map((o) => <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>)}
                      </SelectContent>
                    </Select>
                  </div>
                  <div className="space-y-1">
                    <Label htmlFor="receivables-from">Vencimento de</Label>
                    <Input id="receivables-from" type="date" value={from ?? ""} onChange={(e) => update({ de: e.target.value || null })} />
                  </div>
                  <div className="space-y-1">
                    <Label htmlFor="receivables-to">Vencimento até</Label>
                    <Input id="receivables-to" type="date" value={to ?? ""} onChange={(e) => update({ ate: e.target.value || null })} />
                  </div>
                  <div className="flex gap-2">
                    <Button type="submit" variant="outline">Buscar</Button>
                    {filtered && (
                      <Button type="button" variant="ghost" onClick={() => { setTyped(""); setParams(new URLSearchParams()); }}><X className="h-4 w-4 mr-1" />Limpar</Button>
                    )}
                  </div>
                </form>
                {!validPeriod && <p className="text-sm text-destructive mt-2">A data inicial deve ser anterior ou igual à data final.</p>}
              </CardContent>
            </Card>

            <Card>
              <CardContent className="p-0">
                <div className="flex flex-wrap items-center justify-between gap-2 p-4 border-b text-sm" data-testid="asaas-receivables-total">
                  <span className="font-medium">
                    Total geral: {view?.total?.count ?? 0} {(view?.total?.count ?? 0) === 1 ? "boleto" : "boletos"} · {formatMoney(view?.total?.amount ?? "0")} emitidos
                  </span>
                  {isFetching && <Loader2 className="h-4 w-4 animate-spin text-muted-foreground" />}
                </div>
                {rows.length === 0 ? (
                  <p className="p-10 text-center text-muted-foreground">{filtered ? "Nenhum boleto encontrado com esses filtros." : "Nenhum boleto Asaas emitido até agora."}</p>
                ) : (
                  <>
                    <div className="hidden md:block overflow-x-auto">
                      <Table>
                        <TableHeader>
                          <TableRow>
                            <TableHead>Pedido</TableHead><TableHead>Comprador</TableHead><TableHead className="text-right">Valor</TableHead>
                            <TableHead>Vencimento</TableHead><TableHead>Situação</TableHead><TableHead>Confirmação</TableHead>
                            <TableHead>Liquidação</TableHead>{!historyOnly && <TableHead className="text-right">Ações</TableHead>}
                          </TableRow>
                        </TableHeader>
                        <TableBody>
                          {rows.map((row) => (
                            <TableRow key={row.orderId} data-testid="asaas-receivables-row">
                              <TableCell className="font-medium whitespace-nowrap">{row.orderNumber ?? `#${row.orderId.slice(0, 8)}`}</TableCell>
                              <TableCell className="max-w-[220px] truncate">{row.customerName || "—"}</TableCell>
                              <TableCell className="text-right whitespace-nowrap">{formatMoney(row.value)}</TableCell>
                              <TableCell className="whitespace-nowrap">{formatDay(row.dueDate)}</TableCell>
                              <TableCell>{badge(row)}</TableCell>
                              <TableCell className="whitespace-nowrap">{confirmationLabel(row)}</TableCell>
                              <TableCell className="whitespace-nowrap">{settlementLabel(row)}</TableCell>
                              {!historyOnly && <TableCell>{actions(row)}</TableCell>}
                            </TableRow>
                          ))}
                        </TableBody>
                      </Table>
                    </div>
                    <div className="md:hidden divide-y">
                      {rows.map((row) => (
                        <div key={row.orderId} className="p-4 space-y-2 text-sm" data-testid="asaas-receivables-card">
                          <div className="flex items-start justify-between gap-2">
                            <div className="min-w-0">
                              <p className="font-medium">{row.orderNumber ?? `#${row.orderId.slice(0, 8)}`}</p>
                              <p className="text-muted-foreground truncate">{row.customerName || "—"}</p>
                            </div>
                            {badge(row)}
                          </div>
                          <div className="grid grid-cols-2 gap-x-4 gap-y-1">
                            <span className="text-muted-foreground">Valor</span><span className="text-right font-medium">{formatMoney(row.value)}</span>
                            <span className="text-muted-foreground">Vencimento</span><span className="text-right">{formatDay(row.dueDate)}</span>
                            <span className="text-muted-foreground">Confirmação</span><span className="text-right">{confirmationLabel(row)}</span>
                            <span className="text-muted-foreground">Liquidação</span><span className="text-right">{settlementLabel(row)}</span>
                          </div>
                          {!historyOnly && actions(row)}
                        </div>
                      ))}
                    </div>
                  </>
                )}
                {(view?.total?.count ?? 0) > PAGE_SIZE && (
                  <div className="p-4 border-t">
                    <AdminPagination page={page} totalItems={view?.total?.count ?? 0} pageSize={PAGE_SIZE} itemLabel="boletos"
                      onPageChange={(next) => update({ pagina: next > 1 ? String(next) : null })} disabled={isFetching} />
                  </div>
                )}
              </CardContent>
            </Card>
          </>
        )}
      </div>

      <Dialog open={!!selected} onOpenChange={(next) => !next && setSelected(null)}>
        <DialogContent className="max-w-lg max-h-[90vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Pedido {selected?.orderNumber ?? ""}</DialogTitle>
            <DialogDescription>{selected?.customerName || "Comprador não informado"}</DialogDescription>
          </DialogHeader>
          {selected && <AsaasOrderBoleto orderId={selected.orderId} />}
        </DialogContent>
      </Dialog>
    </DashboardLayout>
  );
};

export default Receivables;
