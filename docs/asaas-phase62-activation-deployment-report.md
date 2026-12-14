# Asaas BaaS — Fase 6.2 — Implantação e ativação financeira Sandbox

Data: 14/12/2026 (UTC). Escopo autorizado: Edge Functions `asaas-webhook` e `asaas-manage-subaccount`, subconta Sandbox da loja ShopDrive — Homologação Asaas (`323c7e89-7d28-492f-b3bc-be9f7f014bf0`).

## 1. Hashes
Reconfirmados antes da implantação, idênticos aos apresentados:
- `asaas-manage-subaccount/webhookEvents.ts` `2d5257f7fd250a523f85952de15126e8cb71b196817460e44549cc5939e6dad2`
- `asaas-manage-subaccount/provisioning.ts` `164abd0df79623af95a4fef523d0eadc4b97ffd338f4a9ceab8b1128a3d0119b`
- `asaas-webhook/financialWiring.ts` `6e17a34eb9099476b4bf903bcfaae5e5c0f1b26b5b5a6df072eee00c7f72754f`
- `asaas-webhook/index.ts` `fc1432e0d3c8a7762127e7d6c9abf0af3a874ac47011d3e9a6d9120d20e5a424` (substituído pelo ajuste de CORS abaixo)

Correção ao relatório anterior: a listagem de `index.ts` exibida naquela mensagem não correspondia ao arquivo (mostrava um tratamento de OPTIONS e dependências que o arquivo não tinha). O hash informado era o do arquivo real. O arquivo `docs/asaas-phase62-activation.md` citado ali não chegou a ser gravado.

## 2. CORS da recuperação manual
- Constatado: o arquivo não respondia a OPTIONS e a lista padrão de cabeçalhos aceitos não inclui `x-asaas-financial-recovery`. Uma chamada feita por navegador seria bloqueada.
- Ajuste, somente em `asaas-webhook/index.ts`: resposta a OPTIONS declarando o cabeçalho. Nenhuma mudança na autenticação Master, no roteamento ou nas dependências cadastrais.
- Novo SHA-256 de `index.ts`: `f63b0c08e8219abdad31d337d54708fd279fa8d6db878111d3ebe330bcd1e49a`.
- Teste novo `financialRecoveryCors_test.ts` (`d0ad851f3076e76017f5c3af5fba070950dcc30c0784b945cd25265a6759e811`): 2/2. Suíte da ativação em cópia isolada: 68/68.

## 3. `asaas-webhook` (implantada primeiro)
- Arquivos copiados byte a byte (`index.ts` f63b0c08…e49a, `financialWiring.ts` 6e17a34e…754f). Pacote enviado: `250047e011d2ab95af8b4eeb8c38dac77a36984c1da59697ff3222ae46fe7056`.
- `FINANCIAL_WEBHOOK_EXECUTION_ENABLED = true` e `FINANCIAL_OFFICIAL_READS_ENABLED = true`, limitados no código à loja e à conta de homologação em Sandbox. `CUSTOMER_EXTERNAL_EXECUTION_ENABLED = false`. Production bloqueado.

| Chamada sintética (sem credencial válida) | Resultado |
|---|---|
| GET | 405 |
| OPTIONS | 200, cabeçalho da recuperação aceito |
| Evento cadastral, token inválido / sem token | 401 / 401 |
| Corpo inválido | 401 |
| `PAYMENT_*`, token inválido / sem token | 401 / 401 (antes 503: processamento disponível) |
| Recuperação sem sessão / sessão forjada | 401 / 401 |

- Recuperação manual, uma única execução com sessão Master: 200, `state recovered`, `stores 1`, `batches 1`, `examined 0`, `finished 0`, `reconciled 0`, `remaining 0`. Contagens iguais antes e depois.

## 4. `asaas-manage-subaccount` (implantada depois)
- Arquivos copiados byte a byte (`provisioning.ts`, `webhookEvents.ts`). Pacote enviado: `e329a78fe265eb05f05528403a341c1dbfde5b94cb49461206fbbf5c161ecdd8`.
- Versão nova confirmada sem chamar o Asaas: sem sessão 401; sem confirmação 400 `processing_confirmation_required`; production 403 `ASAAS_PRODUCTION_BLOCKED`; modo inválido 400.

## 5. Atualização do Webhook (uma única execução)
Ação `update_webhook_events`, `enable_financial`: leitura, um PUT só com `events`, leitura de confirmação. Resposta 200, `state updated`.

Configuração observada no Asaas pela leitura posterior:
- Identificador `05d63ef9-8285-4761-afbd-6955d19e1661` (o original); um único Webhook para a URL (`matchingCount 1`).
- URL `…/functions/v1/asaas-webhook`.
- 30 eventos: 16 cadastrais + 14 financeiros; nenhum ausente, nenhum inesperado.
- Ativo, envio sequencial, fila não interrompida, API v3, configuração válida.

## 6. Contagens finais (leitura)
1 subconta Sandbox, 1 pagador, 0 cobranças, 0 associações pedido–pagador, 0 eventos financeiros, 4 eventos cadastrais, 0 autorizações disponíveis, 2 flags visuais, 0 agendamentos. Idênticas às iniciais. Registros de execução sem erros além das quatro recusas provocadas.

## 7. Não comprovado
- Preservação do token do Webhook: o Asaas não devolve o token e só o hash é guardado. O PUT não enviou o campo; a prova direta será o próximo evento autêntico aceito.
- Processamento de um evento financeiro ou cadastral autêntico pela versão nova: nenhum chegou nesta etapa.
- Homologações comportamentais das migrations 0098, 0099 e 0100 no banco real: continuam pendentes, não homologadas.

## 8. Não realizado
Nenhuma migration, nenhuma outra função implantada, nenhum agendamento, nenhuma publicação do frontend, nenhuma cobrança ou boleto, nenhuma repetição da atualização, nenhuma reversão, Fase 6.3 não iniciada. Os arquivos de teste da proposta não foram copiados para `supabase/functions/`; `supabase/functions/AGENTS.md` não foi editado.

## 9. Reversão (somente com autorização expressa, nunca automática)
1. `update_webhook_events` com `disable_financial` e conferência dos 16 eventos.
2. Confirmar que não há entregas financeiras pendentes (fila do Asaas e eventos `received`/`error`).
3. Só então restaurar `financialWiring.ts` (`88dce5872e0b9f6558e99af26937f2e4cfcb669df0e3b44c6296175ce6440ca6`) e `index.ts` (`0fe3450846addd8033a108b255bd9e1c261ee00169ac5cb6463bf7a23430989f`) e implantar `asaas-webhook`.
4. `asaas-manage-subaccount`: `provisioning.ts` anterior `ce82ffa70e6ed4193c89e715999b8f7a81da9188d390f8163d4b2f7ce3e5b10f`.
