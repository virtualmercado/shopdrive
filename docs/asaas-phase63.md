# Asaas BaaS — Fase 6.3 — Preparação da primeira emissão de boleto (Sandbox)

Data: 14/12/2026 (UTC). Desenvolvimento exclusivamente local e simulado. Nada foi aplicado, implantado, publicado ou enviado ao Asaas. Nenhum arquivo de `supabase/functions/` foi alterado.

## 1. O que foi preparado

| Entrega | Arquivo | SHA-256 |
|---|---|---|
| Migration 0101 (proposta, não aplicada) | `docs/asaas-phase63-migration-0101-proposal.sql` (702 linhas, 50.442 bytes) | `aa25812d154fb0c24b884d4222454f407dfec4a85b33777d1c998890c1b5c267` |
| Reversão de referência | `docs/asaas-phase63-migration-0101-rollback.sql` | `d3fb84a1a8af1ffb7a909e7a0da71805fda7754147d7db17efc3f49b94d2491a` |
| Conferência anterior (8 linhas) | `docs/asaas-phase63-0101-pre-conference.sql` | `fab8ae33b9f7da2fbabd4c96472f9fade35d81b8ea34ce389a7a404ee4c7560a` |
| Conferência posterior (12 linhas) | `docs/asaas-phase63-0101-post-conference.sql` | `aa48225d477a011dbcbf8c4ec71c9066ed88da9ab8343ed355dc120b04b72ae8` |
| Função nova `asaas-manage-charge` — regras e entrada HTTP | `docs/asaas-phase63-proposal/asaas-manage-charge/charge.ts` | `059e92e675120d1c8f1176b437b51d2a768cd181aa02dc09bf222cf271b3c67d` |
| — orquestração da emissão | `…/operations.ts` | `d8d7814cdedba5a9fbce8eca3a3e014a68c08a413bbcece139e80175c841bb34` |
| — ponto de entrada | `…/index.ts` | `e4a71bb0fb79110888d7eb1370cedc8793fb821cbbaf892efc2a70f5d2081a4e` |
| Testes da função | `…/charge_test.ts`, `…/operations_test.ts` | `c9698754…ed20`, `69c7d174…d8e3` |
| Testes de banco | `scripts/test-asaas-charge-issue-db.py` | `ea5ee57eadbbe2f7f8d2075c0c608f17507b055a77e4c9a37ca0198f17a1a6a9` |
| Roteiro dos testes da função | `scripts/test-asaas-charge-issue.sh` | `f75daae999396ceb79397533f28ecdf033da5d742ba225290bf7f88d3eb44d81` |

Diferenças em relação aos arquivos operacionais: não há. A função `asaas-manage-charge` é nova (três arquivos novos); nenhuma função implantada, nenhum arquivo de `_shared` e nenhum arquivo de `asaas-webhook`, `asaas-manage-subaccount` ou `asaas-manage-customer` é modificado.

## 2. Por que uma migration é indispensável

As migrations 0098 a 0100 entregam a reserva local, a projeção financeira e os Webhooks, mas não existe no banco:
- nenhuma função capaz de gravar a associação pedido–pagador (a 0098 deixou a tabela sem escritor de propósito);
- nenhuma autorização de envio de cobrança;
- nenhuma função que leve a cobrança de `reserved` a `sending`, `unknown`, `linked` ou `blocked` (o `service_role` só lê `store_charges`).

A 0101 acrescenta somente isso: 1 tabela (`asaas_charge_send_authorizations`), 1 função de gatilho e 8 RPCs. Não recria nem altera função, gatilho, tabela, coluna ou regra anterior, não cria linhas e não cita papéis da plataforma. As colunas do boleto (`invoice_url`, `bank_slip_url`, `identification_field`, `bar_code`) já existiam.

