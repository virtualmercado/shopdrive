# Asaas — Fase 6.4.1 — Migration 0103 (exclusividade transacional entre gateways)

Situação em 19/12/2026: **proposta preparada e testada; nada aplicado, implantado ou publicado; nenhuma chamada ao Asaas.**

## 1. Caminhos efetivos de emissão (lidos no código e no banco)

| Caminho | Reserva antes do envio hoje | Enxerga o Asaas hoje |
|---|---|---|
| Asaas (`reserve_asaas_charge` → `claim_asaas_charge_send`) | sim, com bloqueio da linha do pedido | — (recusa registros dos outros gateways em alguns estados) |
| PIX Mercado Pago / PagBank (`generate-pix` → `claim_checkout_payment`), clientes e visitantes | sim, bloqueio por pedido + linha do pedido | **não** |
| Cartão Mercado Pago (`process-credit-card` → `claim_checkout_payment`) | sim, idem | **não** |
| Boleto Mercado Pago (`generate-boleto`) | **não**: envia e só depois grava | **não** |
| Link InfinitePay (`create-infinitepay-checkout`) | **não**: envia e só depois marca o pedido | **não** |

Dados reais: 1 cobrança Asaas (`linked/settled`), 0 boletos legados, 34 PIX, 23 tentativas de checkout, 1 loja com boleto habilitado, 5 com InfinitePay, nenhum pedido nos dois lados.

## 2. O que a 0103 faz (4 funções; nenhuma tabela, coluna, restrição, gatilho, política ou dado)

Proteção comum por pedido, com uma única ordem de bloqueios: `[escopo da subconta, só Asaas] → bloqueio por pedido → linha do pedido → tentativa / pagador / cobrança / autorização`.

1. `claim_checkout_payment`: uma tentativa ainda não enviada não avança nem é criada se o pedido tiver cobrança Asaas em **qualquer** situação (reservada, em envio, desconhecida, bloqueada, vinculada, confirmada, liquidada, vencida, cancelada, estornada). Erro `order_gateway_conflict`; as funções `generate-pix` e `process-credit-card` já respondem "Nenhuma cobrança foi realizada" a qualquer erro dessa etapa, sem mudança de código. Tentativas já enviadas continuam consultando e conciliando normalmente.
2. `reserve_asaas_charge` e 3. `claim_asaas_charge_send`: tomam o mesmo bloqueio por pedido do checkout antes da linha do pedido e recusam qualquer tentativa de checkout ou registro PIX em **qualquer** estado (antes, rejeitada/cancelada/expirada não contavam).
4. `claim_order_legacy_gateway_issue` (nova, só backend): reivindicação para boleto Mercado Pago e InfinitePay, chamada antes do envio. Recusa se houver cobrança Asaas; caso contrário garante a reserva persistida (o registro de tentativa do pedido, criado se não existir, sem token utilizável e sem alterar o pedido), que o Asaas passa a recusar.

Cada função substituída reproduz o texto aplicado (0072, 0098, 0101) mais as linhas marcadas `0103` (ver `asaas-phase641-migration-0103-differences.diff`). A migration confere antes o corpo homologado das três funções (md5), a ausência de pedidos nos dois lados, e confere depois corpo, dono, `SECURITY DEFINER`, `search_path` e privilégios, tudo na mesma transação.

## 3. Alterações de código necessárias (preparadas em `docs/asaas-phase641-proposal/`, não implantadas)

- `_shared/orderGatewayExclusivity.ts` (novo): só um `clear` explícito do banco permite o envio; qualquer outra resposta ou falha não envia nada.
- `generate-boleto/index.ts` e `create-infinitepay-checkout/index.ts`: +10 linhas cada, a reivindicação imediatamente antes do único envio externo; recusa com 409.
- `generate-pix`, `process-credit-card`, `asaas-manage-charge`, frontend: sem alteração.

## 4. Testes direcionados

