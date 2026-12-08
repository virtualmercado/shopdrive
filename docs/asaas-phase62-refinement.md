# ShopDrive + Asaas — Fase 6.2: refinamento final da migration 0100

Desenvolvimento exclusivamente local e simulado. Nada foi aplicado ao banco real, publicado ou enviado ao Asaas. Esta versão substitui a proposta anterior (SHA `6c6a94a2…fa3d8`, preservada como `docs/asaas-phase62-migration-0100-proposal-v1.sql`), que **não deve ser aplicada**.

## Arquivos e SHA-256

| Arquivo | SHA-256 |
|---|---|
| `docs/asaas-phase62-migration-0100-proposal.sql` (migration 0100 refinada, 1.152 linhas) | `b8685248023acbde05eece34cc36ca1926a4bcb3eef0a5b41bf1c395dd465046` |
| `docs/asaas-phase62-migration-0100-rollback.sql` | `b4c7dbdb3302967464ec68e2738af290acd5107e3293a19d7c801bc391c9d042` |
| `docs/asaas-phase62-0100-pre-conference.sql` (somente leitura, 12 linhas) | `0d01bb07a3b1ac152eeebb753ff8477456ae53998a4433ed00ebb5cca369288c` |
| `docs/asaas-phase62-0100-post-conference.sql` (somente leitura, 16 linhas) | `ebbf66897ad30cfaa5d53e1e72892c65d01686852f94bd6f76f2489101234b98` |
| `supabase/functions/asaas-webhook/financialEvents.ts` | `1c33e9088e93a8429bb543d6dcce63f6cb56f16f34896106c4b7ce0adf012081` |
| `supabase/functions/asaas-webhook/financialWebhook.ts` | `418e295daa3706905310ceeb3e9e42f5e44cd183812708add9ba89f4676ed966` |

## Diferenças objetivas em relação à versão anterior

### 1. Autoridade da reconciliação
- **Controle de revisão.** Nova RPC `begin_asaas_charge_reconciliation` marca o início da consulta oficial e devolve a revisão (`provider_state_revision`). `apply_asaas_charge_provider_snapshot` recebeu o parâmetro `p_expected_revision` e responde `stale_snapshot` se a cobrança mudou, se outra consulta começou ou se a mesma leitura já foi aplicada. A revisão é aumentada por gatilho em toda mudança da projeção financeira, por qualquer caminho.
- **A matriz normal não é mais reaplicada após a consulta oficial.** O parâmetro `p_official` foi removido. Os eventos pendentes recebidos **antes** do início da consulta são avaliados por uma função própria (`_settle_asaas_financial_event_by_snapshot`): concluídos só quando o estado oficial os esclarece (vencimento, exclusão/restauração, pagamento já refletido); **retidos** (`CONTRADICTS_PROVIDER_STATE`) quando o contradizem (pagamento ou estorno que o estado oficial não confirma); **mantidos pendentes** quando não são esclarecidos (estorno parcial sem lista oficial completa).
- **Eventos posteriores preservados.** Eventos recebidos depois do início da consulta não são julgados por ela; continuam pendentes e seguem a matriz normal.
- **Evento antigo entregue depois do estado oficial.** Evento criado antes do último estado oficial aplicado (`provider_state_at`) não muda a situação pela matriz: pede nova consulta.
- **Exclusão e restauração.** Sem data, ou com data igual à do último evento de exclusão/restauração aplicado, nada é cancelado nem reaberto: pede o estado oficial. A coerência do indicador `deleted` com o tipo do evento é exigida.

### 2. Exatidão financeira
- Coluna nova `paid_value` (valor efetivamente pago). `original_value`, `original_due_date`, `value`, `due_date` e todas as regras da 0098 ficam intactas.
- `net_value` só recebe o valor líquido informado pelo provedor. **`fee_amount` não é mais calculado** (a diferença entre valores não representa a taxa de forma inequívoca).
- Estorno integral **não recebe mais `original_value`**: exige o total da lista oficial completa de estornos concluídos; sem ela, `refund_evidence_required` e nada muda.
- Regras novas: estorno limitado por `paid_value` (não pelo valor original); nenhuma situação paga sem `paid_value`; `paid_value` não é reescrito; total estornado nunca diminui.
- O estado oficial válido completa informações ausentes (valor líquido, valor pago) mesmo sem mudança de situação; nunca substitui o que já está registrado; valor pago divergente é recusado (`PAID_VALUE_DIVERGENCE`).

### 3. Estornos parciais (`financialEvents.ts`)
- Removido o corte em 50 itens: 51 estornos concluídos de R$ 1,00 somam R$ 51,00.
- Estorno concluído sem valor, com valor inválido, situação não documentada ou item ilegível torna a lista **incompleta e sem total** (antes era omitido em silêncio).
- A lista embutida na notificação vira apenas um resumo de evidência; o campo `refundedValue` deixou de existir. O total vem só da lista oficial paginada (`sanitizeRefundPages`): páginas contíguas desde o início, última página sem `hasMore`, `totalCount` igual em todas e igual ao número de itens lidos; limite de 20 páginas (acima disso, incompleta).
- Contabilização cumulativa e idempotente: o valor registrado é sempre o total da lista completa, nunca um incremento por evento; reler a mesma lista não soma nada.
- Formato conferido na documentação pública de `GET /v3/payments/{id}/refunds` (`object`, `hasMore`, `totalCount`, `limit`, `offset`, `data`; situações `PENDING`, `AWAITING_CRITICAL_ACTION_AUTHORIZATION`, `AWAITING_CUSTOMER_EXTERNAL_AUTHORIZATION`, `CANCELLED`, `DONE`). Só respostas simuladas foram usadas.

