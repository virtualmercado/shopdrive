# Asaas — Fase 6.4.1 — Migration 0103 (exclusividade transacional entre gateways)

Situação em 20/12/2026 (a seção 10 prevalece para o SQL e o rollback; a seção 8 para as seções 3, 5 e 6): **preparada e testada; nada aplicado, implantado ou publicado; nenhuma chamada ao Asaas.**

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

## 8. Ajuste final (19/12/2026) — autorização do boleto, tela de checkout e implantação coordenada

Nada aplicado, implantado ou publicado. O SQL mudou: o SHA anterior (`91fbf6d6…19b1`) deixa de valer.

### 8.1 Hashes definitivos

| Arquivo | SHA-256 |
|---|---|
| `docs/asaas-phase641-migration-0103-proposal.sql` (412 linhas, 30.561 bytes) | `e61d4a0098f61fe7c847562d048f9fda9ab9f9dd7b4414c34e98e35954c23e2d` |
| `docs/asaas-phase641-migration-0103-rollback.sql` (inalterado) | `bc0cf037a4a98371eb2439492feddae97660964b9bb97cc24a00607d547f3fd9` |
| `docs/asaas-phase641-0103-pre-conference.sql` (inalterado) | `ac3cb790f2c7d7a02ad42ef8fd75c9acbfe0b918a7e2d073c3738648534970d6` |
| `docs/asaas-phase641-0103-post-conference.sql` (inalterado) | `d06f4a463f6dea173de5a3ef0b525689ba487d6bf8371664c4e1799b779bc605` |
| `_shared/orderGatewayExclusivity.ts` | `174b78e2180828109a035be9380dc58a9d42cadc84b0a058559839934322a62c` |
| `generate-boleto/index.ts` | `a0717daf6641ab4db983903dc6181dd687bfbde17e06cf578cafc5946621e420` |
| `create-infinitepay-checkout/index.ts` (inalterado) | `95f9030cb90fd9ffdf7bd2743b004999b6ec693912b4a500ce874abdb3b855e5` |
| `frontend/Checkout.tsx.patch` (5 trechos, +15 linhas) | `3ce8fcf6b4d517d326a3a0f3a539ff64ddb9c47eb623f5d86f5b3fcbccce3fce` |

Diferenças completas: `docs/asaas-phase641-final-differences.diff`.

### 8.2 Boleto de visitante

- `generate-boleto` passa a exigir a mesma autorização de PIX, cartão e InfinitePay: cliente do pedido, dono da loja, administrador ou a capacidade do visitante vinculada ao pedido e à loja. A regra antiga (pedido de visitante recente e não pago, só pelos ids) foi removida.
- A verificação acontece duas vezes: na função, antes de revelar qualquer coisa, e no banco, dentro da reserva (`claim_order_legacy_gateway_issue` agora exige a autorização para os dois gateways; era só para o InfinitePay). Sem identidade a função auxiliar nem consulta o banco.
- Pedido desconhecido, de outra loja, de terceiro ou com cobrança Asaas: mesma resposta 403, sem reserva nem envio.
- Requisição de visitante sem nenhuma capacidade (página de checkout aberta antes desta versão): nada é consultado, reservado ou enviado; a resposta é sempre a mesma, qualquer que seja o pedido, e traz o aviso "Atualize esta página para concluir o pagamento. Seu carrinho será mantido e nenhuma cobrança foi gerada.", que a tela antiga já exibe. Não é um caminho de compatibilidade: nenhum boleto é emitido.
- Para visitantes mantém-se a recusa de pedido já pago ou cancelado.

### 8.3 Tela de checkout (não aplicada em `src/`)

Um único trecho decide o caso "visitante pagando por boleto ou InfinitePay"; nele o pedido é criado com a capacidade já usada por PIX e cartão, ela é enviada ao pedir o boleto ou o link e descartada em seguida. Cliente autenticado, PIX, cartão, WhatsApp, frete, criação de pedido e estoque não mudam.

### 8.4 Testes diretamente afetados

