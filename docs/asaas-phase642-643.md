# Asaas — Fases 6.4.2 e 6.4.3 — Relatório final da entrega consolidada (proposta)

Data: 23/12/2026. **Nada foi aplicado, implantado ou publicado.** Nenhuma chamada ao Asaas. Nenhum registro no banco real (somente leituras de conferência). A Fase 6.4.4 não foi iniciada. Aguardando aprovação expressa por SHA-256.

## 1. O que a entrega contém

| Parte | Onde está | Situação |
|---|---|---|
| Migration 0104 (sincronização do pedido, integridade, escopo do lojista, recebimento financeiro por loja autorizada) | `docs/asaas-phase642-643-migration-0104-proposal.sql` | Proposta, testada em banco descartável |
| Reversão de referência | `docs/asaas-phase642-643-migration-0104-rollback.sql` | Proposta, testada |
| Conferências prévia (9 linhas) e posterior (12 linhas) | `docs/asaas-phase642-643-0104-pre-conference.sql`, `...-post-conference.sql` | Somente leitura |
| Recebimento de notificações de cobrança generalizado | `docs/asaas-phase642-643-proposal/asaas-webhook/financialWiring.ts` | Área de proposta, não implantado |
| Emissão pelo lojista | `docs/asaas-phase642-643-proposal/asaas-manage-charge/` | Área de proposta, chave de execução desligada |
| Tela do boleto no detalhe do pedido | `docs/asaas-phase642-643-proposal/frontend/` | Área de proposta, não publicada |

## 2. Ajustes desta etapa

### 2.1 Recebimento financeiro para subcontas Sandbox autorizadas individualmente
- A decisão fica no banco: função nova `resolve_asaas_financial_webhook_scope(loja, hash do token)`, somente backend (assertiva de executor como primeira instrução; visitantes, lojistas e a sessão do Master não a executam).
- Aceita: a loja de homologação, presa à sua subconta; e, para as demais lojas, a autorização individual do Master (`charge_issue_enabled`) **ou** uma cobrança já enviada pela própria subconta.
- Somente Sandbox: uma subconta Production nunca é reconhecida, autorizada ou não; com o ambiente configurado diferente de exatamente Sandbox, o caminho inteiro permanece fechado (503).
- No código proposto, cada operação (registro, processamento, recuperação, conciliação, leitura oficial) pergunta o escopo antes de agir, usa a loja e a subconta que o banco respondeu e lê o Asaas apenas com a credencial daquela subconta. O par de homologação continua conferido também no código. Qualquer resposta incompleta ou falha na pergunta resulta em recusa.
- Autenticação pelo token da subconta, gravação antes da resposta de sucesso, regras de eventos e travas de execução não foram alterados (`financialWebhook.ts`, `financialEvents.ts` e `index.ts` permanecem os implantados).
- A recuperação manual pelo Master passa a aceitar qualquer loja permitida pelo banco; as demais continuam recusadas (403).

### 2.2 Forma de pagamento com cobrança Asaas em andamento
- No gatilho do pedido (`a0_asaas_order_charge_guard`): com cobrança reservada, em envio, inconclusiva, em revisão, ativa ou paga, a forma de pagamento só pode passar a **boleto**. A troca para outro meio, para nenhum meio ou para "a combinar" é recusada com a mensagem "Este pedido tem um boleto Asaas em andamento. A forma de pagamento não pode ser alterada." (`ASAAS_ORDER_PAYMENT_METHOD_LOCKED`).
- A edição pelo painel que mantém a forma de pagamento continua aceita; a que a altera é recusada por inteiro (nada é salvo).
- As regras da 0103 não foram tocadas: o pedido continua recusado nos gateways anteriores, inclusive depois de recusa comprovada, cancelamento ou estorno (liberação administrativa: Fase 6.4.4, não antecipada).
- Pedidos sem cobrança Asaas mudam de forma de pagamento exatamente como antes.

## 3. Testes executados nesta etapa (somente os afetados)

| Teste | Resultado | Saída |
|---|---|---|
| Banco descartável (PostgreSQL 17 local), migration 0104 completa — executado de novo porque o SQL mudou; inclui 11 casos novos da forma de pagamento (I08–I12) e 7 do recebimento financeiro (W01–W07) | **78/78** | `docs/asaas-phase642-643-0104-db-test-output.txt` |
| Recebimento financeiro proposto (banco e Asaas simulados, sem rede) | **12/12** | `docs/asaas-phase642-643-webhook-scope-test-output.txt` |
| Tratamento de eventos implantado, com o arquivo proposto ao lado | **20/20**, e verificação de tipos do ponto de entrada sem erros | idem |
| Navegador, desktop (1280x1800) e celular (390x844), cópia isolada, sem backend e sem Asaas | **16/16** | `docs/asaas-phase642-643-browser-test-output.txt` |

