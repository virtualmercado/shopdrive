# Roadmap — Custom Domains V2: provisionamento automático Cloudflare + ingress multi-hostname

## Asaas Fases 7, 9 e 10 — Contas a Receber, WhatsApp e Asaas BaaS no Master — 2026-12-28

- [x] Proposta consolidada concluída (migration 0107 somente leitura, reversão, conferências, recuperação programada desligada, telas); testes: banco 28/28, regras 50/50, navegador 28/28, recuperação 6/6 + 31/31, conferência prévia real 5/5. Relatório e hashes: `docs/asaas-phases-7-9-10.md`.
- [x] Aprovada e implantada em 28/12/2026: migration 0107 (conferências 5/5 e 6/6), `asaas-webhook` com a recuperação desligada, telas e publicação (commit `de1d6abd`).
- [x] Loja sem autorização e com histórico: somente consulta, confirmado pelo usuário em 28/12/2026.
- [ ] Ativar a recuperação programada e liberar a alteração da autorização de emissão por loja — aguardando autorização própria.
- [ ] Fase 8 — não iniciada; aguardando autorização.

## Asaas Fase 6.4.4 — Cancelamentos, estornos e liberação de reservas — 2026-12-28

- [x] Proposta preparada (migration 0106, reversão, conferências, função de cobranças, bloco Boleto Asaas); testes: banco 60/60, função 18/18 + 46/46 + 32/32, tela 6/6, navegador 14/14, conferência prévia real 9/9. Relatório: `docs/asaas-phase644.md`.
- [x] Aprovada e implantada em 28/12/2026: migration 0106 (conferências 9/9 e 12/12), `asaas-webhook` e `asaas-manage-charge`, tela e publicação. Cancelamento, estorno e emissão desligados; liberação pelo Master ligada.
- [x] Tela de liberação administrativa do Master — entregue com as Fases 7, 9 e 10 (Asaas BaaS no Master).
- [ ] Habilitar cancelamento e estorno pelo lojista — aguardando autorização própria do usuário.
- [ ] Confirmar em Sandbox o comportamento do estorno de boleto negado — depende de autorização para chamadas ao Asaas.

## Checkpoint 01 — Publicação e manutenção — 2026-12-01

