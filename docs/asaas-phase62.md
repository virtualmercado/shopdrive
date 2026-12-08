# ShopDrive + Asaas — Fase 6.2: Webhooks financeiros seguros

> Este relatório descreve a primeira versão. A proposta foi refinada em 08/12/2026: ver `docs/asaas-phase62-refinement.md`, que prevalece (novos SHA, matriz de estornos, reconciliação com revisão e roteamento fail-safe).

Desenvolvimento exclusivamente local e simulado. Nada foi aplicado ao banco real, publicado ou enviado ao Asaas.

## Arquitetura

```text
Asaas (POST, asaas-access-token)
  -> routeAsaasWebhook                      evento PAYMENT_* -> caminho financeiro; demais -> handler cadastral atual, sem mudanca
  -> handleAsaasFinancialWebhook
       1. token da subconta: hash + comparacao em tempo constante (mecanismo existente)
       2. corpo saneado (sem dados pessoais, cartao, descricao ou links) + hash canonico
       3. record_asaas_financial_webhook_event     transacao 1: persistencia duravel e idempotente
       4. process_asaas_financial_webhook_event    transacao 2: cobranca + conclusao do evento, juntas
       5. recover_asaas_financial_webhook_events   eventos que aguardavam (ordem do provedor)
       6. apply_asaas_charge_provider_snapshot     so quando o banco pede; estado oficial simulado nesta fase
```

- Loja, ambiente e subconta vêm do vínculo persistido da subconta autenticada; o corpo do evento nunca escolhe a loja.
- Se a persistência falha, a resposta é 503. Depois de persistido, a resposta é 200 mesmo que o processamento falhe: o evento fica recuperável.
- A decisão sobre o que cada evento pode mudar existe só no banco (uma única matriz).
- Production permanece bloqueado: as RPCs só procuram a subconta Sandbox e a tabela só aceita `sandbox`.

### Por que uma tabela própria para eventos financeiros
`asaas_webhook_events` não foi reutilizada para os eventos financeiros porque `reconcile_asaas_account_events` encerra como `ignored` todo evento pendente da loja nessa tabela, e a reconciliação cadastral é disparada por qualquer pendência ali (com consulta ao provedor). Um evento financeiro aguardando vínculo seria perdido. Além disso, a chave ali é só o identificador do evento; a nova identidade é provedor + ambiente + subconta + identificador. Os Webhooks cadastrais, suas funções e sua tabela não foram alterados.

### Ligação ao ponto de entrada publicado
`index.ts` e `webhook.ts` de `asaas-webhook` não foram modificados. `routeAsaasWebhook` está implementado e testado, mas a troca de `handleAsaasWebhook` por ele no ponto de entrada (com as dependências reais) fica para a etapa de publicação autorizada, depois da aplicação da migration. Até lá, um evento `PAYMENT_*` segue o comportamento atual: é registrado em `asaas_webhook_events` como `ignored`.

## Arquivos

| Arquivo | Conteúdo |
|---|---|
| `supabase/functions/asaas-webhook/financialEvents.ts` | Leitura, saneamento e hash canônico do evento (novo) |
| `supabase/functions/asaas-webhook/financialWebhook.ts` | Handler financeiro e roteador (novo; não importado pelo ponto de entrada) |
| `supabase/functions/asaas-webhook/financialWebhook_test.ts` | 14 testes simulados (novo) |
| `docs/asaas-phase62-migration-0100-proposal.sql` | Proposta de migration 0100, **não aplicada** |
| `docs/asaas-phase62-migration-0100-rollback.sql` | Referência de reversão (nunca automática) |
| `scripts/test-asaas-financial-webhook-db.py` | 126 verificações em PostgreSQL descartável |
| `scripts/asaasFinancialWebhookLocalIntegration.ts` | Handler real contra a réplica local, sem rede |
| `docs/asaas-phase62-test-output.txt` | Saída integral dos testes |

Nenhum arquivo existente de função, migration, tela, checkout ou gateway foi alterado.

## Matriz de eventos financeiros

Situações locais: `pending`, `viewed`, `overdue`, `confirmed`, `settled`, `cancelled`, `refunded`.

| Evento | Efeito | Quando não se aplica |
|---|---|---|
| `PAYMENT_CREATED` | Nenhum (registrado e concluído) | — |
| `PAYMENT_UPDATED` | Nenhum, se valor e vencimento são os autorizados | Termos diferentes: retido `TERMS_DIVERGENCE` |
| `PAYMENT_BANK_SLIP_VIEWED`, `PAYMENT_CHECKOUT_VIEWED` | `pending` → `viewed`. Nunca confirma pagamento | Demais situações: atrasado, sem efeito |
| `PAYMENT_OVERDUE` | `pending`/`viewed` → `overdue` | Paga, cancelada ou estornada: atrasado |
| `PAYMENT_CONFIRMED` | → `confirmed` (data, valor líquido e taxa) | Já liquidada ou estornada: atrasado |
| `PAYMENT_RECEIVED` | → `settled` | Estornada: atrasado |
| `PAYMENT_DELETED` | Aberta → `cancelled` (exclusão da cobrança) | Mais antigo que a última restauração: atrasado. Cobrança paga: pede estado oficial |
| `PAYMENT_RESTORED` | `cancelled` → `pending` ou `overdue`, conforme o provedor | Mais antigo que a última exclusão: atrasado |
| `PAYMENT_BANK_SLIP_CANCELLED` | Só registra `bank_slip_cancelled_at`. Não cancela nem exclui a cobrança | — |
| `PAYMENT_REFUNDED` | `confirmed`/`settled` → `refunded`, total devolvido = valor autorizado | Cobrança ainda não paga: aguarda o pagamento |
| `PAYMENT_PARTIALLY_REFUNDED` | Mantém a situação; registra o total devolvido (só estornos concluídos); nunca diminui | Sem valor concluído ou igual/maior que o total: pede estado oficial |
| `PAYMENT_REFUND_IN_PROGRESS`, `PAYMENT_REFUND_DENIED` | Nenhum (registrado e concluído) | — |
| Chargeback, negativação, Split, antecipação, análise de risco de cartão, recebimento em dinheiro desfeito e qualquer tipo desconhecido | Nenhum | Retido `UNSUPPORTED_EVENT`, identificável e reprocessável |

