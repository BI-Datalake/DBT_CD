-- =====================================================================
-- APP, parte 4: semantic view para perguntas em linguagem natural (Cortex Analyst).
-- Fora do dbt. Rodar depois que o REFINED existir (o dbt precisa ter criado as duas tabelas abaixo).
-- Porte da SV_CONSUMO_INSUMOS_CD de DOC_AI_DB.LAB para DB_CDS.APP. A produção atual não é alterada.
--
-- O que mudou em relação à produção:
--   * Lê DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD e DB_CDS.REFINED.DIM_CENTRO_CUSTO (tabelas do dbt).
--   * FLAG_CU_AUMENTOU virou FLAG_AUMENTO_CUSTO (aumento do custo unitário acima de 0,5%).
--   * Saiu ORIGEM_FORNECEDOR (a regra da Opção A não tem transferência). O fornecedor é o da última
--     entrada do item no estoque, em todas as unidades.
--   * Entrou FLAG_TOP10_VALOR. Colunas de data da última entrada ficaram de fora de propósito:
--     o vocabulário da área é consumo, nunca compra.
-- =====================================================================
USE ROLE SYSADMIN;
USE DATABASE DB_CDS;
USE SCHEMA APP;

create or replace semantic view DB_CDS.APP.SV_CONSUMO_INSUMOS_CD
	tables (
		DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD primary key (CD_CODIGO,GRANULARIDADE,PERIODO,CCUSTO,COD_PROD) comment='Consumo líquido de insumos por CD, granularidade (MES ou SEMANA), período,
centro de custo e produto, com variações, efeitos, fornecedor e motivo da variação.
Linha com CCUSTO = ''TODOS'' é o total do CD (sem centro de custo específico).
ATENÇÃO: a mesma tabela tem linhas por CC e linhas ''TODOS''. Sempre filtrar um ou outro.
',
		DB_CDS.REFINED.DIM_CENTRO_CUSTO primary key (CD_CODIGO,CCUSTO) comment='Dimensão de centros de custo por CD. Lista fixa (seed), com a linha TODOS (total do CD).'
	)
	relationships (
		FCT_TO_DIM_CC as FCT_CONSUMO_INSUMOS_CD(CD_CODIGO,CCUSTO) references DIM_CENTRO_CUSTO(CD_CODIGO,CCUSTO)
	)
	facts (
		FCT_CONSUMO_INSUMOS_CD.CUSTO_ATUAL as CUSTO_ATUAL with synonyms=('valorização','valor consumido','consumo em R$') comment='Valor consumido no período em R$. Consumo líquido.',
		FCT_CONSUMO_INSUMOS_CD.CUSTO_ANT as CUSTO_ANT with synonyms=('valorização anterior') comment='Valor consumido no período anterior.',
		FCT_CONSUMO_INSUMOS_CD.DELTA_RS as DELTA_RS with synonyms=('variação em R$','diferença em R$') comment='Variação em R$ (CUSTO_ATUAL - CUSTO_ANT).',
		FCT_CONSUMO_INSUMOS_CD.DELTA_PCT as DELTA_PCT with synonyms=('variação percentual','delta %') comment='Variação percentual (decimal). Não somar entre linhas; recalcular a partir das somas.',
		FCT_CONSUMO_INSUMOS_CD.QUANT_ATUAL as QUANT_ATUAL with synonyms=('volumetria','quantidade consumida') comment='Quantidade consumida no período. Não somar entre itens com UM diferente.',
		FCT_CONSUMO_INSUMOS_CD.QUANT_ANT as QUANT_ANT with synonyms=('volumetria anterior') comment='Quantidade consumida no período anterior.',
		FCT_CONSUMO_INSUMOS_CD.QUANT_DELTA_PCT as QUANT_DELTA_PCT comment='Variação % da quantidade. Não somar entre linhas.',
		FCT_CONSUMO_INSUMOS_CD.CUSTO_UNIT as CUSTO_UNIT with synonyms=('custo unitário') comment='Custo unitário no período (valorização dividida pela volumetria). Não somar entre linhas.',
		FCT_CONSUMO_INSUMOS_CD.CUSTO_UNIT_ANT as CUSTO_UNIT_ANT with synonyms=('custo unitário anterior') comment='Custo unitário no período anterior. Não somar.',
		FCT_CONSUMO_INSUMOS_CD.CUSTO_UNIT_DELTA_PCT as CUSTO_UNIT_DELTA_PCT with synonyms=('variação do custo unitário %') comment='Variação % do custo unitário. Não somar.',
		FCT_CONSUMO_INSUMOS_CD.EFEITO_VOLUMETRIA as EFEITO_VOLUMETRIA with synonyms=('efeito de quantidade','impacto da volumetria') comment='Parte da variação explicada pela quantidade (R$).',
		FCT_CONSUMO_INSUMOS_CD.EFEITO_CUSTO_UNIT as EFEITO_CUSTO_UNIT with synonyms=('efeito de custo unitário') comment='Parte da variação explicada pelo custo unitário (R$).',
		FCT_CONSUMO_INSUMOS_CD.CUSTO_ACUM_ANO as CUSTO_ACUM_ANO with synonyms=('acumulado do ano') comment='Acumulado desde janeiro do ano.',
		FCT_CONSUMO_INSUMOS_CD.PARTICIPACAO as PARTICIPACAO with synonyms=('participação no período') comment='Participação no total do período (decimal). Não somar.',
		FCT_CONSUMO_INSUMOS_CD.PARTICIPACAO_ANO as PARTICIPACAO_ANO with synonyms=('participação no ano') comment='Participação no acumulado do ano (decimal). Não somar.',
		FCT_CONSUMO_INSUMOS_CD.CUSTO_AA as CUSTO_AA with synonyms=('valorização no ano anterior','mesmo mês do ano anterior','consumo no ano anterior') comment='Valor consumido no mesmo período do ano anterior (mês contra o mesmo mês; semana contra 52 semanas antes). Zero se não houve consumo; nulo antes do corte dos dados.',
		FCT_CONSUMO_INSUMOS_CD.DELTA_AA_RS as DELTA_AA_RS with synonyms=('variação ano a ano em R$') comment='Variação em R$ contra o mesmo período do ano anterior (CUSTO_ATUAL - CUSTO_AA).',
		FCT_CONSUMO_INSUMOS_CD.DELTA_AA_PCT as DELTA_AA_PCT with synonyms=('variação ano a ano %','tendência anual','crescimento ano a ano') comment='Variação percentual contra o mesmo período do ano anterior (decimal). Nulo sem consumo no ano anterior. Não somar; recalcular a partir das somas.',
		FCT_CONSUMO_INSUMOS_CD.CUSTO_ACUM_ANO_AA as CUSTO_ACUM_ANO_AA with synonyms=('acumulado do ano anterior') comment='Acumulado do ano anterior até o mesmo ponto do ano.',
		FCT_CONSUMO_INSUMOS_CD.DELTA_ACUM_AA_PCT as DELTA_ACUM_AA_PCT comment='Variação % do acumulado do ano contra o acumulado do ano anterior. Não somar.'
	)
	dimensions (
		FCT_CONSUMO_INSUMOS_CD.CD_CODIGO as CD_CODIGO with synonyms=('cd','centro de distribuição','unidade') comment='Código do centro de distribuição: SANTOS, JUNDIAI ou CUIABA.',
		FCT_CONSUMO_INSUMOS_CD.CD_NOME as CD_NOME comment='Nome do CD (ex.: Santos, Jundiaí, Cuiabá).',
		FCT_CONSUMO_INSUMOS_CD.GRANULARIDADE as GRANULARIDADE with synonyms=('frequência','periodicidade') comment='MES ou SEMANA. Sempre filtrar uma única granularidade.',
		FCT_CONSUMO_INSUMOS_CD.PERIODO as PERIODO with synonyms=('mês','semana','data') comment='YYYYMM para mês (ex.: 202609) ou YYYY-MM-DD (segunda-feira) para semana.',
		FCT_CONSUMO_INSUMOS_CD.CCUSTO as CCUSTO with synonyms=('centro de custo','cc') comment='Código do centro de custo. ''TODOS'' = total do CD. Filtrar = ''TODOS'' ou <> ''TODOS'', nunca misturar.',
		FCT_CONSUMO_INSUMOS_CD.CC_DESC as CC_DESC with synonyms=('descrição do centro de custo') comment='Nome descritivo do centro de custo.',
		FCT_CONSUMO_INSUMOS_CD.COD_PROD as COD_PROD with synonyms=('código do produto','código do insumo') comment='Código do produto (insumo) no Protheus.',
		FCT_CONSUMO_INSUMOS_CD.ITEM as ITEM with synonyms=('insumo','produto','material','descrição do produto') comment='Descrição do produto (insumo).',
		FCT_CONSUMO_INSUMOS_CD.UM as UM with synonyms=('unidade de medida') comment='Unidade de medida (UN, CX, PT). Não somar quantidades entre itens com UM diferente.',
		FCT_CONSUMO_INSUMOS_CD.RANK_VALOR as RANK_VALOR with synonyms=('ranking no período') comment='Posição no ranking de maior consumo no período (dentro do CC, ou do CD quando CCUSTO = TODOS).',
		FCT_CONSUMO_INSUMOS_CD.RANK_VALOR_ANO as RANK_VALOR_ANO with synonyms=('ranking no ano') comment='Posição no ranking de maior consumo acumulado do ano.',
		FCT_CONSUMO_INSUMOS_CD.PERIODO_ANO_ANTERIOR as PERIODO_ANO_ANTERIOR comment='Período de comparação do ano anterior (AAAAMM no mês; segunda-feira 52 semanas antes na semana).',
		FCT_CONSUMO_INSUMOS_CD.FLAG_TOP10_VALOR as FLAG_TOP10_VALOR with synonyms=('top 10','10 maiores') comment='TRUE para os 10 itens de maior valorização no período.',
		FCT_CONSUMO_INSUMOS_CD.FORNECEDOR_COD as FORNECEDOR_COD with synonyms=('código do fornecedor') comment='Código e loja do fornecedor da última entrada do item no estoque (todas as unidades). SEM_ENTRADA quando não há.',
		FCT_CONSUMO_INSUMOS_CD.FORNECEDOR_NOME as FORNECEDOR_NOME with synonyms=('fornecedor','nome do fornecedor') comment='Nome reduzido do fornecedor da última entrada do item no estoque.',
		FCT_CONSUMO_INSUMOS_CD.FORNECEDOR_NOME_PERIODO_ANTERIOR as FORNECEDOR_NOME_PERIODO_ANTERIOR with synonyms=('fornecedor anterior') comment='Fornecedor do período anterior.',
		FCT_CONSUMO_INSUMOS_CD.FLAG_TROCA_FORNECEDOR as FLAG_TROCA_FORNECEDOR comment='TRUE quando o fornecedor mudou em relação ao período anterior.',
		FCT_CONSUMO_INSUMOS_CD.FLAG_EXIBIR_FORNECEDOR as FLAG_EXIBIR_FORNECEDOR comment='TRUE quando houve troca de fornecedor E o custo unitário subiu (acima de 0,5%). Só citar fornecedor neste caso.',
		FCT_CONSUMO_INSUMOS_CD.FLAG_CONSUMO_NO_PERIODO as FLAG_CONSUMO_NO_PERIODO comment='TRUE se houve consumo no período. FALSE = linha sem consumo (valor zero).',
		FCT_CONSUMO_INSUMOS_CD.FLAG_AUMENTO_CUSTO as FLAG_AUMENTO_CUSTO comment='TRUE quando o custo unitário subiu mais que o limite mínimo (0,5%).',
		FCT_CONSUMO_INSUMOS_CD.MOTIVO_VARIACAO as MOTIVO_VARIACAO with synonyms=('motivo','causa da variação','classificação') comment='Classificação do motivo da variação:
ITEM_NOVO, SEM_CONSUMO_NO_PERIODO, AJUSTE_DEVOLUCAO (devolução, sem separar volumetria de custo unitário),
TROCA_FORNECEDOR_CUSTO_UNIT, CUSTO_UNITARIO, VOLUMETRIA. NULL quando DELTA_RS = 0.
',
		DIM_CENTRO_CUSTO.CD_CODIGO as CD_CODIGO with synonyms=('cd') comment='Código do CD.',
		DIM_CENTRO_CUSTO.CD_NOME as CD_NOME comment='Nome do CD.',
		DIM_CENTRO_CUSTO.CCUSTO as CCUSTO with synonyms=('centro de custo') comment='Código do centro de custo.',
		DIM_CENTRO_CUSTO.CC_DESC as CC_DESC comment='Descrição do centro de custo.',
		DIM_CENTRO_CUSTO.ATIVO as ATIVO comment='TRUE se o centro de custo está ativo.',
		DIM_CENTRO_CUSTO.REGRA_ORIGEM as REGRA_ORIGEM comment='Origem da linha: SEED (centro de custo da lista), TOTAL_CD (total do CD) ou MEMBRO_PADRAO.'
	)
	metrics (
		FCT_CONSUMO_INSUMOS_CD.VALORIZACAO_TOTAL as SUM(CUSTO_ATUAL) with synonyms=('valor total consumido','consumo total em R$') comment='Soma do valor consumido (valorização) no período.',
		FCT_CONSUMO_INSUMOS_CD.VALORIZACAO_ANTERIOR_TOTAL as SUM(COALESCE(CUSTO_ANT, 0)) with synonyms=('valor total do período anterior') comment='Soma do valor consumido no período anterior.',
		FCT_CONSUMO_INSUMOS_CD.VARIACAO_RS_TOTAL as SUM(DELTA_RS) with synonyms=('variação total em R$') comment='Soma da variação em R$.',
		FCT_CONSUMO_INSUMOS_CD.VARIACAO_PCT_TOTAL as SUM(CUSTO_ATUAL) / NULLIF(SUM(COALESCE(CUSTO_ANT, 0)), 0) - 1 with synonyms=('variação percentual total') comment='Variação percentual total, recalculada a partir das somas.',
		FCT_CONSUMO_INSUMOS_CD.EFEITO_VOLUMETRIA_TOTAL as SUM(EFEITO_VOLUMETRIA) with synonyms=('efeito de quantidade total') comment='Soma do efeito de volumetria.',
		FCT_CONSUMO_INSUMOS_CD.EFEITO_CUSTO_UNIT_TOTAL as SUM(EFEITO_CUSTO_UNIT) with synonyms=('efeito de custo unitário total') comment='Soma do efeito de custo unitário.',
		FCT_CONSUMO_INSUMOS_CD.ACUMULADO_ANO_TOTAL as SUM(CUSTO_ACUM_ANO) with synonyms=('consumo acumulado no ano') comment='Soma do acumulado do ano.',
		FCT_CONSUMO_INSUMOS_CD.VALORIZACAO_ANO_ANTERIOR_TOTAL as SUM(CUSTO_AA) with synonyms=('valor total no mesmo mês do ano anterior') comment='Soma do valor consumido no mesmo período do ano anterior.',
		FCT_CONSUMO_INSUMOS_CD.VARIACAO_ANO_A_ANO_PCT_TOTAL as SUM(CUSTO_ATUAL) / NULLIF(SUM(CUSTO_AA), 0) - 1 with synonyms=('variação percentual ano a ano','tendência anual total') comment='Variação percentual total contra o mesmo período do ano anterior, recalculada a partir das somas.',
		FCT_CONSUMO_INSUMOS_CD.QTD_ITENS_CONSUMIDOS as COUNT(DISTINCT IFF(CUSTO_ATUAL <> 0, COD_PROD, NULL)) with synonyms=('itens consumidos','quantidade de itens') comment='Quantidade de itens distintos com consumo no período.'
	)
	comment='Consumo de insumos dos centros de distribuição (CDs): Santos, Jundiaí e Cuiabá.