- [x] Versão candidata `23d8d8af` publicada em shopdrive.com.br em 01/12/2026 01:54 UTC (única diferença: `previewAuthStorage.ts`); sem alteração de código, banco, migrations, permissões, credenciais ou flags; zero chamadas Asaas.
- [x] Pós-publicação: site e www disponíveis, sessão/recarregamento/saída, painel, lojas públicas, 2 flags visuais Asaas, gate `false`, 0 autorizações disponíveis e Production recusado (403) confirmados. Login com senha real não executado (sem credenciais em testes).
- [ ] Manutenção (não bloqueante): `scripts/test-marca-secondary-billing.py` falha por motivos do próprio teste (endereço interno de carregamento e fatura fictícia com vencimento fixo em 20/10/2026, hoje fora da tolerância) — aguardando autorização.
- [ ] Manutenção (não bloqueante): arquivos de navegador em `e2e/` são coletados pelo executor de testes unitários e aparecem como 4 "arquivos com falha" sem nenhum teste falhar — aguardando autorização.
- [ ] Manutenção (não bloqueante): painel Master de domínios próprios ainda sem "Reprocessar SSL" e sem redirecionamento 301 (pedidos em janeiro) — aguardando decisão do usuário.
- [x] Hotfix 01/12 (prévia): tela branca com armazenamento bloqueado/cheio corrigida via `src/lib/safeStorage.ts` (memória só durante a visita) no aviso de cookies, no cabeçalho da loja e no carrinho; pré-visualização de modelos já estava protegida. 5 cenários de armazenamento × 9 rotas sem erro fatal; 767 testes e build OK; zero chamadas Asaas, zero gravações.
- [x] Pendências do hotfix (01/12, prévia): item removido não volta ao carrinho com armazenamento cheio (cópia antiga apagada; o que a página gravou/removeu por último prevalece) e o checkout avisa o consumidor quando o navegador não guarda os dados. Limite: com bloqueio total a cópia antiga não pode ser apagada e volta se o bloqueio for retirado e a página recarregada. 771 testes; navegador em 5 cenários, computador e celular.
- [x] Aviso complementado (01/12): carrinho e checkout informam que alterações feitas durante o bloqueio podem não ser preservadas, que itens salvos antes podem reaparecer após liberar o armazenamento e recarregar, e pedem para conferir os itens; oculto com armazenamento normal.
- [ ] Manutenção — limitação residual aceita pelo usuário: com bloqueio total do armazenamento o navegador não permite apagar a cópia antiga do carrinho; itens removidos durante o bloqueio podem voltar após liberar e recarregar. Não criar nova arquitetura de persistência; coberto apenas pelo aviso ao consumidor.
- [x] Hotfix de armazenamento publicado em 01/12/2026 03:09 UTC (versão `b6201046`) e conferido em shopdrive.com.br: 45/45 rotas×cenários, carrinho, checkout e avisos. Hotfix encerrado.
- [ ] Com armazenamento cheio, novo login é recusado com mensagem (sessão não pode ser gravada); depende do arquivo de sessão mantido pela plataforma — aguardando decisão do usuário.
- [x] Fase 6.1 (01/12): proposta revisada de reforço de `store_charges` em `docs/asaas-phase61-charge-reservation-review.sql` (SHA-256 `f64eec07…d5bd6`; substitui `c739b917…`): elegibilidade financeira do pedido, pedido com FOR UPDATE, associação explícita para visitante, uma cobrança por loja/ambiente/pedido, valor/vencimento fixos, TRUNCATE revogado. 231 verificações em PostgreSQL descartável + regressões; NADA aplicado, zero chamadas Asaas.
- [ ] Fase 6.3 (requisito obrigatório): revalidar a situação financeira do pedido antes do POST, incluindo conflitos com outros meios de pagamento.
- [ ] Pré-requisito para liberar a lojistas: identificação fiscal segura de compradores visitantes.
- [ ] Limites provisórios de homologação (mínimo R$ 5,00, vencimento até 60 dias, lease 15 min) dependem de validação oficial antes do primeiro boleto.
- [x] Fase 6.1 (02/12): ajuste final de permissões. `service_role` só lê `store_charges` e `asaas_order_payer_associations`; reserva só pela RPC; migration termina com verificação fail-closed de privilégios; elegibilidade também recusa `payment_method = 'whatsapp'` (32 pedidos reais "a combinar" antigos estavam `pending/pending`). Novo SHA-256 `2542ca29…b8bc6` (substitui `f64eec07…`). 309 verificações em PostgreSQL descartável (231 + 78); NADA aplicado, zero chamadas Asaas.
- [x] Fase 6.1 (02/12): ajuste complementar. Papéis internos de manutenção (`sandbox_exec`, `sandbox_exec_nkoogfznnqlnragbauez`; concessões diretas, sem herança) perdem `INSERT/UPDATE/DELETE/TRUNCATE` só nas duas tabelas, leitura mantida; conferência final recusa qualquer escrita direta efetiva de papel que não seja o proprietário/superusuário. Novo SHA-256 `95714334…5ab16` (substitui `2542ca29…`). 416 verificações (309 + 107) em PostgreSQL descartável; NADA aplicado, zero chamadas Asaas.
- [x] Fase 6.1 (02/12): conferência definitiva de privilégios. `EXECUTE` retirado dos dois papéis internos nas cinco funções da fase e de `service_role` nas três funções de gatilho; RPCs só por `service_role`; conferência 10b recusa qualquer privilégio fora da matriz (direto, herdado, padrão, por coluna). Novo SHA-256 `b28e0102…e449c` (substitui `95714334…`). 761 verificações (416 + 345), regressões Fases 1/3/5.1/5.2, 122 Deno e build aprovados; NADA aplicado, zero chamadas Asaas.
- [x] Fase 6.1 (03/12): viabilidade dos controles compensatórios. Sem mecanismo oficial documentado para restringir os papéis internos; caminhos 1 e 2 recusados pelo usuário. Prova mínima (`docs/asaas-phase61-executor-guard-poc.sql`, `scripts/poc-asaas-phase61-executor-guard.py`): gatilhos de guarda por executor/origem + verificação de origem nas RPCs + conferência por comportamento na mesma transação, sem GRANT/REVOKE/ALTER/DROP nos papéis internos; 56/56 em PostgreSQL descartável. NADA aplicado, zero chamadas Asaas.
- [x] Fase 6.1 (03/12): SQL definitivo com Controles A, B e C em `docs/asaas-phase61-charge-reservation-final.sql` (SHA-256 `7fea80b6…6acc0b`); original `b28e0102…e449c` inalterado. 785 verificações consolidadas, 146 dos controles em réplica fiel (`scripts/test-asaas-charge-guard-db.py`), regressões Fases 1/3/5.1/5.2, 122 Deno e build aprovados; NADA aplicado, zero chamadas Asaas.
- [x] Fase 6.1 — impedimento do Controle C resolvido pelo caminho 2 (03/12): conferência estrutural na mesma transação (C1) no lugar de assumir os papéis internos. Não usar a opção de administração de `postgres` para conceder a si mesmo esse acesso.
- [x] Fase 6.1 (03/12): SQL revisado `docs/asaas-phase61-charge-reservation-c1.sql` (SHA-256 `25892951…b5e5a0`; base `7fea80b6…` e anteriores preservados). Seções 0–10b idênticas (só 2 linhas de comentário). 187 verificações direcionadas (`scripts/test-asaas-charge-c1-db.py`), 146 dos controles e 785 consolidadas repetidas sobre o SQL revisado, tudo em PostgreSQL descartável; NADA aplicado, zero chamadas Asaas.
- [x] Fase 6.1 (03/12): SHA `25892951…b5e5a0` aprovado, mas não aplicado: o mecanismo oficial de migrations não permite citar os papéis internos reservados. Arquivo preservado.
- [x] Fase 6.1 (03/12): adequação `docs/asaas-phase61-migration-0098.sql` sem nenhuma referência nominal aos papéis internos; seções 0–9 idênticas; conferências desses papéis transferidas para fora da transação (`docs/asaas-phase61-platform-roles-conference.md`: antes 9 linhas, depois 14 + 6). 136 verificações direcionadas (`scripts/test-asaas-charge-0098-db.py`); conferência prévia no banco real (somente leitura): 9/9.
- [x] Fase 6.1 (03/12 21:59 UTC): SHA `7cf46d4f…0fdf6f` aprovado; conferência prévia 9/9; envio ao mecanismo oficial RECUSADO antes de executar (nada aplicado, 0097 segue a mais recente): 4 colunas novas obrigatórias sem valor padrão em `store_charges` (linhas 26, 31, 32, 33) são barradas pela permissão "Execute backward incompatible database migrations" = Never allow.
- [x] Fase 6.1 (04/12): migration 0098 aplicada pelo mecanismo oficial após autorização controlada; SQL registrado idêntico byte a byte ao aprovado (SHA `7cf46d4f…0fdf6f`). Conferências somente leitura: prévias 9/9, C2 Parte 1 14/14, complemento 6/6. Tipos regenerados pelo mecanismo; build automático OK em 21:11:19 UTC. Contagens: 1 conta, 1 pagador, 0 cobranças, 0 associações, 4 eventos, 2 flags visuais, 0 autorizações disponíveis. Sem Asaas, publicação ou Fase 6.2. Relatório: `docs/asaas-phase61-0098-application-report.md`.
- [ ] Antes de qualquer emissão efetiva (obrigatório): validação comportamental do segundo papel interno; Controle B no banco real; caminho authenticator + service_role; reconferência estrutural e de segurança; revisão dos privilégios das funções Asaas das fases anteriores; consulta ao suporte oficial da Lovable.
- [x] Controle C2: Parte 1 somente leitura e complemento concluídos após aplicação da 0098 (14 + 6 asserções verdadeiras).
- [ ] Controle C2: Parte 2 (`docs/asaas-phase61-post-application-behaviour.psql`) não executada; depende de autorização específica.
- [ ] Obrigatório antes de qualquer emissão efetiva: validar o segundo papel interno (`sandbox_exec_nkoogfznnqlnragbauez`) e o caminho real `authenticator` + `service_role`, por procedimento oficialmente suportado ou evidência equivalente aprovada. Testar `sandbox_exec` não comprova o segundo papel.
- [ ] Consultar o suporte oficial da Lovable sobre as limitações dos papéis internos de manutenção (ação do usuário).
- [ ] Antes de qualquer operação financeira efetiva: reconferir atributos, vínculos e capacidade de alterar/desligar gatilhos dos papéis internos de manutenção.
- [ ] Segurança (tarefa separada, exige autorização explícita, antes de novas operações financeiras efetivas): revisar os privilégios efetivos de EXECUTE das funções Asaas das fases anteriores, especialmente os concedidos por padrão aos papéis internos de manutenção. Não modificar essas funções nem suas permissões até lá.
- [ ] Fase 6.3 (requisito): antes da emissão, verificar possíveis pagamentos presenciais ou externos, incluindo pedidos em dinheiro e cartão de débito.
- [ ] Antes do primeiro POST de cobrança (Fase 6.3): validar a prevenção de pagamentos concorrentes entre gateways; o bloqueio do pedido só protege a reserva até o commit.
- [ ] Mecanismo administrativo de associação de pagador visitante (Master validado, `authorized_by` autoritativo): não implementado, aguardando fase própria.

