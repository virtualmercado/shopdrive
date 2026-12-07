# Asaas — Migration 0099 (hardening das Fases 1 a 5.2), versão refinada

**Estado: proposta. Nada foi aplicado.** Banco real apenas lido (catálogo e contagens). Nenhuma chamada ao Asaas, nenhuma publicação, nenhum registro operacional, nenhuma migration anterior alterada, Fase 6.2 não iniciada.

| Arquivo | SHA-256 |
|---|---|
| `docs/asaas-hardening-0099-migration.sql` (SQL integral refinado, 1.176 linhas) | `4d090c9174943393dc8acc6324a592b0ae2e2c26b579ee301b815fafa4edb106` |
| `docs/asaas-hardening-0099-proposal-v1.sql` (versão anterior, inalterada) | `a48f70273694fdfb8feabfca8ee2bf13e298880193e285e3491dd624f4ce87f2` |
| `docs/asaas-hardening-0099-pre-conference.sql` (conferência externa anterior) | `bd616f19587ed1b2d745cdf418dd86a474c167742e31f29d49728910fdb994f5` |
| `docs/asaas-hardening-0099-post-conference.sql` (conferência externa posterior) | `25c0bf75df6c7c3cd7bac71f332c9b34c9fdd089ecf14256cf12ca26dce7c4ce` |
| `docs/asaas-hardening-0099-pre-state.sql` (estado anterior exato, referência de reversão) | `e6a06e794df5f7a5d890de6bca180ee29069864a1b94d598a26b4f50974670ed` |
| `scripts/test-asaas-hardening-0099-db.py` (153 verificações, réplica local) | saída em `docs/asaas-hardening-0099-test-output.txt` |

## 1. Preservação das funções existentes

Lido do catálogo real (somente leitura, 07/12/2026): assinatura, nomes e padrões dos parâmetros, retorno, linguagem, volatilidade, SECURITY DEFINER, `search_path`, dono, ACL e corpo das 26 funções Asaas. A réplica local montada com as migrations 0092–0098 do repositório tem as 26 funções **idênticas** às reais (corpo, atributos, dono e ACL).

Divergências encontradas na versão anterior (`a48f7027…`), todas corrigidas:

- `record_asaas_customer_unknown`: a função real tem **6 parâmetros e retorna boolean** (é assim que a Edge Function a chama). A versão anterior criava outra função, com 8 parâmetros e retorno jsonb, e deixava a real sem proteção. Agora a função real é protegida e nenhuma sobrecarga é criada.
- As funções tinham sido reescritas à mão, com mudanças não necessárias (por exemplo `now()` trocado por `clock_timestamp()`, o que altera a conciliação de Webhooks; declarações movidas). Agora cada função é a definição exata do catálogo real.
- A assertiva administrativa repetia a checagem de administrador e trocava a mensagem de recusa (`ASAAS_ADMIN_FORBIDDEN` no lugar de `Acesso negado.`, `forbidden`, `ASAAS_CUSTOMER_FORBIDDEN`). Agora ela confere só a origem; a identidade de administrador continua no corpo de cada RPC, com as mesmas mensagens e códigos.
- `begin_asaas_subaccount_creation(uuid,uuid,text)` (3 parâmetros, linguagem SQL, devolve uma constante) e `get_my_asaas_homologation_ui_access(uuid)` (somente leitura) eram reconstruídas sem necessidade. Agora não são tocadas.

Resultado, provado na réplica (C02–C06) e conferido dentro da própria migration (seção 5.2):

- 15 funções recriadas: 4 administrativas, a trava de escopo `_lock_asaas_customer_scope` e 10 de backend.
- Em cada uma, o corpo é o anterior **mais exatamente uma linha** (a assertiva de executor, primeira instrução), e o único atributo alterado é o `search_path` (`public` → `pg_catalog, public, pg_temp`, o padrão aprovado da 0098; a ordem efetiva de resolução de funções e tipos é a mesma, só as tabelas temporárias deixam de ter precedência).
- Inalterados: oid, assinatura, nomes e padrões dos parâmetros, retorno, linguagem, volatilidade, SECURITY DEFINER, dono e ACL.
- As outras 11 funções Asaas (inclusive as 7 da Fase 6.1) ficam byte a byte como estão.
- A migration recusa a si mesma se qualquer uma das 15 funções não tiver, no momento da aplicação, o corpo revisado (precondição 0.1).

