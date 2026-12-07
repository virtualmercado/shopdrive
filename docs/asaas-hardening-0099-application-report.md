# ShopDrive + Asaas — Aplicação controlada da migration 0099

## Resultado
Migration aplicada com sucesso pelo mecanismo oficial da Lovable Cloud, em uma única chamada (transação única), exclusivamente com o SQL aprovado. Registrada como `drizzle/migrations/0099_asaas_hardening_phases1_52.sql` (entrada 99 do histórico).

## Antes da aplicação
- SHA-256 de `docs/asaas-hardening-0099-migration.sql`: `4d090c9174943393dc8acc6324a592b0ae2e2c26b579ee301b815fafa4edb106` (75.829 bytes, 1.176 linhas).
- Conferência prévia somente leitura (`docs/asaas-hardening-0099-pre-conference.sql`): 12/12 verdadeiras.
- Histórico consistente, 99 entradas aplicadas (0000–0098); 0099 disponível.

## Depois da aplicação (somente leitura)
- SQL registrado: mesmo SHA-256 e `cmp` idêntico byte a byte ao arquivo aprovado.
- Conferência posterior (`docs/asaas-hardening-0099-post-conference.sql`): 14/14 verdadeiras — 3 funções novas, 15 funções protegidas (corpo anterior + única linha da assertiva), 11 funções não tocadas, 22 gatilhos nas seis tabelas (18 novos + 4 anteriores), matriz de privilégios e RLS.
- Estruturas da 0098: funções com corpo inalterado (Q09) e verificação 5.4 da própria migration aprovada na transação.

## Contagens persistidas
| Item | Valor |
|---|---|
| Subconta Sandbox ativa | 1 |
| Pagador Sandbox vinculado | 1 |
| Cobranças | 0 |
| Associações pedido–pagador | 0 |
| Eventos cadastrais | 4 (último em 2026-11-27 21:25:30 UTC; nenhum novo) |
| Autorizações operacionais disponíveis | 0 |
| Flags visuais | 2 |
| `CUSTOMER_EXTERNAL_EXECUTION_ENABLED` | false (sem alteração no código) |

## Tipos e build
Tipos regenerados automaticamente pelo mecanismo (apenas as 2 funções de assertiva novas). Build: OK.

## Pendências mantidas
- Homologação comportamental no banco real (recusas e fluxos legítimos) não executada: comprovada apenas na réplica local.
- Correspondência entre as Edge Functions implantadas e o repositório não comprovada.
- Risco residual: leitura das seis tabelas por papéis da infraestrutura; privilégios formais de INSERT dos papéis internos contidos pelos Controles A e B.
- Sem reversão automática após o commit; qualquer reversão exige autorização expressa (`docs/asaas-hardening-0099-pre-state.sql`).

## Não realizado
Nenhuma chamada à API Asaas, nenhum registro operacional, nenhuma outra migration, nenhuma publicação de frontend ou Edge Functions, Fase 6.2 não iniciada.