| RPC | Quem executa | Papel |
|---|---|---|
| `prepare_asaas_homologation_order` | backend | pedido sintético + associação ao pagador existente, na mesma transação |
| `admin_authorize_asaas_charge_send` | sessão Master (`auth.uid()`) | autorização individual: cobrança, tentativa, conteúdo (hash), valor, vencimento, operador, até 15 min e nunca além da reserva |
| `recover_asaas_charge_reservation` | backend | renova reserva vencida que nunca iniciou envio; invalida autorizações anteriores |
| `claim_asaas_charge_send` | backend | reconfere elegibilidade, exclusividade, termos e pagador; consome a autorização e marca o início do envio juntos |
| `record_asaas_charge_unknown` | backend | resultado inconclusivo |
| `record_asaas_charge_rejected` | backend | recusa definitiva do provedor (somente HTTP 400): cobrança bloqueada |
| `complete_asaas_charge_send` | backend | vínculo mediante evidência; conflito bloqueia; ausência mantém inconclusiva |
| `record_asaas_charge_bank_slip` | backend | linha digitável, código de barras e links, gravados uma única vez |

Conferência anterior executada agora no banco real, somente leitura: **8 de 8 verdadeiras** (proteções com o corpo homologado, nenhum objeto da 0101 existente, dono único, gatilhos 7/4/4, pedido sintético aceito, pagador vinculado, contagens, caminho da API).

## 3. Fluxo de emissão

```text
prepare_order -> reserve (0098) -> authorize (sessao Master) -> create
create: consulta previa (lista completa e vazia pela referencia)
        -> claim (consome a autorizacao, sending)
        -> POST /v3/payments (uma unica vez, os bytes autorizados)
        -> complete (linked) -> linha digitavel -> recuperacao dos eventos
falha inconclusiva -> unknown -> reconcile (somente GET) ; nunca outro POST
HTTP 400           -> blocked (PROVIDER_REJECTED)
```

- **Corpo enviado:** `billingType BOLETO`, `customer`, `value`, `dueDate`, `externalReference` (`sd_charge_<id>`, estável) e `description`. Sem juros, multa, desconto ou Split. O valor vem do pedido e o pagador do banco; nada vem da requisição.
- **Pedido sintético:** sem itens, sem cliente, sem meio de pagamento e com nome do comprador vazio. O nome vazio é necessário: o cadastro automático existente vincula a um cliente qualquer pedido com nome, e o pedido deixaria de ser associável ao pagador. Valor entre R$ 5,00 e R$ 100,00; um pedido pendente por vez.
- **Duplicidade:** uma cobrança por pedido (0098); autorização de uso único; depois do início do envio a cobrança nunca volta a `reserved`; consulta prévia obrigatória; limite de uma emissão iniciada na loja (`CHARGE_MAX_SENT = 1`).
- **Exclusividade:** a reivindicação repete, sob bloqueio, as regras da reserva (pedido pendente, sem PIX, boleto, cartão ou tentativa de checkout).
- **Webhooks antes do vínculo:** ficam pendentes (`CHARGE_NOT_LINKED`), como na Fase 6.2. O vínculo libera a nova tentativa e a função chama a recuperação existente.
- **Pedidos:** nenhuma função altera `payment_status`, `status`, estoque, checkout ou gateways. A única escrita em pedidos é a inserção do pedido sintético.

## 4. Testes executados (somente os relacionados)

| Conjunto | Resultado |
|---|---|
| PostgreSQL descartável, réplica com 0092–0100 (`docs/asaas-phase63-db-test-output.txt`) | **88 de 88** |
| Função proposta em cópia isolada, sem rede (`docs/asaas-phase63-deno-test-output.txt`) | **33 de 33** (11 + 22) e verificação de tipos do ponto de entrada |

Cobrem: aplicação em transação única, 5 variantes recusadas, reversão, autorização (11), reivindicação e exclusividade (17, com 4 reivindicações simultâneas e uma única aceita), resultado inconclusivo e vínculo (22), boleto (4), renovação de reserva (7), eventos anteriores ao vínculo processados pela recuperação da 0100, pedido idêntico byte a byte depois do fluxo, funções das fases anteriores idênticas.