## Fase 5.2 — Primeira criação efetiva autorizada — 2026-11-29

- [x] Gate temporário restrito ao Master, identidade sintética única, loja/subconta Sandbox e prazo; 122 testes Deno (39 focados) e 84 verificações SQL/concorrência em PostgreSQL descartável aprovados sem rede externa.
- [x] Estado inicial confirmado; prepare/reserve/authorize pelo serviço existente, grant único de nove minutos e hash server-side dos bytes exatos.
- [x] Preflight completo e exatamente um POST: pagador local dc04f1b8-e19b-4695-95da-5336f4fb8650, externo cus_000010174610, linked; GET confirma correspondência única e notificationDisabled=true; mesma criação reutiliza sem nova autorização/POST.
- [x] Gate false reimplantado e comprovado via 403; nenhum grant não consumido para revogar; estado final 1 conta/1 pagador/0 cobranças/4 eventos/2 flags/0 autorizações disponíveis. Relatório final preparado; Fase 6.1 não iniciada.

## Fase 5.2 — Conclusão técnica autorizada — 2026-11-29

- [x] Conferir SHA-256 autorizado e aplicar exclusivamente o SQL revisado como migration 0097, sem registros operacionais.
- [x] Caminhos operacionais concluídos com hash server-side dos bytes exatos, autorização antes de GET, claim após commit e gate real fechado; função implantada.
- [x] 84 verificações SQL preservadas; 120 Deno, 87 SQL Fase 5.1, Fases 1/3/complementar (48), 12 Vitest e seis grupos integrados em PostgreSQL descartável aprovados; build OK.
- [x] Relatório final, contagens, payload sanitizado e procedimento de uso único preparados; banco real com 1 conta, 0 pagadores, 0 cobranças, 4 eventos, 2 flags e 0 autorizações disponíveis; zero chamadas Asaas.
- [x] Primeira criação efetiva Sandbox autorizada e concluída em 29/11: um pagador linked, um POST, zero cobranças e gate restaurado. Production e Fase 6 permanecem bloqueados.

## Fase 5.2 — Revisão final da autorização de envio de pagador — 2026-11-29

- [x] Proposta complementar corrigida pontualmente: lease/validade após locks, recuperação administrativa pré-envio, reconciliação inconclusiva, identidade na reutilização e integridade do payload.
- [x] 84 verificações aprovadas (47 anteriores + 37 novas), incluindo expiração durante espera real por lock; regressões Fase 5.1 (87), Fases 1/3 e complementar (48) aprovadas em PostgreSQL descartável, sem chamadas Asaas.
- [x] SQL integral, SHA-256, diferenças, resultados e rollback preparados para apresentação; nada aplicado e nenhuma autorização operacional concedida. Banco real sem tabela/claim/recuperação 5.2; Fases 5.2 real e 6 bloqueadas.

## Fase 5.1 — Pagadores Asaas: verificação prévia — 2026-11-28

