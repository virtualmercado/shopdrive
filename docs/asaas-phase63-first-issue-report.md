# Asaas BaaS — Fase 6.3 — Execução da primeira emissão (Sandbox)

Data: 18/12/2026, 03:28–03:31 UTC (18/12/2026, 00:28–00:31 em Brasília). Operador: Master `contato@virtualmercado.com.br` (`e599e99d-9156-4b8e-a5af-00b19ceec4c1`), sessão iniciada às 03:27:09 UTC.

## Resultado

A emissão **não foi concluída**. O único POST autorizado foi enviado ao Asaas, mas a cobrança ficou em estado inconclusivo (`unknown`, `RESULT_UNKNOWN`) e não foi vinculada. Nenhum segundo POST foi feito. As notificações financeiras do Asaas estão sendo recusadas com 401.

## Sequência executada

| Etapa | Hora UTC | Ação | Resultado |
|---|---|---|---|
| E4 | 03:28:54 | `prepare_order`, R$ 10,00 | pedido sintético `799da4c6-3bb3-4190-a0d2-d2850476d4ad`, associação ao pagador criada |
| E4 | 03:28:59 | `reserve`, vencimento 23/12/2026 | cobrança `a598ee35-8502-4e5c-bbf8-3de97cc09072`, `reserved`, BOLETO, referência `sd_charge_a598ee35-…9072` |
| E5 | 03:29:12 | `authorize` (sessão Master) | autorização `d6702acf-1ebd-434f-8098-f87957bb905a`, validade até 03:37:30 |
| E6 | 03:29:18–20 | `create`, uma vez | consulta prévia (GET) aceita, autorização consumida às 03:29:19, **1 POST /payments**, resposta 409 `reconciliation_required` |
| E8 | 03:29:39 | `reconcile`, uma vez (somente GET) | 409 `reconciliation_required`; a cobrança permaneceu `unknown` |
| — | 03:31 | trava de emissão fechada e função reimplantada | `status` responde 403 `ASAAS_PHASE_63_NOT_AUTHORIZED` |

Chamadas ao Asaas feitas por esta execução: 2 GET `/payments?externalReference=…` e 1 POST `/payments`. Nenhuma outra.

## Estado final (leitura)

- Cobranças: 1 (`unknown`, `creating`, `RESULT_UNKNOWN`, sem identificador do provedor, sem links, sem linha digitável, sem código de barras). Valor 10,00, vencimento 23/12/2026.
- Envios iniciados na loja: 1 (limite de 1 atingido).
- Autorizações de emissão: 1, consumida; 0 disponíveis.
- Associações pedido–pagador: 1. Pedidos na loja de homologação: 1, `pending/pending`, sem cliente e sem meio de pagamento.
- Eventos financeiros armazenados: 0. Eventos cadastrais: 4. Agendamentos: 0.

## Impedimentos encontrados

1. **Resposta do Asaas não aceita pela validação estrita.** O POST e a consulta posterior responderam, mas a evidência foi classificada como incompleta nas duas vezes (`RESULT_UNKNOWN`, não `NO_MATCH`): existe um registro com a referência no Asaas, porém em formato que a função não reconheceu como pagamento completo ou lista completa. O campo divergente não é conhecido, porque a função não registra respostas do provedor. Era a limitação "formatos reais não observados" de `docs/asaas-phase63.md`.
2. **Webhook financeiro recusa as notificações reais (401).** Em `asaas-webhook/financialWiring.ts`, `findAccountByTokenHash` e `officialGet` comparam o identificador interno da linha da subconta (`b373aa89-169b-4f9e-b181-94eab9491afe`) com `FINANCIAL_HOMOLOGATION_ACCOUNT`, que contém o identificador do provedor (`111ce0e7-8dd0-4348-97bd-4b25add64fb0`). A comparação nunca é verdadeira. Três entregas foram recusadas (03:29:25, 03:29:57, 03:30:59) e o Asaas continua tentando. Os testes sintéticos anteriores esperavam 401 por token inválido e não exercitaram este caminho com o token real.
3. **Risco em andamento:** recusas repetidas podem levar o Asaas a pausar a fila do Webhook, que também entrega os eventos cadastrais. O estado da fila não foi consultado (exigiria as leituras da inspeção, não autorizadas agora).

## Trava de emissão

`CHARGE_EXTERNAL_EXECUTION_ENABLED = false` em `supabase/functions/asaas-manage-charge/operations.ts` (SHA-256 `ef76afd1c72ec3ea9b461e5886bf6d4e51a0ea8076688c3e3762b8b4c4d773f4`); somente `asaas-manage-charge` reimplantada (pacote `f23ede59…60c1`). Com a trava fechada a função também não reconcilia: concluir o vínculo exigirá reabri-la.

## Preservado

Master autorizado inalterado; nenhuma migration; nenhum pagamento; frontend não publicado; `CUSTOMER_EXTERNAL_EXECUTION_ENABLED = false`; Webhook com 30 eventos não alterado; `asaas-webhook` e demais funções não reimplantadas; arquivos de proposta em `docs/` intactos; Fase 6.4 não iniciada.

## Decisões pendentes

1. Corrigir a comparação de identificador em `financialWiring.ts` e reimplantar `asaas-webhook`, ou remover temporariamente os 14 eventos financeiros (`update_webhook_events`/`disable_financial`) para cessar as recusas.
2. Autorizar uma leitura de diagnóstico da cobrança no Asaas (GET pela referência) para identificar o campo divergente, corrigir a validação e reconciliar por GET. Nunca um novo POST.
