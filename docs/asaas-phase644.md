# Asaas — Fase 6.4.4 — Cancelamentos, vencimentos, estornos e liberação de reservas — Relatório

Data da proposta: 28/12/2026. **Aprovada pelo usuário e implantada em 28/12/2026** (ver seção 11). Nenhuma chamada ao Asaas. Fases seguintes não iniciadas.

Numeração: a migration desta fase é a **0106**. O número 0105 já pertence à correção dos indicadores financeiros do painel Master, aplicada em 27/12/2026.

## 1. O que a entrega contém

| Parte | Onde está | Situação |
|---|---|---|
| Migration 0106 | `docs/asaas-phase644-migration-0106-proposal.sql` | Proposta, testada em banco descartável |
| Reversão de referência | `docs/asaas-phase644-migration-0106-rollback.sql` | Proposta, testada |
| Conferências prévia (9 linhas) e posterior (12 linhas) | `docs/asaas-phase644-0106-pre-conference.sql`, `...-post-conference.sql` | Somente leitura |
| Cancelamento, estorno, acompanhamento e liberação pelo Master | `docs/asaas-phase644-proposal/asaas-manage-charge/` (`lifecycle.ts` novo, `index.ts` alterado) | Área de proposta, não implantado |
| Regras de leitura oficial compartilhadas | `docs/asaas-phase644-proposal/_shared/asaasFinancialEvents.ts` e `asaas-webhook/financialEvents.ts` | Área de proposta, não implantado |
| Bloco Boleto Asaas no detalhe do pedido | `docs/asaas-phase644-proposal/frontend/` | Área de proposta, não publicado |

A migration é montada por `scripts/build-asaas-0106-proposal.py` a partir dos textos já aplicados (0103 e 0104), conferidos por hash contra o banco real, mais os modelos em `docs/asaas-phase644-proposal/sql/`.

## 2. Regras implementadas

### 2.1 Cancelamento de boleto não pago
- Somente o dono da loja com autorização individual, somente o próprio pedido e a própria subconta, somente Sandbox. A loja de homologação é recusada.
- Antes de qualquer envio o backend lê a situação oficial do boleto; o banco só aceita o pedido de cancelamento se essa leitura tiver sido aplicada há no máximo dois minutos.
- Boleto confirmado, liquidado ou estornado nunca é cancelado. Notificação de pagamento ainda pendente também impede.
- Um único envio por pedido de cancelamento. Dois cliques simultâneos geram um só pedido.
- A resposta do Asaas não cancela nada: a cobrança só passa a cancelada pela situação oficial (consulta ou notificação autêntica).
- Resultado inconclusivo (tempo esgotado, falha de comunicação): a cobrança continua ativa, o pedido continua travado, os outros meios continuam recusados e só existe consulta. "Nada aconteceu" só é concluído por uma leitura oficial feita pelo menos um minuto depois do envio.
- Pagamento que chega com cancelamento em aberto: a cobrança registra o pagamento, o pedido é aprovado pela regra da 0104 e o pedido de cancelamento termina recusado.
- Cancelar o boleto não cancela o pedido nem movimenta estoque.

### 2.2 Vencimento
- Boleto vencido não é tratado como encerrado: continua prendendo o pedido e os outros meios de pagamento, não é liberável e pode ser cancelado pelo lojista ou pago depois.

