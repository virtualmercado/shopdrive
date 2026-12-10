# Asaas BaaS — Fase 6.2 — Conclusão da homologação operacional (preparação)

Data: 10/12/2026 (UTC). Somente leitura e documentação. Nada alterado no banco, nenhuma chamada ao Asaas, nenhuma implantação, nenhuma migration, nenhuma função temporária. Travas `FINANCIAL_WEBHOOK_EXECUTION_ENABLED`, `FINANCIAL_OFFICIAL_READS_ENABLED` e `CUSTOMER_EXTERNAL_EXECUTION_ENABLED` continuam `false`.

## 1. Papel de execução de SQL (observado)

Uma única consulta, sem escrita, pelo mecanismo oficial de execução de SQL do Lovable Cloud:

| Item | Resultado |
|---|---|
| `current_user` / `session_user` | `postgres` / `postgres` |
| Superusuário | não |
| Ignora RLS (`bypassrls`) | sim |
| Membro de `service_role`, `authenticated`, `anon` | sim, e pode assumir os três |
| Transação somente leitura | não |
| PostgreSQL | 17.6 |

Demais caminhos: a consulta de leitura roda como `supabase_read_only_user` (reconfirmado hoje). As funções Asaas do banco pertencem todas a `postgres`, o que é coerente com o mecanismo de migrations usar o mesmo papel (inferência; o mecanismo de migrations não foi sondado, pois isso registraria uma migration).

Não verificado: se esse mecanismo executa um roteiro de vários comandos em uma única transação e se respeita um desfazimento ao final.

## 2. Contagens (leitura, hoje)

1 subconta Sandbox, 1 pagador, 0 cobranças, 0 associações pedido–pagador, 0 eventos financeiros, 4 eventos cadastrais, 2 flags visuais, 0 agendamentos Asaas. Inalteradas. A tabela de autorizações tem 1 registro no total; a contagem aprovada é de 0 disponíveis e o estado desse registro não foi reconferido nesta consulta.

## 3. Estratégia mínima de homologação comportamental (0098, 0099, 0100)

**E1 — Conferências de leitura (já suportadas, sem risco).** Reexecutar as pós-conferências aprovadas: 0098 (14 linhas), 0099 (14), 0100 (19, SHA `2d441b7e…c361`) e as contagens. Cobrem privilégios por papel (inclusive os papéis de conexão direta), donos, corpos das funções por hash e gatilhos.

**E2 — Recusas pelo caminho real da aplicação.** Usar a própria API pública de dados do app, com a chave pública (papel `anon`) e com a sessão Master (papel `authenticated`). São os papéis reais, pela conexão real, sem função temporária. Lista mínima, a aprovar antes de rodar, sempre com identificador de loja inexistente:
- 0098: inserção direta em `store_charges` e em `asaas_order_payer_associations`.
- 0099: três RPCs sensíveis com conferência de executor e uma inserção direta em tabela legada.
- 0100: inserção direta em `asaas_financial_webhook_events`, alteração de coluna de projeção em `store_charges`, e as RPCs de registrar, processar e recuperar eventos financeiros.
- Esperado: todas recusadas. Contagens antes e depois. Risco a aceitar: se uma proteção falhasse, poderia ficar uma linha sintética; nesse caso, parar e relatar.

**E3 — Fluxos legítimos (`service_role`).** O papel das Edge Functions não pode ser exercido isoladamente sem função temporária. Ele é comprovado durante a própria ativação (seção 5): cada etapa usa uma RPC real pela função já implantada, com contagens antes e depois.

**Não será usado:** assumir papéis dentro do mecanismo de SQL como `postgres`. Não reproduz a conexão real (a sessão continua `postgres`; a aplicação chega por outro papel de conexão), não tem desfazimento comprovado e, em caso de erro de roteiro, gravaria com o papel dono. Também não se repetem a conexão direta ao banco nem a função temporária.

## 4. Impedimentos reais e limitações aceitáveis

**Impedimentos reais (bloqueiam a ativação; cada um exige código e implantação autorizados):**
1. Não existe mecanismo implantado para alterar os eventos do Webhook da subconta. Hoje só há a criação (na abertura da subconta) e a inspeção por leitura.
2. A inspeção existente exige exatamente os 16 eventos cadastrais; depois de acrescentar `PAYMENT_*`, ela passaria a acusar configuração inválida. Precisa aceitar os dois conjuntos aprovados.
3. As travas são constantes de código: ligar qualquer uma é uma nova implantação de `asaas-webhook`, com novo SHA.
4. A recuperação de eventos pendentes está escrita, mas sem ponto de entrada nem token de tarefa; não pode ser executada, nem manualmente.

