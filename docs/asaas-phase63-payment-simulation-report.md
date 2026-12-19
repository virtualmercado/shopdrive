# Asaas BaaS — Fase 6.3 — Homologação complementar: pagamento simulado e webhook financeiro

Data: 19/12/2026 (horários em UTC). Ambiente: exclusivamente Sandbox. Loja: ShopDrive — Homologação Asaas.

## 1. Escopo executado
- Cobrança `a598ee35-8502-4e5c-bbf8-3de97cc09072`, identificador Asaas `pay_0_w36p161wtnsec9`, boleto de R$ 10,00.
- Mecanismo oficial: `POST /v3/sandbox/payment/pay_0_w36p161wtnsec9/confirm` (existe só no Sandbox).
- Uma única confirmação simulada. Nenhum POST repetido, nenhuma emissão, nenhuma migration, nenhum estado forçado no banco, nenhum webhook simulado localmente, frontend não publicado.

## 2. Ação temporária
Não havia mecanismo existente para a simulação. Foi acrescentada à função `asaas-manage-charge` a ação `simulate_confirm`, atrás de uma janela própria (`CHARGE_SANDBOX_CONFIRMATION_ONLY`), válida só com a emissão bloqueada:
- somente o Master controlado (`contato@virtualmercado.com.br`) e somente a cobrança indicada;
- ações aceitas na janela: `status`, `diagnose`, `simulate_confirm`; nenhuma RPC é executada;
- o único envio possível é o POST ao caminho fixo de simulação, com corpo fixo, também barrado na camada de transporte;
- antes do POST, leitura oficial: só confirma se o Asaas ainda mostra o mesmo pagamento como `PENDING`, com mesma referência, modalidade e valor, e se a cobrança local está `linked`/`pending`;
- resposta inconclusiva é devolvida como `confirmation_unknown` e nunca reenviada.

Testes direcionados (`scripts/test-asaas-charge-issue.sh`): 48/48 (7 novos em `sandboxConfirmation_test.ts`) e verificação de tipos do ponto de entrada.

## 3. Sequência
| Hora | Passo | Resultado |
|---|---|---|
| 19:58 | Implantação com a janela aberta (pacote `91fb12ee…6e18`) | emissão bloqueada |
| 19:58:57 | `status` | 200, `linked`/`pending`/`PENDING` |
| 19:58:57–58 | `reserve` e `reconcile` | 400 recusadas (`ASAAS_CHARGE_PHASE_NOT_AUTHORIZED`) |
| 19:59:03 | `simulate_confirm` (1 GET + 1 POST) | 200, `confirmation_sent`, Asaas respondeu `RECEIVED`, R$ 10,00 |
| 19:59:10 | Entrega autêntica ao `asaas-webhook` | 200 |
| 19:59:17 | `diagnose` (2 GET) | situação oficial `RECEIVED` |
| 20:0x | Janela fechada e função reimplantada (pacote `b6273520…22c6`) | `simulate_confirm` e `status` → 403 |

Sessão usada: emitida para a própria conta do solicitante, que corresponde ao Master autorizado (`e599e99d…c4c1`); o arquivo de sessão foi apagado ao final.

## 4. Situação oficial no Asaas
Exatamente um pagamento com a referência da cobrança: `pay_0_w36p161wtnsec9`, `BOLETO`, `RECEIVED`, não excluído, R$ 10,00, vencimento 23/12/2026, pagador coerente. Linha digitável (47) e código de barras (44) continuam disponíveis.

## 5. Webhook financeiro
- Recebimento autêntico: 1 entrega, `PAYMENT_RECEIVED`, criada no Asaas às 19:59:06 e recebida às 19:59:09, respondida com 200.
- Persistência e processamento: evento gravado com o pagamento e a cobrança associados, `processed` / `APPLIED` em 1 tentativa, 0 conflitos.
- No Sandbox o boleto foi direto a `RECEIVED`; nenhum `PAYMENT_CONFIRMED` foi entregue.
- Evento anterior `PAYMENT_CREATED` permanece retido (`INCOMPLETE_PAYLOAD`), preservado e não reconstruído.
- Total de eventos financeiros: 2; nenhum identificador de evento duplicado.

## 6. Cobrança local após o processamento
| Campo | Antes | Depois |
|---|---|---|
| Estado da reserva | `linked` | `linked` |
| Situação local | `pending` | `settled` |
| Situação do provedor | `PENDING` | `RECEIVED` |
| Valor original | 10,00 | 10,00 |
| Valor pago | — | 10,00 |
| Valor líquido | — | 9,01 |
| Confirmada / liquidada em | — | 19/12/2026 19:59:06 |
| Revisão do estado | 1 | 2 |

Observação: o valor líquido 9,01 implica tarifa de R$ 0,99, mas a coluna `fee_amount` ficou vazia (assim como `split_value`). Nada foi alterado; registrar a tarifa explicitamente fica como ponto a decidir.

## 7. Preservação
- 1 cobrança, 1 envio, 1 autorização (consumida), 0 autorizações disponíveis, 0 agendamentos.
- Pedido sintético `799da4c6…d4ad` inalterado (`pending`/`pending`, R$ 10,00, sem atualização desde 18/12): a liquidação da cobrança não altera pedidos, checkout nem estoque nesta fase.
- Emissão bloqueada (`CHARGE_EXTERNAL_EXECUTION_ENABLED = false`), janelas de reconciliação e de simulação fechadas (`null`).
- `asaas-webhook` não foi alterado nem reimplantado. Fase 6.4 não iniciada.