- [x] Publicação da Fase 4.2 confirmada (28/11 01:52:23 UTC, sem alterações pendentes); domínio oficial HTTP 200 e bundle contém o título refinado; inspeção autenticada não repetida.
- [x] Documentação oficial de criar/listar clientes e estrutura real de pagadores/cobranças consultadas somente em leitura; 1 conta, 0 pagadores, 0 cobranças, 4 eventos, 2 flags visuais e 0 autorizações disponíveis.
- [x] Autorização mínima recebida em 28/11 para ampliar a tabela existente e criar RPCs de reserva atômica, sem chamadas reais Asaas nem liberação da Fase 5.2.
- [x] Revisão pontual: exclusão comercial permite somente ON DELETE SET NULL legítimo, sem reassociação; subconta NOT NULL após conferência/backfill; cliente validado pelo vínculo store_customers; todas as correspondências são examinadas antes de reutilizar/reservar.
- [x] Proposta em docs/asaas-phase51-reservation-review.sql validada em PostgreSQL descartável: 81 verificações, 8 tentativas concorrentes, exclusão comercial preservando pagador/cobrança; regressões Fase 1 e complementar (48 assertivas + handlers reais com transporte simulado) aprovadas.
- [x] Aprovação explícita recebida em 28/11; SQL revisado aplicado integralmente em transação como migration 0096; Fases 5.2/6 continuam bloqueadas.
- [x] Serviço asaas-manage-customer implantado: somente prepare autenticado Master/local; criação/reserva executável/consulta externa/reconciliação HTTP bloqueadas, sem leitura de credenciais; validadores existentes reaproveitados e payload/evidências puros.
- [x] Regressões finais aprovadas: 105 Deno, 87 verificações PostgreSQL + fluxo handler/RPC/leitura local, Fases 1/3/complementar (48), 12 Vitest, Deno check e build OK; função implantada recusa sem sessão/JWT sintético inválido (401).
- [x] Relatório técnico final entregue; SQL aplicado idêntico ao aprovado; 1 conta, 0 pagadores, 0 cobranças, 4 eventos, 2 flags visuais, 0 autorizações disponíveis; sem API Asaas ou publicação de frontend. Fases 5.2/6 aguardam autorização explícita.
- [x] Lacunas de `store_charges` registradas para Fase 6, sem alteração; zero chamadas à API Asaas e operações financeiras; Fases 5.2/6 não iniciadas.

## Fase 4.2 — Situação cadastral Asaas na interface do lojista — 2026-11-27

- [x] Consulta local sanitizada na função existente, exclusiva do titular da loja de homologação, sem API Asaas, polling ou ampliação da inspeção Master.
- [x] Reutilizar a rota e os componentes visuais; painel para oito estados reais/simulados, limpeza de contexto/sessão e CTA específico da homologação.
- [x] Somente duas flags visuais habilitadas: homologação e Varejo; demais lojas bloqueadas e nenhuma autorização operacional disponível.
- [x] 83 testes Deno, 23 testes Vitest direcionados, estados simulados e fluxos reais Playwright, responsividade e build OK; função implantada, frontend não publicado. Fase encerrada para aprovação visual.

## Fase 4.1 — Onboarding e consulta documental Asaas Sandbox — 2026-11-27

- [x] Ação `inspect_onboarding` na função existente, somente Master e restrita à loja/conta de homologação; credencial da própria subconta, intervalo de 15 segundos sem espera artificial, nenhuma migration, persistência documental ou escrita externa.
- [x] Projeções sanitizadas para grupos aprovados/pendentes/rejeitados/em análise/CUSTOM/futuros, canal por `onboardingUrl` e Webhook; URLs individualizadas, dados pessoais e tokens fora de logs e respostas não autorizadas.
- [x] 75 testes Asaas aprovados (14 novos), Deno check e build OK; isolamento entre lojas, Master, Production, falhas e configuração de 16 eventos cobertos.
- [x] Exatamente três GET reais Sandbox (documentos, status e Webhooks), sem repetição: 1 grupo IDENTIFICATION APPROVED, nenhuma pendência/rejeição/URL; conta active com quatro áreas APPROVED; 1 Webhook correspondente, habilitado, sequencial, não interrompido, API v3 e 16 eventos exatos.
- [x] Estado final preservado: 1 conta, 0 clientes, 0 cobranças, 4 eventos processados, `status_revision=5`, nenhuma autorização de criação disponível e somente a flag visual da Varejo habilitada. Fase encerrada; próxima etapa aguarda autorização.

## Fase 3.1 — Primeira subconta Asaas Sandbox controlada — 2026-11-27

- [x] Loja dedicada “ShopDrive — Homologação Asaas” (`shopdrive-homologacao-asaas`, `store_id` `323c7e89-7d28-492f-b3bc-be9f7f014bf0`, plano Grátis, sem vínculo MULTILOJA) e gestor dedicado (`suporte@shopdrive.com.br`) criados pelo cadastro limpo, sem alterar lojas comerciais.
- [x] Confirmação explícita recebida em 27/11: exclusivamente loja/gestor de homologação e payload fictício previamente apresentado.
- [x] Autorização Master de 30 minutos emitida pela RPC existente e consumida atomicamente; exatamente um `create` Sandbox retornou 201/created, sem retry.
- [x] Credencial AES-256-GCM v1 e fingerprint SHA-256 confirmados sem exposição; GET autenticado da própria subconta retornou todas as áreas APPROVED, estado active.
- [x] Quatro webhooks reais autenticados e processados, payloads sanitizados, conta correspondente e sincronização autoritativa; 1 conta, 0 clientes, 0 cobranças, 4 eventos; nenhuma outra loja autorizada e flag visual Varejo preservada.
- [x] Fase 3.1 encerrada com relatório; nenhuma chamada Production, alteração de código financeiro ou loja comercial. Reentrega real de evento duplicado não observada; configuração dos 16 eventos enviada na criação aceita, sem leitura independente da configuração. Fase 4 não iniciada, depende de nova autorização.

