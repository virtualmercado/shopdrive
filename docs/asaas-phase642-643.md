# Asaas — Fases 6.4.2 e 6.4.3 (proposta, trabalho interrompido antes da conclusão)

Nada foi aplicado, implantado ou publicado. Nenhuma chamada ao Asaas. Nenhum registro no banco real (somente leituras).

## Pronto e testado
- Migration 0104 (proposta): `docs/asaas-phase642-643-migration-0104-proposal.sql`, reversão, conferências pré (9) e pós (10).
  Sincronização do pedido por gatilho único (webhook e reconciliação), divergências registradas na cobrança, travas de itens/valores/frete/cliente,
  cancelamento e exclusão, escopo do lojista com autorização individual (somente Sandbox, nenhuma loja autorizada).
- Banco descartável: 60/60 (`scripts/test-asaas-order-sync-0104-db.py`, saída em `docs/asaas-phase642-643-0104-db-test-output.txt`).
- Emissão pelo lojista (proposta em `docs/asaas-phase642-643-proposal/asaas-manage-charge/`, chave de execução desligada): 14/14 novos + 33/33 do caminho de homologação (`scripts/test-asaas-merchant-charge.sh`).
- Tela (proposta em `docs/asaas-phase642-643-proposal/frontend/`): componente, regras e alteração do detalhe do pedido; regras 4/4; tipos sem erro em cópia isolada.

## Pendente
- Validação da tela no navegador (desktop e mobile) com backend simulado: não executada.
- Relatório final, cópia dos arquivos para conferência externa e revisão final dos hashes.
- Generalização do recebimento de webhooks financeiros para lojas comerciais (hoje restrito à loja de homologação no código da função): não tratada.

## Hashes SHA-256 (estado atual, ainda não submetidos para aprovação)
```
374eab7aa8cc5b6b3ef983ef353b2f3da60f47a59366c10dac19af60fb6cb71d  docs/asaas-phase642-643-migration-0104-proposal.sql
023c023cc85151007312e714b0b217ac03229438ab27bed3521c4d72c830ab01  docs/asaas-phase642-643-migration-0104-rollback.sql
ef1097d2f72a7018d593a03d36fc788ba9deb05bd43af8af8a8b4f6b4822faed  docs/asaas-phase642-643-0104-pre-conference.sql
fb6d89160f02c64e1740fc58bc147078c216c42a435c8a6ce517e7f3bba1514c  docs/asaas-phase642-643-0104-post-conference.sql
e9cb1d01a85dd04021e60d16a6ca87857726b454abce8d8d111d5021c6375a1f  docs/asaas-phase642-643-proposal/asaas-manage-charge/index.ts
855291d597c1f9ada198564012e24b6cb12c5292696ed28c45c9b72cb77e90ed  docs/asaas-phase642-643-proposal/asaas-manage-charge/merchant.ts
c746215bb380c26bda976e8b34fcdffb8b05b97c9bf0372c2fd564d95a1bf02b  docs/asaas-phase642-643-proposal/frontend/orders-panel.patch
593ce673a537aef398c96513400e72dccda46ef93c332d5af6a97a53806e8262  docs/asaas-phase642-643-proposal/frontend/src/components/orders/AsaasOrderBoleto.tsx
2527803cc0c17c3e2bbedc0e7e66ae6b89903d7797f59a06562a1e7cb787d3c4  docs/asaas-phase642-643-proposal/frontend/src/lib/asaasOrderBoleto.ts
```
