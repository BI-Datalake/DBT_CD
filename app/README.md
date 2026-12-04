# app/ — objetos fora do dbt

Scripts versionados dos objetos que o dbt não gerencia. Todos moram em `DB_CDS.APP`. Rodar na ordem, com SYSADMIN, no worksheet:

| Arquivo | O que faz | Status |
|---|---|---|
| `01_funcoes_log_cfg.sql` | funções de formatação (`FMT_BRL`, `FMT_PCT`...), `LOG_RELATORIO_INSUMOS_IA`, `CFG_RELATORIO_INSUMOS_CD` (nasce ATIVO = FALSE, sem destinatários) | pronto |
| `02_sp_relatorio_insumos_cd.sql` | `SP_RELATORIO_INSUMOS_CD` e `_LOTE`, lendo `DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD` | pronto, a testar |
| `03_testes_preview.sql` | chamadas de preview, sempre `P_ENVIAR = FALSE` | pronto |
| `04_semantic_view.sql` | `SV_CONSUMO_INSUMOS_CD`, lendo `FCT_CONSUMO_INSUMOS_CD` e `DIM_CENTRO_CUSTO` | pronto, a testar |
| tasks | agendamento do lote | não criar até a validação das áreas |

Regras: nunca enviar e-mail sem pedido explícito; destinatários só na tabela CFG (contém e-mails, não vai no git); a produção atual (`DOC_AI_DB.LAB`) não é alterada.