Não repetidos (arquivos inalterados, resultados anteriores mantidos): emissão pelo lojista 14/14, caminho de homologação 33/33, regras da tela 4/4.

Navegador — o que foi exercitado em cada tamanho de tela: loja sem autorização não vê a seção; pedido "a combinar" com botão desabilitado e motivo; confirmação com pedido, comprador, valor e vencimento; data fora do intervalo recusada; um único pedido de emissão, sem valor; situação, linha digitável e link após emitir, sem segundo botão de emissão; CPF inválido recusado e válido enviado; recusa por outro meio em andamento explicada; emissão inconclusiva oferece apenas verificação; boleto pago mostra confirmação e liquidação separadas; divergência informada como revisão; edição recusada pela trava da forma de pagamento mostra a mensagem e mantém o formulário aberto.

## 4. Hashes SHA-256 definitivos

```
208ce0abd21991cad5245792a05f0ad67f0f4628c8d2ea124e97377adaff404f  docs/asaas-phase642-643-migration-0104-proposal.sql
46ea9bc833f941a80a566e3cffb4213782f9a3410a193d66eab4e02ae246037f  docs/asaas-phase642-643-migration-0104-rollback.sql
6b6b7b1a07d7d239bf37335de83a88468a443bd1743e8b0dac1a220b05b14529  docs/asaas-phase642-643-0104-pre-conference.sql
9f9aa79c11aec2014562c583fc4f5b7e968da6d16e7b36e3370aa37864538041  docs/asaas-phase642-643-0104-post-conference.sql
a23420223c7698feb0f3d0ef6c3499ed6d34db7451bcf97ff1d99cdd4483b10c  docs/asaas-phase642-643-proposal/asaas-webhook/financialWiring.ts
e9cb1d01a85dd04021e60d16a6ca87857726b454abce8d8d111d5021c6375a1f  docs/asaas-phase642-643-proposal/asaas-manage-charge/index.ts      (inalterado)
855291d597c1f9ada198564012e24b6cb12c5292696ed28c45c9b72cb77e90ed  docs/asaas-phase642-643-proposal/asaas-manage-charge/merchant.ts   (inalterado)
c746215bb380c26bda976e8b34fcdffb8b05b97c9bf0372c2fd564d95a1bf02b  docs/asaas-phase642-643-proposal/frontend/orders-panel.patch      (inalterado)
593ce673a537aef398c96513400e72dccda46ef93c332d5af6a97a53806e8262  docs/asaas-phase642-643-proposal/frontend/src/components/orders/AsaasOrderBoleto.tsx (inalterado)
2527803cc0c17c3e2bbedc0e7e66ae6b89903d7797f59a06562a1e7cb787d3c4  docs/asaas-phase642-643-proposal/frontend/src/lib/asaasOrderBoleto.ts (inalterado)
```
Os hashes anteriores da migration (`374eab7a…`), da reversão (`023c023c…`) e das conferências (`ef1097d2…`, `fb6d8916…`) deixam de valer.

## 5. Sequência após aprovação e reversão
1. Conferência prévia (9 linhas, todas verdadeiras) → migration 0104 pelo mecanismo oficial → conferência posterior (12 linhas).
2. Funções: `asaas-webhook` (somente `financialWiring.ts`) e `asaas-manage-charge`.
3. Tela (patch e dois arquivos) e publicação.

Reversão, na ordem inversa: tela, funções, SQL. A função `asaas-webhook` tem de voltar à versão anterior **antes** da reversão do SQL: sem a função de escopo, a versão generalizada recusa todas as notificações de cobrança, inclusive as da homologação.

## 6. Pontos para decisão e impedimentos
1. **Autorização retirada com boleto já emitido:** as notificações de pagamento dessa loja continuam sendo recebidas (para não deixar um pagamento sem registro). Uma loja que nunca emitiu volta a ser recusada. É uma decisão desta proposta; se a regra desejada for o bloqueio total, a alteração é de uma linha na função de escopo.
2. **Troca para boleto permitida:** é a única troca de forma de pagamento aceita com cobrança em andamento. Se a regra desejada for bloquear toda troca, o ajuste é pontual.
3. **Assinatura dos eventos de cobrança no Asaas para lojas comerciais (impedimento):** hoje a assinatura de `PAYMENT_*` é feita somente para o webhook fixo da subconta de homologação. Uma subconta comercial autorizada só passará a enviar notificações de cobrança depois que o seu webhook for assinado, o que exige uma chamada ao Asaas e não foi tratado (fora da autorização desta etapa).
4. **Recuperação automática de eventos pendentes:** continua sem agendamento; existe apenas a recuperação manual pelo Master.
5. Nenhuma loja sai autorizada a emitir; a chave de execução da emissão pelo lojista permanece desligada; a taxa (`fee_amount`) continua intocada.
6. Itens já registrados: sete funções reproduzidas com marcas "0104", troca da restrição da associação comprador-pedido, trava valendo também para reserva nunca enviada até a 6.4.4, estorno apenas registra revisão.

