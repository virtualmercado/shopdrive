# Asaas — Fases 7, 9 e 10 — Contas a Receber, compartilhamento por WhatsApp e gerenciamento pelo Master — Relatório

Situação em 28/12/2026: **IMPLANTADA** (seção 12). As seções 1 a 11 são o texto da proposta aprovada. Nenhuma chamada ao Asaas. A Fase 8 não foi iniciada.

## 1. O que a entrega contém

| Parte | Arquivos | Efeito ao aprovar |
|---|---|---|
| Banco | `docs/asaas-phases-7-9-10-migration-0107-proposal.sql` | Cinco funções de leitura. Nenhuma tabela, coluna, gatilho, política, função existente ou registro alterado. |
| Reversão | `docs/asaas-phases-7-9-10-migration-0107-rollback.sql` | Remove só as cinco funções. |
| Conferências | `...-0107-pre-conference.sql` (5 linhas), `...-0107-post-conference.sql` (6 linhas) | Somente leitura. |
| Função de notificações | `docs/asaas-phases-7-9-10-proposal/asaas-webhook/` | Entrada da recuperação programada, preparada e **desligada**. |
| Modelo de agendamento | `docs/asaas-phases-7-9-10-recovery-schedule-template.sql` | Não é migration; não deve ser executado. |
| Telas | `docs/asaas-phases-7-9-10-proposal/frontend/` (arquivos novos e `shared-files.patch`) | Contas a Receber, botão de compartilhar, Asaas BaaS no Master, itens de menu e rotas. |

## 2. Regras

### 2.1 Contas a Receber (Fase 7)
- Somente boletos Asaas dos pedidos de venda da própria loja; a loja é sempre a da sessão (nenhum identificador de loja é aceito). Faturas da assinatura ShopDrive não são lidas.
- Seis indicadores (pendentes, vencidos, confirmados, liquidados, cancelados, estornados), cada cobrança em exatamente um; busca por pedido ou comprador, situação, período por vencimento, 50 por página, total geral.
- **Disponibilidade (ajuste de 28/12/2026):** a seção existe para a loja **autorizada a emitir** ou que **possua cobranças Asaas anteriores**.
  - Loja autorizada: modo completo (ações do bloco de boleto do pedido e compartilhamento).
  - Loja sem autorização, com cobranças anteriores: **somente consulta** — lista, indicadores, total e filtros, com aviso na tela; sem abrir o boleto, compartilhar, cancelar, estornar ou emitir.
  - Loja sem autorização e sem cobranças: a seção e o item de menu não existem.
- Retirar a autorização de emissão não oculta o histórico e não libera emissão: a emissão, o painel do pedido, o cancelamento e o estorno continuam decididos pelas funções das migrations 0104 e 0106, que a 0107 não altera (conferido por md5 antes e depois).

### 2.2 Compartilhar boleto pelo WhatsApp (Fase 9)
- Botão no detalhe do pedido e em Contas a Receber; usa a janela de envio por WhatsApp que já existe. Só o lojista inicia; nada é enviado automaticamente; nenhum serviço externo novo.
- Mensagem: loja, pedido, valor, vencimento, link oficial do boleto e linha digitável. Sem dados pessoais do comprador.
- O boleto é lido de novo no momento do envio; recusado para boleto pago, cancelado, estornado ou não vinculado.

### 2.3 Asaas BaaS no Master (Fase 10)
- Abas: Visão geral (saúde), Lojas e subcontas (situação das notificações por subconta), Cobranças (situação, divergências, parecer de liberação), Eventos pendentes.
- Liberação administrativa: a função da 0106, com confirmação e motivo obrigatório (10 a 500 caracteres).
- Autorização de emissão por loja: exibida e **travada** (`ASAAS_ISSUE_AUTHORIZATION_CHANGES_ENABLED = false`).
- Recuperação programada: entrada preparada e **desligada** (`FINANCIAL_SCHEDULED_RECOVERY_ENABLED = false`); nenhum agendamento existe.

## 3. Correção da falha do teste de compartilhamento
Causa: a janela do WhatsApp preenchia a mensagem só depois de aparecer, ficando por um instante com a mensagem vazia (e podendo manter a mensagem de um envio anterior). O teste leu o campo nesse instante.
Correção na tela: a janela do boleto já nasce com a mensagem e o telefone, e é montada de novo a cada compartilhamento. O teste passou a aguardar o valor do campo e a registrar se a janela apareceu vazia em algum momento.

## 4. Travas na entrega
- Emissão, cancelamento e estorno pelo lojista: desligados (sem alteração).
- Autorização de emissão por loja: nenhuma loja autorizada; alteração travada na tela do Master.
- Recuperação programada: desligada; 0 agendamentos.
- Production: desligado; nenhuma subconta fora do Sandbox.

## 5. Testes executados (somente os pendentes e os afetados)