- Banco descartável: **67/67** (`docs/asaas-phase641-0103-db-test-output.txt`); novas H01–H05: boleto recusado só com ids, token errado, de outro pedido, vencido, terceiro; autorizado com a capacidade, para cliente, dono e administrador; terceiro não descobre cobrança Asaas; após falha definitiva só aquele pedido fica marcado (mesmo pedido pode tentar de novo no mesmo gateway; o pedido seguinte do mesmo visitante ou cliente é autorizado em PIX, cartão e boleto).
- Funções executadas com banco e provedores simulados, sem rede: **19/19** (`docs/asaas-phase641-0103-deno-test-output.txt`).
- Navegador, cópia isolada com a alteração da tela, dados fictícios, toda requisição externa bloqueada: **15/15** (`docs/asaas-phase641-checkout-browser-test-output.txt`, `scripts/test-checkout-legacy-capability.sh`): boleto e InfinitePay para visitante e cliente, em 1280x1800 e 390x844; nova tentativa após falha (boleto, InfinitePay, e boleto seguido de PIX); aviso de atualização com carrinho mantido após recarregar; PIX de visitante e de cliente e WhatsApp inalterados.
- Não exercitado em navegador: cartão Mercado Pago (não alterado) e a página antiga recebendo a resposta nova (o trecho que exibe o aviso é o mesmo, inalterado).

### 8.5 Sequência de implantação (após aprovação expressa por SHA)

1. Reconferir SHA e conferência prévia (9/9, leitura).
2. Aplicar a 0103; conferência posterior (8/8). Compatível com as funções e a tela atuais: nenhuma delas chama a função nova.
3. Implantar `generate-boleto` e `create-infinitepay-checkout` (com `_shared/orderGatewayExclusivity.ts`).
4. Imediatamente depois, aplicar a alteração em `src/pages/Checkout.tsx` e publicar o frontend.
5. Emissão Asaas permanece fechada.

Por que funções antes da tela: tela nova com função antiga criaria pedido de visitante com registro não marcado, que a rotina horária cancelaria em 24 h mesmo com boleto ou link em aberto. Esse estado é evitável e esta ordem o elimina. O estado inverso (função nova, tela antiga) existe de qualquer forma enquanto houver páginas abertas ou em cache.

Visitante com a página antiga aberta, depois do passo 3: clientes autenticados não são afetados; o visitante que escolher boleto vê o aviso de atualização; o que escolher InfinitePay vê a mensagem genérica já existente ("Tente novamente ou escolha outro método"), porque a tela antiga não exibe texto do servidor nesse caminho. Em ambos nenhuma cobrança é gerada, o carrinho fica guardado no navegador e, ao recarregar, a página nova conclui o pagamento. O pedido criado pela página antiga fica pendente e sem cobrança, como já ocorre hoje em qualquer falha desses dois meios. PIX, cartão e WhatsApp da página antiga seguem funcionando.

Reversão (manual): tela primeiro (republicar a versão anterior), depois as duas funções, por último o SQL de rollback.

### 8.6 Observações

- Hoje, visitante sem e-mail informado não consegue boleto: a função exige nome e e-mail e a tela só pede e-mail ao visitante no cartão. Regra existente, não alterada.
- Pendência da Fase 6.4.4 (liberação administrativa de reservas) mantida.


## 9. Ajuste final do e-mail (19/12/2026) — visitante pagando por boleto

Nada aplicado, implantado ou publicado. Só mudaram o patch da tela e o roteiro de teste de navegador; SQL, rollback, conferências e as duas funções ficaram byte a byte iguais (a seção 8.6, primeiro item, fica resolvida por esta alteração).

| Arquivo | SHA-256 |
|---|---|
| `docs/asaas-phase641-migration-0103-proposal.sql` (inalterado) | `e61d4a0098f61fe7c847562d048f9fda9ab9f9dd7b4414c34e98e35954c23e2d` |
| `docs/asaas-phase641-migration-0103-rollback.sql` (inalterado) | `bc0cf037a4a98371eb2439492feddae97660964b9bb97cc24a00607d547f3fd9` |
| `frontend/Checkout.tsx.patch` (definitivo; substitui `3ce8fcf6…3fce`) | `78d6858e2c05c4192b5b471ab173289acdffa7d375be9be34bb14dfe790ba3c6` |