### 2.3 Estorno de boleto
- Segue a documentação oficial do Asaas para boleto: a solicitação devolve um endereço para o pagador informar os dados da devolução; o valor só é considerado devolvido quando o estorno estiver concluído ([Estornar boleto](https://docs.asaas.com/reference/estornar-boleto), [Eventos para cobranças](https://docs.asaas.com/docs/webhook-para-cobrancas)).
- Somente boleto liquidado e ainda sem estorno. Confirmado não basta. Somente estorno integral; o valor vem do registro, nunca da tela.
- Situações distintas do pedido de estorno: solicitado, em processamento, concluído, negado, recusado pelo Asaas e não registrado.
- A cobrança só passa a estornada pela lista oficial completa com o valor pago integralmente devolvido (regra da 0100, inalterada).
- Notificações autênticas de "estorno em processamento" e "estorno negado" avançam apenas o acompanhamento.
- Estorno concluído não cancela o pedido nem devolve estoque: o caso vai para revisão e o lojista pode cancelar o pedido pela transição normal, que devolve o estoque uma vez.

### 2.4 Liberação administrativa pelo Master
- Elegíveis: reserva vencida nunca enviada; recusa definitiva do Asaas; boleto cancelado com comprovação oficial; boleto integralmente estornado.
- Nunca liberados: reserva ainda válida, envio em andamento, envio inconclusivo, emissão em revisão, boleto ativo ou vencido, boleto pago, cancelamento conhecido só por notificação (pede antes uma consulta oficial), cobrança com pedido de cancelamento ou estorno em aberto, cobrança com notificação de pagamento pendente e qualquer cobrança da loja de homologação.
- Atômica: sob o mesmo bloqueio por pedido usado pela emissão e pelo checkout. A reserva nunca enviada passa a bloqueada na mesma transação; depois disso não pode ser renovada, enviada nem reemitida.
- Auditável: registro imutável com quem liberou, quando, o motivo (obrigatório), o código do parecer e a situação anterior da cobrança.
- Depois da liberação o pedido aceita outro meio de pagamento (PIX, cartão, boleto Mercado Pago, InfinitePay) e volta a poder ser editado. Continua existindo um único boleto Asaas por pedido (decisão confirmada pelo usuário em 28/12/2026).
- A liberação não altera pedido nem estoque.

### 2.5 Notificações tardias e restauração
- Boleto liberado que é restaurado no Asaas: a cobrança mostra a situação verdadeira, volta a prender o pedido e os outros meios, e vai para revisão (`REACTIVATED_AFTER_RELEASE`).
- Boleto liberado que é pago depois: fica registrado como pago com o valor pago, **não aprova o pedido sozinho** e vai para revisão (`PAID_AFTER_RELEASE`). Se o pedido já tinha sido pago por outro meio, os dois pagamentos ficam registrados e o pedido não é aprovado duas vezes.

### 2.6 Tela
- Bloco Boleto Asaas: botões "Cancelar boleto", "Solicitar estorno" e "Atualizar situação", cada um com confirmação mostrando pedido, valor e vencimento.
- A tela nunca diz que o boleto foi cancelado ou que o valor foi devolvido antes da confirmação oficial.
- O endereço do estorno para o comprador aparece com botão de copiar.
- Boleto encerrado informa que o pedido não foi cancelado e que outro meio de pagamento depende da liberação.

## 3. Travas na entrega

| Chave | Valor | Efeito |
|---|---|---|
| `MERCHANT_CHARGE_CANCEL_EXECUTION_ENABLED` | `false` | Cancelamento responde 403; nada é lido, gravado ou enviado |
| `MERCHANT_CHARGE_REFUND_EXECUTION_ENABLED` | `false` | Estorno responde 403 |
| `MASTER_CHARGE_RELEASE_ENABLED` | `true` | Liberação disponível ao Master; não chama o Asaas |
| `MERCHANT_CHARGE_EXECUTION_ENABLED`, `CHARGE_EXTERNAL_EXECUTION_ENABLED` | `false` (inalteradas) | Emissão continua desligada |

Nenhuma loja autorizada (`charge_issue_enabled` falso), Production recusado em todas as funções novas, cobrança histórica de homologação protegida por regra explícita.

## 4. Testes executados (somente os relacionados)

| Teste | Resultado | Saída |
|---|---|---|
| Banco descartável (PostgreSQL 17 local): aplicação, cancelamento, estorno, liberação, concorrência, eventos tardios, autorização, estoque, exclusividade, reversão | **60/60** | `docs/asaas-phase644-0106-db-test-output.txt` |
| Função proposta: cancelamento, estorno, acompanhamento e liberação (banco e Asaas simulados, sem rede) | **18/18** | `docs/asaas-phase644-function-test-output.txt` |
| Emissão pelo lojista e caminho de homologação sobre a pasta proposta | **46/46** | idem |
| Recebimento de notificações com as regras movidas para o módulo compartilhado | **32/32**, e verificação de tipos dos dois pontos de entrada sem erros | idem |
| Regras da tela | **6/6** | `docs/asaas-phase644-browser-test-output.txt` |
| Navegador, desktop (1280x1800) e celular (390x844), cópia isolada | **14/14** | idem |
| Verificação de tipos do app com a tela proposta, em cópia isolada | sem erros | — |
| Conferência prévia no banco real (somente leitura) | **9/9** | — |

Observação: um teste antigo da Fase 6.3 que exige a janela de emissão daquela fase aberta foi deixado de fora, porque a janela está fechada desde 18/12/2026.

## 5. Hashes SHA-256

```
f014cecd3ff436a000126aa4c520d86a4b8a55b2eddbe7483d0ca634cbafe527  docs/asaas-phase644-migration-0106-proposal.sql
61a561ca6313011b81da103d530f3911509572ee8cc3f8a57c4bff51229dfeb0  docs/asaas-phase644-migration-0106-rollback.sql
7cfad6a80023f307c903842027d65fd2c211c57b94100aafe8a17534aa29696e  docs/asaas-phase644-0106-pre-conference.sql
ac19bdc05625fadff6cf4bdfedbb5661a9ebc6dd3b0d42ebd50ac0701d7c869a  docs/asaas-phase644-0106-post-conference.sql
6e657bad2410d07046d8d3b9acf136e2cd8f47ef63ab33aa519280eeb41732db  docs/asaas-phase644-proposal/_shared/asaasFinancialEvents.ts
45a51725dd3ae75cdc8e780cc489d235489affb069b1ae9e830b05e581d1dbe5  docs/asaas-phase644-proposal/asaas-webhook/financialEvents.ts
082809d900bc355c684fb4227717d91c08507cd3ba253378ad310a0787b6eee5  docs/asaas-phase644-proposal/asaas-manage-charge/lifecycle.ts
75fc698bd25e012f9e36fe654fecd777bb341d1ef44db9ff8c00f720f2097290  docs/asaas-phase644-proposal/asaas-manage-charge/index.ts
0ca7231fe3d09a3ff44280b589be0e1b5d19b97391eda2107bf3cb0a47aed407  docs/asaas-phase644-proposal/asaas-manage-charge/charge.ts      (igual ao implantado)
855291d597c1f9ada198564012e24b6cb12c5292696ed28c45c9b72cb77e90ed  docs/asaas-phase644-proposal/asaas-manage-charge/merchant.ts    (igual ao implantado)
9f2fcdb300b82e8281312269508ea01c32509c8b520d1459325d58f61b6100a9  docs/asaas-phase644-proposal/asaas-manage-charge/operations.ts  (igual ao implantado)
9b8a812bdba06fa7f6c3a299601cf9369a9ab608bd9795888f1b786a3dc91eb6  docs/asaas-phase644-proposal/frontend/src/components/orders/AsaasOrderBoleto.tsx
ae405a81f8bd968c5dfa8a7ca2e078b097b339309350105fcc4a5d5f6e20d7a1  docs/asaas-phase644-proposal/frontend/src/lib/asaasOrderBoleto.ts
1b1a83abf4844a7e038bb516699970f7d7903a39082a1c4b5c5dd7794d800f0a  docs/asaas-phase644-proposal/frontend/src/lib/asaasOrderBoleto.test.ts
```

## 6. O que a migration 0106 muda no banco
- Tabela nova `asaas_charge_operations` (protegida por linha, sem política, o backend apenas lê; escrita só pelas funções).
- Um código novo na restrição de erros da cobrança (`RELEASED_BEFORE_SEND`).
- Cinco funções existentes reproduzidas do texto aplicado com apenas as linhas marcadas "0106": as duas reivindicações dos gateways existentes, a regra do que prende o pedido, a sincronização do pedido e a leitura do painel.
- Treze funções novas e dois gatilhos novos (um em `store_charges`, um em `asaas_financial_webhook_events`).
- Nenhuma cobrança, pedido, evento, pagador ou autorização existente é modificado (conferido byte a byte no teste A08).

## 7. Sequência após aprovação e reversão
1. Conferência prévia (9 linhas verdadeiras) → migration 0106 pelo mecanismo oficial → conferência posterior (12 linhas).
2. Funções: `asaas-webhook` (somente `financialEvents.ts` e o módulo compartilhado novo) e `asaas-manage-charge` (`lifecycle.ts` novo e `index.ts`).
3. Tela (três arquivos) e publicação.

Reversão, somente manual e com aprovação: tela, funções, SQL. A reversão do SQL é recusada quando já existe qualquer cancelamento, estorno ou liberação registrado.

## 8. Pontos para decisão e impedimentos
1. **Liberação pelo Master ligada na entrega.** Não chama o Asaas e hoje não existe nenhuma cobrança elegível. Se preferir desligada até uma autorização própria, é uma constante.
2. **Tela do Master.** O projeto não tem tela de Asaas no painel Master. A liberação e a listagem ficam disponíveis como operações do backend, sem tela. Uma tela seria uma etapa própria.
3. **Função de notificações é tocada.** Para o cancelamento e o estorno lerem a situação oficial com as mesmas regras do recebimento de notificações, essas regras foram movidas, sem alteração de conteúdo, para um módulo compartilhado. Isso exige implantar também `asaas-webhook`.
4. **Estorno negado por consulta.** A documentação não descreve a situação exata do pagamento depois de um estorno de boleto negado. A proposta conclui "negado" pela notificação autêntica, ou por consulta quando o pagamento volta a "recebido" e a lista oficial completa não tem estorno em andamento. O primeiro estorno real em Sandbox deve confirmar esse comportamento.
5. **Estorno parcial** não é oferecido.
6. **Autorização retirada:** fecha também cancelamento, estorno e a leitura do painel daquela loja; as notificações continuam sendo recebidas (regra da 0104).
7. Pré-requisitos já registrados continuam valendo: webhooks financeiros da subconta antes da primeira habilitação comercial e recuperação programada antes da liberação definitiva.

## 9. Não verificado
- Nenhuma chamada real ao Asaas: cancelamento e estorno foram exercitados somente com o Asaas simulado.
- Painel com sessão real de lojista.

## 10. Como repetir os testes
```
python3 scripts/build-asaas-0106-proposal.py        # remonta a proposta e a reversão
python3 scripts/test-asaas-lifecycle-0106-db.py     # banco descartável local
bash scripts/test-asaas-charge-lifecycle.sh         # função proposta
bash scripts/test-asaas-order-lifecycle-ui.sh       # regras da tela e navegador
```

## 11. Implantação — 28/12/2026

Aprovação expressa do usuário sobre o commit `aad90fcd` e os hashes da seção 5 (migration 0106 `f014cecd…e527`).

| Etapa | Resultado |
|---|---|
| Hashes dos 14 arquivos aprovados reconferidos antes de qualquer alteração | idênticos à seção 5 |
| Conferência prévia no banco real | **9/9** |
| Migration 0106 pelo mecanismo oficial (`drizzle/migrations/0106_asaas_phase644_charge_lifecycle.sql`) | aplicada; arquivo byte a byte igual ao aprovado (mesmo SHA-256) |
| Conferência posterior no banco real | **12/12** |
| Funções `asaas-webhook` e `asaas-manage-charge` | implantadas; arquivos em `supabase/functions/` com os mesmos SHA-256 da seção 5 |
| Tela (três arquivos) | aplicada com os mesmos SHA-256; verificação do projeto sem erros; regras da tela 6/6 |
| Publicação | feita |

Travas na implantação: cancelamento `false`, estorno `false`, emissão pelo lojista `false`, emissão de homologação `false`, liberação pelo Master `true`. Nenhuma loja autorizada a emitir, nenhuma subconta fora do Sandbox.

Preservação (comparação antes da migration e depois da publicação, por quantidade e resumo do conteúdo): cobrança existente (1), notificações financeiras (2), autorização de envio (1), subconta (1), pagador (1), autorizações por loja (2), configurações de pagamento das lojas (25), gateways da plataforma (2) e o pedido da cobrança de homologação (1) — todos idênticos. Tabela de operações vazia: nenhum cancelamento, estorno ou liberação registrado.

Comportamento pedido na aprovação, coberto pelos testes já aprovados (não repetidos):
- A liberação não altera pedido nem estoque: L07 (e L03, L05, L06 para os demais casos elegíveis).
- A liberação não reabre nem reaprova pedido: L11 (pagamento tardio do boleto liberado nunca aprova o pedido), L12 (pedido pago por outro meio não é aprovado duas vezes), F06 (estorno concluído não cancela o pedido).
- Outro meio de pagamento continua sujeito às regras próprias de situação do pedido: A03 (as reivindicações dos gateways existentes são o texto já aplicado mais somente a linha da trava Asaas — pedido já aprovado, fechado ou fora de "pendente" continua recusado), L04 e P01.
- Um único boleto Asaas por pedido: L03 (reserva liberada não pode ser renovada, enviada nem reemitida).

Verificações sem efeito: as duas funções respondem e recusam chamadas sem credencial (401). Nenhuma chamada ao Asaas, nenhuma cobrança, cancelamento ou estorno real, nenhum registro histórico reprocessado, Production desligado.

Pendências registradas:
- **Tela de liberação administrativa do Master**: fará parte da entrega consolidada das Fases 7, 9 e 10 (decisão do usuário em 28/12/2026). Até lá a liberação existe apenas como operação do backend.
- Cancelamento e estorno pelo lojista permanecem desligados até autorização própria; o comportamento do estorno negado deve ser confirmado no primeiro estorno real em Sandbox.
- Pré-requisitos anteriores continuam valendo (webhooks financeiros da subconta antes da primeira habilitação comercial; recuperação programada antes da liberação definitiva).
