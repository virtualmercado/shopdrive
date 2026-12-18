# Asaas BaaS — Fase 6.3 — Correção do Webhook e diagnóstico do primeiro boleto (Sandbox)

Data: 18/12/2026, 03:38–03:46 UTC. Operador: Master `contato@virtualmercado.com.br` (`e599e99d-9156-4b8e-a5af-00b19ceec4c1`).

## Resultado

- **Webhook: corrigido e implantado.** Ainda não confirmado por uma entrega autêntica (nenhuma chegou depois da correção).
- **Fila do Webhook no Asaas: ativa**, não interrompida. Nenhuma reativação foi necessária nem feita.
- **Cobrança: causa identificada, reconciliação NÃO concluída.** A correção exige alterar regras e restrições do banco, o que depende de uma migration — fora do escopo autorizado. Execução interrompida para decisão.
- Acesso temporário de reconciliação encerrado; emissão bloqueada.

## Causa 1 — Webhook financeiro (corrigida)

`asaas-webhook/financialWiring.ts` comparava o identificador da linha local da subconta (`b373aa89-…afe`) com `FINANCIAL_HOMOLOGATION_ACCOUNT`, que é o identificador no Asaas (`111ce0e7-…4fb0`). Agora `findAccountByTokenHash` e `officialGet` comparam `asaas_account_id` com essa constante (identificadores da mesma natureza). Autenticação por token, isolamento por loja/ambiente e o caminho cadastral não mudaram. Os testes anteriores passavam porque a simulação usava a constante como identificador da linha; as simulações foram corrigidas.

- Testes: `financialAccountIdentity_test.ts` (novo, 3/3) e `scripts/test-asaas-financial-activation.sh` (68/68).
- `financialWiring.ts` SHA-256 `71a919b69dfcb98cc35f4eb5f7c1be0bc2a3223459b418fca5bd5bc672435531`; somente `asaas-webhook` reimplantada (pacote `f5edada6…b5d2`).
- Entregas reais recusadas com 401 antes da correção: 03:29:25, 03:29:57, 03:30:59, 03:34:32, 03:39:34.

## Causa 2 — Resposta do Asaas não reconhecida (identificada, não corrigida)

Uma leitura de diagnóstico (1 GET `/payments?externalReference=…`) mostrou **exatamente um pagamento** com a referência, coerente em tudo: mesma referência, mesmo pagador, `BOLETO`, `PENDING`, não excluído, valor 10,00, vencimento 2026-12-23, links em `sandbox.asaas.com`, lista completa (`totalCount` 1, `hasMore` falso, `offset` 0).

O único campo recusado é o **identificador do pagamento**: tem 20 caracteres no formato `pay_<dígito>_<14 letras e dígitos>`, com um sublinhado interno. A regra `^pay_[A-Za-z0-9]{6,64}$` não admite sublinhado.

Essa regra existe em nove lugares:

| Camada | Local |
|---|---|
| Código | `asaas-manage-charge/charge.ts`, `asaas-webhook/financialEvents.ts`, `asaas-webhook/financialWiring.ts` |
| Banco — restrições | `store_charges_payment_id_format_check`, `asaas_financial_webhook_events_payment_id_check` |
| Banco — funções | `complete_asaas_charge_send`, `record_asaas_financial_webhook_event`, `begin_asaas_charge_reconciliation`, `apply_asaas_charge_provider_snapshot` |

Corrigir só o código não resolve: o banco recusaria o vínculo (`RESULT_UNKNOWN`) e a própria gravação do identificador. É necessária uma migration (0102) que troque o padrão nas duas restrições e nas quatro funções.

## Efeito sobre os eventos financeiros enquanto a regra não for ajustada

Com o Webhook corrigido, as próximas entregas `PAYMENT_*` serão autenticadas. Como o identificador do pagamento não é reconhecido, o evento é armazenado **sem o pagamento** e fica retido sem efeito (resposta 200, a fila segue). A informação daquele evento não é aproveitável depois; a situação da cobrança continua recuperável pela leitura oficial. Se o corpo real divergir em outro ponto, a resposta será 400 e contará como falha na fila.

## Acesso temporário de reconciliação

`asaas-manage-charge` recebeu uma janela restrita (somente `status`, `diagnose`, `reconcile`; somente a cobrança `a598ee35-…9072`; somente o Master controlado; somente GET, também no transporte; nenhuma função de criação, reserva, autorização ou envio). Aberta às 03:42, usada para 1 `status` e 1 `diagnose`, e **fechada às 03:45** (`CHARGE_RECONCILIATION_ONLY = null`, pacote `bab11524…64d3`); `reconcile` responde 403 `ASAAS_PHASE_63_NOT_AUTHORIZED`. Testes: `scripts/test-asaas-charge-issue.sh` 38/38 (5 novos).

SHA-256 implantados: `charge.ts` `8aeb5657…2b33`, `operations.ts` `953aad59…3121`, `index.ts` `bb97607b…c595`.

## Chamadas externas desta execução (todas GET, Sandbox)

1. `/payments?externalReference=sd_charge_a598ee35-…9072` (diagnóstico).
2. `/myAccount/documents`, `/myAccount/status`, `/webhooks` (inspeção existente, usada para ler a situação da fila; é o único mecanismo disponível e faz as três leituras).

Nenhum POST, PUT ou DELETE. Webhook `05d63ef9-…1661`: ativo, sequencial, API v3, 30 eventos (16 + 14), não interrompido, configuração válida.

## Contagens finais (leitura)

1 subconta Sandbox, 1 pagador, 1 cobrança (`unknown`, `creating`, `RESULT_UNKNOWN`, sem identificador do provedor), 1 envio iniciado, 1 associação, 1 autorização de emissão (consumida; 0 disponíveis), 0 eventos financeiros, 4 cadastrais, 0 agendamentos, 1 pedido de homologação.

## Preservado

Nenhum POST de cobrança; boleto não pago, cancelado ou excluído; nenhuma migration; gateways, checkout, estoque e lojas comerciais intactos; frontend não publicado; Fase 6.4 não iniciada.

## Decisão pendente

Autorizar a preparação da migration 0102 (padrão do identificador de pagamento nas 2 restrições e 4 funções, sem outra mudança), para aprovação por SHA, junto com o ajuste do mesmo padrão nos três arquivos de código; depois reabrir a janela de reconciliação, vincular por GET, ler linha digitável e código de barras e fechar.