- A tela reutiliza o campo "E-mail para pagamento" do cartão: uma única condição (`paymentEmailRequired`) passa a valer para cartão (como hoje) e para visitante com boleto habilitado. Ela mostra o campo, mantém o botão de finalizar desabilitado enquanto o e-mail estiver vazio ou inválido e repete a recusa no início da finalização, antes de criar pedido, reservar estoque ou pedir a cobrança.
- O e-mail informado segue no pedido (`p_customer_email`) e na chamada do boleto (`customerEmail`); nenhum cadastro ou login é exigido.
- Cliente autenticado (e-mail do cadastro), PIX, cartão, InfinitePay e WhatsApp: mesma condição de antes; o campo não aparece fora de cartão e boleto de visitante.
- `generate-boleto` não mudou: já recusa nome ou e-mail ausente antes da reserva e do envio. O formato do e-mail é validado na tela; a função não ganhou validação de formato.
- Navegador, cópia isolada, provedor simulado, requisições externas bloqueadas: **17/17** (`docs/asaas-phase641-checkout-browser-test-output.txt`). Novos: e-mail vazio, incompleto e malformado recusados em 1280x1800 e 390x844 com zero pedidos e zero chamadas; com e-mail válido, um pedido e um boleto levando o e-mail digitado; campo ausente para cliente autenticado, PIX, InfinitePay e WhatsApp. Os 15 cenários anteriores foram reexecutados por usarem o mesmo patch. Banco (67) e funções (19) não foram repetidos.
- Diferença em relação ao patch anterior: `docs/asaas-phase641-email-differences.diff`.

## 10. Ajuste após a conferência externa: executor da função nova e recusa da reversão (20/12/2026)

Nada aplicado, implantado ou publicado. Mudaram somente o SQL da 0103 e o rollback; o patch de `Checkout.tsx`, as duas funções preparadas, o helper e as conferências pré e pós ficaram byte a byte iguais. **Os hashes abaixo substituem `e61d4a00…3e2d` (SQL) e `bc0cf037…3fd9` (rollback), que deixam de valer.**

| Arquivo | SHA-256 |
|---|---|
| `docs/asaas-phase641-migration-0103-proposal.sql` (423 linhas, 31.670 bytes) | `41d59d9c5c5d818d8f87de89371412018bdb84f26bec9319193c081fff0b0ca7` |
| `docs/asaas-phase641-migration-0103-rollback.sql` (319 linhas, 22.900 bytes) | `607b2c88657bf419c56e26e7c14c9e9ce13e3ab362712220f175acd9563d2c70` |
| `frontend/Checkout.tsx.patch` (inalterado) | `78d6858e2c05c4192b5b471ab173289acdffa7d375be9be34bb14dfe790ba3c6` |
| `generate-boleto/index.ts` (inalterado) | `a0717daf6641ab4db983903dc6181dd687bfbde17e06cf578cafc5946621e420` |
| `create-infinitepay-checkout/index.ts` (inalterado) | `95f9030cb90fd9ffdf7bd2743b004999b6ec693912b4a500ce874abdb3b855e5` |
| `_shared/orderGatewayExclusivity.ts` (inalterado) | `174b78e2180828109a035be9380dc58a9d42cadc84b0a058559839934322a62c` |
| `docs/asaas-phase641-0103-pre-conference.sql` (inalterado) | `ac3cb790f2c7d7a02ad42ef8fd75c9acbfe0b918a7e2d073c3738648534970d6` |
| `docs/asaas-phase641-0103-post-conference.sql` (inalterado) | `d06f4a463f6dea173de5a3ef0b525689ba487d6bf8371664c4e1799b779bc605` |

### 10.1 Executor de `claim_order_legacy_gateway_issue`

- Constatado no banco real (somente leitura): os privilégios padrão do esquema concedem EXECUTE, em toda função nova criada pelo dono, também a um papel interno de manutenção da plataforma. O `REVOKE ... FROM PUBLIC, anon, authenticated` da 0103 não o alcança (e a regra do projeto proíbe nomear ou alterar esses papéis em migrations). Sem a assertiva, esse papel poderia executar a função diretamente.
- Correção: `PERFORM public._assert_asaas_financial_executor();` é a primeira instrução da função (a mesma assertiva de `reserve_asaas_charge` e `claim_asaas_charge_send`). Ela só aceita a origem backend (`service_role` pela conexão da API), o dono ou superusuário; o caminho legítimo das duas funções não muda.
- A migration passou a conferir antes que a assertiva existe com o corpo homologado (`ASAAS_0103_EXECUTOR_ASSERTION_NOT_AS_EXPECTED`) e, na conferência final, o md5 do corpo da função nova (uma variante sem a assertiva é recusada: `ASAAS_0103_GATE_FUNCTION_NOT_SAFE`).
- Observação fora do escopo, não alterada: `claim_checkout_payment` e `expire_abandoned_checkout_attempts` (existentes desde 0070–0073) têm a mesma concessão padrão e não usam a assertiva.

### 10.2 Reversão recusada enquanto houver proteção a perder