Valorização = valor em R$. Volumetria = quantidade consumida.
Custo unitário = valorização dividida pela volumetria.
NUNCA use compra, compras, aquisição ou preço: a área apenas consome os insumos.
Troca de fornecedor é coincidência temporal, não causa da variação.
Cite fornecedor SOMENTE quando FLAG_EXIBIR_FORNECEDOR = true.
'
	ai_sql_generation 'REGRAS OBRIGATÓRIAS PARA GERAÇÃO DE SQL:
1. Sempre filtrar UMA ÚNICA GRANULARIDADE: ''MES'' por padrão; ''SEMANA'' só se a pergunta falar em semana.
2. Para totais do CD ou análise por item no CD: filtrar CCUSTO = ''TODOS''.
   Para quebra por centro de custo: filtrar CCUSTO <> ''TODOS''. NUNCA misturar as duas.
3. Nunca somar DELTA_PCT, QUANT_DELTA_PCT, CUSTO_UNIT, CUSTO_UNIT_ANT, CUSTO_UNIT_DELTA_PCT,
   PARTICIPACAO ou PARTICIPACAO_ANO; para percentuais agregados, recalcular a partir das somas
   (ex.: variação % = SUM(CUSTO_ATUAL) / NULLIF(SUM(CUSTO_ANT), 0) - 1).
