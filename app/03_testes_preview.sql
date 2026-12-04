-- =====================================================================
-- APP, parte 3: testes do e-mail. SEMPRE com P_ENVIAR = FALSE (devolve o HTML, não envia nada).
-- Rodar depois do 01 e do 02. Cada CALL com IA consome créditos do Cortex: comece por um CD só.
-- Referência de 202609: Santos R$ 15.054,87; Cuiabá R$ 232.872,02; Jundiaí R$ 202.845,97.
-- =====================================================================
USE ROLE SYSADMIN;
USE DATABASE DB_CDS;
USE SCHEMA APP;

-- 1) Preview de Santos, set/2026 (o menor CD, para testar com pouco custo).
CALL DB_CDS.APP.SP_RELATORIO_INSUMOS_CD('SANTOS', 'MES', '202609', FALSE);

-- 2) Conferir o consumo da IA (tokens, sucesso, erro) da execução acima.
SELECT * FROM DB_CDS.APP.LOG_RELATORIO_INSUMOS_IA ORDER BY DT_EXECUCAO DESC LIMIT 5;

-- 3) Conferir o total do e-mail contra a fato (deve ser R$ 15.054,87 em Santos).
SELECT ROUND(SUM(CUSTO_ATUAL), 2) AS TOTAL
  FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
 WHERE CD_CODIGO = 'SANTOS' AND GRANULARIDADE = 'MES' AND PERIODO = '202609' AND CCUSTO = 'TODOS';

-- 4) Depois que o de Santos estiver bom, os outros (um de cada vez):
CALL DB_CDS.APP.SP_RELATORIO_INSUMOS_CD('JUNDIAI', 'MES', '202609', FALSE);
CALL DB_CDS.APP.SP_RELATORIO_INSUMOS_CD('CUIABA',  'MES', '202609', FALSE);
CALL DB_CDS.APP.SP_RELATORIO_INSUMOS_CD('SANTOS', 'SEMANA', NULL, FALSE);

-- Envio de teste só para você (com pedido explícito, nunca para a lista da CFG):
 CALL DB_CDS.APP.SP_RELATORIO_INSUMOS_CD('SANTOS', 'MES', '202609', TRUE, 'laura.barcot@afip.com.br');
