# Asaas BaaS — Fase 6.3 — Migration 0102 (proposta) — Formato do identificador de pagamento

Data: 18/12/2026. Situação: **preparada, não aplicada**. Nenhuma função implantada, nenhuma chamada ao Asaas, nenhuma escrita no banco real.

## Correção

Regra `^pay_[A-Za-z0-9]{6,64}$` → `^pay_[A-Za-z0-9_]{6,64}$`. Mesmo prefixo, mesmos limites (6 a 64 após o prefixo), sensível a maiúsculas e minúsculas, somente letras, dígitos e sublinhado. O identificador é tratado como valor opaco; nenhum segmento é lido.

| Camada | Objeto | Origem |
|---|---|---|
| Restrição | `store_charges_payment_id_format_check` | 0098 |
| Restrição | `asaas_financial_webhook_events_payment_id_check` | 0100 |
| Função | `record_asaas_financial_webhook_event` | 0100 |
| Função | `begin_asaas_charge_reconciliation` | 0100 |
| Função | `apply_asaas_charge_provider_snapshot` | 0100 |
| Função | `complete_asaas_charge_send` | 0101 |
| Código | `asaas-webhook/financialEvents.ts`, `asaas-webhook/financialWiring.ts`, `asaas-manage-charge/charge.ts` | — |

Outras validações do mesmo identificador: nenhuma. Conferido por leitura no banco real (funções, restrições, visões, políticas, índices e gatilhos do esquema `public`) e por busca no código (`supabase/functions` e `src`). O identificador entra em caminhos de URL (`/payments/{id}`), onde o sublinhado é seguro.

## Arquivos e SHA-256

| Arquivo | SHA-256 |
|---|---|
| `docs/asaas-phase63-migration-0102-proposal.sql` (392 linhas, 26.917 bytes) | `5cfedc81bde15f71cd0e2a5bbf2022a25fb3141c1b7b600dbf2b943413e081f0` |
| `docs/asaas-phase63-migration-0102-rollback.sql` | `d63c7621e78f1e80bee36200288aaaf08b27304a1cfebf7b8d940875c240c2a6` |
| `docs/asaas-phase63-0102-pre-conference.sql` (9 linhas) | `4ad2055287981e85bdfe7424a2efb05197b042ef001ec547b2a6aa6c2ad8003d` |
| `docs/asaas-phase63-0102-post-conference.sql` (9 linhas) | `bab57db65fe939f8509fed0266ed80a7be6b3ef4312d52065050dc5b6d22057f` |
| `docs/asaas-phase62-activation-proposal/asaas-webhook/financialEvents.ts` | `12027fea873f013e507f7aac32c200a4ec32601693bcf4fbcfdac2699885a677` |
| `docs/asaas-phase62-activation-proposal/asaas-webhook/financialWiring.ts` | `68ba5f1ded4f8cb09cf6cf7616d766af84543fd35facd6bcd8c77298f479ceac` |
| `docs/asaas-phase63-proposal/asaas-manage-charge/charge.ts` | `eff515b850f85da60986a24603adff46411df88c0bfc0574c67c6d8b15689024` |

Diferenças objetivas: `docs/asaas-phase63-migration-0102-differences.diff` (uma linha por objeto de banco; uma linha de regra e uma de comentário por arquivo de código).

## Como a migration é construída

1. Precondição: as 4 funções com o corpo homologado (md5 lido do banco real), as 2 restrições com a definição homologada, e o padrão presente em exatamente esses 6 objetos. Qualquer diferença recusa tudo.
2. Restrições: `DROP` e `ADD` no mesmo comando, de modo que a tabela nunca fica sem a restrição. O novo padrão contém o anterior, então toda linha existente continua válida.
3. Funções: `CREATE OR REPLACE` com o texto exato das migrations 0100 e 0101 e a única substituição. Dono, privilégios, `SECURITY DEFINER` e `search_path` são preservados; nenhum `GRANT` ou `REVOKE`.
4. Fail closed, na mesma transação: corpo esperado (md5 calculado no banco real para o texto substituído), mesmo dono, privilégios somente do papel de serviço, restrições validadas, padrão anterior ausente.

Nenhuma tabela, coluna, gatilho, política, papel ou linha é criado, alterado ou removido. Nenhum papel administrado pela plataforma é citado.

Reversão (`…-rollback.sql`): nunca automática; restaura as 4 funções e as 2 restrições. É recusada se alguma linha já guardar um identificador que só o novo formato aceita.

## Testes direcionados