- O rollback passa a recusar (`ASAAS_0103_ROLLBACK_WOULD_EXPIRE_LEGACY_GATEWAY_ORDERS`), sem alterar nada, enquanto existir registro em situação inicial, com gateway marcado, com conteúdo de compra e sem referência externa, cujo pedido ainda esteja aberto e sem pagamento: exatamente os registros que a rotina anterior cancelaria. O prazo de 24 h não entra na condição (a proteção seria perdida depois).
- A tabela de tentativas é bloqueada no início (espera reivindicações em andamento e impede novas até o fim da transação) e a conferência é repetida no final. Aplicar em transação única, depois de reverter as duas funções, como já previsto.
- Para reverter com pedidos assim, é preciso aguardar o pagamento ou o encerramento deles; não há liberação automática.

### 10.3 Verificações (somente estes dois pontos)

Banco descartável local, mesma réplica: **13/13** — `scripts/test-asaas-0103-executor-rollback-db.py`, saída em `docs/asaas-phase641-0103-executor-rollback-test-output.txt`. X01–X07: assertiva como primeira instrução; variante sem ela recusada; papéis internos e login puro recusados sem leitura ou gravação; visitantes e usuários sem permissão; backend preservado. R01–R06: reversão recusada antes e depois das 24 h e com reivindicação em andamento; reversão concluída quando os pedidos estão pagos ou encerrados, sem cancelamento posterior pela rotina antiga. As suítes anteriores (67, 19, 17) não foram repetidas. Diferenças: `docs/asaas-phase641-executor-rollback-differences.diff`.

## 11. Aplicação, implantação e publicação (21/12/2026, 03:10–03:30 UTC)

Autorização expressa do usuário pelos SHA `41d59d9c…0ca7` (SQL) e `607b2c88…2c70` (rollback de referência), proposta do commit `8d01922b`. Situação: **aplicada, implantada e publicada.** Nenhuma chamada ao Asaas, nenhum pedido ou cobrança criado, nenhum rollback executado.

| Etapa | Resultado |
|---|---|
| Hashes dos seis arquivos preparados | iguais aos aprovados (seção 10) |
| Conferência prévia no banco real | 9/9 |
| Versão publicada antes | commit `b6201046` (01/12/2026) |
| Diferenças de tela que entrariam na publicação além do checkout | somente arquivos gerados pela plataforma (`types.ts`, `previewAuthStorage.ts`, versão de um plugin de pré-visualização); nenhuma alteração operacional não aprovada |
| Migration 0103 | aplicada pelo mecanismo oficial em transação única: `drizzle/migrations/0103_asaas_phase641_gateway_exclusivity.sql`, byte a byte igual à proposta (`41d59d9c…0ca7`) |
| Conferência posterior | 8/8 |
| Funções | `generate-boleto` (`a0717daf…e420`) e `create-infinitepay-checkout` (`95f9030c…55e5`) implantadas com `_shared/orderGatewayExclusivity.ts` (`174b78e2…a62c`) |
| Tela | patch `78d6858e…a3c6` aplicado em `src/pages/Checkout.tsx`; build OK |
| Publicação | commit `d4e9bf90`, 03:22 UTC, `https://shopdrive.com.br` |

Verificações posteriores (sem pedidos, cobranças ou chamadas a provedores):

- Funções implantadas, com pedido inexistente: boleto de visitante sem capacidade → aviso de atualização da página (página antiga); boleto e InfinitePay com capacidade desconhecida ou ausente → "Pedido não autorizado." (403). Nenhuma leitura de credencial, reserva ou envio.
- Navegador, código definitivo, cópia isolada com provedores simulados: 17/17 (boleto e InfinitePay, cliente e visitante, desktop e mobile, nova tentativa após falha, aviso de atualização com carrinho mantido, e-mail obrigatório no boleto de visitante, PIX e WhatsApp preservados).
- Site publicado, desktop (1280x1800) e mobile (390x844): página inicial, login, painel lojista sem sessão (redireciona ao login), loja pública com preços e rota de checkout sem erros de página; o código publicado contém a alteração do checkout.
- Banco depois de tudo: cobrança liquidada e pedido sintético intactos, nenhum pedido ou boleto novo, nenhum registro reservado para gateway legado.
- `CHARGE_EXTERNAL_EXECUTION_ENABLED = false` e demais travas Asaas inalteradas; funções do webhook não tocadas.

Não verificado: painel lojista com sessão real e pagamento real no site publicado (sem credenciais de teste e sem autorização para criar pedidos). Fase 6.4.2 não iniciada.