- Banco descartável (PostgreSQL 17 local, réplica com 0092–0102, corpos das funções idênticos aos lidos no banco real): **52/52** — `scripts/test-asaas-gateway-exclusivity-0103-db.py`, saída em `asaas-phase641-0103-db-test-output.txt`.
  - A: fidelidade, texto, conferências, 4 recusas fail-closed, a lacuna atual reproduzida antes da aplicação.
  - B: Asaas primeiro, 11 situações da cobrança × PIX (MP e PagBank), cartão, boleto legado, InfinitePay, visitante.
  - C: outro gateway primeiro, 8 estados de tentativa, 4 de PIX, boleto, cartão, reivindicação legada, e registro surgindo depois da reserva.
  - D: concorrência real em conexões separadas: espera e recusa nos dois sentidos (inclusive no passo anterior ao envio Asaas), 16 pedidos com os quatro caminhos disparados juntos (Asaas venceu 8, os demais 8, nunca ambos), cliques triplos simultâneos, nenhum deadlock.
  - E: isolamento entre pedidos e lojas, fluxo de pedido sem Asaas inalterado, visitante, privilégios.
  - F: reversão manual.
- Funções (cópia isolada, sem rede): **4/4** — `scripts/test-asaas-gateway-exclusivity.sh`.
- Conferência prévia no banco real (somente leitura, 19/12/2026): **9/9**.

## 5. Sequência após aprovação por SHA-256

1. Reconferir o SHA e a conferência prévia (9/9).
2. Aplicar a 0103 pelo mecanismo oficial; conferência posterior (8/8).
3. Implantar `generate-boleto` e `create-infinitepay-checkout` (sempre depois da migration: sem a função nova elas recusam a emissão).
4. Emissão Asaas permanece fechada (`CHARGE_EXTERNAL_EXECUTION_ENABLED = false`).

Reversão: manual, nunca automática; primeiro as duas funções de borda, depois o SQL de rollback (recusado se houver reserva Asaas aberta).

## 6. Pontos para decisão

- Uma reserva Asaas vencida e nunca enviada continua bloqueando os outros gateways (regra conservadora pedida; liberar exigiria uma operação explícita de encerramento da reserva).
- A reivindicação legada marca o pedido de forma permanente: se o boleto/InfinitePay falhar depois, o pedido não volta a ser elegível ao Asaas automaticamente.
- `create-infinitepay-checkout` não exige sessão; quem conhece o id de um pedido consegue marcá-lo (efeito: só torna o pedido inelegível ao Asaas).
- Itens de um pedido com cobrança Asaas ativa ainda podem ser alterados pelo lojista (o envio Asaas recusa valor divergente; depois do envio não há trava). Fica para a etapa de sincronização.

## 7. Mapeamento para a Fase 6.4.2 (não implementado)

**Eventos Asaas.** `PAYMENT_CONFIRMED` → cobrança `confirmed` (pagamento confirmado, saldo ainda não disponível; típico de cartão). `PAYMENT_RECEIVED` → `settled` (valor recebido). No boleto Sandbox veio apenas `PAYMENT_RECEIVED`. Estorno, vencimento e exclusão já viram `refunded`, `overdue`, `cancelled` em `store_charges`. Hoje nenhum deles toca `orders`.

**Como os gateways atuais atualizam o pedido.**
- `apply_checkout_payment_result` (PIX/cartão): `payment_status = approved` e `status = confirmed`; recusado/cancelado/expirado → `status = cancelled`.
- `pix-webhook`, `boleto-webhook`: `status = paid` e `pix_/boleto_payment_status = approved`.
- Gatilho `guard_checkout_payment_stock`: com PIX aprovado e tentativa existente, força `payment_status = approved`.
- `expire_abandoned_checkout_attempts`: `cancelled/expired`.

**Estoque.** Reservado na criação do pedido; aprovação não movimenta estoque. `trg_orders_restore_variant_stock` devolve uma única vez quando `status` ou `payment_status` entra em cancelado/expirado/recusado/**refunded**/chargeback.

**Pontos a definir na 6.4.2.** (a) aprovar o pedido em `confirmed` ou só em `settled`; (b) se estorno Asaas deve levar `payment_status = refunded` (devolveria estoque) ou ficar só no financeiro; (c) aplicar na mesma transação do evento, sob o bloqueio por pedido criado aqui, e só para pedido ainda `pending/pending`; (d) tarifa: `fee_amount` permanece nulo, nunca inferido por bruto − líquido.