| Conjunto | Resultado | Saída |
|---|---|---|
| Banco descartável, migration 0107 (afetado pelo ajuste de disponibilidade) | **28/28** | `docs/asaas-phases-7-9-10-0107-db-test-output.txt` |
| Regras das telas | **50/50**, sem erros de tipos | `docs/asaas-phases-7-9-10-ui-test-output.txt` |
| Navegador, computador 1280x1800 e celular 390x844 | **28/28** (14 + 14) | idem |
| Recuperação programada (não afetada; não repetida) | 6/6 + 31/31 | `docs/asaas-phases-7-9-10-function-test-output.txt` |

Verificações novas: R01b e R10 (histórico mantido após retirar a autorização, mesma lista, indicadores e total; nova emissão recusada; nenhuma cobrança criada; painel do pedido fechado; outra loja não vê nada); tela em modo de consulta; item de menu do lojista com o painel real (loja autorizada, loja com histórico, loja sem nenhum dos dois).

## 6. Conferência prévia no banco real (somente leitura, 28/12/2026)
P01 a P05: **5/5 verdadeiras**. Informativo: 1 loja com cobranças Asaas (1 cobrança); 0 agendamentos de recuperação ativos.
Consequência do ajuste: após a aprovação, essa loja passa a ver Contas a Receber em modo de consulta.

## 7. Hashes SHA-256

