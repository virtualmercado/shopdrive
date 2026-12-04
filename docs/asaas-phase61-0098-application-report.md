# ShopDrive + Asaas — Aplicação controlada da migration 0098

**Data:** 04/12/2026. Última conferência persistida: 21:15:31 UTC.

## Resultado

Migration aplicada com sucesso pelo mecanismo oficial da Lovable Cloud, em uma única chamada, exclusivamente com o SQL aprovado. A ferramenta informou aplicação no banco do projeto e regeneração dos tipos, sem necessidade de chamada adicional para tipos.

- Fonte preservada: `docs/asaas-phase61-migration-0098.sql`.
- Registro: `drizzle/migrations/0098_asaas_phase61_charge_reservation.sql`.
- SHA-256 de ambos: `7cf46d4f60c5daf4e5ddd4c547b43198297eb4b01643d5b0b675c2860d0fdf6f`.
- Comparação `cmp`: identidade byte a byte, inclusive comentários, espaços e quebra de linha final.
- Nenhum SQL revisado ou hash substituto foi produzido.

## Conferências autorizadas

| Etapa | Resultado |
|---|---|
| Conferência prévia, P01–P09, somente leitura | 9/9 verdadeiras |
| Cobranças antes do envio | 0 |
| Pedidos nos 30 minutos anteriores à conferência | 0 |
| Outras sessões cliente ativas na conferência | 0 |
| Rotinas do aplicativo que citam `store_charges` | Nenhuma em telas ou funções de servidor; apenas referências nos tipos gerados |
| Controle C2 Parte 1, 01–14, somente leitura | 14/14 verdadeiras |
| Complemento externo, 15–20, somente leitura | 6/6 verdadeiras |
| Funções da Fase 6.1 persistidas | 7 |
| Colunas novas de `store_charges` persistidas | 9 |
| Tipos | Regenerados automaticamente pelo mecanismo |
| Build automático | `build OK`, 04/12/2026 21:11:19 UTC |

As consultas confirmaram dono único, segurança das funções, conferência de executor no início das RPCs, RLS sem políticas, oito gatilhos de proteção habilitados e guardas em primeiro. Confirmaram também os atributos, vínculos e privilégios previstos dos papéis internos e a matriz de acesso das tabelas e funções.

Os privilégios formais padrão dos papéis internos foram preservados; as guardas A/B constituem os controles compensatórios aprovados. As conferências provam estrutura, não substituem validação comportamental no banco real.

## Contagens persistidas após aplicação

- Subcontas: **1**.
- Pagadores: **1**.
- Cobranças: **0**.
- Associações pedido–pagador: **0**.
- Eventos cadastrais: **4**.
- Flags visuais habilitadas: **2**.
- Autorizações disponíveis de criação de subconta: **0**.
- Autorizações disponíveis de envio de pagador: **0**.
- Trava existente `CUSTOMER_EXTERNAL_EXECUTION_ENABLED`: **false**, sem alteração.

## Limites preservados

Não houve chamada à API Asaas, criação de registro operacional, execução das RPCs da fase para testar comportamento, Parte 2 do C2, novos testes, auditoria estrutural adicional, alteração de permissões administrativas fora do SQL aprovado, publicação ou início da Fase 6.2.

O build foi o automático da plataforma; não foi executado outro build manual. Nenhum checkout, pedido, estoque, credencial ou função das fases anteriores foi alterado por esta tarefa.

## Reversão e pendências

Nenhuma reversão foi executada ou nova migration de reversão foi gerada. Em caso de impedimento posterior, manter execução externa bloqueada, preservar histórico/evidência e submeter uma correção específica à aprovação; não restaurar estruturas financeiras mais fracas.

A Parte 2 do C2 continua dependendo de autorização específica. Antes de qualquer emissão efetiva permanecem obrigatórias a validação do segundo papel interno, do Controle B e do caminho real `authenticator` + `service_role`, a reconferência de segurança e a revisão separada dos privilégios das funções Asaas anteriores. Na Fase 6.3, revalidar pagamentos presenciais/externos e conflitos entre meios imediatamente antes da emissão, inclusive dinheiro e cartão de débito.

**A permissão “Execute backward incompatible database migrations” pode retornar para “Never allow” agora:** a aplicação e as conferências autorizadas foram concluídas; nenhuma outra migration está prevista nesta autorização.