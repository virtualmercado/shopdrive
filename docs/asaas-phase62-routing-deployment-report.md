# Asaas BaaS — Fase 6.2 — Implantação controlada do roteamento financeiro

Data: 09/12/2026 (UTC). Autorização expressa pelos SHA-256 dos dois arquivos. Somente a Edge Function `asaas-webhook` foi implantada.

## Antes
- Inspeção autorizada (`inspect_onboarding`, 04:22Z): Webhook da subconta Sandbox ativo, sequencial, fila não interrompida, exatamente os 16 eventos cadastrais, nenhum `PAYMENT_*`.
- Hashes reconfirmados na proposta: `index.ts` `0fe3450846addd8033a108b255bd9e1c261ee00169ac5cb6463bf7a23430989f`; `financialWiring.ts` `88dce5872e0b9f6558e99af26937f2e4cfcb669df0e3b44c6296175ce6440ca6`.
- Resposta da função implantada (versão anterior): GET 405; evento cadastral com token inválido 401; `PAYMENT_*` com token inválido 401.

## Implantação
- Os dois arquivos foram copiados sem alteração para `supabase/functions/asaas-webhook/` (comparação byte a byte idêntica, mesmos SHA).
- `webhook.ts` (`9dbc5857…3990`), `financialEvents.ts` (`1c33e908…2081`) e `financialWebhook.ts` (`418e295d…d966`) inalterados. Os dois arquivos de teste da proposta não foram copiados (fora da autorização).
- Implantação explícita apenas de `asaas-webhook` pelo mecanismo oficial da Lovable Cloud. Hash do pacote enviado: `d36db40db4fdebcf853d8665e9537d2966a1809691da38e31a644328096515bf`.
- Travas, constantes de código: `FINANCIAL_WEBHOOK_EXECUTION_ENABLED = false`, `FINANCIAL_OFFICIAL_READS_ENABLED = false`, `CUSTOMER_EXTERNAL_EXECUTION_ENABLED = false`.

## Verificações funcionais (chamadas sintéticas, sem credencial válida, nada gravado)
| Chamada | Antes | Depois (2 rodadas) |
|---|---|---|
| GET | 405 | 405 |
| Evento cadastral, token inválido | 401 | 401 |
| Evento cadastral, sem token | 401 | 401 |
| Corpo inválido, token inválido | — | 401 |
| `PAYMENT_*`, token inválido | 401 | 503 `financial_processing_unavailable` |
| `PAYMENT_*`, sem token | — | 503 `financial_processing_unavailable` |

A mudança 401 → 503 em `PAYMENT_*` identifica a versão nova em execução. Registros de execução: apenas inicializações, nenhum erro.

## Contagens (leitura, depois da implantação)
1 subconta Sandbox, 1 pagador, 0 cobranças, 0 associações pedido–pagador, 0 eventos financeiros, 4 eventos cadastrais, 0 autorizações disponíveis, 2 flags visuais, 0 agendamentos Asaas. Idênticas às anteriores.

## Não comprovado
- Processamento de um evento cadastral autêntico pela versão nova: exige o token real do Webhook (só o hash é guardado) e gravaria um evento. A continuidade foi comprovada pelos 16 testes locais já aprovados e pelas respostas idênticas do caminho cadastral; a prova direta ocorrerá no próximo evento real enviado pelo Asaas.
- O comportamento das RPCs financeiras no banco real: o caminho financeiro está fechado e nenhuma foi chamada.

## Não realizado
Nenhuma chamada ao Asaas nesta etapa, nenhuma migration, nenhuma outra função implantada, nenhuma alteração de Webhook, nenhum evento financeiro, cobrança, agendamento, publicação do frontend ou Fase 6.3. `supabase/functions/AGENTS.md` não foi editado para não provocar outra implantação.

## Reversão
Restaurar `asaas-webhook/index.ts` ao SHA `0a697e1b843dd01ecac22deb1c6a4b7febf55243896c0c05734e95980b567dad` e implantar de novo. Somente com autorização expressa.

## Caminho suportado para as homologações comportamentais pendentes (0098, 0099, 0100)
A consulta de leitura do Lovable Cloud roda como `supabase_read_only_user` e a conexão direta ao banco não está disponível; esses dois caminhos não serão repetidos.

1. **Identificar o papel do mecanismo oficial de execução de SQL** do Lovable Cloud, com um único comando que só devolve o papel da sessão. Ainda não executado.
2. **Se esse papel puder assumir os papéis da aplicação dentro de uma transação desfeita ao final:** executar roteiros aprovados por SHA, somente com tentativas que devem ser recusadas. O roteiro da 0098 existe (`docs/asaas-phase61-post-application-behaviour.psql`); os da 0099 e 0100 precisam ser extraídos das suítes locais.
3. **Se não puder:** função temporária de homologação, restrita ao administrador Master, que repete as mesmas tentativas pelo caminho real da aplicação (`service_role`, `authenticated`, `anon`), devolve apenas recusado/aceito e é removida ao final. Exige uma implantação e uma remoção autorizadas. Risco a aceitar antes: uma proteção que falhasse deixaria uma linha sintética gravada.
4. Contagens repetidas antes e depois de qualquer das opções.

A compatibilidade das demais funções Asaas implantadas (`asaas-manage-subaccount`, `asaas-manage-customer`, `asaas-sandbox-diagnostic`) só pode ser provada por implantação explícita a partir do repositório, com autorização própria; para `asaas-webhook` ela está provada por esta implantação.
