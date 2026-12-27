# Correção restrita dos indicadores financeiros Master

## 1. Arquivos e funções
- `src/pages/admin/AdminInvoices.tsx`: leitura única centralizada, classificação exibida/filtros, card Pagas no Mês, erros explícitos nos cinco indicadores e na listagem, atualização sem sucesso falso; vencimento mantém o instante timestamptz e o fuso local, agora com horário.
- `admin_list_subscribers`: somente pending/past_due deixam de ser sobrescritos por fatura paga; ambos usam filter_status pending. Os demais estados/derivações, assinatura, permissões, paginação e controles permanecem.
- `admin_get_invoice_indicators`: leitura Master/financeiro autorizada, agregações globais e paginação no servidor, mesma projeção para indicadores e linhas. Cinco consultas silenciosas substituídas por uma leitura atômica: qualquer falha mostra Indisponível, não zero.
- `admin_invoice_indicator_status`: regra pura de apresentação; não cria nem grava um novo status financeiro.
- Tipos regenerados automaticamente: `src/integrations/supabase/types.ts`.

## 2. Migration e rollback
- Aplicada: `drizzle/migrations/0105_master_financial_indicators_read_only.sql`, byte a byte igual a `docs/master-financial-indicators-migration.sql`.
- Reversão preparada, não executada: `docs/master-financial-indicators-rollback.sql`. Restaura a RPC original e retira exclusivamente as duas novas funções; reverter o frontend junto antes de aplicar.

## 3. Classificação final
- Status reais diferentes de pending/overdue são mantidos: paid/cancelled/expired/rejected nunca entram na dívida exigível.
- Pending/overdue exigem vínculo comprovado à assinatura da mesma loja/plano e à última assinatura, estado active/pending/past_due, ausência de gratuidade, valor positivo, identificação da emissão, referência de período compatível com o período vigente e ausência de confirmação paga/aprovada/estornada da mesma cobrança.
- Com essas evidências: vencimento anterior ao instante atual = Atrasada; no prazo = Pendente.
- Sem evidência suficiente ou vencimento ausente = Reconciliação necessária; nenhuma declaração de substituição ou encerramento jurídico é inventada.
- Uma cobrança posterior paga não é usada como prova de substituição. inv_00002, inv_00003 e inv_00024 continuam pending no banco, sem reconciliação ou encerramento.
- Pagas no Mês e seu filtro usam o mesmo período/cálculo mensal preexistente. Busca por nome/email passa a ser aplicada no servidor antes da paginação.

## 4. Contagens antes/depois
| Indicador | Antes | Depois |
|---|---:|---:|
| Faturas reais | 39 | 39 |
| Pagas reais (todos os períodos) | 19 | 19 |
| Pagas no mês | 1 | 1 |
| Pendentes no indicador | 3 | 0 |
| Atrasadas exigíveis | 0 | 0 |
| Reconciliação necessária | não distinguida | 3 |
| Canceladas / expiradas / rejeitadas | 1 / 3 / 13 | 1 / 3 / 13 |
| Assinantes Ativos | 8 | 7 |
| Assinantes Pagamento pendente | 0 | 1 |
| Assinantes Inativos | 185 | 185 |
| Exclusão solicitada | 5 | 5 |
| Total de assinantes | 198 | 198 |
Invictas é a única mudança de grupo; status real past_due preservado, plano pro e tolerância até 28/12 inalterados.

## 5. Testes
- 25/25 SQL direcionados em PostgreSQL descartável: estados, exigibilidade, indicador/filtro/lista, sem dupla contagem, pending/past_due, precedência administrativa, permissões, recusa não Master e rollback.
- Navegador localhost: telas reais em 1280×1800 e 390×844, fixtures de históricos/Invictas, filtros e falha controlada com Indisponível; nenhuma chamada real aos serviços.
- Build automático OK após a alteração e a migration.
- Scripts: `scripts/test-master-financial-indicators.py`, `scripts/test-master-financial-indicators-browser.py`.
- Saídas: `docs/master-financial-indicators-sql-results.txt`, `docs/master-financial-indicators-browser-results.txt`.
- Versão caa1819e publicada e exercitada em https://shopdrive.com.br: telas reais, desktop e celular, com RPCs/auth simulados e todos os serviços reais bloqueados. Não foi utilizada sessão real de Master; resultados reais foram conferidos por leituras das tabelas. Saída em `docs/master-financial-indicators-published-results.txt`.

## 6. Preservação financeira
As 39 faturas, 39 assinaturas e 39 pagamentos mantiveram contagens e hashes MD5 integrais antes/depois:
- Faturas: 506f98960e2ecc7d8ecce61a5f1142ba
- Assinaturas: 24920cf01176e675a1570cba430eb101
- Pagamentos: bf98ef4d270f21848c22c5f2d3484ce7
Nenhuma escrita em registros financeiros reais. Nenhuma mudança de cobrança, tolerância, plano, downgrade/upgrade, confirmação financeira, produto, gateway, webhook, automação, MARCA/multiloja ou Asaas. A sequência Asaas permanece pausada.