## Validação complementar Asaas Fase 3 — 2026-11-27

- [x] Bloquear criação sem autorização Master independente, por loja/gestor/tentativa única; migration 0095 aplicada, zero autorizações.
- [x] Bloquear repetição inconclusiva/lease vencido e associação cadastral ambígua; IDs de conta e wallet únicos entre lojas/ambientes.
- [x] Recuperar eventos pendentes com status autoritativo, corte de recebimento e fencing; ação administrativa na função existente.
- [x] 61 testes Deno, 48 assertivas SQL, fluxo integrado handlers→RPCs locais e regressões históricas Fases 1/3; duas funções implantadas, compilação automática OK; nenhuma chamada Asaas/criação/liberação ou mudança nas lojas.

## Refinamento textual Gateway / Asaas — 2026-11-27

- [x] Diferenciar Boleto no checkout e Asaas — Serviços financeiros somente nos textos solicitados.
- [x] Validar controles e navegação desktop/mobile com dados fictícios; 31 testes unitários, regressão multiloja e compilação automática OK.
- [x] Conferir somente leitura: uma flag habilitada (Varejo), quatro tabelas operacionais vazias; nenhuma chamada à API Asaas.
- [ ] Publicação solicitada para shopdrive.com.br (commit 59063a83); aguarda conclusão externa para confirmar a versão servida.

## Fase 3 — Subcontas e Webhooks Asaas BaaS Sandbox — 2026-11-24

- [x] Validar autorização multiloja, dados PF/PJ e e-mail institucional existente.
- [x] Reservar subconta com lease, token com hash único e RPCs transacionais service-only.
- [x] Implementar criação Sandbox sem retry, captura/criptografia imediata, sincronização e reconciliação fail-closed.
- [x] Implementar Webhook autenticado, idempotente e sanitizado para situação cadastral.
- [x] Executar 48 testes Asaas, regressões SQL das Fases 1/3 e oito tentativas concorrentes em banco descartável; checagem Deno limpa.
- [x] Funções implantadas; acessos anônimos/token inválido recusados; zero `POST /v3/accounts` real, aguardando autorização e loja selecionada.

## Fase 2 — Infraestrutura Asaas BaaS Sandbox — 2026-11-24

- [x] Criar cliente compartilhado API v3 com resolver fail-closed, timeout, sanitização e sem retry de POST.
- [x] Criar helpers AES-256-GCM, fingerprint, token/hash e comparação segura de Webhook.
- [x] Criar diagnóstico administrativo somente leitura em Sandbox, sem conector/OAuth e sem escritas.
- [x] Gerar somente a chave mestra no cofre; parar e solicitar `ASAAS_SANDBOX_API_KEY` antes do teste real.
- [x] Executar 23 testes automatizados, Deno check e build; verificar Fase 1 intacta/vazia e implantar somente o diagnóstico autorizado.
- [x] Secret Sandbox cadastrado pelo usuário; única chamada GET Sandbox autenticada com sucesso, resposta sanitizada e nenhuma escrita.

## Limite de 20 ativos após inadimplência — 2026-11-18

- [x] AROMA principal corrigida (20/217 ativos; migration 0089).
- [x] Rotina diária usa o rebaixamento atômico para todas as lojas vencidas (decisão do usuário: todas); implantada, vale a partir da execução das 03:00 UTC.
- [x] Loja vinculada (Varejo): limitar a 20 ativos quando o próprio Premium terminar e a MARCA da principal estiver vencida; volta ao regularizar (migration 0090).
- [x] Testes em banco descartável (18), rotina implantada, foto do estado atual de Bioflora/Origem/Varejo para restauração.
- [ ] Conferir após a execução de 19/11 03:00 UTC (Bioflora, Origem) e de 20/11 03:00 UTC (Varejo).

## Ativação do ingresso global de domínios próprios — 2026-11-14

- [x] Elegibilidade automática no servidor (Premium/MARCA, loja ativa) com bloqueio individual pelo Master; linha piloto da AROMA preservada (migrations 0085–0086).
- [x] DNS só com CNAME do www (raiz sem alvo) com escopo exato; criação do domínio na Cloudflare só após "Verificar" com DNS confirmado; desconexão revoga na hora e deixa remoção externa pendente (DELETE desligado).
- [x] Testes: banco descartável (56 casos A–J + AROMA), unitários (692), sem criar domínio real; funções implantadas.
- [x] Flags ligadas: recurso, ingresso e criações; remoção automática desligada. Custom Hostnames antes/depois: 1 (AROMA). AROMA conferida só leitura.
- [ ] Primeiro lojista real: acompanhar o primeiro domínio (CNAME www → domains.shopdrive.com.br) e o certificado.
- [x] Interface do painel publicada em 14/11 (versão index-B3a-gZsD.js); conferida sem criar domínio real.

## Worker global de domínios próprios (mesmo Worker, sem `*/*`) — 2026-11-13

