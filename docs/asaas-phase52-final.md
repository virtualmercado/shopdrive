# ShopDrive + Asaas — Relatório técnico final da preparação operacional da Fase 5.2

**Data:** 29/11/2026, UTC.  
**Resultado:** migration aprovada aplicada; caminhos operacionais implementados, testados e implantados com execução real bloqueada. Nenhuma chamada à API Asaas, inclusive GET Sandbox. Primeira criação efetiva depende de nova autorização explícita; Fase 6 não iniciada.

## 1. Migration aplicada e integridade

- Aplicada pelo mecanismo transacional do Lovable Cloud: `drizzle/migrations/0097_asaas_phase52_customer_send_authorization.sql`.
- SHA-256 conferido antes da aplicação e novamente no arquivo criado após aplicação:

```text
399b7e7dbd936f2087c30d67c4fee1da165615e9c94bee87c9dde3a90a5c0970
```

- O arquivo aplicado e `docs/asaas-phase52-send-authorization-review.sql` são idênticos. Nenhum SQL aprovado foi reformulado. Os comentários históricos “PROPOSAL ONLY” foram preservados intencionalmente para manter os mesmos bytes.
- Nenhuma autorização ou linha operacional foi inserida pela migration.
- A migration 0096 permaneceu inalterada; SHA-256:

```text
bd1dd62c99f86b9a8e16342caf0aa64299a40ea3c25f387373fd4b2da11f5f52
```

- Conferência no banco real: nova tabela existente, RLS ativa, `anon` sem SELECT, `authenticated` sem INSERT e `service_role` com INSERT. Claim executável exclusivamente pelo servidor; autorizar/recuperar exigem identidade autenticada Master validada dentro das funções e escopo da homologação.
- O verificador automático informou um aviso de desempenho sobre índice composto da FK de subconta. Não foi criada outra migration nem modificado o SQL autorizado para tratá-lo; não impede a operação nem altera permissões. Qualquer ajuste posterior será separado deste escopo.

## 2. Mecanismos concluídos e reaproveitados

### Identidade, ambiente e bloqueio independente

- `asaas-manage-customer` conserva a ação `prepare`: Master autenticado, verificação local, sem reserva, gravação, credenciais ou rede Asaas.
- Os caminhos `reserve`, `authorize`, `recover`, `lookup_external`, `create` e `reconcile` estão implementados, mas todos permanecem bloqueados na função implantada por `CUSTOMER_EXTERNAL_EXECUTION_ENABLED = false`, antes de qualquer reserva, autorização, descriptografia ou transporte.
- A constante não aceita valor do frontend, flag visual ou variável de ambiente como substituto. Habilitar execução real exige autorização específica e uma alteração controlada futura; não ocorreu nesta entrega.
- JWT e papel Master são verificados no servidor. Somente a loja `323c7e89-7d28-492f-b3bc-be9f7f014bf0`, ambiente Sandbox e sua subconta existente são admitidos. `_lock_asaas_customer_scope` revalida aprovação e vínculo; a situação cadastral da conta não concede autorização financeira.

### Reserva e autorização

- Reutiliza `reserve_asaas_customer`, a referência `sd_customer_UUID` gerada no banco e o token da tentativa; não duplica tabelas de pagadores ou a migration 0096.
- A autorização de pagador é independente das autorizações de subcontas e das duas flags visuais.
- O servidor normaliza os campos existentes, monta o payload com `sandboxCustomerPayload`, ordena as chaves e serializa uma única vez em JSON determinístico, sem espaços adicionais.
- Calcula SHA-256 com WebCrypto sobre os bytes UTF-8 dessa string. Hash recebido do frontend é rejeitado; campos extras não entram no payload.
- A autorização vincula Master, loja, ambiente, subconta, pagador, documento normalizado, referência, token, hash e vencimento. A chamada administrativa conserva o JWT do Master para a validação de `auth.uid()`.

### Consulta prévia, claim e transporte

