# Asaas — Fase 6.4.1 — Migration 0103 (exclusividade transacional entre gateways)

Situação em 19/12/2026 (proposta refinada): **preparada e testada; nada aplicado, implantado ou publicado; nenhuma chamada ao Asaas.**

## 1. Caminhos efetivos de emissão (lidos no código e no banco)

| Caminho | Reserva antes do envio hoje | Enxerga o Asaas hoje |
|---|---|---|
| Asaas (`reserve_asaas_charge` → `claim_asaas_charge_send`) | sim, com bloqueio da linha do pedido | — (recusa registros dos outros gateways em alguns estados) |
| PIX Mercado Pago / PagBank (`generate-pix` → `claim_checkout_payment`), clientes e visitantes | sim, bloqueio por pedido + linha do pedido | **não** |
| Cartão Mercado Pago (`process-credit-card` → `claim_checkout_payment`) | sim, idem | **não** |
| Boleto Mercado Pago (`generate-boleto`) | **não**: envia e só depois grava | **não** |
| Link InfinitePay (`create-infinitepay-checkout`) | **não**: envia e só depois marca o pedido | **não** |

Dados reais: 1 cobrança Asaas (`linked/settled`), 0 boletos legados, 34 PIX, 23 tentativas de checkout, 1 loja com boleto habilitado, 5 com InfinitePay, nenhum pedido nos dois lados.

## 2. O que a 0103 faz (5 funções; nenhuma tabela, coluna, restrição, gatilho, política ou dado)

Proteção comum por pedido, com uma única ordem de bloqueios: `[escopo da subconta, só Asaas] → bloqueio por pedido → linha do pedido → tentativa / pagador / cobrança / autorização`.

1. `claim_checkout_payment`: uma tentativa ainda não enviada não avança nem é criada se o pedido tiver cobrança Asaas em **qualquer** situação. Erro `order_gateway_conflict`. Tentativas já enviadas continuam consultando e conciliando normalmente.
2. `reserve_asaas_charge` e 3. `claim_asaas_charge_send`: tomam o mesmo bloqueio por pedido do checkout e recusam qualquer tentativa de checkout ou registro PIX em **qualquer** estado.
4. `claim_order_legacy_gateway_issue(pedido, usuário, hash da capacidade, gateway)` (nova, só backend): reivindicação para boleto Mercado Pago e InfinitePay antes do envio.
   - **InfinitePay**: exige, dentro da própria função e sob o bloqueio do pedido, a autorização já usada por PIX e cartão (`authorize_checkout_payment`): cliente do pedido, dono da loja, administrador ou a capacidade do visitante vinculada àquele pedido e loja. Sem isso responde `not_authorized` antes de revelar ou gravar qualquer coisa (inclusive se o pedido tiver cobrança Asaas).
   - Boleto: mantém a autorização já existente na função de borda.
   - Recusa (`gateway_conflict`) se houver cobrança Asaas ou se o registro do pedido já pertencer a outro gateway.
   - Caso contrário grava a reserva: o registro de tentativa do pedido passa a indicar o gateway (criado se não existir). A situação do registro **não muda** (permanece a inicial) e o pedido não é alterado, de modo que cancelamento e confirmação pelo lojista seguem como hoje.
5. `expire_abandoned_checkout_attempts` (rotina horária existente): deixa de encerrar um pedido cujo registro foi entregue ao boleto ou ao InfinitePay. Sem isso, um pedido de visitante pago pelo link InfinitePay e ainda não confirmado pelo lojista seria cancelado após 24 h. Para PIX e cartão nada muda (no banco real não existe hoje nenhum registro inicial com gateway definido).

Cada função substituída reproduz o texto aplicado (0072, 0098, 0101, 0073) mais as linhas marcadas `0103` (ver `asaas-phase641-migration-0103-differences.diff`). A migration confere antes o corpo homologado das quatro funções (md5), a autorização do checkout (existente e só backend) e a ausência de pedidos nos dois lados; confere depois corpo, dono, `SECURITY DEFINER`, `search_path` e privilégios, tudo na mesma transação.

## 3. Alterações de código necessárias (preparadas em `docs/asaas-phase641-proposal/`, não implantadas)

- `_shared/orderGatewayExclusivity.ts`: só um `clear` explícito do banco permite o envio; repassa a identidade de quem solicita.
- `create-infinitepay-checkout/index.ts`: identidade obtida pelo mesmo mecanismo de PIX e cartão (`paymentIdentity` + `authorizePayment`), antes de revelar qualquer dado do pedido; pedido desconhecido e pedido não autorizado recebem a mesma resposta 403; a reivindicação (que repete a autorização no banco) vem imediatamente antes do único envio; recusa 409. A biblioteca do cliente de banco passa à mesma versão usada por `generate-pix` (a anterior não tinha a leitura de sessão usada pelo mecanismo existente).
- `generate-boleto/index.ts`: inalterada neste refinamento (+10 linhas da proposta original).
- **Tela de checkout** (`frontend/Checkout.tsx.patch`, 3 trechos, +7 linhas, não aplicada): somente para visitante pagando por InfinitePay, o pedido passa a ser criado com a mesma capacidade vinculada ao pedido já usada por PIX e cartão, a capacidade é enviada na solicitação do link e descartada da sessão logo depois. Cliente autenticado: nada muda. Compilação conferida em cópia isolada.
- `generate-pix`, `process-credit-card`, `asaas-manage-charge`: sem alteração.

## 4. Testes direcionados