- [x] Código piloto substituído por roteador global sem hostname fixo; resolução pela regra já existente do backend; 421/503 fail-closed; hosts internos intactos; redirects para o hostname atual; métodos do piloto preservados.
- [x] Testes A–J (unitários), banco descartável com a regra real, simulador oficial da Cloudflare com AROMA/backend reais (só leitura); suíte 667.
- [ ] BLOQUEADO (admin, painel Cloudflare): colar o código no Worker `shopdrive-custom-domain-router` e publicar (credenciais do agente não publicam Workers; conexão Cloudflare do workspace com token inválido).
- [ ] Após publicação: validar AROMA só leitura (home, categoria, produto, carrinho, checkout antes de gravar); regressão → rollback para `a241104b`.
- [ ] Depois: rota `*/*` (manual, etapa separada).

## Ingresso global de domínios próprios (sem piloto) — 2026-11-11

- [x] Auditoria só leitura: 1 Custom Hostname (AROMA, ativo, protegido), fallback `saas-origin.shopdrive.com.br`, nenhum Worker na conta; rotas/regras/DNS não legíveis (403).
- [x] Kill switch no banco (migration 0084), DELETE mais restrito, id da AROMA protegido; criação idempotente (consulta antes do POST) e remoção só explícita com GET de confirmação.
- [x] Worker deixa hosts internos passarem intactos; runbook e rollback em `docs/custom-domain-global-ingress.md`.
- [x] Testes A–H (28 unitários + banco descartável), funções implantadas, produção conferida sem mudanças.
- [ ] BLOQUEADO (admin, painel Cloudflare): publicar o Worker e a rota `*/*`; depois conferência + `ingress_ready`/escritas.
- [x] Decisão do usuário: liberação automática para lojas elegíveis, salvo bloqueio individual (2026-11-14).

## Edição manual do endereço principal do cliente — 2026-11-10

- [x] Auditoria: endereço em `customer_addresses` (por cliente, marcado com a loja); pedidos guardam cópia própria; guests sem endereço salvo; edição antiga em linha não salvava (lojista sem permissão de escrita).
- [x] Migration 0083: função segura `merchant_save_customer_primary_address` (só cliente vinculado à loja atual; só endereço da própria loja; nunca toca pedidos, perfil ou login).
- [x] Janela Adicionar/Editar no card "Endereço Principal" com campos e validações do cadastro manual.
- [x] Testes: banco à parte (14 cenários), navegador com dados fictícios (7), unitários (7; suíte 600), recusas reais em produção sem gravação.
- [x] Etiqueta de envio lê só a cópia do endereço gravada no pedido; cadastro atual só como reserva para pedidos sem cópia utilizável (retirada, "a combinar", incompletos).
- [x] Cadastro manual grava o endereço pela mesma função segura; falha do endereço avisa e tenta de novo só o endereço (sem duplicar cliente).
- [x] Testes: banco descartável (A–F), navegador fictício (cadastro + etiquetas), unitários 604.
- [x] Etiqueta de pedidos antigos sem endereço histórico: confirmação explícita, Retirada bloqueada, sem endereço bloqueado (sem publicar).
- [x] Publicado em 10/11 (versão index-D0C6bMp8.js); Clientes, detalhe e Pedidos conferidos em produção só leitura.

## Gerenciamento seguro multiloja MARCA — 2026-11-06

- [x] Membership explícito com aprovação independente; só as duas lojas AROMA solicitadas aprovadas. Actor/JWT intactos; header validado pelo servidor.
- [x] Contexto central, Minha Rede/Minhas Lojas, Trocar loja, cache isolado e navegação Dashboard; teste de navegador com provider/seletor/hooks reais e fixtures, sem hosted writes.
- [x] Migração dos módulos nomeados e dependências principais; projeções operacionais impedem acesso delegado a campos de conta, credenciais e assinatura mutável. URLs preservadas, credenciais/IA não delegadas.
- [x] Cancelamento com claim transacional/fencing, estado incerto somente GET; função implantada. Seis testes sintéticos incluindo concorrência passaram; nenhuma chamada financeira real.
- [x] Doze testes unitários relacionados, cinco cenários financeiros desktop/mobile e teste SQL descartável de projeções/negação de secrets/conta passaram; compilação automática OK.
- [x] 08/11 01:43 UTC: usuário autorizou continuar até finalizar.
- [x] Release gate: navegador com rota/provider/layout/páginas reais dos oito módulos na loja B (186 chamadas capturadas, só B; ativar produto, criar grupo, salvar Personalizar/Minha Loja/Gateway por projeções; rota de conta negada; alerta de cobrança da conta oculto). Migrations reais 0076–0079 em PostgreSQL descartável: link sem aprovação negado, header manipulado negado, segredos/conta protegidos, revogação e cancelamento concorrente único.
- [x] Nada publicado; sem cobrança, alteração de produtos/pedidos/faturas/assinaturas, domínio global ou Cloudflare.

## Migração controlada AROMA Varejo → segunda loja MARCA — 2026-11-06

- [x] Auditoria somente leitura: principal MARCA direto ativo (`d98b895f`, período até 11/11), conta `b1f7437d` com apenas slot 1; Varejo PREMIUM direto ativo (`825c1194`, até 20/11), preapproval `c4536ee702544c568b6179a514ab7b6d`; ambas com 217 produtos ativos, Varejo com 2 pedidos, perfis elegíveis sem origem de template.
- [x] Bloqueio histórico de vínculo resolvido pela migration 0075 e transição registrada abaixo; Varejo vinculada como slot 2, PREMIUM pago preservado até 20/11/2026 e MARCA herdado depois.
- [x] Recorrência externa encerrada no turno anterior após vínculo; nenhum novo cancelamento executado neste turno.
- [x] Financeiro herdado preparado no turno anterior; neste turno também ocultada a renovação virtual no histórico, sem modificar faturas. Frontend não publicado.

