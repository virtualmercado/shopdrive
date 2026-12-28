import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useSearchParams } from "react-router-dom";
import { AlertTriangle, CheckCircle2, Loader2, RefreshCw, Search, Unlock } from "lucide-react";
import AdminLayout from "@/components/layout/AdminLayout";
import { AdminPagination } from "@/components/admin/AdminPagination";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { toast } from "@/hooks/use-toast";
import { supabase } from "@/integrations/supabase/client";
import { formatDay, formatMoney, stageLabel } from "@/lib/asaasOrderBoleto";
import {
  ASAAS_ISSUE_AUTHORIZATION_CHANGES_ENABLED, CHARGE_VIEWS, accountStatusLabel, approvalLabel, chargeView, eventStatusLabel, formatDateTime,
  recoveryScheduleLabel, releaseMessage, releaseReasonValid, releaseVerdictLabel, syncLabel, webhookHealth,
  type AsaasMasterCharge, type AsaasMasterOverview,
} from "@/lib/asaasMasterManagement";

const PAGE_SIZE = 50;
const TABS = ["visao-geral", "lojas", "cobrancas", "eventos"];

/** Master management of the Asaas BaaS integration. Readings come from the database; nothing here calls the provider. */
const AdminAsaas = () => {
  const queryClient = useQueryClient();
  const [params, setParams] = useSearchParams();
  const tab = TABS.includes(params.get("tab") ?? "") ? params.get("tab") as string : "visao-geral";
  const view = chargeView(params.get("visao"));
  const search = (params.get("q") ?? "").slice(0, 80);
  const page = Math.max(1, Number.parseInt(params.get("pagina") ?? "1", 10) || 1);
  const [typed, setTyped] = useState(search);
  const [releasing, setReleasing] = useState<AsaasMasterCharge | null>(null);
  const [reason, setReason] = useState("");

  const update = (changes: Record<string, string | null>) => setParams((previous) => {
    const next = new URLSearchParams(previous);
    for (const [key, value] of Object.entries(changes)) { if (value) next.set(key, value); else next.delete(key); }
    if (!("pagina" in changes)) next.delete("pagina");
    return next;
  });

  const overview = useQuery({
    queryKey: ["admin-asaas-overview"],
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc("admin_get_asaas_baas_overview");
      if (error || !data?.summary) throw error ?? new Error("unavailable");
      return data as AsaasMasterOverview;
    },
  });
  const charges = useQuery({
    queryKey: ["admin-asaas-charges", search, view, page],
    enabled: tab === "cobrancas",
    queryFn: async () => {
      const { data, error } = await (supabase as any).rpc("admin_list_asaas_charges", { p_search: search || null, p_view: view, p_page: page });
      if (error || data?.state !== "listed") throw error ?? new Error("unavailable");
      return data as { total: number; rows: AsaasMasterCharge[] };
    },
  });

  // Administrative release (migration 0106): the existing backend function records it; the database decides eligibility.
  const release = useMutation({
    mutationFn: async (input: { chargeId: string; reason: string }) => {
      const { data, error } = await supabase.functions.invoke("asaas-manage-charge", {
        body: { scope: "master", action: "release", environment: "sandbox", chargeId: input.chargeId, reason: input.reason.trim() },
      });
      let answer: any = data;
      if (error) { try { answer = await (error as any).context?.json?.(); } catch { answer = null; } }
      return (answer ?? {}) as { ok?: boolean; state?: string; error?: string; code?: string | null };
    },
    onSuccess: (answer) => {
      const message = releaseMessage(answer);
      toast({ title: "Liberação administrativa", description: message.text, variant: message.ok ? undefined : "destructive" });
      setReleasing(null); setReason("");
      queryClient.invalidateQueries({ queryKey: ["admin-asaas-charges"] });
      queryClient.invalidateQueries({ queryKey: ["admin-asaas-overview"] });
    },
    onError: () => toast({ title: "Liberação administrativa", description: releaseMessage(null).text, variant: "destructive" }),
  });

  const summary = overview.data?.summary;
  const stores = overview.data?.stores ?? [];
  const events = overview.data?.pendingEvents ?? [];
  const unavailable = (retry: () => void) => (
    <Card><CardContent className="py-10 text-center space-y-3" data-testid="admin-asaas-unavailable">
      <p className="text-muted-foreground">Indisponível. Nenhum número é exibido para não mostrar uma situação incorreta.</p>
      <Button type="button" variant="outline" onClick={retry}><RefreshCw className="h-4 w-4 mr-2" />Tentar novamente</Button>
    </CardContent></Card>
  );
  const loading = <div className="flex items-center gap-2 text-muted-foreground py-12 justify-center"><Loader2 className="h-5 w-5 animate-spin" />Carregando...</div>;
  const healthBadge = (tone: "ok" | "attention" | "off", label: string) => (
    <Badge variant={tone === "ok" ? "default" : tone === "attention" ? "destructive" : "secondary"}>{label}</Badge>
  );
  const indicators: { label: string; value: number | undefined; hint: string }[] = [
    { label: "Subcontas", value: summary?.subaccounts, hint: `${summary?.activeSubaccounts ?? 0} ativas` },
    { label: "Lojas autorizadas a emitir", value: summary?.authorizedStores, hint: `${summary?.visualAccessStores ?? 0} com acesso visual` },
    { label: "Cobranças", value: summary?.charges, hint: `${summary?.releases ?? 0} liberadas` },
    { label: "Divergências", value: summary?.divergences, hint: "Pedido e boleto em revisão" },
    { label: "Eventos pendentes", value: summary?.pendingEvents, hint: `${summary?.heldEvents ?? 0} retidos` },
    { label: "Cancelamentos e estornos em andamento", value: summary?.openOperations, hint: "Aguardando o Asaas" },
  ];

  return (
    <AdminLayout>
      <div className="space-y-6" data-testid="admin-asaas">
        <div>
          <h1 className="text-2xl font-bold">Asaas BaaS</h1>
          <p className="text-muted-foreground">Boletos Asaas dos pedidos de venda dos lojistas. Ambiente de testes (Sandbox); produção desligada.</p>
        </div>

        <Tabs value={tab} onValueChange={(value) => update({ tab: value === "visao-geral" ? null : value, visao: null, q: null })}>
          <TabsList className="flex flex-wrap h-auto">
            <TabsTrigger value="visao-geral">Visão geral</TabsTrigger>
            <TabsTrigger value="lojas">Lojas e subcontas</TabsTrigger>
            <TabsTrigger value="cobrancas">Cobranças</TabsTrigger>
            <TabsTrigger value="eventos">Eventos pendentes</TabsTrigger>
          </TabsList>

          <TabsContent value="visao-geral" className="space-y-4">
            {overview.isLoading ? loading : overview.isError || !summary ? unavailable(() => overview.refetch()) : (
              <>
                <div className="grid gap-3 grid-cols-2 lg:grid-cols-3" data-testid="admin-asaas-indicators">
                  {indicators.map((item) => (
                    <Card key={item.label}>
                      <CardHeader className="p-4 pb-1"><CardTitle className="text-sm font-medium">{item.label}</CardTitle></CardHeader>
                      <CardContent className="p-4 pt-0"><div className="text-2xl font-bold">{item.value ?? "—"}</div><p className="text-xs text-muted-foreground">{item.hint}</p></CardContent>
                    </Card>
                  ))}
                </div>
                <Card>
                  <CardHeader><CardTitle className="text-lg">Saúde da integração</CardTitle><CardDescription>Situação registrada no banco; nenhuma consulta ao Asaas é feita por esta tela.</CardDescription></CardHeader>
                  <CardContent className="space-y-2 text-sm" data-testid="admin-asaas-health">
                    {[
                      { ok: summary.productionSubaccounts === 0, text: summary.productionSubaccounts === 0 ? "Produção desligada: nenhuma subconta fora do Sandbox." : `${summary.productionSubaccounts} subconta(s) fora do Sandbox.` },
                      { ok: summary.authorizedStores === 0, text: summary.authorizedStores === 0 ? "Emissão desligada: nenhuma loja autorizada a emitir." : `${summary.authorizedStores} loja(s) autorizada(s) a emitir.` },
                      { ok: summary.pendingEvents === 0, text: summary.pendingEvents === 0 ? "Nenhuma notificação financeira pendente." : `${summary.pendingEvents} notificação(ões) financeira(s) pendente(s).` },
                      { ok: summary.divergences === 0, text: summary.divergences === 0 ? "Nenhuma divergência entre boleto e pedido." : `${summary.divergences} cobrança(s) em divergência ou revisão.` },
                      { ok: summary.recoverySchedules === 0, text: `Recuperação programada de notificações: ${recoveryScheduleLabel(summary.recoverySchedules)}.` },
                    ].map((line) => (
                      <div key={line.text} className="flex items-start gap-2">
                        {line.ok ? <CheckCircle2 className="h-4 w-4 mt-0.5 text-green-600 shrink-0" /> : <AlertTriangle className="h-4 w-4 mt-0.5 text-amber-600 shrink-0" />}
                        <span>{line.text}</span>
                      </div>
                    ))}
                    <p className="text-muted-foreground pt-2">Cancelamento, estorno e emissão pelo lojista permanecem desligados. A liberação administrativa de cobranças encerradas está na aba Cobranças.</p>
                  </CardContent>
                </Card>
              </>
            )}
          </TabsContent>

          <TabsContent value="lojas" className="space-y-4">
            {overview.isLoading ? loading : overview.isError ? unavailable(() => overview.refetch()) : (
              <Card>
                <CardHeader>
                  <CardTitle className="text-lg">Lojas, subcontas e autorização de emissão</CardTitle>
                  <CardDescription>A autorização de emissão é individual por loja. Nesta etapa todas permanecem desabilitadas e não podem ser alteradas por aqui.</CardDescription>
                </CardHeader>
                <CardContent className="p-0">
                  {stores.length === 0 ? <p className="p-10 text-center text-muted-foreground">Nenhuma loja com registro Asaas.</p> : (
                    <div className="divide-y" data-testid="admin-asaas-stores">
                      {stores.map((store) => {
                        const health = webhookHealth(store);
                        return (
                          <div key={store.storeId} className="p-4 grid gap-3 md:grid-cols-[1.2fr_1fr_1fr_auto] md:items-center text-sm" data-testid="admin-asaas-store">
                            <div className="min-w-0">
                              <p className="font-medium truncate">{store.storeName}</p>
                              <div className="flex flex-wrap gap-1 mt-1">
                                {store.homologation && <Badge variant="outline">Homologação</Badge>}
                                <Badge variant="secondary">{store.visualAccess ? "Acesso visual liberado" : "Sem acesso visual"}</Badge>
                              </div>
                            </div>
                            <div>
                              <p className="text-muted-foreground">Subconta</p>
                              <p className="font-medium">{accountStatusLabel(store.account?.status)}</p>
                              {store.account && (
                                <p className="text-xs text-muted-foreground">
                                  Cadastro {approvalLabel(store.account.commercial)} · Banco {approvalLabel(store.account.bankAccount)} · Documentos {approvalLabel(store.account.documents)} · Geral {approvalLabel(store.account.general)}
                                </p>
                              )}
                            </div>
                            <div>
                              <p className="text-muted-foreground">Notificações financeiras</p>
                              {healthBadge(health.tone, health.label)}
                              {store.webhook && (
                                <p className="text-xs text-muted-foreground mt-1">
                                  {store.webhook.events} recebidas · última em {formatDateTime(store.webhook.lastEventAt)}{store.webhook.held > 0 ? ` · ${store.webhook.held} retidas` : ""}
                                </p>
                              )}
                              <p className="text-xs text-muted-foreground">{store.charges.total} cobranças · {store.charges.open} em aberto · {store.charges.review} em revisão</p>
                            </div>
                            <div className="flex items-center gap-2">
                              <Switch id={`issue-${store.storeId}`} checked={store.chargeIssueEnabled} disabled={!ASAAS_ISSUE_AUTHORIZATION_CHANGES_ENABLED}
                                aria-label={`Emissão de boletos para ${store.storeName}`} />
                              <Label htmlFor={`issue-${store.storeId}`} className="text-sm">{store.chargeIssueEnabled ? "Emissão habilitada" : "Emissão desabilitada"}</Label>
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  )}
                </CardContent>
              </Card>
            )}
          </TabsContent>

          <TabsContent value="cobrancas" className="space-y-4">
            <Card>
              <CardContent className="p-4">
                <form className="grid gap-3 md:grid-cols-[1fr_280px_auto] md:items-end" onSubmit={(e) => { e.preventDefault(); update({ q: typed.trim() || null }); }}>
                  <div className="space-y-1">
                    <Label htmlFor="admin-asaas-search">Buscar</Label>
                    <div className="relative">
                      <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
                      <Input id="admin-asaas-search" className="pl-9" placeholder="Loja ou número do pedido" maxLength={80} value={typed} onChange={(e) => setTyped(e.target.value)} />
                    </div>
                  </div>
                  <div className="space-y-1">
                    <Label htmlFor="admin-asaas-view">Situação</Label>
                    <Select value={view} onValueChange={(value) => update({ visao: value === "all" ? null : value })}>
                      <SelectTrigger id="admin-asaas-view"><SelectValue /></SelectTrigger>
                      <SelectContent>{CHARGE_VIEWS.map((v) => <SelectItem key={v.value} value={v.value}>{v.label}</SelectItem>)}</SelectContent>
                    </Select>
                  </div>
                  <Button type="submit" variant="outline">Buscar</Button>
                </form>
              </CardContent>
            </Card>
            {charges.isLoading ? loading : charges.isError ? unavailable(() => charges.refetch()) : (
              <Card>
                <CardContent className="p-0">
                  <div className="p-4 border-b text-sm font-medium" data-testid="admin-asaas-charges-total">Total: {charges.data?.total ?? 0} cobranças</div>
                  {(charges.data?.rows ?? []).length === 0 ? <p className="p-10 text-center text-muted-foreground">Nenhuma cobrança encontrada.</p> : (
                    <>
                      <div className="hidden lg:block overflow-x-auto">
                        <Table>
                          <TableHeader><TableRow>
                            <TableHead>Loja</TableHead><TableHead>Pedido</TableHead><TableHead className="text-right">Valor</TableHead><TableHead>Vencimento</TableHead>
                            <TableHead>Situação financeira</TableHead><TableHead>Liberação</TableHead><TableHead className="text-right">Ações</TableHead>
                          </TableRow></TableHeader>
                          <TableBody>
                            {charges.data!.rows.map((row) => (
                              <TableRow key={row.chargeId} data-testid="admin-asaas-charge">
                                <TableCell className="max-w-[200px]"><span className="block truncate font-medium">{row.storeName}</span>{row.homologation && <Badge variant="outline">Homologação</Badge>}</TableCell>
                                <TableCell className="whitespace-nowrap">{row.orderNumber ?? `#${row.orderId.slice(0, 8)}`}</TableCell>
                                <TableCell className="text-right whitespace-nowrap">{formatMoney(row.value)}</TableCell>
                                <TableCell className="whitespace-nowrap">{formatDay(row.dueDate)}</TableCell>
                                <TableCell>{chargeSituation(row)}</TableCell>
                                <TableCell className="max-w-[260px] text-sm">{releaseCell(row)}</TableCell>
                                <TableCell className="text-right">{releaseAction(row, setReleasing)}</TableCell>
                              </TableRow>
                            ))}
                          </TableBody>
                        </Table>
                      </div>
                      <div className="lg:hidden divide-y">
                        {charges.data!.rows.map((row) => (
                          <div key={row.chargeId} className="p-4 space-y-2 text-sm" data-testid="admin-asaas-charge-card">
                            <div className="flex items-start justify-between gap-2">
                              <div className="min-w-0"><p className="font-medium truncate">{row.storeName}</p><p className="text-muted-foreground">{row.orderNumber ?? `#${row.orderId.slice(0, 8)}`} · {formatMoney(row.value)} · vence {formatDay(row.dueDate)}</p></div>
                              {row.homologation && <Badge variant="outline">Homologação</Badge>}
                            </div>
                            {chargeSituation(row)}
                            <div>{releaseCell(row)}</div>
                            {releaseAction(row, setReleasing)}
                          </div>
                        ))}
                      </div>
                    </>
                  )}
                  {(charges.data?.total ?? 0) > PAGE_SIZE && (
                    <div className="p-4 border-t">
                      <AdminPagination page={page} totalItems={charges.data?.total ?? 0} pageSize={PAGE_SIZE} itemLabel="cobranças"
                        onPageChange={(next) => update({ pagina: next > 1 ? String(next) : null })} disabled={charges.isFetching} />
                    </div>
                  )}
                </CardContent>
              </Card>
            )}
          </TabsContent>

          <TabsContent value="eventos" className="space-y-4">
            {overview.isLoading ? loading : overview.isError ? unavailable(() => overview.refetch()) : (
              <Card>
                <CardHeader>
                  <CardTitle className="text-lg">Notificações financeiras pendentes</CardTitle>
                  <CardDescription>Recuperação programada: {recoveryScheduleLabel(summary?.recoverySchedules)}. Nenhuma recuperação é disparada por esta tela.</CardDescription>
                </CardHeader>
                <CardContent className="p-0">
                  {events.length === 0 ? <p className="p-10 text-center text-muted-foreground" data-testid="admin-asaas-no-events">Nenhuma notificação financeira pendente.</p> : (
                    <div className="divide-y" data-testid="admin-asaas-events">
                      {events.map((event) => (
                        <div key={event.eventRowId} className="p-4 grid gap-1 md:grid-cols-[1.2fr_1fr_1fr] text-sm" data-testid="admin-asaas-event">
                          <div className="min-w-0"><p className="font-medium truncate">{event.storeName}</p><p className="text-muted-foreground break-all">{event.eventType}</p></div>
                          <div><p>{eventStatusLabel(event.status)}</p><p className="text-xs text-muted-foreground">{event.attempts} tentativa(s){event.linkedToCharge ? " · vinculada a uma cobrança" : ""}</p></div>
                          <div className="text-muted-foreground"><p>Recebida em {formatDateTime(event.receivedAt)}</p>{event.nextAttemptAt && <p>Próxima tentativa prevista: {formatDateTime(event.nextAttemptAt)}</p>}</div>
                        </div>
                      ))}
                    </div>
                  )}
                </CardContent>
              </Card>
            )}
          </TabsContent>
        </Tabs>
      </div>

      <Dialog open={!!releasing} onOpenChange={(next) => !release.isPending && !next && (setReleasing(null), setReason(""))}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <DialogTitle>Liberar cobrança encerrada</DialogTitle>
            <DialogDescription>
              O pedido deixa de ficar preso a este boleto e pode receber por outro meio de pagamento. O pedido e o estoque não são alterados, nenhum novo boleto Asaas é emitido e a liberação fica registrada com o seu usuário e o motivo.
            </DialogDescription>
          </DialogHeader>
          {releasing && (
            <div className="rounded-lg bg-muted/50 p-3 space-y-1 text-sm" data-testid="admin-asaas-release-summary">
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Loja:</span><span className="text-right">{releasing.storeName}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Pedido:</span><span>{releasing.orderNumber ?? `#${releasing.orderId.slice(0, 8)}`}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Valor:</span><span className="font-semibold">{formatMoney(releasing.value)}</span></div>
              <div className="flex justify-between gap-4"><span className="text-muted-foreground">Parecer:</span><span className="text-right">{releaseVerdictLabel(releasing.releaseVerdict)}</span></div>
            </div>
          )}
          <div className="space-y-2">
            <Label htmlFor="admin-asaas-release-reason">Motivo da liberação (obrigatório)</Label>
            <Textarea id="admin-asaas-release-reason" rows={3} maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Descreva por que esta cobrança está sendo liberada" />
            {reason.length > 0 && !releaseReasonValid(reason) && <p className="text-sm text-destructive">Informe um motivo com 10 a 500 caracteres.</p>}
          </div>
          <DialogFooter className="gap-2">
            <Button type="button" variant="outline" onClick={() => { setReleasing(null); setReason(""); }} disabled={release.isPending}>Voltar</Button>
            <Button type="button" disabled={!releasing || !releaseReasonValid(reason) || release.isPending}
              onClick={() => releasing && release.mutate({ chargeId: releasing.chargeId, reason })}>
              {release.isPending && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}Confirmar liberação
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </AdminLayout>
  );
};

function chargeSituation(row: AsaasMasterCharge) {
  const sync = syncLabel(row.syncStatus, row.syncCode);
  return (
    <div className="space-y-1">
      <Badge variant={["confirmed", "settled"].includes(row.stage) ? "default" : "secondary"}>{stageLabel(row.stage)}</Badge>
      {sync && <p className="text-xs text-amber-700">{sync}</p>}
      {row.openOperation && <p className="text-xs text-muted-foreground">{row.openOperation.kind === "refund" ? "Estorno" : "Cancelamento"} em andamento</p>}
    </div>
  );
}
function releaseCell(row: AsaasMasterCharge) {
  if (row.release) return <span>Liberada em {formatDateTime(row.release.at)}<span className="block text-xs text-muted-foreground break-words">Motivo: {row.release.reason}</span></span>;
  return <span className={row.canRelease ? "" : "text-muted-foreground"}>{releaseVerdictLabel(row.releaseVerdict)}</span>;
}
function releaseAction(row: AsaasMasterCharge, open: (row: AsaasMasterCharge) => void) {
  if (!row.canRelease) return null;
  return <Button type="button" variant="outline" size="sm" onClick={() => open(row)}><Unlock className="h-4 w-4 mr-2" />Liberar</Button>;
}

export default AdminAsaas;
