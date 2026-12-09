# Fase 6.2 — Integração final dos Webhooks financeiros (proposta, não implantada)

Data: 09/12/2026. Ambiente: local e simulado. Nenhuma chamada ao Asaas, nenhuma escrita no banco real, nenhuma publicação, nenhum agendamento, nenhuma migration nova, Fase 6.3 não iniciada.

## 1. Implantação automática

Confirmado: neste projeto, qualquer alteração de arquivo dentro de `supabase/functions/` feita pelo agente é implantada automaticamente (a documentação da Lovable só evita a implantação para commits vindos de um repositório Git externo). Por isso **nenhum arquivo de `supabase/functions/` foi modificado**. A integração foi entregue como proposta em `docs/asaas-phase62-entrypoint-proposal/` e testada em uma cópia local.

Arquivos implantados, inalterados (SHA-256):

| Arquivo | SHA-256 |
|---|---|
| `asaas-webhook/index.ts` | `0a697e1b843dd01ecac22deb1c6a4b7febf55243896c0c05734e95980b567dad` |
| `asaas-webhook/webhook.ts` | `9dbc58570e1944761e21fa5ee4d73138885997bf0954f8fa17a4eb234f5c3990` |
| `asaas-webhook/financialEvents.ts` | `1c33e9088e93a8429bb543d6dcce63f6cb56f16f34896106c4b7ce0adf012081` |
| `asaas-webhook/financialWebhook.ts` | `418e295daa3706905310ceeb3e9e42f5e44cd183812708add9ba89f4676ed966` |

## 2. Alteração proposta

| Arquivo da proposta | Destino futuro | SHA-256 |
|---|---|---|
| `index.ts` | substitui `asaas-webhook/index.ts` | `0fe3450846addd8033a108b255bd9e1c261ee00169ac5cb6463bf7a23430989f` |
| `financialWiring.ts` | novo, `asaas-webhook/financialWiring.ts` | `88dce5872e0b9f6558e99af26937f2e4cfcb669df0e3b44c6296175ce6440ca6` |
| `index.diff` | diferença do ponto de entrada (referência) | `c7d70fa94c9c420b8801d99c3d5afabb2efba2e426559a17f4b730b662c663a7` |
| `financialWiring_test.ts`, `entrypoint_test.ts` | testes | `05f81e43…f23a`, `77fc0d8c…25c7` |

**Ponto de entrada.** A diferença é de cinco linhas: dois imports e a troca de `handleAsaasWebhook(req, deps)` por `routeAsaasWebhook(req, { account: deps, financial })`. As dependências cadastrais (`findAccountByTokenHash`, `apply`, `reconcileEvents`) ficam literalmente iguais; `webhook.ts`, `financialEvents.ts` e `financialWebhook.ts` não mudam.

**Roteamento.** Evento cujo tipo começa com `PAYMENT_` segue só o caminho financeiro; todo o resto segue o tratamento cadastral atual.

**Travas (em `financialWiring.ts`).**
- `FINANCIAL_WEBHOOK_EXECUTION_ENABLED = false`: caminho financeiro fechado. `PAYMENT_*` recebe 503 `financial_processing_unavailable`, sem leitura, gravação ou chamada externa.
- `FINANCIAL_OFFICIAL_READS_ENABLED = false`: nenhuma consulta oficial ao Asaas existe; pedidos de reconciliação ficam adiados e recuperáveis.
- `ASAAS_ENVIRONMENT` diferente de exatamente `sandbox`: caminho fechado, mesmo com as travas ligadas.
- Loja e subconta fixas: `323c7e89-…4bf0` / `111ce0e7-…4fb0` (ShopDrive — Homologação Asaas). Token válido de outra subconta é recusado (401); nenhuma função do banco é chamada para outra loja; a lista de lojas a recuperar é filtrada para a de homologação.
- As travas são constantes de código, como `CUSTOMER_EXTERNAL_EXECUTION_ENABLED`: ligar exige alteração revisada e nova implantação.

**Reconciliação e recuperação.** A ligação usa as seis RPCs da migration 0100 (`record_`, `process_`, `recover_`, `list_…recovery_stores`, `begin_…reconciliation`, `apply_…provider_snapshot`). As consultas oficiais previstas são apenas `GET /payments/{id}` e `GET /payments/{id}/refunds`, com a credencial da subconta decifrada só no momento do uso. `handleFinancialRecoveryJob` é o corpo de uma futura tarefa interna (`x-internal-job-token`, tarefa `asaas-financial-recovery`), limitada à loja de homologação. **Não existe** ponto de entrada, token de tarefa nem agendamento para ela.

**Mudança de comportamento a aprovar.** Hoje, um `PAYMENT_*` autenticado é gravado em `asaas_webhook_events` como `ignored` e respondido com 200. Com a proposta e as travas desligadas, passa a receber 503 e nada é gravado. É a regra já aprovada do roteador.

## 3. Testes (somente os relacionados)

`scripts/test-asaas-financial-routing.sh` copia `_shared` e `asaas-webhook` para uma pasta temporária, sobrepõe a proposta e roda sem permissão de rede. Resultado: **38 de 38**.

| Grupo | Resultado |
|---|---|
| Webhooks cadastrais existentes + reconciliação cadastral | 16/16 |
| Tratamento financeiro existente (autenticação, roteamento, recuperação, reconciliação) | 10/10 |
| Ligação proposta (travas, loja única, contrato com a 0100, leituras simuladas, tarefa de recuperação) | 10/10 |
| Ponto de entrada proposto, carregado como seria implantado | 2/2 |

