# Fase 6.1 — Conferência externa dos papéis internos da plataforma

A migration 0098 (`docs/asaas-phase61-migration-0098.sql`) não cita os papéis internos reservados da Lovable Cloud, porque o mecanismo oficial de migrations não permite. Tudo o que dependia de citá-los foi transferido para as duas conferências abaixo, somente leitura, executadas fora da migration.

**Essas conferências não fazem parte da transação da migration.** Um desvio nesses papéis deixa de recusar a migration e passa a ser detectado imediatamente antes ou imediatamente depois da aplicação.

## Antes da aplicação

- **Arquivo:** `docs/asaas-phase61-pre-migration-conference.sql`.
- **Mecanismo:** consulta de leitura do agente (papel de leitura da plataforma, transação somente leitura).
- **Conteúdo:** um único SELECT sobre o catálogo. Não grava, não chama função da fase, não lê pedidos, clientes ou dados financeiros (apenas a contagem de `store_charges`).
- **Resultado exigido:** 9 linhas, todas `ok = true`.
  P01 atributos dos dois papéis; P02 nenhum vínculo com outro papel; P03 não desligam gatilhos, não são donos do schema nem do banco, não criam objetos em `public`; P04 privilégios atuais em `store_charges` (SELECT e INSERT, nada repassável); P05 privilégios padrão que as novas estruturas receberão (SELECT e INSERT em tabelas, EXECUTE em funções); P06 nenhum outro papel recebe privilégios padrão além do dono, dos três papéis de aplicação que a migration redefine e dos dois papéis internos; P07 nenhum outro papel tem privilégio em `store_charges`; P08 papéis citados pela migration e caminho da API; P09 ponto de partida (tabela vazia, fase inexistente).
- **Se qualquer linha vier `false`:** não aplicar a migration; relatar.

## Texto enviado ao mecanismo de migrations

1. Imediatamente antes: conferir o SHA-256 de `docs/asaas-phase61-migration-0098.sql` contra o hash aprovado e repetir a conferência acima.
2. O mecanismo recebe o SQL como texto, não como arquivo. O hash do texto em trânsito não pode ser calculado antes do envio; o que se confere antes é o arquivo de origem.
3. Imediatamente depois: comparar o arquivo registrado pelo mecanismo (`drizzle/migrations/0098_*.sql`) com o arquivo aprovado, por SHA-256 e por comparação linha a linha, e informar qualquer diferença, inclusive espaços e quebra de linha final.
4. Só afirmar identidade byte a byte se os dois hashes forem iguais. Se diferirem apenas na formatação, dizer exatamente em quê.

## Depois da aplicação

Executar, nesta ordem, pelo mesmo mecanismo somente leitura:

1. `docs/asaas-phase61-post-application-validation.sql` — Parte 1 do Controle C2, inalterada: 14 linhas, todas `true`. As linhas 07 a 10 já cobrem atributos, vínculos, capacidades e privilégios de escrita dos dois papéis internos.
2. `docs/asaas-phase61-post-application-complement.sql` — complemento com o que saiu da migration: 6 linhas, todas `true`.
   15 nenhum outro papel com escrita direta (única exceção, formal: INSERT dos dois papéis internos, recusado pelo Controle A); 16 leitura dos dois papéis internos mantida; 17 matriz exata das concessões diretas nas tabelas; 18 leitura efetiva só por `service_role`, papéis internos e detentores da leitura global; 19 matriz exata das concessões diretas nas funções; 20 EXECUTE efetivo só de `service_role` nas duas RPCs e dos papéis internos (recusado pelo Controle B).

**Se qualquer linha vier `false`:** a infraestrutura permanece operacionalmente bloqueada (0 autorizações, execução externa desligada, nenhuma emissão), o desenvolvimento financeiro para, e o impedimento é apresentado com a estratégia de correção segura antes de qualquer outra ação.

## O que a migration continua recusando sozinha

- UPDATE, DELETE ou TRUNCATE nas duas tabelas por qualquer papel que não seja o dono ou superusuário, sem exceção.
- INSERT por `anon`, `authenticated`, `authenticator` ou `service_role`.
- Qualquer concessão repassável, para PUBLIC, por coluna, ou de tipo diferente de SELECT/INSERT nas tabelas.
- REFERENCES ou TRIGGER por qualquer papel.
- Qualquer acesso de `anon`, `authenticated` ou `authenticator` às tabelas ou às sete funções; `service_role` fora da matriz (SELECT nas tabelas, EXECUTE só nas duas RPCs).
- Toda a estrutura do Controle C1 que não depende dos papéis internos: dono único, segurança das sete funções, RLS sem políticas, oito gatilhos de proteção, guarda em primeiro, caminho da API.

## O que deixou de ser recusado dentro da transação

- INSERT, SELECT ou EXECUTE concedidos a um papel que não seja um dos quatro citados (linhas 15, 17, 18, 19 e 20).
- Perda da leitura pelos papéis internos (linha 16).
- Atributos, vínculos e capacidades dos papéis internos (P01 a P03 antes; linhas 07 a 09 depois).

## Parte 2 do Controle C2

Inalterada (`docs/asaas-phase61-post-application-behaviour.psql`), e continua exigindo autorização específica.