- Banco descartável (PostgreSQL 17 local, réplica com 0092–0102, corpos idênticos aos do banco real): **62/62** — `scripts/test-asaas-gateway-exclusivity-0103-db.py`, saída em `asaas-phase641-0103-db-test-output.txt`. Grupos A–F da proposta original reexecutados com a função ajustada, mais o grupo G:
  - G01–G05 autorização do InfinitePay: só o id, token errado, token de outro pedido, token cru, capacidade vencida, pedido sem capacidade, usuário estranho e dono de outra loja recusados sem gravar nada; visitante com a capacidade, cliente, dono e administrador autorizados; quem não é autorizado não descobre a existência de cobrança Asaas.
  - G06 um registro já entregue a um gateway nunca é entregue a outro (7 estados de PIX/cartão; InfinitePay × boleto × PIX).
  - G07 expiração: tentativa nunca enviada continua sendo encerrada; pedido entregue ao InfinitePay ou ao boleto permanece aberto.
  - G08–G09 recuperação dos gateways existentes: PIX inconclusivo consultado sem novo envio e resultado aplicado; visitante com cartão, segundo clique sem novo envio.
  - G10 guarda do pedido: PIX inconclusivo continua bloqueando cancelamento; pedido entregue ao InfinitePay ou ao boleto pode ser cancelado ou confirmado pelo lojista.
- Funções **executadas** em cópia isolada, com banco e provedores simulados e sem permissão de rede: **18/18** (4 + 14) — `scripts/test-asaas-gateway-exclusivity.sh`, saída em `asaas-phase641-0103-deno-test-output.txt`.
  - Cliente, visitante com capacidade (com e sem cabeçalho), dono e administrador atendidos; boleto de visitante recente preservado.
  - Terceiros recusados antes de qualquer reserva ou envio (403/401).
  - Conflito com Asaas: 409 e nenhuma requisição externa.
  - Seis formas de falha da reserva: nenhum envio.
  - Valores só do pedido, pedido pago recusado, loja sem o meio configurado não é reservada, falha do provedor não grava nada, nova tentativa atendida.
- Conferência prévia no banco real (somente leitura, 19/12/2026, proposta refinada): **9/9**.

## 5. Sequência após aprovação por SHA-256

1. Reconferir o SHA e a conferência prévia (9/9).
2. Aplicar a 0103 pelo mecanismo oficial; conferência posterior (8/8).
3. Publicar a tela de checkout e, em seguida, implantar `generate-boleto` e `create-infinitepay-checkout`, na mesma janela. Entre uma coisa e outra: com a função nova e a tela antiga, visitantes não conseguem pagar por InfinitePay (clientes autenticados sim); com a tela nova e a função antiga, tudo funciona, mas o pedido de visitante ainda poderia ser encerrado pela rotina de 24 h.
4. Emissão Asaas permanece fechada (`CHARGE_EXTERNAL_EXECUTION_ENABLED = false`).

Reversão: manual, nunca automática; primeiro as duas funções de borda, depois o SQL de rollback (recusado se houver reserva Asaas aberta).

## 6. Pontos para decisão e pendências

- **Pendência Fase 6.4.4:** liberação administrativa de reservas. Até lá o bloqueio entre Asaas e os outros gateways é permanente, inclusive para reserva Asaas vencida, resultado inconclusivo e reivindicação de boleto/InfinitePay cujo envio falhou. Nenhuma liberação automática foi implementada.
- **Boleto de visitante:** `generate-boleto` continua aceitando, por até 2 horas, o pedido de visitante ainda não pago apenas pelo id do pedido e da loja (regra existente, não alterada aqui). Quem conhecer esses ids nesse intervalo consegue emitir o boleto e, com a 0103, marcar o pedido. Fechar isso exige o mesmo ajuste feito no InfinitePay (função e tela); não foi incluído por estar fora do item autorizado.
- Um pedido com registro de checkout não pode ser excluído (regra já existente para PIX e cartão). A tela do lojista só permite excluir pedidos manuais, que não passam por esses caminhos.
- Itens de um pedido com cobrança Asaas ativa ainda podem ser alterados pelo lojista. Fica para a etapa de sincronização.

## 7. Mapeamento para a Fase 6.4.2 (não implementado)

**Eventos Asaas.** `PAYMENT_CONFIRMED` → cobrança `confirmed` (pagamento confirmado, saldo ainda não disponível; típico de cartão). `PAYMENT_RECEIVED` → `settled` (valor recebido). No boleto Sandbox veio apenas `PAYMENT_RECEIVED`. Estorno, vencimento e exclusão já viram `refunded`, `overdue`, `cancelled` em `store_charges`. Hoje nenhum deles toca `orders`.

**Como os gateways atuais atualizam o pedido.**
- `apply_checkout_payment_result` (PIX/cartão): `payment_status = approved` e `status = confirmed`; recusado/cancelado/expirado → `status = cancelled`.
- `pix-webhook`, `boleto-webhook`: `status = paid` e `pix_/boleto_payment_status = approved`.
- Gatilho `guard_checkout_payment_stock`: com PIX aprovado e tentativa existente, força `payment_status = approved`.
- `expire_abandoned_checkout_attempts`: `cancelled/expired`.

**Estoque.** Reservado na criação do pedido; aprovação não movimenta estoque. `trg_orders_restore_variant_stock` devolve uma única vez quando `status` ou `payment_status` entra em cancelado/expirado/recusado/**refunded**/chargeback.

**Pontos a definir na 6.4.2.** (a) aprovar o pedido em `confirmed` ou só em `settled`; (b) se estorno Asaas deve levar `payment_status = refunded` (devolveria estoque) ou ficar só no financeiro; (c) aplicar na mesma transação do evento, sob o bloqueio por pedido criado aqui, e só para pedido ainda `pending/pending`; (d) tarifa: `fee_amount` permanece nulo, nunca inferido por bruto − líquido.