Spec: IMPLEMENTAÇÃO ESTRUTURAL — CUSTOM DOMAINS V2 (upload 2026-10-31). Flags `feature_enabled`/`ingress_ready` permanecem `false`. AROMA não pode ser afetada.

- [x] Migration 0069: colunas de provisionamento + 6 RPCs service-role + token de job interno + cron 5min
- [x] `_shared/customDomainProvisioning.ts`: lógica pura (estado, backoff, conflito, sanitização)
- [x] Edge Function `manage-custom-domain-hostname` (create/status/retry/delete; ownership+CNAME antes de criar; idempotente; 503 `credential_not_configured` sem o secret)
- [x] Edge Function `sync-custom-domain-provisioning` (job interno, lotes de 10, só pendentes, backoff)
- [x] Worker genérico multi-hostname entregue em `cloudflare/workers/` (sem deploy — credencial atual é somente leitura)
- [x] 35 testes novos da lógica de provisionamento (spec §19); suíte completa 520 passando
- [x] Verificado: flags desligadas, AROMA intacta (active), cron agendado, funções rejeitam anon (401), build OK
- [ ] BLOQUEADO (ação manual do admin): criar secret `CLOUDFLARE_CUSTOM_HOSTNAMES_TOKEN` (SSL and Certificates: Edit na zona shopdrive.com.br) e publicar o Worker + route wildcard `*/*`

## Hotfix checkout guest — 2026-11-05

- [x] Auditar autorização existente, criação/retry, PIX e estoque.
- [x] Implementar autorização guest segura e tentativa lógica única no servidor.
- [x] Integrar cartão/PIX e conciliação no mesmo pedido; sem nova cobrança em estado desconhecido.
- [x] Integrar checkout persistente e mensagens distintas; validar cliente autenticado com fixture.
- [x] Reauditar dados locais #001238/#001239 somente em leitura; manter #001240 intacto.
- [x] Testes locais SQL concorrentes, handlers reais com transporte sintético, checkout visual desktop/mobile e compilação automática OK.
- [x] Reconsulta real somente leitura ao Mercado Pago (04–05/11): #001238/#001239/#001240 sem pagamento vinculado; R$ 585,38 é 'Link de pagamento' sem referência — revisão manual.
- [x] Homologação PIX guest/legado (handlers + navegador), compatibilidade do frontend publicado, expiração de tentativas abandonadas antes do gateway (migration 0073, cron horário), typecheck/build/testes.
- [ ] Operação manual do lojista: cancelar #001239 pelo fluxo normal; conciliar R$ 585,38 com #001240.
- [x] Relatar implementação parcial e bloqueios, sem cobrança real ou publicação automática.

## Publicação controlada do hotfix guest — 2026-11-05

- [x] Conferir delta frontend contra a versão realmente publicada: HTML público identifica commit `1ad6619966996e0099569149dcca23a151230170`; candidato `0e5d970dc70acaa3a9f163a4d96c5917fc8df08d`. Cartão/PIX sintéticos (11 cenários) e 26 testes específicos passaram; build OK.
- [x] Gate objetivo autorizado: teste de provisionamento fora do grafo de imports de produção; adições de domínio somente em tipos, com JavaScript emitido e `Constants` idênticos à revisão pública. Nenhuma alteração funcional de UI/domínio/Worker/provisionamento incluída no bundle; nenhum código alterado nesta etapa.
- [x] Publicado e confirmado: revisão `0eb19644a187e055d7559493606a018d1fcb97cc`, novo bundle `/assets/index-CPTehEbV.js` servido em ShopDrive e www AROMA. Produto real com aroma Açaí → carrinho → checkout guest → formulário de cartão editável → opção PIX abriram; zero erros de página/401/403/chamadas de pagamento e nenhum marcador sensível observado. Escritas interceptadas; nenhum pedido/QR/cobrança criado. Homologação autenticada anterior preservada, sem repetir testes ou autenticar conta real nesta etapa.

## Webhook Mercado Pago de assinaturas — 2026-11-05