## 5. Decisões que pedem sua confirmação

1. **Trava de execução.** Na proposta, `CHARGE_EXTERNAL_EXECUTION_ENABLED = true`, para evitar uma segunda implantação. Mesmo assim, o envio depende da migration aplicada, da função implantada, do Master controlado (`e599e99d…c4c1`, conferido como administrador) e de uma autorização Master individual de até 10 minutos. Se preferir implantar fechada e abrir depois, o SHA de `operations.ts` muda.
2. **Associação pedido–pagador.** É gravada pelo backend com o operador validado (`authorized_by` = operador). A guarda da 0098 só aceita escrita de origem de backend nessa tabela, por isso a identidade vem da sessão validada pelo backend, não de `auth.uid()`. A autorização do envio, esta sim, usa `auth.uid()`.
3. **Valor e vencimento da primeira emissão.** Não foram fixados. Sugestão: R$ 10,00 com vencimento em 5 dias.

## 6. Limitações

**Reais (não resolvidas nesta fase)**
- Exclusividade depois da emissão: os gateways existentes não foram alterados e não consultam `store_charges`. O pedido sintético não tem caminho de checkout; para pedidos comerciais isso precisa ser tratado antes da Fase 6.4.
- Cobrança inconclusiva sem pagamento no provedor permanece `unknown` e impede novo pedido sintético. Encerrá-la exige procedimento administrativo próprio, a aprovar.
- Formatos reais do Asaas não foram observados: lista por `externalReference`, resposta de `identificationField` e a recusa 400. Estão simulados conforme a documentação; a primeira emissão é a primeira prova.
- Homologação comportamental das migrations 0098, 0099 e 0100 no banco real continua pendente. A primeira emissão será o primeiro exercício real dessas funções.

**Aceitáveis**
- O pedido sintético aparece na lista de pedidos da loja de homologação, sem nome de comprador.
- `nossoNumero` não é armazenado; linha digitável, código de barras e links são.
- Falha ao obter a linha digitável não desfaz o vínculo; `reconcile` repete a leitura.
- Situações diferentes de pendente no momento do vínculo são projetadas depois pela reconciliação da Fase 6.2 (recuperação manual existente).

## 7. Procedimento da primeira emissão (cada etapa com autorização)

| Etapa | Ação | Critério |
|---|---|---|
| E0 | Conferência anterior (leitura) | 8 de 8 |
| E1 | Aplicar a 0101 pelo SHA aprovado, transação única | registrada byte a byte |
| E2 | Conferência posterior (leitura) e contagens | 12 de 12; 0 cobranças, 0 associações, 0 autorizações |
| E3 | Implantar somente `asaas-manage-charge` pelos SHAs | recusas sem sessão 401, Production 403; nenhuma outra função implantada |
| E4 | `prepare_order` (valor aprovado) e `reserve` (vencimento aprovado) | 1 pedido sintético, 1 associação, 1 cobrança `reserved` |
| E5 | `authorize` com a sessão Master | 1 autorização disponível, até 10 min |
| E6 | `create`, uma única vez | `linked`; exatamente 1 POST |
| E7 | Leitura: cobrança `linked/pending`, boleto armazenado, eventos financeiros processados, pedido inalterado | sem divergência |
| E8 | Em resposta inconclusiva: somente `reconcile` (GET); nunca repetir `create` com nova autorização | parar e relatar |

Reversão: a função pode ser removida a qualquer momento; a 0101 só é reversível enquanto não houver autorização registrada nem envio em andamento. Nenhuma reversão é automática.

## 8. Estado preservado

1 subconta Sandbox, 1 pagador, 0 cobranças, 0 associações, 0 eventos financeiros, 4 eventos cadastrais, 0 autorizações disponíveis, 2 flags, 0 agendamentos. Webhook com 30 eventos não foi tocado. `CUSTOMER_EXTERNAL_EXECUTION_ENABLED = false`. Production bloqueado.