- Banco descartável local (PostgreSQL 17, réplica com 0092–0101): `scripts/test-asaas-payment-id-0102-db.py` — **46/46** (`docs/asaas-phase63-0102-db-test-output.txt`).
  - A: o incidente real reproduzido antes da 0102 (pagamento coerente recusado; notificação recusada).
  - B: texto da proposta, 5 variantes recusadas com reversão total, aplicação, segunda aplicação recusada, reversão e reaplicação; todos os demais objetos e todas as linhas idênticos byte a byte.
  - C: formatos anterior e novo aceitos, limites 6 e 64 aceitos, 13 identificadores inválidos recusados nas 2 restrições e nas 4 funções.
  - D: a cobrança inconclusiva é vinculada com a mesma evidência antes recusada, sem nova cobrança, pedido ou autorização; linha digitável e código de barras gravados; repetição idempotente; mesmo pagamento nunca vinculado a outra cobrança.
  - E: notificações e reconciliação oficial com o novo formato; formato anterior continua funcionando; duplicidade, conflito de identidade, revisão vencida, isolamento por loja e privilégios preservados.
  - F: um evento armazenado sem pagamento permanece como está; nada é inventado.
  - G: reversão recusada depois de um identificador novo gravado; pedidos intactos.
- Código (cópia temporária, sem rede): `scripts/test-asaas-financial-activation.sh` 94/94 (6 novos) e `scripts/test-asaas-charge-issue.sh` 41/41 (3 novos).
- Conferência prévia no banco real, somente leitura: **9/9**.

## Estado real observado (leitura)

- Às 03:49:37 UTC chegou a primeira entrega autêntica após a correção do Webhook: autenticada, conta correta, resposta 200. A correção do Webhook está confirmada.
- Esse evento (`PAYMENT_CREATED`, criado às 03:29:22 UTC) foi armazenado **sem o pagamento**, retido com `INCOMPLETE_PAYLOAD`, exatamente como previsto para a regra anterior. Ele não altera a cobrança.
- Cobrança `a598ee35-…9072`: inalterada desde 03:29:39 UTC (`unknown`, `RESULT_UNKNOWN`).

### Eventos retidos pela validação anterior

O conteúdo original do pagamento não foi guardado nesse evento, e a migration não o reconstrói: nenhum dado é fabricado. O evento permanece como evidência de recebimento. A situação da cobrança é recuperada pela evidência oficial: a leitura por referência vincula a cobrança (`PENDING`), que é tudo o que um `PAYMENT_CREATED` informaria. Eventos futuros chegam completos depois da implantação do código. Um evento recusado antes de ser armazenado é reentregue pelo Asaas com o conteúdo original (teste E01).

## Sequência após a aprovação do SHA-256

Ordem escolhida para que nenhum evento seja recusado no meio: o banco passa a aceitar o novo formato antes de o código enviá-lo.

1. Conferência prévia no banco real (`…-0102-pre-conference.sql`): 9/9. Reconfirmar o SHA-256 da proposta.
2. Aplicar a migration 0102 pelo mecanismo oficial, em transação única, byte a byte.
3. Conferência posterior (`…-0102-post-conference.sql`): 9/9.
4. Implantar `asaas-webhook` com `financialEvents.ts` e `financialWiring.ts` preparados. Verificações sintéticas: GET 405, token inválido 401.
5. Implantar `asaas-manage-charge` com `charge.ts` preparado, `CHARGE_EXTERNAL_EXECUTION_ENABLED = false` e a janela de reconciliação reaberta somente para `a598ee35-…9072` (Master controlado, somente GET, também no transporte).
6. Com a sessão do Master `contato@virtualmercado.com.br`: `status`, depois **uma** chamada `reconcile` (GET por referência, vínculo, GET da linha digitável, recuperação de eventos pendentes).
7. Conferir: uma única cobrança para a referência, identificador Asaas, vínculo local, links, linha digitável, código de barras; eventos financeiros recebidos e processados.
8. Fechar a janela (`CHARGE_RECONCILIATION_ONLY = null`), reimplantar `asaas-manage-charge`, confirmar 403. Relatório final.

Em nenhuma etapa há POST de cobrança, pagamento, cancelamento ou exclusão do boleto. Emissão permanece bloqueada. Frontend não publicado. Fase 6.4 não iniciada.

## Limitações

- O formato novo foi observado em uma única resposta real. A regra aprovada admite sublinhado em qualquer posição após o prefixo; outros caracteres continuam recusados.
- Os testes de banco rodam em réplica local; as linhas das conferências que nomeiam dados reais só valem no banco real.
- O changelog do Asaas citado na autorização não foi lido por mim nesta execução.