### 4. Coerência dos eventos
- `billingType`, `status` e `deleted` passam a ser obrigatórios; ausentes → evento retido (`INCOMPLETE_PAYLOAD`).
- Situação do pagamento incompatível com o tipo do evento → retido (`EVENT_STATUS_MISMATCH`).
- `RECEIVED_IN_CASH` nunca é liquidação (nem por evento, nem por estado oficial): retido (`CASH_RECEIPT_NOT_SUPPORTED`). Antes o estado oficial o tratava como liquidado.
- Campo monetário ausente (nulo) é distinto de presente e inválido (`invalidFields` → `INVALID_MONETARY_FIELD`).
- Cobrança que não é boleto → retida (`UNSUPPORTED_BILLING_TYPE`). Production continua bloqueado em todas as RPCs e na tabela.
- Todo evento retido continua identificável e reprocessável, sem efeito financeiro.

### 5. Recuperação e concorrência
- Recuperação com progresso: cada evento pendente recebe nova tentativa agendada com espera crescente (1 min a 6 h); o lote escolhe primeiro os de menos tentativas; na 30ª tentativa o evento sai da fila automática e fica retido. Lote máximo de 50 (antes 200).
- Caminho que não depende de novos Webhooks: RPC `list_asaas_financial_recovery_stores` e função `recoverAsaasFinancialEvents` (lojas e lotes limitados). **Nenhum agendamento foi criado.** O caminho administrativo é o parâmetro `p_ignore_schedule`.
- Uma recuperação por loja de cada vez (resposta `busy`, sem espera).
- Escopo de loja, ambiente e subconta aplicado **antes** do bloqueio da cobrança; ordem fixa subconta → cobrança → evento.
- Roteamento: evento `PAYMENT_*` nunca vai ao tratamento cadastral; com o caminho financeiro indisponível responde 503 (o provedor reentrega). O ponto de entrada publicado não foi alterado.

### 6. Controles e rollback
- C1 completado no padrão 0098/0099: corpo homologado das quatro proteções compartilhadas (por hash), conjunto exato de gatilhos das duas tabelas (4 e 7), atributos das RPCs (linguagem, retorno, volatilidade), concessões por coluna e privilégios efetivos também em `store_charges`, guarda disparando primeiro, nenhum gatilho desligado.
- Precondição de tabela vazia atômica: `store_charges` é bloqueada antes da conferência.
- Rollback: as duas tabelas são bloqueadas **antes** da conferência de histórico. Nenhuma reversão é automática.

## Conferências externas
- Prévia (12 linhas) e posterior (16 linhas), um único SELECT cada, somente leitura.
- A conferência prévia foi executada no banco real pelo mecanismo somente leitura em 08/12/2026: **12 de 12 verdadeiras**. Estado lido, sem alteração: 1 subconta Sandbox, 1 pagador, 0 cobranças, 0 associações, 4 eventos cadastrais, 0 autorizações disponíveis.

## Testes (réplica local descartável e simulações)
- PostgreSQL descartável: **218 de 218** verificações (`scripts/test-asaas-financial-webhook-db.py`).
- Webhook simulado: **31 de 31** (20 financeiros e 11 cadastrais existentes).
- Build do projeto: OK.
- Cenários da revisão: snapshot concorrente (K01–K04), evento antigo contra o estado oficial (K05–K11), exclusão/restauração fora de ordem e sem data (K12–K16), juros e desconto (E05, K17–K18), estorno integral diferente do original (E13.1, K19–K20, K25), estornos parciais repetidos (E08–E11, K29), listas incompletas ou acima de 50 itens (K30–K31 e testes do handler), pagamento em dinheiro (K32), campos ausentes ou inconsistentes (K33–K36), fila bloqueada (K38–K43), concorrência no rollback (B00.1–B00.3) e na precondição (A15.2).
- Saída integral: `docs/asaas-phase62-test-output.txt`.
- Os resultados demonstram o comportamento na réplica local, não no banco real.

## Riscos residuais e pendências (inalterados ou novos)
- Homologação comportamental no banco real das migrations 0098 e 0099: não executada.
- Correspondência entre as Edge Functions implantadas e o repositório: não comprovada.
- Nenhum evento financeiro real do Sandbox foi observado; a semântica de `value`/`originalValue` em pagamentos com juros ou desconto segue a documentação pública.
- A comparação entre a data do evento (relógio do provedor) e o início da consulta oficial (relógio do banco) admite diferença de relógios: um evento antigo dentro dessa diferença pode ser tratado como novo.
- Com o roteamento ligado e o caminho financeiro indisponível, a resposta 503 repetida pode levar o provedor a pausar a fila de Webhooks da subconta, o que afetaria também os eventos cadastrais até a retomada.
- Um evento retido na 30ª tentativa perde o motivo anterior no registro (fica `ATTEMPTS_EXHAUSTED`); eventos que aguardam o vínculo da cobrança dependem da agenda (até 6 h) ou do caminho administrativo.
- Não há tela nem alerta para eventos retidos; a leitura real do estado oficial e da lista de estornos não está ligada; nenhum job de recuperação está agendado.
- Taxas não são registradas nesta fase.