## 2. Controle C1

Mesma estrutura das seções 10, 10b e 11 da 0098, na mesma transação, sem citar papéis da plataforma:

- **Precondição (0):** corpos revisados; nenhum objeto com nome da 0099 existe; proteção da 0098 presente.
- **Privilégios (4):** dono único; privilégios do dono; concessões diretas (nada repassável, nada para PUBLIC, nada por coluna, só SELECT/INSERT); efetivos por qualquer vínculo (ninguém além do dono com UPDATE, DELETE, TRUNCATE, REFERENCES ou TRIGGER; nenhum papel da aplicação com INSERT); leitura exata (`service_role` nas seis; `authenticated` só em `asaas_baas_ui_access`; `anon` e `authenticator` nada); EXECUTE direto e efetivo função a função.
- **Estrutura (5):** contrato e corpo das 15 RPCs; guardas e assertivas SECURITY INVOKER com a recusa presente, incluindo `_block_asaas_financial_truncate`; funções e 8 gatilhos da 0098 como criados; RLS ativo, cinco tabelas sem política e a de visibilidade com exatamente a política administrativa existente; os 18 gatilhos um a um (tabela, função, nível, momento, eventos, ativo, sem condição, sem lista de colunas), os 4 gatilhos anteriores como estavam, nenhum outro gatilho, nenhum desligado, guarda em primeiro; caminhos `authenticator + service_role` e `authenticator + authenticated`.

Os 18 gatilhos: 6 guardas de linha (INSERT/UPDATE/DELETE), 6 guardas de instrução, 6 bloqueios de TRUNCATE. Guardas de instrução: todos os eventos em quatro tabelas; sem UPDATE em `store_asaas_customers` e sem DELETE em `asaas_baas_ui_access`, por causa das ações referenciais (item 3).

Fora da transação (não podem ser escritas numa migration): atributos, vínculos, capacidades e concessões dos papéis internos — conferências externas P01–P12 (antes) e Q01–Q14 (depois).

**Divergência sobre `asaas_baas_ui_access`, resolvida pelo catálogo real:** a afirmação anterior de que a 0094 havia revogado tudo estava errada. Hoje a tabela concede tudo a `anon`, `authenticated` e `service_role` (privilégios padrão do schema) e SELECT + INSERT aos dois papéis internos, como nas outras cinco. Os clientes web só não gravam porque o RLS não tem política de escrita. A 0099 reduz para: `authenticated` e `service_role` só SELECT; `anon` nada. O INSERT formal dos papéis internos permanece (a migration não pode tocá-lo) e é recusado pelo Controle A.

## 3. Retrocompatibilidade

- **Edge Functions implantadas × repositório:** não tenho como ler o código implantado, então a correspondência **não está comprovada**. O que está comprovado: o código do repositório só lê as seis tabelas e só grava por RPC, e os nomes e parâmetros que ele envia coincidem com as assinaturas reais. Implantação segura proposta: como nenhum contrato muda, qualquer versão implantada que use as RPCs atuais continua funcionando; uma versão antiga que gravasse direto falharia fechada, sem dano. Se desejado, autorizar a reimplantação das quatro funções Asaas a partir do repositório imediatamente antes da aplicação.
- **Ações referenciais (catálogo real):** `store_asaas_customers.customer_profile_id` ON DELETE SET NULL; `asaas_baas_ui_access.store_id` ON DELETE CASCADE (via `profiles` ← `auth.users`); todas as demais RESTRICT. A versão anterior **bloquearia a exclusão de conta** de qualquer loja com linha de visibilidade (hoje 2), porque a exclusão é feita pelo serviço de autenticação, que não é origem aceita. Corrigido: a guarda aceita a exclusão em cascata quando a loja já não existe, e nada mais.
- **Caminhos alternativos de escrita:** no catálogo real, as únicas funções que gravam nas seis tabelas são as 14 RPCs conhecidas, todas do mesmo dono, e não há regra de reescrita (P11/Q13).
- **0098:** `reserve_asaas_charge` e `get_asaas_charge_reservation` funcionam sobre a 0099.