## 7. Como repetir os testes
```
python3 scripts/test-asaas-order-sync-0104-db.py      # banco descartável local
bash scripts/test-asaas-financial-webhook-scope.sh    # recebimento financeiro proposto
bash scripts/test-asaas-order-boleto-ui.sh            # navegador, cópia isolada
bash scripts/test-asaas-merchant-charge.sh            # emissão pelo lojista (não repetido nesta etapa)
```

## 7. Implantação (23/12/2026)
Autorização expressa do usuário pelos hashes do commit `e29ae82c` (migration 0104 `208ce0ab…404f`). Situação: **aplicada, implantada e publicada.** Nenhuma chamada ao Asaas, nenhuma cobrança emitida, nenhum pedido criado, Fase 6.4.4 não iniciada. Esta seção prevalece sobre as menções anteriores a "nada aplicado".

| Etapa | Resultado |
|---|---|
| Hashes dos dez arquivos | Idênticos aos do relatório |
| Conferência prévia | 9/9 |
| Migration 0104 (mecanismo oficial) | `drizzle/migrations/0104_asaas_phase642_643_order_sync_merchant_scope.sql`, idêntica byte a byte ao arquivo aprovado |
| Conferência posterior | 12/12 |
| `asaas-webhook` | Implantada; mudou somente `financialWiring.ts` (`a2342022…b10c`) |
| `asaas-manage-charge` | Implantada; `index.ts` (`e9cb1d01…5a1f`) e `merchant.ts` (`855291d5…90ed`) |
| Tela de pedidos | Patch aplicado sem rejeições, dois arquivos novos, build e tipos sem erros, regras da tela 4/4 |
| Publicação | Commit `ca1c21f1`, https://shopdrive.com.br |

Verificações após a implantação:
- Dados preservados (comparação por hash antes e depois): 1 cobrança (liquidada), pedido sintético, 2 eventos financeiros, associação do comprador e 236 pedidos, todos inalterados. Sem reprocessamento retroativo: o pedido sintético permanece como estava e a cobrança antiga fica sem marca de sincronização.
- Travas: nenhuma loja autorizada a emitir (`charge_issue_enabled` falso nas 2 linhas), `MERCHANT_CHARGE_EXECUTION_ENABLED = false`, `CHARGE_EXTERNAL_EXECUTION_ENABLED = false`, nenhuma subconta fora do Sandbox, nenhum agendamento Asaas.
- Funções publicadas, somente com pedidos sem autorização: emissão pelo lojista sem sessão → 401; notificação de cobrança sem token ou com token desconhecido → 401 `invalid_token`, sem gravação; OPTIONS 200.
- Gateways existentes: boleto sem capacidade → aviso de atualizar a página, sem cobrança; InfinitePay com pedido desconhecido → 403 "Pedido não autorizado."; PIX e cartão respondendo.
- Site publicado, desktop (1280x1800) e celular (390x844): página inicial, login, loja pública com preços e rota de checkout sem erros de página; a versão no ar contém a seção "Boleto Asaas".

Divergência tratada sem interrupção: a cópia de `operations.ts` na área de proposta estava com a chave de execução da homologação ligada (resto da janela da Fase 6.3) e não constava entre os hashes aprovados. **Não foi implantada**; permaneceu o arquivo já publicado, com a chave desligada, e a cópia da proposta foi igualada a ele.

Não verificado: painel de pedidos com sessão real de lojista no site publicado (sem credenciais de teste); a seção só aparece para loja autorizada e hoje não há nenhuma.

### Pré-requisitos obrigatórios registrados
1. **Antes da primeira habilitação comercial de uma loja:** configurar os webhooks financeiros (`PAYMENT_*`) da respectiva subconta. Exige chamada ao Asaas e autorização própria.
2. **Antes da liberação comercial definitiva:** recuperação programada dos eventos pendentes (hoje só existe a recuperação manual pelo Master).

Reversão (somente manual e com aprovação): tela, funções (`asaas-webhook` antes do SQL), SQL `46ea9bc8…037f`.

