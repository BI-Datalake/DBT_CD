SELECT cd_codigo,
       TO_CHAR(dt_emissao, 'YYYYMM') AS aaaamm,
       ROUND(SUM(total_custo), 2)    AS valor
FROM DB_CDS.STG.STG_SD3_CONSUMO
WHERE TO_CHAR(dt_emissao, 'YYYYMM') = '202609'
GROUP BY 1, 2
ORDER BY 1;

SELECT cd_nome, ROUND(SUM(custo_liq), 2) AS total
FROM DB_CDS.TRUSTED.TRS_CONSUMO_PERIODO
WHERE granularidade = 'MES' AND periodo = '202609' AND cod_cc = 'TODOS'
GROUP BY cd_nome;


SELECT cd_codigo, cod_prod, fornecedor_cod, fornecedor_nome, dt_ultima_compra,
       fornecedor_periodo_anterior, flag_troca_fornecedor
FROM DB_CDS.TRUSTED.TRS_FORNECEDOR
WHERE granularidade = 'MES' AND periodo = '202609' AND flag_consumo_no_periodo
LIMIT 20;


SELECT cod_prod, filial, dt_entrada, cod_fornecedor, loja, tes, tipo_entrada
FROM DB_CDS.STG.STG_SD1_ENTRADAS
WHERE cod_prod = 'ENVE0106' AND tipo_entrada = 'COMPRA'
ORDER BY dt_entrada DESC
LIMIT 5;

SELECT cod_prod, item, custo_atual, delta_rs, custo_unit_delta_pct, motivo_variacao,
       flag_exibir_fornecedor, fornecedor_nome, fornecedor_nome_periodo_anterior
FROM DB_CDS.TRUSTED.TRS_CONSUMO_ANALISE
WHERE cd_codigo = 'JUNDIAI' AND granularidade = 'MES' AND periodo = '202609'
  AND cod_cc = 'TODOS' AND flag_top10_valor
ORDER BY custo_atual DESC;

SELECT cd_codigo, cod_prod, item, delta_rs, custo_unit_delta_pct, motivo_variacao,
       fornecedor_nome, fornecedor_nome_periodo_anterior
FROM DB_CDS.TRUSTED.TRS_CONSUMO_ANALISE
WHERE granularidade = 'MES' AND periodo = '202609' AND cod_cc = 'TODOS'
  AND flag_exibir_fornecedor
ORDER BY ABS(delta_rs) DESC
LIMIT 20;

SELECT cd_codigo, ROUND(SUM(custo_atual), 2) AS total
FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
WHERE granularidade = 'MES' AND periodo = '202609' AND ccusto = 'TODOS'
GROUP BY cd_codigo;

SELECT CD_CODIGO,
       ROUND(SUM(CUSTO_ATUAL), 2) AS set_2026,
       ROUND(SUM(CUSTO_AA), 2)    AS set_2025,
       ROUND(SUM(CUSTO_ATUAL) / NULLIF(SUM(CUSTO_AA), 0) - 1, 4) AS variacao
FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
WHERE GRANULARIDADE = 'MES' AND PERIODO = '202609' AND CCUSTO = 'TODOS'
GROUP BY CD_CODIGO;