## 4. Testes (réplica PostgreSQL local descartável, dados sintéticos)

153 de 153 verificações passaram.

- **A (7):** texto, papéis citados, conferência anterior 12/12.
- **B (40):** 24 desvios do banco e 14 variantes do texto, cada um recusando a migration inteira com o erro esperado e rollback total; estado final idêntico ao inicial.
- **C (9):** aplicação em uma transação pelo dono sem superusuário; preservação das funções; papéis, privilégios padrão e dados inalterados; conferência posterior 14/14.
- **D (36):** fluxos legítimos pelos caminhos reais da API, incluindo os adicionais pedidos: falha de criação de subconta (D12–D14), recuperação de reserva expirada (D26–D29), resultado inconclusivo de envio (D22–D25), reprocessamento de Webhooks pendentes (D06, D09–D11), mensagens de recusa inalteradas (D30–D32), Fase 6.1 (D33–D34).
- **E (6):** SET NULL pela aplicação e por papel de login da plataforma; CASCADE na exclusão de conta; RESTRICT inalterado.
- **F (51):** os 38 cenários direcionados reexecutados (38 recusas, cada uma pela proteção nomeada, nenhuma linha alterada) e 12 complementares.
- **G (5):** reversão de referência restaura exatamente funções, ACLs, gatilhos e políticas, sem perder registros; a migration reaplica sobre dados existentes.

Limite: isto prova comportamento na réplica. No banco real, antes da aplicação, só há a conferência estrutural P01–P12 (executada em 07/12/2026: 12 de 12 verdadeiras).

## 5. Aplicação (somente após aprovação expressa deste SHA-256)

1. Conferir o SHA-256 do arquivo e executar a conferência anterior (12 linhas verdadeiras). Qualquer falsa: não aplicar.
2. Enviar o texto ao mecanismo oficial, sem alteração.
3. Comparar o arquivo registrado com o aprovado (hash e linha a linha) e relatar qualquer diferença.
4. Executar a conferência posterior (14 linhas verdadeiras) e as contagens: 1 subconta, 1 pagador, 1 + 1 autorizações (0 ativas), 4 eventos, 2 linhas de visibilidade, 0 cobranças, 0 associações.
5. Qualquer linha falsa: manter tudo bloqueado, parar e apresentar a correção.

## 6. Rollback

- **Falha durante a aplicação:** automático e total. A migration é uma transação; qualquer erro ou verificação recusada desfaz tudo (provado em 38 recusas).
- **Depois do commit:** nenhuma reversão automática. `docs/asaas-hardening-0099-pre-state.sql` contém as 15 definições exatas do catálogo real, a remoção dos 18 gatilhos e das 3 funções, e a restauração exata das ACLs anteriores (não um `ALL` genérico: `service_role` nas cinco tabelas; `anon`, `authenticated` e `service_role` na de visibilidade; ACLs de função e concessões dos papéis internos nunca são alteradas pela 0099). Não apaga registros, eventos nem histórico.
- Esse arquivo **reintroduz as vulnerabilidades demonstradas**. Só pode ser usado com autorização expressa e específica. A alternativa preferida a qualquer reversão é uma correção para a frente.

## 7. Riscos residuais

- **Leitura pela infraestrutura:** os papéis internos e os detentores da leitura global da plataforma leem as seis tabelas ignorando RLS (inclui documentos de pagadores, chave de API cifrada e hash do token de Webhook). São concessões administradas pela Lovable; a migration não as altera.
- INSERT formal dos papéis internos e EXECUTE formal do papel interno do projeto permanecem; são recusados pelos Controles A e B.
- Dono e superusuário continuam sendo exceção administrativa e podem desligar gatilhos.
- O comportamento dos dois papéis internos e do caminho `authenticator + service_role` no banco real continua sem validação comportamental (pendência já registrada para antes de qualquer emissão).
- Correspondência entre Edge Functions implantadas e repositório não comprovada (item 3).
