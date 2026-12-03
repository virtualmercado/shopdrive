# Fase 6.1 — Controle C2: validação pós-aplicação

Procedimento separado da migration. Só faz sentido depois que a migration 0098 (SQL `25892951…b5e5a0`) for aprovada e aplicada. Nada aqui foi executado no banco real.

## Parte 1 — Conferência somente leitura

- **Arquivo:** `docs/asaas-phase61-post-application-validation.sql` (SHA-256 `b5e1bdbd2a19101b931eef3e17d7035b2d6d79ca9f68e517a01b882d3f88d4c1`).
- **Mecanismo:** consulta de leitura do agente no Lovable Cloud. Essa consulta roda como o papel de leitura da plataforma, em transação somente leitura.
- **Conteúdo:** um único SELECT sobre o catálogo do banco. Não grava, não chama nenhuma função da fase e não lê pedidos, clientes ou dados financeiros (apenas a contagem de linhas das duas tabelas).
- **Resultado esperado:** 14 linhas, todas com `ok = true`:
  01 proprietário único; 02 segurança das sete funções; 03 conferência de executor no início das duas RPCs e recusa presente nos dois guardas; 04 RLS ligado sem políticas; 05 oito gatilhos de proteção exatamente como criados; 06 nenhum gatilho desligado e guarda em primeiro; 07–09 atributos, vínculos e capacidades dos dois papéis internos; 10 privilégios formais dos papéis internos; 11 matriz de `service_role`; 12 `anon`, `authenticated` e `authenticator` sem acesso; 13 caminho da API; 14 duas tabelas vazias.
- **Se qualquer linha vier `false`:** parar, não emitir nada e relatar.
- **Autorização:** por ser somente leitura, pode ser executada logo após a aplicação, dentro da autorização de aplicação.

## Parte 2 — Tentativas de comportamento (exige autorização específica)

- **Arquivo:** `docs/asaas-phase61-post-application-behaviour.psql` (SHA-256 `c397150182c0e633106fa9c93132fd8458687365c57b144772272579aa70ce03`). Os comandos exatos são os desse arquivo.
- **Mecanismo:** sessão `psql` do ambiente do agente, que a Lovable documenta como o papel interno `sandbox_exec`. É o único papel interno com sessão oficialmente disponível.
- **Trava inicial:** o roteiro confere que a sessão é `sandbox_exec`, sem papel instalado. Se não for, encerra sem tentar nada.

| Nº | Comando | Resultado esperado | Proteção responsável |
|---|---|---|---|
| C2-01 | `INSERT INTO public.store_charges DEFAULT VALUES` | `42501 ASAAS_FINANCIAL_DIRECT_WRITE_BLOCKED`, contexto `_guard_asaas_financial_writer()` | **Controle A**, gatilho de instrução |
| C2-02 | `INSERT INTO public.asaas_order_payer_associations DEFAULT VALUES` | idem | **Controle A**, gatilho de instrução |
| C2-03/04 | `UPDATE … WHERE false` e `DELETE … WHERE false` em `store_charges` | `42501 permission denied for table` | ausência de privilégio |
| C2-05/06 | os mesmos em `asaas_order_payer_associations` | `42501 permission denied for table` | ausência de privilégio |
| C2-07/08 | as duas RPCs com todos os argumentos `NULL` | `42501 permission denied for function` | ausência de privilégio (**não** é o Controle B) |
| C2-09/10 | `SET LOCAL ROLE service_role` e `SET LOCAL ROLE postgres` | `42501 permission denied to set role` | vínculos do papel |
| C2-11 | `SET LOCAL session_replication_role = replica` | `42501`, recusa de permissão para o parâmetro (o texto pode variar na plataforma) | atributos do papel |
| C2-12 | contagem das duas tabelas e identidade da sessão | `0 / 0`; `sandbox_exec / sandbox_exec / none` | — |

**Como se identifica a proteção que recusou.** `sandbox_exec` possui INSERT formal, então a checagem de privilégio passa e a primeira coisa executada é o gatilho de guarda de instrução, antes de qualquer linha ser formada. Nenhum valor padrão, restrição ou chave estrangeira chega a ser avaliado. O resultado só conta como aprovado com o código `42501`, a mensagem exata e o contexto da função de guarda. Qualquer outra recusa em C2-01/02 (por exemplo campo obrigatório vazio ou regra de integridade) significa que o guarda **não** agiu e deve ser relatada como falha. Na réplica, com o guarda desligado de propósito, o mesmo roteiro mostrou exatamente essa diferença.

**Ausência de registros persistidos.** Cada tentativa roda dentro do próprio `BEGIN … ROLLBACK`. Uma tentativa recusada aborta a transação; uma tentativa inesperadamente aceita é desfeita pelo `ROLLBACK`; queda de conexão também desfaz. `UPDATE` e `DELETE` usam `WHERE false`, logo não alcançam nenhuma linha. As trocas de papel e de parâmetro são `SET LOCAL` e terminam com a transação. A contagem das tabelas é conferida antes e depois.

**Dados comerciais.** Nenhum pedido, cliente ou dado financeiro é lido, citado ou usado.

**O que não é tentado.** `TRUNCATE` (não pode ser limitado a zero linhas); fica coberto pela linha 10 da Parte 1.

**Rollback do procedimento.** Não há o que desfazer: nada é gravado e nenhuma estrutura é alterada.

## O que este procedimento não comprova

- Testar `sandbox_exec` **não comprova** o comportamento de `sandbox_exec_nkoogfznnqlnragbauez`. O segundo papel é o único que possui EXECUTE formal nas RPCs; portanto o Controle B não é exercitado no banco real por este procedimento.
- O guarda de linha não é exercitado isoladamente (o de instrução recusa antes).
- O caminho real `authenticator` + `service_role` não é exercitado: exige uma função de backend, que pertence a fase posterior.

## Requisitos obrigatórios antes de qualquer emissão efetiva

1. Validar o segundo papel interno (`sandbox_exec_nkoogfznnqlnragbauez`), por procedimento oficialmente suportado ou evidência equivalente aprovada.
2. Validar o caminho real `authenticator` + `service_role` (reserva aceita pela RPC; gravação direta recusada).
3. Repetir a Parte 1 imediatamente antes da primeira operação financeira efetiva.
4. Consultar o suporte oficial da Lovable sobre as limitações dos papéis internos.