Estados do evento: `received`/`error` (pendente, recuperável), `held` (retido para revisão, sem efeito), `processed`/`ignored` (final, não reabre).

## Autenticação e isolamento
- Token individual da subconta, hash SHA-256 e comparação em tempo constante; a RPC confere de novo o hash sob bloqueio da subconta.
- Evento que cita outra conta do provedor: retido `ACCOUNT_MISMATCH`, nunca processado.
- Pagamento de outra loja: retido `CROSS_TENANT_PAYMENT`; a cobrança da outra loja não é tocada.
- Uma loja não processa nem reconcilia evento ou cobrança de outra.

## Idempotência
- Chave única: provedor + ambiente + subconta + identificador do evento.
- Repetição: um único registro. Mesmo identificador com outro conteúdo: não substitui, deixa contagem de conflito.
- Processamento concorrente: bloqueio da cobrança e depois do evento; aplica uma única vez.
- Fora de ordem: matriz de situações (a da 0098), marca de exclusão/restauração e espera pelo evento anterior.

## Vínculo e termos
- Nenhum evento vincula uma cobrança: sem pagamento vinculado, o evento fica pendente (`CHARGE_NOT_LINKED` ou `CHARGE_UNKNOWN`). O vínculo exige as evidências de envio da 0098 e pertence à fase de emissão.
- Antes de qualquer efeito: mesma referência externa, mesmo pagador, mesmo tipo, mesmo valor autorizado e mesmo vencimento. `original_value`, `original_due_date`, moeda e vínculos nunca são reescritos.

## Escritas
- Quatro RPCs `SECURITY DEFINER`, executáveis só por `service_role`, com a assertiva de executor da 0098 como primeira instrução.
- Tabela nova com a guarda de escrita da 0098; `service_role` só lê. Histórico não é apagado nem truncado.
- Nenhum papel administrado pela plataforma é citado ou alterado.

## Proposta de migration 0100 (não aplicada)
- Arquivo: `docs/asaas-phase62-migration-0100-proposal.sql`
- SHA-256: `6c6a94a27610d744aa3e9922139a0332cf14699b1b949d97ab105905018fa3d8`
- Reversão de referência: `docs/asaas-phase62-migration-0100-rollback.sql` — SHA-256 `766220bd9250dd1a4280aad1e16fba8fff60e6ba3fa9beb88e2b46fd18947746`
- Conteúdo: quatro colunas anuláveis em `store_charges` (`refunded_value`, `refunded_at`, `bank_slip_cancelled_at`, `provider_removal_event_at`), tabela `asaas_financial_webhook_events`, 10 funções internas, 4 RPCs, 5 gatilhos e a seção fail-closed.
- Exige `store_charges` vazia e recusa a aplicação inteira diante de qualquer desvio estrutural.
- A reversão recusa executar se já existir histórico financeiro.

## Testes
- Banco descartável: 126 de 126 verificações.
- Handler simulado: 14 de 14; os 11 testes cadastrais existentes continuam passando.
- Cobertura: autenticação correta e incorreta, isolamento entre lojas, Production bloqueado, duplicados, concorrência (10 processamentos e 12 entregas simultâneas), fora de ordem, divergência de identidade e de termos, falha de persistência, recuperação após erro, cobrança ainda não vinculada, transições inválidas, preservação dos termos, continuidade dos Webhooks cadastrais, Controles A e B, conferência da 0099 (14/14) depois da proposta.
- Os resultados demonstram o comportamento na réplica local, não no banco real.

## Riscos residuais e bloqueios antes da primeira emissão
- Homologação comportamental no banco real das migrations 0098 e 0099: não executada.
- Correspondência entre as Edge Functions implantadas e o repositório: não comprovada.
- Leitura das tabelas pelos papéis da infraestrutura; INSERT formal dos papéis internos, contido pela guarda de escrita.
- Formatos de evento confirmados na documentação pública; nenhum evento financeiro real do Sandbox foi observado.
- A ordem entre exclusão e restauração usa a data do evento informada pelo provedor; sem ela, vale a matriz de situações.
- Eventos retidos precisam de revisão: não há tela nem alerta nesta fase.
- A leitura real do estado oficial (GET do pagamento) não está ligada; só existe a versão simulada.
- A baixa de pedidos é da Fase 7; nenhum pedido, estoque ou `payment_status` é alterado por estes eventos.