- Antes de uma consulta prévia de tentativa ainda não enviada, exige autorização não consumida, habilitada, dentro do prazo e coincidente em todos os campos, incluindo o hash calculado no servidor. Ausência ou divergência impede até o GET.
- Consultas são fixas em `/customers`, na própria subconta. Lista incompleta, paginação restante, offset desconhecido ou total inconsistente impedem criação; não há fallback que considere ausência a partir de evidência parcial. O limite é 100 e respostas que ainda têm páginas permanecem bloqueadas, sem envio.
- Uma lista completa vazia pode permitir somente a primeira tentativa ainda não enviada e autorizada. CPF/CNPJ isolado nunca estabelece vínculo. Correspondência prévia sem evidência de envio não é associada automaticamente: exige análise administrativa.
- `claim_asaas_customer_send` continua sendo a autoridade transacional de POST: consome a autorização e registra `sending`/`send_started_at` atomicamente, com rechecagem dos prazos após locks.
- O adaptador só entrega o resultado após retorno bem-sucedido da transação da RPC. Resultado diferente de `claimed`, erro, perda de confirmação ou identidade divergente jamais inicia POST.
- O transporte recebe a mesma string imutável que foi utilizada no hash. `asaasRequest()` ganhou a opção exclusiva `serializedBody`, sem nova serialização; o comportamento de seus consumidores anteriores permanece inalterado. Body comum e body serializado simultâneos são recusados.
- A API Key é exclusivamente da subconta, lida e descriptografada em memória com `asaasCrypto.ts`, somente depois das barreiras de execução. A chave-pai não é utilizada. Não há retry de POST.

### Conclusão e reconciliação

- A resposta de criação deve confirmar ID válido, documento e referência; o vínculo é persistido por `complete_asaas_customer_reservation` com a tentativa original.
- Timeout, perda de resposta ou rollback da conclusão preservam a evidência da tentativa e usam `record_asaas_customer_unknown`; novo POST permanece proibido.
- Tentativas `sending`/`unknown` usam exclusivamente consulta e reconciliação. Lista vazia ou incompleta não comprova ausência remota nem renova autorização. Múltiplas correspondências mantêm bloqueio administrativo.
- Uma resposta inequívoca da tentativa original pode concluir o vínculo; um pagador `linked` é reutilizado localmente, sem nova autorização e sem outro POST.
- A ação explícita de confirmação remota do vínculo existente verifica identidade, ID por meio da RPC e `notificationDisabled: true`, devolvendo apenas confirmação sanitizada.
- Recuperação administrativa atende somente reserva pré-envio realmente expirada: conserva identidade/referência, troca o token de fencing e revoga autorizações anteriores não consumidas. Não recupera automaticamente `sending`, `unknown` ou `blocked` para `reserved`.

## 3. Testes e validações

| Grupo | Resultado |
|---|---|
| Deno: testes Asaas anteriores + novos testes operacionais | **120 aprovados, 0 falhas** |
| SQL da autorização/claim Fase 5.2 | **84 verificações preservadas e aprovadas** |
| SQL da reserva Fase 5.1 + integração local existente | **87 verificações aprovadas** |
| SQL/handlers da validação complementar | **48 assertivas aprovadas** |
| SQL Fase 1 | Aprovado |
| SQL Fase 3 | Aprovado, incluindo 8 tentativas concorrentes |
| Testes existentes de situação cadastral/compliance | **12 Vitest aprovados** |
| Verificação Deno da função e integração local | Aprovada |
| Compilação automática da aplicação | **build OK** |
| Função implantada, JWT sintético inválido | **401 unauthorized** |

As 84 verificações SQL mantêm seus asserts concretos, incluindo oito claims concorrentes produzindo um `claimed` e sete reconciliações, expiração durante espera real por lock, autorização ausente/expirada/consumida/divergente, imutabilidade, recuperação explícita, identidades divergentes e conclusão fail-closed.

### Fluxo integrado exercitado de ponta a ponta

O novo runner usa o handler real, as RPCs aprovadas em PostgreSQL descartável, roles locais, criptografia com chaves sintéticas e `asaasRequest()` com fetch simulado. Não recebe permissão de rede externa; somente subprocessos `psql` apontados para uma DSN localhost fixa.

Seis grupos aprovados:

1. Reserva → autorização com hash server-side → nome, contato e endereço alterados bloqueados → claim confirmado → POST simulado com bytes exatos → conclusão → leitura persistida → reutilização e confirmação remota sem segundo POST.
2. POST simulado aceito com resposta perdida → `unknown` → GET vazio mantém `unknown` → evidência exata posterior conclui, sem novo POST.
3. Confirmação da RPC perdida após commit → zero POST, apesar do claim consumido → nova solicitação somente reconcilia.
4. GET prévio indisponível impede claim/envio; posteriormente, múltiplas correspondências de reconciliação resultam em `blocked`, sem repetição do POST.
5. Reserva vencida → recuperação administrativa explícita → mesma referência, novo token e autorização anterior revogada; nenhum envio.
6. Rollback real da transação de conclusão após POST simulado → `unknown` → nova solicitação reconcilia e conclui, sem segundo POST.

Antes de cada POST simulado, o teste lê `sending`/`send_started_at` e a autorização consumida no PostgreSQL local, comprovando commit anterior ao transporte. No runner integrado final houve quatro POSTs **simulados**, distribuídos entre cenários independentes; nenhum foi enviado ao Asaas. Nenhum teste usa conta, credencial ou dado pessoal real.

## 4. Implantação e arquivos alterados

Implantada somente a função `asaas-manage-customer`, com bloqueio de execução real preservado. SHA-256 da fonte/configuração submetida no deploy final:

```text
d0b7e62b1b55805fd5b470f65be2950d9e7069e1c06a384bfca495aacd89c99f
```

O retorno de deploy confirmou implantação; uma requisição de teste com JWT sintético inválido confirmou 401 no endpoint. Não foi autenticada conta real para testes operacionais, nem executado fluxo real de criação.

Arquivos de implementação/documentação:

- `supabase/functions/asaas-manage-customer/customer.ts`
- `supabase/functions/asaas-manage-customer/index.ts`
- `supabase/functions/asaas-manage-customer/operations.ts` — novo
- `supabase/functions/asaas-manage-customer/operations_test.ts` — novo
- `supabase/functions/_shared/asaasClient.ts`
- `supabase/functions/AGENTS.md`
- `scripts/test-asaas-customer-send-auth-db.py`
- `scripts/asaasCustomerSendLocalIntegration.ts` — novo
- `docs/asaas-phase52-final.md` — este relatório
- `roadmap.md`

Gerados exclusivamente pelo mecanismo de migration:

- `drizzle/migrations/0097_asaas_phase52_customer_send_authorization.sql`
- `drizzle/migrations/meta/_journal.json`
- `drizzle/migrations/meta/0097_snapshot.json`
- `src/integrations/supabase/types.ts`

Não houve edição de frontend funcional, `store_charges`, pedidos, checkout, estoque, gateways, flags visuais, lojas comerciais ou migrations anteriores.

## 5. Estado final do banco real

| Estrutura | Contagem |
|---|---:|
| Subcontas Asaas | **1**, Sandbox |
| Pagadores Asaas, incluindo reservas | **0** |
| Cobranças em `store_charges` | **0** |
| Eventos Asaas recebidos | **4**, anteriores e preservados |
| Autorizações de criação de subconta, histórico total | **1**, anterior |
| Autorizações de criação de subconta disponíveis | **0** |
| Autorizações de envio de pagador, total | **0** |
| Autorizações de envio de pagador disponíveis | **0** |
| Flags visuais habilitadas | **2**, inalteradas |

As duas lojas visuais continuam sendo exclusivamente:

- ShopDrive — Homologação Asaas: `323c7e89-7d28-492f-b3bc-be9f7f014bf0`.
- AROMA/Varejo: `8ee93f18-ae1e-4fd0-ae08-43006f4c7504`.

Conta existente: `active`, quatro áreas `APPROVED`, ambiente Sandbox, revisão cadastral **5**, sem alteração nesta entrega. Nenhuma loja comercial foi modificada.

## 6. Payload sanitizado previsto e próxima autorização