| Arquivo | SHA-256 |
|---|---|
| `docs/asaas-phases-7-9-10-migration-0107-proposal.sql` | `dec00cc33674b09357f76882d89d3c80a41e0a9a54b20e5fc89d60813a17cab7` |
| `docs/asaas-phases-7-9-10-migration-0107-rollback.sql` | `b8d135e97a0429dd33b4a8098fa7bc8eb25708953774a281fcb04308e8ae5901` |
| `docs/asaas-phases-7-9-10-0107-pre-conference.sql` | `1ff7f7ab48b888a6001fdc1e6385b67b9828da75cf88ba1ad68910a85743f59d` |
| `docs/asaas-phases-7-9-10-0107-post-conference.sql` | `7c7f9137aa6ec93576cba6b8016b73796991ecb43a53632a2fe7e9aebbd1619b` |
| `docs/asaas-phases-7-9-10-recovery-schedule-template.sql` | `9c642eba3bdc1e5d5d21358402977afe1b80b1d64dd4f447976bb7d6f39a7ed1` |
| `docs/asaas-phases-7-9-10-proposal/asaas-webhook/financialRecoveryJob.ts` | `6d96c5d2bc2ec8841cd477a61dc5be662bc824a14ea3fa4a8b60ce89331ee20c` |
| `docs/asaas-phases-7-9-10-proposal/asaas-webhook/financialRecoveryJob_test.ts` | `32a28e6c86717932ed7d2629561c4c8b6e0f3dea8aff71ac1615c2f9fc9bb85e` |
| `docs/asaas-phases-7-9-10-proposal/asaas-webhook/index.ts` | `bda9da22a22c2cc011c42887f9195d2b9829849db05923f5622a732690eeb166` |
| `docs/asaas-phases-7-9-10-proposal/frontend/shared-files.patch` | `4076fbffe3a4ea2e13016e90ae5ae98e822ab14ae1d15fd2873351e63dee9233` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/components/orders/AsaasBoletoShareButton.tsx` | `a82fb4722cf46096dd111fc2055862a48418054cbfc332ff912dab050d5d96f0` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/components/orders/AsaasOrderBoleto.tsx` | `20c7e4999a5744e6758474b1757b365043df9ca9676c34485cf73198845b279e` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/components/orders/WhatsAppOrderModal.tsx` | `8531f614080fe2c993696a6c9cc322f0f1f288670b21fadbc0cfe026908fd43b` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/hooks/useAsaasReceivablesAccess.ts` | `2f8ac5c4852c45dce7d597cd4d14227fbc865635f4ce2f7178651010a0747189` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/lib/asaasBoletoShare.test.ts` | `fd31008f9572a91b8d406216b0b87657ecc702bc66c719db3135b26d30f8e56b` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/lib/asaasBoletoShare.ts` | `5593f0fb7e65af352fa35b7b7ca6dfe6be2e1708769fa7c51e64e4139022ea82` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/lib/asaasMasterManagement.test.ts` | `200f70d1c25abe692092eb9d32fc7e3fc795b3decb8fa4e798f5f5ee379daffb` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/lib/asaasMasterManagement.ts` | `8499962131ffee8ce94d765403d7b29b624d14133d6b9aba3f5cdcdccda38f46` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/lib/asaasReceivables.test.ts` | `3fcfb669d63853def6528b12efc758d9eed10111a78175bc7936149e48ff9e11` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/lib/asaasReceivables.ts` | `f2af5659d1331eb6d6da3bc5bf4960f10d465f79be88a9d5418095576bdcc69a` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/pages/admin/AdminAsaas.tsx` | `366e3376e388f4e915006f9695a1a65b1e2036b40fedf7ca022f122fbcb7fcfb` |
| `docs/asaas-phases-7-9-10-proposal/frontend/src/pages/dashboard/Receivables.tsx` | `0244915327fa9155b3ad120b12a8e568328ea16bdc804df1fe8745617b01719b` |
| `scripts/test-asaas-receivables-0107-db.py` | `0831b4b348ec37558bc5e24ee90da6737eaa9dce7d4485e30cbe45776aad4f00` |
| `scripts/test-asaas-recovery-job.sh` | `fe374b3532080bf74e04b2f30d09e99894487bf4b19072bc4d3f3fd0e0462e2a` |
| `scripts/test-asaas-receivables-ui.sh` | `936c438c040284dfb5b984b81f0b4e3963faf8fe7e823d1f3fc9cd45979c409e` |
| `e2e/asaas-receivables-master.browser.py` | `490ed185a6648ec834f0f231f77abb405cd4ac5aa7ea22e8d4416a768921da0f` |
| `docs/asaas-phases-7-9-10-0107-db-test-output.txt` | `54a6780f36740e4ea10435e645c0606c0cd0c12d1668ad9b5bbfefde1894e9a8` |
| `docs/asaas-phases-7-9-10-function-test-output.txt` | `864b4f82105d7f2bec08d30a5f6ac661c072ffcc9fba9c39f5f133c1868b60ba` |
| `docs/asaas-phases-7-9-10-ui-test-output.txt` | `66c6971a82c5a9e427395d5a3508a17dfe52b39a6cdb760eadd93629b61caa4f` |

## 8. Sequência após aprovação e reversão
Sequência: (1) reconferir hashes e conferência prévia 5/5; (2) aplicar a migration 0107 e a conferência posterior 6/6; (3) implantar `asaas-webhook` com a recuperação desligada; (4) aplicar as telas, validar e publicar; (5) conferir preservação dos dados e travas.
Reversão, na ordem inversa: (1) retirar as telas (rotas, itens de menu, arquivos novos) e publicar; (2) restaurar `asaas-webhook` da versão implantada em 28/12/2026; (3) executar `...-0107-rollback.sql`. A 0107 não grava nada: a reversão não altera dados.

## 9. Pontos para decisão
- Loja sem autorização e com histórico: entregue como **somente consulta**. Permitir abrir e compartilhar o boleto em aberto exigiria alterar `get_my_asaas_order_charge` (0106).
- Habilitar a alteração da autorização de emissão por loja na tela do Master: aguarda autorização própria.
- Ativar a recuperação programada e definir a frequência: aguarda autorização própria (pré-requisito da liberação definitiva).

## 10. Não verificado
- Telas com sessão real de lojista ou de Master (os testes usam dados locais fictícios).
- Qualquer operação real no Asaas.

## 11. Como repetir os testes
`python3 scripts/test-asaas-receivables-0107-db.py` · `bash scripts/test-asaas-recovery-job.sh` · `bash scripts/test-asaas-receivables-ui.sh`


## 12. Implantação — 28/12/2026

Aprovação expressa do usuário sobre o commit `40ed0225`, os 28 arquivos da seção 7 e a migration 0107 (`dec00cc3…7cab7`); modalidade somente consulta confirmada para loja sem autorização e com histórico.

| Etapa | Resultado |
|---|---|
| Hashes dos 28 arquivos reconferidos antes de qualquer alteração | idênticos à seção 7 |
| Conferência prévia no banco real | **5/5** |
| Migration 0107 pelo mecanismo oficial (`drizzle/migrations/0107_asaas_phases_7_9_10_receivables_master_read_only.sql`) | aplicada; arquivo byte a byte igual ao aprovado |
| Conferência posterior no banco real | **6/6** |
| Função `asaas-webhook` | implantada com os três arquivos aprovados; recuperação programada desligada |
| Telas (12 arquivos novos ou substituídos e os três arquivos compartilhados do `shared-files.patch`) | aplicadas, idênticas às aprovadas; verificação de tipos sem erros; regras das telas aprovadas |
| Publicação | feita (commit `de1d6abd`); shopdrive.com.br serve a versão com Contas a Receber e Asaas BaaS |

Travas na implantação: emissão `false`, cancelamento `false`, estorno `false`, alteração da autorização de emissão por loja `false`, recuperação programada `false`, liberação pelo Master `true`. Nenhuma loja autorizada a emitir; nenhuma subconta fora do Sandbox; nenhum agendamento criado (8 agendamentos existentes, idênticos antes e depois).

Verificações sem efeito: chamada à função com o cabeçalho da recuperação programada é recusada (503, `scheduled_recovery_not_enabled`); chamada sem credencial é recusada (401); as duas telas novas, sem sessão, levam à entrada do lojista e do Master.

Preservação (quantidade e resumo do conteúdo, antes da migration e depois da publicação): cobrança (1), notificações financeiras (2), operações (0), subconta (1), autorizações por loja (2), associação de pagador (1), pedidos (236) e agendamentos (8) — idênticos. A 0107 criou apenas funções; gateways existentes e configurações de pagamento não foram tocados.

Não verificado: telas com sessão real de lojista ou de Master; qualquer operação real no Asaas.

Pendências: abrir/compartilhar boleto por loja sem autorização (não solicitado; exigiria alterar a 0106); alteração da autorização de emissão por loja; ativação da recuperação programada; cancelamento e estorno pelo lojista; Fase 8 — todas aguardam autorização própria.