Observado: com as travas padrão, `PAYMENT_*` recebe 503 e nenhuma requisição é feita; evento cadastral chega à mesma RPC com os mesmos parâmetros; os nomes de parâmetros das seis chamadas coincidem com as assinaturas do SQL aplicado da 0100; leituras simuladas usam só GET no host Sandbox.

Não testado: o comportamento contra o banco real e contra a função implantada; a ligação contra PostgreSQL (o tratamento financeiro já tinha sido validado na réplica descartável; a ligação nova foi validada apenas contra um cliente simulado e contra as assinaturas do SQL).

## 4. Procedimento de homologação operacional

Cada etapa depende de autorização expressa própria. Em qualquer divergência: parar e relatar, sem correção automática.

**H0 — Conferências de leitura (sem escrita).** Reexecutar no banco real, pela consulta de leitura do Lovable Cloud: pós-conferência 0098 (14 linhas), 0099 (14), 0100 (19, SHA `2d441b7e…c361`) e as contagens: 1 subconta, 1 pagador, 0 cobranças, 0 associações, 0 eventos financeiros, 4 eventos cadastrais, 0 autorizações, 2 flags.

**H1 — Identificar o papel de execução (sem escrita).** A validação comportamental das migrations depende de saber com qual papel o mecanismo oficial de alteração de dados do Lovable Cloud executa. Isso ainda não foi verificado: a tentativa anterior parou porque só havia sessão de leitura e o `psql` não conectava. Primeiro passo: uma consulta que apenas devolve o papel da sessão. Sem um papel adequado, a etapa H2 não é executável com mecanismos oficiais e isso deve ser relatado como limite da plataforma.

**H2 — Validação comportamental real das migrations 0098, 0099 e 0100 (pendente desde a aplicação).** Somente tentativas que devem ser recusadas, cada uma dentro de transação desfeita ao final, sem ler pedidos ou clientes:
- 0098: roteiro existente `docs/asaas-phase61-post-application-behaviour.psql` (C2-01 a C2-12).
- 0099: recusa das 15 RPCs com conferência de executor e das escritas diretas nas cinco tabelas legadas.
- 0100: recusa de escrita direta em `asaas_financial_webhook_events` e das colunas de projeção de `store_charges`; recusa das seis RPCs para papel sem permissão.
- Os roteiros de 0099 e 0100 ainda precisam ser extraídos das suítes locais e aprovados por SHA antes de rodar.
- Contagens de H0 repetidas ao final: devem ficar idênticas.

**H3 — Compatibilidade das Edge Functions implantadas.** A plataforma não oferece leitura do código implantado. O mecanismo suportado é: (a) implantação explícita das quatro funções Asaas a partir do repositório (`asaas-webhook`, `asaas-manage-subaccount`, `asaas-manage-customer`, `asaas-sandbox-diagnostic`), o que é uma publicação de backend e exige autorização; (b) chamadas sintéticas às funções implantadas que não gravam nada: `asaas-webhook` com GET (405) e com token inválido (401); as demais sem credencial (401/403); (c) leitura dos registros de execução das funções. Antes da ligação, um `PAYMENT_*` com token inválido deve responder 401; depois dela, 503. Essa diferença identifica qual versão está implantada sem tocar em dados.

**H4 — Publicar a ligação com as travas desligadas.** Copiar `index.ts` e `financialWiring.ts` da proposta (conferindo os SHA acima) e os dois testes para `asaas-webhook/`. Conferir: evento cadastral com token inválido 401; `PAYMENT_*` 503; contagens de H0 idênticas. Antes disso, confirmar no Asaas que o Webhook da subconta Sandbox não assina eventos `PAYMENT_*` (exige uma consulta ao Asaas, com autorização própria): respostas 503 repetidas podem pausar a fila e atrasar também os eventos cadastrais.

**H5 — Abrir a homologação financeira (depende da Fase 6.3).** Só faz sentido quando existir uma cobrança Sandbox vinculada. Ordem: ligar `FINANCIAL_WEBHOOK_EXECUTION_ENABLED`; assinar os eventos `PAYMENT_*` no Webhook da subconta; conferir gravação e processamento de um evento; só depois ligar `FINANCIAL_OFFICIAL_READS_ENABLED` e conferir uma reconciliação.

**H6 — Recuperação.** Primeiro por execução manual única. Ponto de entrada próprio, token da tarefa e agendamento só com autorização específica.

**Reversão.** Restaurar `asaas-webhook/index.ts` ao SHA `0a697e1b…7dad` (o arquivo novo deixa de ser usado). Travas de volta a `false` fecham o caminho sem remover código. Reversão de banco continua apenas com autorização expressa.

## 5. Ressalvas

- A restrição à loja de homologação existe na camada da Edge Function; o banco aceita eventos financeiros de qualquer subconta Sandbox autenticada. Hoje há uma única subconta. Restringir também no banco exigiria nova migration; não foi proposta.
- Não se sabe se o Webhook atual da subconta Sandbox assina eventos `PAYMENT_*`; verificar exige chamada ao Asaas.
- Sem tela ou alerta para eventos retidos.
- Pendências anteriores continuam: validação comportamental real de 0098/0099/0100 e prova de correspondência das funções implantadas.