**Limitações aceitáveis:**
- `service_role` comprovado só pelos fluxos legítimos (E3).
- Papéis de conexão direta comprovados só pelo catálogo de privilégios (E1).
- Código implantado não é legível pela plataforma. `asaas-webhook` está comprovada; `asaas-manage-subaccount` ficará comprovada na implantação do item 1; `asaas-manage-customer` na Fase 6.3; `asaas-sandbox-diagnostic` (só leitura) permanece sem prova.
- Evento cadastral autêntico ainda não observado na versão nova (continuam 4 eventos): será observado no próximo envio real do Asaas.
- A restrição à loja de homologação existe só na camada da Edge Function; há uma única subconta.
- Sem tela ou alerta para eventos retidos.
- Desfazimento do mecanismo de SQL não verificado (irrelevante, pois E2 não o utiliza).

## 5. Sequência operacional de ativação (somente subconta Sandbox da loja ShopDrive — Homologação Asaas)

Regra de ordem: na ativação, a trava de execução é ligada antes de assinar os eventos; na reversão, os eventos são removidos antes de desligar a trava. `PAYMENT_*` assinado com a trava desligada gera 503 e pode pausar a fila cadastral.

| Etapa | Ação | Autorização necessária | Verificação |
|---|---|---|---|
| S0 | Conferências E1 e contagens | nenhuma (leitura) | 14 + 14 + 19 e contagens idênticas |
| S1 | Recusas E2 | lista de tentativas | todas recusadas; contagens idênticas |
| S2 | Preparar localmente, sem implantar: (a) ação restrita ao Master para atualizar os eventos do Webhook existente para os 16 cadastrais mais os 14 financeiros reconhecidos pela 0100, mantendo endereço, token, envio sequencial e versão; (b) inspeção aceitando exatamente esse conjunto; (c) ponto de entrada da recuperação com token interno; (d) `asaas-webhook` com a trava de execução ligada e leituras desligadas | desenvolvimento local | testes focados; SHAs entregues para aprovação |
| S3 | Implantar `asaas-webhook` (execução ligada, leituras desligadas, recuperação manual disponível) | SHAs | `PAYMENT_*` com token inválido deixa de responder 503 (esperado 401); cadastral 401; recuperação manual com fila vazia devolve zero; contagens idênticas |
| S4 | Implantar `asaas-manage-subaccount` e executar uma única atualização do Webhook | SHAs e uma chamada de alteração ao Asaas | inspeção (3 leituras): 30 eventos, ativo, sequencial, fila não interrompida |
| S5 | Fase 6.3: primeira emissão Sandbox | autorização própria; `CUSTOMER_EXTERNAL_EXECUTION_ENABLED` | fora deste relatório |
| S6 | Conferir o primeiro evento financeiro | nenhuma (leitura) | evento gravado uma vez e pendente; cobrança não alterada indevidamente |
| S7 | Ligar `FINANCIAL_OFFICIAL_READS_ENABLED` e rodar a recuperação manual uma vez | SHA | o evento pendente é resolvido com evidência oficial; reenvio do mesmo evento não duplica |
| S8 | Agendamento da recuperação | autorização específica | só depois de S7 |

Os 14 eventos: `PAYMENT_CREATED`, `PAYMENT_UPDATED`, `PAYMENT_CONFIRMED`, `PAYMENT_RECEIVED`, `PAYMENT_OVERDUE`, `PAYMENT_DELETED`, `PAYMENT_RESTORED`, `PAYMENT_REFUNDED`, `PAYMENT_PARTIALLY_REFUNDED`, `PAYMENT_REFUND_IN_PROGRESS`, `PAYMENT_REFUND_DENIED`, `PAYMENT_BANK_SLIP_VIEWED`, `PAYMENT_BANK_SLIP_CANCELLED`, `PAYMENT_CHECKOUT_VIEWED`.

S1 a S4 ficam concluídas antes da primeira emissão. S6 e S7 comprovam, com um evento real, gravação e recuperação separadamente.

**Reversão.** Remover os eventos `PAYMENT_*` do Webhook, depois implantar `asaas-webhook` com as travas em `false`. Reversão de banco só com autorização expressa.

## 6. Decisões aguardadas

1. Aprovar a lista de recusas da etapa S1.
2. Autorizar a preparação local da etapa S2.