4. Não somar QUANT_ATUAL entre itens diferentes: as unidades de medida são diferentes.
5. Vocabulário: consumo, valorização (R$), volumetria (quantidade). NUNCA compra, compras, aquisição, preço.
6. MOTIVO_VARIACAO: VOLUMETRIA (puxada pela quantidade), CUSTO_UNITARIO (puxada pelo custo unitário),
   TROCA_FORNECEDOR_CUSTO_UNIT (coincide com troca de fornecedor), ITEM_NOVO (sem consumo anterior),
   SEM_CONSUMO_NO_PERIODO (consumo zerou), AJUSTE_DEVOLUCAO (devolução, sem separar volumetria de custo unitário).
7. Comparação com o mesmo mês do ano anterior: usar CUSTO_AA e as métricas VALORIZACAO_ANO_ANTERIOR_TOTAL e VARIACAO_ANO_A_ANO_PCT_TOTAL;
   só há comparação a partir de 2026 (o corte dos dados é 202501).
8. Use as métricas (VALORIZACAO_TOTAL, VARIACAO_RS_TOTAL etc.) em vez de somar facts diretamente.
'
	ai_verified_queries (
		VALOR_TOTAL_POR_CD_MES AS (
QUESTION 'Qual o valor total consumido por CD e mês?'
VERIFIED_AT 1796323000
VERIFIED_BY 'Laura e Claude'
ONBOARDING_QUESTION false
SQL 'SELECT CD_CODIGO, PERIODO, SUM(CUSTO_ATUAL) AS VALOR_TOTAL FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD WHERE GRANULARIDADE = ''MES'' AND CCUSTO = ''TODOS'' GROUP BY 1, 2 ORDER BY 2 DESC
'),
		TOP_10_ITENS_POR_CD_MES AS (
QUESTION 'Quais os 10 itens de maior consumo de cada CD no mês?'
VERIFIED_AT 1796323000
VERIFIED_BY 'Laura e Claude'
ONBOARDING_QUESTION false
SQL 'SELECT CD_CODIGO, PERIODO, COD_PROD, ITEM, CUSTO_ATUAL, DELTA_RS, MOTIVO_VARIACAO, FORNECEDOR_NOME, FLAG_TROCA_FORNECEDOR FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD WHERE GRANULARIDADE = ''MES'' AND CCUSTO = ''TODOS'' AND RANK_VALOR <= 10 ORDER BY CD_CODIGO, PERIODO DESC, RANK_VALOR
'),
		ITENS_TROCA_FORNECEDOR_CUSTO_UNIT AS (
QUESTION 'Quais itens tiveram troca de fornecedor com aumento de custo unitário?'
VERIFIED_AT 1796323000
VERIFIED_BY 'Laura e Claude'
ONBOARDING_QUESTION false
SQL 'SELECT CD_CODIGO, PERIODO, COD_PROD, ITEM, DELTA_RS, MOTIVO_VARIACAO, FORNECEDOR_NOME, FORNECEDOR_NOME_PERIODO_ANTERIOR FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD WHERE GRANULARIDADE = ''MES'' AND CCUSTO = ''TODOS'' AND FLAG_EXIBIR_FORNECEDOR ORDER BY ABS(DELTA_RS) DESC
'),
		DISTRIBUICAO_MOTIVOS_VARIACAO AS (
QUESTION 'Qual a distribuição dos motivos de variação por CD?'
VERIFIED_AT 1796323000
VERIFIED_BY 'Laura e Claude'
ONBOARDING_QUESTION false
SQL 'SELECT CD_CODIGO, MOTIVO_VARIACAO, COUNT(*) AS QTD_ITENS, SUM(ABS(DELTA_RS)) AS IMPACTO_RS FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD WHERE GRANULARIDADE = ''MES'' AND CCUSTO = ''TODOS'' AND MOTIVO_VARIACAO IS NOT NULL GROUP BY 1, 2 ORDER BY 1, IMPACTO_RS DESC
'),
		VARIACAO_ANO_A_ANO_POR_CD AS (
QUESTION 'Qual a variação do consumo contra o mesmo mês do ano anterior por CD?'
VERIFIED_AT 1796326500
VERIFIED_BY 'Laura e Claude'
ONBOARDING_QUESTION false
SQL 'SELECT CD_CODIGO, PERIODO, SUM(CUSTO_ATUAL) AS VALOR_TOTAL, SUM(CUSTO_AA) AS VALOR_ANO_ANTERIOR, SUM(CUSTO_ATUAL) / NULLIF(SUM(CUSTO_AA), 0) - 1 AS VARIACAO_ANO_A_ANO FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD WHERE GRANULARIDADE = ''MES'' AND CCUSTO = ''TODOS'' GROUP BY 1, 2 ORDER BY 2 DESC, 1
'),
		VALOR_POR_CENTRO_CUSTO_MES AS (
QUESTION 'Qual o valor consumido por centro de custo em um CD no mês?'
VERIFIED_AT 1796323000
VERIFIED_BY 'Laura e Claude'
ONBOARDING_QUESTION false
SQL 'SELECT CD_CODIGO, PERIODO, CCUSTO, CC_DESC, SUM(CUSTO_ATUAL) AS VALOR_TOTAL, SUM(COALESCE(CUSTO_ANT, 0)) AS VALOR_ANTERIOR, SUM(CUSTO_ATUAL) / NULLIF(SUM(COALESCE(CUSTO_ANT, 0)), 0) - 1 AS VARIACAO_PCT FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD WHERE GRANULARIDADE = ''MES'' AND CCUSTO <> ''TODOS'' GROUP BY 1, 2, 3, 4 ORDER BY CD_CODIGO, VALOR_TOTAL DESC
')
	);

-- Conferência 1: a semantic view deve aparecer.
SHOW SEMANTIC VIEWS LIKE 'SV_CONSUMO_INSUMOS_CD' IN SCHEMA DB_CDS.APP;

-- Conferência 2: a métrica deve dar os totais de referência de 202609 (Santos 15.054,87; Cuiabá 232.872,0x; Jundiaí 202.845,9x).
SELECT * FROM SEMANTIC_VIEW(
    DB_CDS.APP.SV_CONSUMO_INSUMOS_CD
    METRICS FCT_CONSUMO_INSUMOS_CD.VALORIZACAO_TOTAL
    DIMENSIONS FCT_CONSUMO_INSUMOS_CD.CD_CODIGO
    WHERE FCT_CONSUMO_INSUMOS_CD.GRANULARIDADE = 'MES'
      AND FCT_CONSUMO_INSUMOS_CD.PERIODO = '202609'
      AND FCT_CONSUMO_INSUMOS_CD.CCUSTO = 'TODOS'
);