**Pagador:** Cliente Homologação Asaas SD 01.  
**Vínculo comercial:** `customer_profile_id = NULL`.  
**Documento:** CPF sintético com dígitos verificadores válidos, utilizado somente nas fixtures; mascarado neste relatório. Não corresponde a dado fornecido de terceiro.  
**Contato/endereço:** omitidos por não serem necessários.  
**Notificações:** desabilitadas.

```json
{
  "cpfCnpj": "529******25",
  "externalReference": "sd_customer_00000000-0000-4000-8000-000000000001",
  "name": "Cliente Homologação Asaas SD 01",
  "notificationDisabled": true
}
```

Este é um **exemplo sanitizado, não transmissível**: CPF mascarado e UUID meramente ilustrativo, sem reserva correspondente. A referência real será a gerada pela RPC de reserva, somente após autorização explícita. Portanto, ainda não existe hash de payload operacional aprovado: ele será calculado no servidor sobre o documento sintético normalizado e a referência realmente persistida, nunca sobre este exemplo mascarado.

### Procedimento futuro de uso único — não executado

1. Receber autorização explícita para a primeira criação controlada, delimitando reserva local, autorização temporária e consulta/criação Sandbox nesta loja.
2. Habilitar controladamente o caminho real autorizado, conservando todas as barreiras e bloqueio Production.
3. Executar `prepare` e reservar somente esse pagador, sem cliente comercial; obter referência e token no servidor.
4. Calcular a string determinística/hash server-side e emitir autorização Master de uso único para o ator/tentativa exatos, com validade curta, por exemplo 10 minutos.
5. Validar o grant antes de acessar credenciais; consultar exclusivamente a própria subconta e exigir evidência completa. Conflito ou resultado inconclusivo interrompe a operação.
6. Somente após claim transacional confirmado como `claimed`, realizar exatamente um POST com os mesmos bytes; persistir o vínculo.
7. Confirmar remotamente identidade e notificações desabilitadas; repetir a solicitação local para comprovar reutilização sem novo POST/autorização.
8. Em ambiguidade, preservar tentativa/evidências e reconciliar sem outro POST. Encerrar a validação e voltar a bloquear novos envios.

Nenhum dos passos operacionais acima foi executado no banco real nesta etapa.

## 7. Rollback seguro

O bloqueio independente já está ativo. Em eventual suspensão futura:

1. Bloquear primeiro novos envios e consultas operacionais pelo gate server-side, sem substituir a função por versões antigas menos protegidas.
2. Revogar apenas autorizações ainda não consumidas, em procedimento administrativo explícito e restrito ao escopo. Exemplo de runbook, **não executado nesta entrega**:

```sql
UPDATE public.asaas_customer_send_authorizations
SET enabled = false
WHERE store_id = '323c7e89-7d28-492f-b3bc-be9f7f014bf0'
  AND environment = 'sandbox'
  AND enabled
  AND consumed_at IS NULL;
```

3. Não remover registros, referências, identificadores, tokens, autorizações consumidas ou `send_started_at`.
4. Nunca restaurar automaticamente `sending`, `unknown` ou `blocked` para `reserved`. Recuperação pré-envio é a RPC administrativa validada; tentativas com envio continuam em reconciliação/análise.
5. Não desfazer a migration nem restaurar funções antigas como rollback automático. Reativação ou mudança estrutural posterior exige análise e autorização próprias.

## 8. Chamadas externas e encerramento

| Destino/operação real | Chamadas nesta entrega |
|---|---:|
| Asaas Sandbox GET, incluindo `/v3/customers` | **0** |
| Asaas Sandbox POST, incluindo `/v3/customers` | **0** |
| Asaas Sandbox PUT/DELETE | **0** |
| Asaas Production, qualquer método | **0** |

As únicas chamadas de validação hospedadas foram ao serviço ShopDrive/Lovable Cloud e consultas SQL de leitura; o teste de função retornou 401 antes de qualquer acesso operacional ao Asaas. Todo transporte de pagador nos testes foi simulado. Nenhum pagador, reserva real, subconta, cobrança, boleto, Pix, cartão ou Split foi criado.

**Preparação operacional da Fase 5.2 encerrada. A única pendência desta fase é a autorização explícita do usuário para a primeira criação efetiva Sandbox e sua validação real. Production e Fase 6 permanecem bloqueadas.**