- [x] Identificado: `master-subscription-webhook` lê `master_payment_gateways.mercadopago_webhook_secret`, não um secret de ambiente. Consulta agregada: um gateway ativo/padrão, Access Token configurado, chave webhook ausente. Nenhum valor secreto lido.
- [x] Revisão somente leitura: usa x-signature/x-request-id e HMAC-SHA256, porém assina body.data.id em vez de query data.id, não normaliza IDs alfanuméricos nem verifica tolerância temporal, e registra hashes na falha; dedup read-then-insert ignora erro de unicidade, não prova atualização única concorrente. Sem alterações de código ou deploy.
- [x] Corrigir HMAC oficial (ts/v1, query data.id case-preserved conforme SDK oficial PR #439 de 23/06/2026, manifesto, WebCrypto.verify, 401); nunca registrar payloads/segredos.
- [x] Migration 0074: receipts com lease/token, applications por pagamento e RPCs service-only; dedup após assinatura/parse e antes dos GETs; conciliação transacional com fatura exata, guardas MARCA existentes, renovações sem sobrescrever primeira fatura e eventos antigos sem rebaixar plano atual. Deploy somente `master-subscription-webhook`; sem executar DML financeiro no backend real.
- [x] 17 testes do handler real + banco PostgreSQL local: oito claims simultâneos, aprovação e invoice exatamente uma vez, eventos distintos, falhas atômicas e retry, renovações concorrentes, eventos antigos e recuperação de pagamento já paid incompleto; Deno check limpo, build OK. Novas tabelas em produção vazias, grants service-only confirmados; sem cobrança ou publicação frontend.
- [x] Configuração manual confirmada por consulta agregada: um gateway Master ativo/padrão com chave webhook e Access Token configurados; nenhum valor secreto lido.

## Validação objetiva do webhook — 2026-11-06

- [x] Função implantada: duas requisições sem credenciais reais confirmaram 401 e resposta exata `Invalid signature` para ausência/assinatura inválida; sem claims, callbacks financeiros ou cobrança.
- [x] 17 testes existentes do handler real passaram com chave e transporte fictícios. Validação adicional integrada handler real → RPCs SQL reais locais passou: HMAC sintético aceito, duplicate com um GET/uma aplicação, approved com uma atualização da invoice/pagamento e evento distinto sem novos efeitos. Sucesso, falha de provider e falha de aplicação não expõem chaves, assinatura, token ou PII fictícios em logs/respostas.
- [x] PostgreSQL 17 descartável em localhost: dez cenários de SQL/concorrência passaram; oito claims/renovações simultâneos aplicam uma vez, rollback e eventos antigos preservam estado. Digests das quatro funções financeiras testadas iguais aos implantados. Cluster encerrado; nenhum dado financeiro real escrito.
- [x] Simulador oficial não executado: requer acesso à aplicação/conta Mercado Pago, indisponível sem usar credenciais reais. Aceitação assinada/reconciliação aprovadas apenas com fixtures isoladas, não por evento oficial em produção. Configuração e rejeições confirmadas na função real; logs consultados contêm só inicialização e nenhum segredo.
- [x] Comparação agregada antes/depois: pagamentos (32), invoices (32), assinaturas (34), receipts (0) e applications (0) mantiveram contagens/digests idênticos; nenhuma mudança de código funcional, deploy, configuração ou cobrança.

## Transição AROMA Varejo PREMIUM → 2ª loja MARCA — 2026-11-06
- [x] Regras de vínculo/precedência/desvinculação ajustadas (migration 0075); Varejo vinculada (vaga 2); PREMIUM próprio até 20/11, depois MARCA herdado (simulação desfeita confirmou MARCA, 0 produtos desativados, nova assinatura própria bloqueada).
- [x] Recorrência Mercado Pago cancelada após o vínculo (authorized → cancelled, reconsulta confirmou); faturas/pagamentos/histórico intactos.
- [x] Financeiro: loja vinculada vê aviso MARCA, sem planos/pagamento próprio; histórico de faturas mantido. Publicação do frontend pendente de autorização.

- [x] 08/11 gate final: IA da loja vinculada liberada (texto de produto e paleta) com loja selecionada validada no servidor; auditoria de credenciais da Varejo concluída (rotação recomendada, não executada). Sem publicação.

## Criação segura da segunda loja MARCA (Minha Rede → Minhas Lojas) — 2026-11-08
- [x] Backend: limite de 2 lojas, pedido único com chave idempotente, conclusão atômica, sem contas órfãs (0080 + função implantada)
- [x] Tela: "Criar segunda loja" com 1 loja; "Limite de 2 lojas do Plano MARCA atingido." com 2 (AROMA)
- [x] Testes: handler sintético, banco descartável (concorrência/limite/órfãos), navegador simulado, regressões MULTILOJA
- [x] Publicação autorizada e feita; AROMA validada em produção com limite e ação desativada
- [ ] Teste real de criação + e-mail + senha — aguardando conta MARCA interna com uma só loja (usuário)

## Hotfix frete Correios (PAC / Mini Envios)
- [x] Auditoria com cotações reais (AROMA + outra loja), causa raiz identificada
- [x] Normalização única por serviço, valor segurado por unidade, logs resumidos (função implantada)
- [x] Checkout: Mini Envios decidido só pela cotação real; motivo real exibido; visual mantido
- [x] Testes unitários + navegador visitante/logado no preview
- [ ] Publicar a parte do checkout — aguardando autorização do usuário

## Hotfix imagens de produtos na loja vinculada (MULTILOJA) — 2026-11-09
- [x] Causa raiz: regra de envio da pasta `brands/<loja>` ainda comparava com a conta logada (pulada pela 0076)
- [x] Correção 0081 (só essa regra), aplicada; testes em banco descartável, armazenamento real e navegador
- [ ] Limpeza de arquivo enviado quando o salvamento do produto falha — comportamento antigo mantido, aguardando decisão do usuário
- [x] Ícones de categoria na loja vinculada: política INSERT "Users can upload category icons" alinhada a `merchant_request_store_id()` (migration 0082); validado em banco descartável, Storage real e navegador

## Asaas — hardening complementar das Fases 1 a 5.2 (migration 0099) — 2026-12-07
- [x] Proposta refinada (`docs/asaas-hardening-0099-migration.sql`, SHA 4d090c91…edb106), conferências externas, referência de reversão e 153 verificações em banco descartável
- [ ] Aplicar a 0099 — aguardando aprovação expressa do SHA-256 pelo usuário
- [ ] Correspondência entre Edge Functions implantadas e repositório — não comprovável por leitura; aguardando decisão do usuário sobre reimplantação

## Correção restrita dos indicadores Master — 27/12/2026
- [x] Classificação centralizada de faturas e erros controlados.
- [x] RPC de assinantes corrigida com migration e rollback.
- [x] Testes direcionados, preservação financeira e validação publicada.
