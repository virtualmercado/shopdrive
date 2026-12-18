# Asaas Fase 6.3 — aplicação da migration 0101 e implantação de `asaas-manage-charge` (18/12/2026)

## Emissão única sob concorrência (conferido antes de aplicar; nenhuma correção necessária)
- Toda função de cobrança bloqueia primeiro a linha da subconta (`_lock_asaas_customer_scope`, `FOR UPDATE`): as operações da loja são serializadas.
- O pagador de homologação não tem perfil comercial; por isso só é cobrável um pedido com associação, e o único escritor de associações é `prepare_asaas_homologation_order`, que recusa um novo pedido enquanto existir outro cuja cobrança não esteja `linked` ou `blocked`. Uma cobrança por pedido (`idx_store_charges_one_per_order`).
- Consequência: nunca há duas cobranças enviáveis ao mesmo tempo. A segunda só pode existir depois de a primeira ter iniciado envio, e então `send_started_at` (nunca apagado) faz `CHARGE_MAX_SENT = 1` recusar `create`.
- Mesma cobrança: `claim_asaas_charge_send` bloqueia a linha, consome a autorização de uso único e passa a `sending`; reivindicações simultâneas recebem `reconciliation_required` (4 simultâneas, 1 aceita, nos testes aprovados).
- Limitação aceita: `CHARGE_MAX_SENT` é regra da função implantada, não do banco; vale enquanto essa função for o único chamador das RPCs de backend.
- Master autorizado: `e599e99d-9156-4b8e-a5af-00b19ceec4c1` (contato@virtualmercado.com.br), papel admin confirmado por leitura.

## Aplicação
- Conferência anterior: 8/8.
- Migration aplicada pelo mecanismo oficial, transação única: `drizzle/migrations/0101_asaas_phase63_charge_issue.sql`, SHA-256 `aa25812d154fb0c24b884d4222454f407dfec4a85b33777d1c998890c1b5c267`, idêntica byte a byte à proposta.
- Conferência posterior: 12/12.

## Implantação (somente `asaas-manage-charge`)
- `charge.ts` `059e92e6…c67d`, `operations.ts` `d8d78144…bb34`, `index.ts` `e4a71bb0…1a4e`; pacote `04d3ba62…28d4`.
- `CHARGE_EXTERNAL_EXECUTION_ENABLED = true`; `CUSTOMER_EXTERNAL_EXECUTION_ENABLED = false`; travas financeiras da 6.2 em `true` (inalteradas).
- Disponibilidade, sem sessão: GET 405; POST com credencial inválida 401; POST sem credencial 401. Recusas que exigem sessão Master (Production 403, ação inválida 400) não foram exercitadas ao vivo; estão cobertas pelos testes locais aprovados.
- Nenhuma chamada ao Asaas; a configuração do Webhook (30 eventos) não foi tocada nem relida.

## Contagens depois de tudo
1 subconta, 1 pagador, 0 cobranças, 0 associações, 0 eventos financeiros, 4 eventos cadastrais, 0 autorizações de emissão, 0 autorizações de pagador disponíveis, 2 flags, 0 agendamentos, 0 pedidos na loja de homologação.

## Primeira emissão (aguardando autorização)
R$ 10,00, vencimento em cinco dias, no máximo um boleto. Aceite inclui links, linha digitável e código de barras; recuperação manual da Fase 6.2 disponível se necessário.
