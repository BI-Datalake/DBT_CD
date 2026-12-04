-- =====================================================================
-- APP, parte 2: procedure do e-mail (HTML + análise por IA) e o lote que roda todos os CDs.
-- Fora do dbt. Rodar depois do 01_funcoes_log_cfg.sql, com SYSADMIN.
-- Porte da SP_RELATORIO_INSUMOS_CD (v5) de DOC_AI_DB.LAB para DB_CDS.APP. A produção atual não é alterada.
--
-- O que mudou em relação à produção:
--   * Lê a tabela dbt DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD (no lugar de VW_CD_INSUMOS_VARIACAO e _ANALISE)
--     e a dimensão DB_CDS.REFINED.DIM_CENTRO_CUSTO (no lugar de DIM_CD_CENTRO_CUSTO).
--   * Fornecedor: última entrada do item (todas as unidades), regra da Opção A; sem transferência.
--   * Δ % do custo unitário em vermelho só quando FLAG_AUMENTO_CUSTO (aumento acima do limite de 0,5%
--     da variável aumento_custo_minimo do dbt), e não mais com qualquer variação > 0.
--   * Legenda do e-mail ajustada à nova regra de fornecedor.
--   * Funções, log e CFG em DB_CDS.APP. Separador do log do lote com CHR(10).
-- Não envia e-mail se P_ENVIAR = FALSE (preview, devolve o HTML). Tasks não são criadas aqui.
-- =====================================================================
USE ROLE SYSADMIN;
USE DATABASE DB_CDS;
USE SCHEMA APP;

CREATE OR REPLACE PROCEDURE DB_CDS.APP.SP_RELATORIO_INSUMOS_CD(
    P_CD VARCHAR,
    P_GRANULARIDADE VARCHAR DEFAULT 'MES',
    P_PERIODO VARCHAR DEFAULT NULL,
    P_ENVIAR BOOLEAN DEFAULT FALSE,
    P_DESTINATARIOS VARCHAR DEFAULT NULL,
    P_MODELO VARCHAR DEFAULT 'claude-sonnet-4-5')
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    v_cd            VARCHAR;
    v_cd_nome       VARCHAR;
    v_dest          VARCHAR;
    v_cfg_ativo     BOOLEAN;
    v_gran          VARCHAR;
    v_mensal        BOOLEAN;
    v_per           VARCHAR;
    v_per_ant       VARCHAR;
    v_per_aa        VARCHAR;
    v_lbl_per       VARCHAR;
    v_lbl_atual     VARCHAR;
    v_lbl_ant       VARCHAR;
    v_lbl_ano       VARCHAR;
    v_lbl_ano_ant   VARCHAR;
    v_nome_per      VARCHAR;
    v_titulo        VARCHAR;
    v_qtd           INTEGER;
    v_qtd_cc        INTEGER;
    v_total         NUMBER(18,2);
    v_total_ant     NUMBER(18,2);
    v_total_ano     NUMBER(18,2);
    v_total_ano_ant NUMBER(18,2);
    v_total_aa      NUMBER(18,2);
    v_top_aa        VARCHAR;
    v_media4        NUMBER(18,2);
    v_sem4_ini      DATE;
    v_sem4_fim      DATE;
    v_sem4_total    NUMBER(18,2);
    v_ef_vol        NUMBER(18,2);
    v_ef_cu         NUMBER(18,2);
    v_ef_outros     NUMBER(18,2);
    v_max           NUMBER(18,2);
    v_max_ano       NUMBER(18,2);
    v_top_a         VARCHAR;
    v_top_b         VARCHAR;
    v_tit_top_a     VARCHAR;
    v_tit_top_b     VARCHAR;
    v_resumo_cc     VARCHAR;
    v_thead         VARCHAR;
    v_blocos        VARCHAR;
    v_dados         VARCHAR;
    v_dados_cc      VARCHAR;
    v_prompt        VARCHAR;
    v_ia_raw        VARCHAR;
    v_ia_resp       VARIANT;
    v_ia_json       VARIANT;
    v_ia_geral      VARCHAR;
    v_ia_sucesso    BOOLEAN DEFAULT FALSE;
    v_ia_erro       VARCHAR;
    v_ia_tokens_p   INTEGER;
    v_ia_tokens_c   INTEGER;
    v_ia_tokens_t   INTEGER;
    v_ia_qtd_cc     INTEGER DEFAULT 0;
    v_limite        NUMBER(18,2);
    v_assunto       VARCHAR;
    v_kpi2          VARCHAR;
    v_logo_url      VARCHAR DEFAULT 'https://cdn.prod.website-files.com/66da0ea8da09c220e4867e7b/6a4bfb72bc945374d92be234_logo-afip-50-anos.svg';
    v_html          VARCHAR;
    c_td            VARCHAR DEFAULT 'padding:4px 6px;text-align:right;white-space:nowrap';
    c_th            VARCHAR DEFAULT 'padding:5px 6px;text-align:right;font-weight:600;white-space:nowrap';
    c_sep           VARCHAR DEFAULT 'border-left:2px solid #EAEAEA';
BEGIN
    v_cd := UPPER(TRIM(P_CD));
    SELECT MAX(CD_NOME) INTO :v_cd_nome FROM DB_CDS.REFINED.DIM_CENTRO_CUSTO WHERE CD_CODIGO = :v_cd;
    IF (v_cd_nome IS NULL) THEN RETURN 'CD inválido: ' || COALESCE(P_CD, 'NULL') || ' (ver DB_CDS.REFINED.DIM_CENTRO_CUSTO)'; END IF;

    /* ---------- Período de referência e rótulos ---------- */
    v_gran   := UPPER(COALESCE(P_GRANULARIDADE, 'MES'));
    v_mensal := (v_gran = 'MES');

    IF (v_mensal) THEN
        v_per         := COALESCE(P_PERIODO, TO_CHAR(DATEADD('month', -1, CURRENT_DATE()), 'YYYYMM'));
        v_per_ant     := TO_CHAR(DATEADD('month', -1, TO_DATE(v_per, 'YYYYMM')), 'YYYYMM');
        v_per_aa      := TO_CHAR(DATEADD('year',  -1, TO_DATE(v_per, 'YYYYMM')), 'YYYYMM');
        v_lbl_per     := DB_CDS.APP.MES_EXTENSO(v_per);
        v_lbl_atual   := LEFT(DB_CDS.APP.MES_EXTENSO(v_per), 3);
        v_lbl_ant     := LEFT(DB_CDS.APP.MES_EXTENSO(v_per_ant), 3);
        v_lbl_ano     := 'Jan–' || v_lbl_atual || '/' || LEFT(v_per, 4);
        v_lbl_ano_ant := 'Jan–' || v_lbl_atual || '/' || LEFT(v_per_aa, 4);
        v_nome_per    := 'mês';
        v_titulo      := 'Consumo mensal de insumos – CD ' || v_cd_nome || '';
        v_limite      := 100;
    ELSE
        v_per         := TO_CHAR(DATE_TRUNC('week', COALESCE(TRY_TO_DATE(P_PERIODO), DATEADD('day', -7, CURRENT_DATE()))), 'YYYY-MM-DD');
        v_per_ant     := TO_CHAR(DATEADD('day', -7, TO_DATE(v_per)), 'YYYY-MM-DD');
        v_lbl_per     := TO_CHAR(TO_DATE(v_per), 'DD/MM') || ' a ' || TO_CHAR(DATEADD('day', 6, TO_DATE(v_per)), 'DD/MM/YYYY');
        v_lbl_atual   := 'Sem. ' || TO_CHAR(TO_DATE(v_per), 'DD/MM');
        v_lbl_ant     := 'Sem. ' || TO_CHAR(TO_DATE(v_per_ant), 'DD/MM');
        v_nome_per    := 'semana';
        v_titulo      := 'Consumo semanal de insumos – CD ' || v_cd_nome || '';
        v_limite      := 50;
    END IF;

    SELECT COUNT(*) INTO :v_qtd
      FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
     WHERE CD_CODIGO = :v_cd AND GRANULARIDADE = :v_gran AND PERIODO = :v_per;
    IF (v_qtd = 0) THEN RETURN 'Sem movimentos para ' || v_gran || ' ' || v_per; END IF;

    /* ---------- Base do período ---------- */
    CREATE OR REPLACE TEMPORARY TABLE DB_CDS.APP.TMP_REL AS
    SELECT * EXCLUDE (CD_CODIGO, CD_NOME) FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD WHERE CD_CODIGO = :v_cd AND 1 = 0;

    INSERT INTO DB_CDS.APP.TMP_REL
    SELECT * EXCLUDE (CD_CODIGO, CD_NOME)
      FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
     WHERE CD_CODIGO = :v_cd AND GRANULARIDADE = :v_gran AND PERIODO = :v_per
       AND (CUSTO_ATUAL <> 0 OR COALESCE(CUSTO_ANT, 0) <> 0 OR (:v_mensal AND (CUSTO_ACUM_ANO <> 0 OR COALESCE(CUSTO_AA, 0) <> 0)));

    /* ---------- Indicadores ---------- */
    SELECT SUM(CUSTO_ATUAL), SUM(COALESCE(CUSTO_ANT, 0)), SUM(CUSTO_ACUM_ANO),
           SUM(EFEITO_VOLUMETRIA), SUM(EFEITO_CUSTO_UNIT),
           MAX(CUSTO_ATUAL), MAX(CUSTO_ACUM_ANO),
           COUNT_IF(CUSTO_ATUAL <> 0 OR COALESCE(CUSTO_ANT, 0) <> 0)
      INTO :v_total, :v_total_ant, :v_total_ano, :v_ef_vol, :v_ef_cu, :v_max, :v_max_ano, :v_qtd
      FROM DB_CDS.APP.TMP_REL WHERE CCUSTO = 'TODOS';

    v_ef_vol    := COALESCE(v_ef_vol, 0);
    v_ef_cu     := COALESCE(v_ef_cu, 0);
    v_ef_outros := (v_total - v_total_ant) - v_ef_vol - v_ef_cu;

    SELECT COUNT(DISTINCT CCUSTO) INTO :v_qtd_cc
      FROM DB_CDS.APP.TMP_REL WHERE CCUSTO <> 'TODOS' AND CUSTO_ATUAL <> 0;

    /* ---------- Tendência ano a ano (só mensal): mesmo mês do ano anterior ---------- */
    v_total_aa := NULL;
    v_top_aa   := NULL;
    IF (v_mensal) THEN
        SELECT SUM(CUSTO_AA) INTO :v_total_aa
          FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
         WHERE CD_CODIGO = :v_cd AND GRANULARIDADE = 'MES' AND PERIODO = :v_per AND CCUSTO = 'TODOS';

        SELECT LISTAGG(
                 '<tr style="border-bottom:1px solid #E2E4E6">'
              || '<td style="padding:5px 6px">' || CC_DESC || ' <span style="color:#5B6670;font-size:10px">CC ' || CCUSTO || '</span></td>'
              || '<td style="' || :c_td || ';color:#5B6670">' || DB_CDS.APP.FMT_BRL(TOT_AA) || '</td>'
              || '<td style="' || :c_td || ';font-weight:600">' || DB_CDS.APP.FMT_BRL(TOT) || '</td>'
              || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_AA) || '">' || DB_CDS.APP.FMT_BRL_SINAL(TOT - TOT_AA) || '</td>'
              || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_AA) || '">' || DB_CDS.APP.FMT_PCT(TOT / NULLIF(TOT_AA, 0) - 1) || '</td>'
              || '</tr>', '')
               WITHIN GROUP (ORDER BY RN)
          INTO :v_top_aa
          FROM (SELECT *, ROW_NUMBER() OVER (ORDER BY ABS(TOT - TOT_AA) DESC) AS RN
                  FROM (SELECT CCUSTO, MAX(CC_DESC) AS CC_DESC, SUM(CUSTO_ATUAL) AS TOT, SUM(CUSTO_AA) AS TOT_AA
                          FROM DB_CDS.APP.TMP_REL WHERE CCUSTO <> 'TODOS' GROUP BY CCUSTO
                        HAVING COUNT_IF(CUSTO_AA IS NULL) = 0 AND ABS(SUM(CUSTO_ATUAL) - SUM(CUSTO_AA)) > 0))
         WHERE RN <= 5;
    END IF;

    IF (v_mensal) THEN
        SELECT SUM(CUSTO_ACUM_ANO) INTO :v_total_ano_ant
          FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
         WHERE CD_CODIGO = :v_cd AND GRANULARIDADE = 'MES' AND PERIODO = :v_per_aa AND CCUSTO = 'TODOS';
        v_kpi2 := '<div style="font-size:10px;color:#5B6670">ACUMULADO NO ANO · ' || v_lbl_ano || '</div>'
               || '<div style="font-size:22px;font-weight:700;margin-top:4px">' || DB_CDS.APP.FMT_BRL(v_total_ano) || '</div>'
               || '<div style="font-size:12px;color:#5B6670">'
               || IFF(v_total_ano_ant IS NULL OR v_total_ano_ant = 0,
                      'sem dados de ' || v_lbl_ano_ant,
                      '<span style="font-weight:700;color:' || DB_CDS.APP.COR_VAR(v_total_ano - v_total_ano_ant) || '">'
                      || DB_CDS.APP.FMT_PCT(v_total_ano / v_total_ano_ant - 1) || '</span> vs ' || v_lbl_ano_ant
                      || ' (' || DB_CDS.APP.FMT_BRL(v_total_ano_ant) || ')')
               || '</div>';
    ELSE
        v_sem4_ini := DATEADD('day', -28, TO_DATE(v_per));
        v_sem4_fim := DATEADD('day',  -7, TO_DATE(v_per));
        SELECT COALESCE(SUM(CUSTO_ATUAL), 0) INTO :v_sem4_total
          FROM DB_CDS.REFINED.FCT_CONSUMO_INSUMOS_CD
         WHERE CD_CODIGO = :v_cd AND GRANULARIDADE = 'SEMANA' AND CCUSTO = 'TODOS'
           AND PERIODO BETWEEN TO_CHAR(:v_sem4_ini, 'YYYY-MM-DD') AND TO_CHAR(:v_sem4_fim, 'YYYY-MM-DD');
        v_media4 := v_sem4_total / 4;
        v_kpi2 := '<div style="font-size:10px;color:#5B6670">MÉDIA DAS 4 SEMANAS ANTERIORES</div>'
               || '<div style="font-size:22px;font-weight:700;margin-top:4px">' || DB_CDS.APP.FMT_BRL(v_media4) || '</div>'
               || '<div style="font-size:12px;color:#5B6670">semana atual '
               || '<span style="font-weight:700;color:' || DB_CDS.APP.COR_VAR(v_total - v_media4) || '">'
               || DB_CDS.APP.FMT_PCT(v_total / NULLIF(v_media4, 0) - 1) || '</span> vs média'
               || ' · semanas de ' || TO_CHAR(v_sem4_ini, 'DD/MM') || ' a ' || TO_CHAR(DATEADD('day', 6, v_sem4_fim), 'DD/MM/YYYY')
               || '</div>';
    END IF;

    /* ---------- Top 10 ---------- */
    SELECT LISTAGG(DB_CDS.APP.HTML_TOP_LINHA(RANK_VALOR, ITEM, COD_PROD, CUSTO_ATUAL, :v_max, PARTICIPACAO, '#FF1A41'), '')
             WITHIN GROUP (ORDER BY RANK_VALOR, ITEM)
      INTO :v_top_a FROM DB_CDS.APP.TMP_REL
     WHERE CCUSTO = 'TODOS' AND CUSTO_ATUAL > 0 AND RANK_VALOR <= IFF(:v_mensal, 10, 5);

    IF (v_mensal) THEN
        SELECT LISTAGG(DB_CDS.APP.HTML_TOP_LINHA(RANK_VALOR_ANO, ITEM, COD_PROD, CUSTO_ACUM_ANO, :v_max_ano, PARTICIPACAO_ANO, '#12212B'), '')
                 WITHIN GROUP (ORDER BY RANK_VALOR_ANO, ITEM)
          INTO :v_top_b FROM DB_CDS.APP.TMP_REL
         WHERE CCUSTO = 'TODOS' AND CUSTO_ACUM_ANO > 0 AND RANK_VALOR_ANO <= 10;
        v_tit_top_a := 'Top 10 de maior consumo no mês <span style="font-weight:400;font-size:11px;color:#5B6670">' || v_lbl_per || '</span>';
        v_tit_top_b := 'Top 10 de maior consumo no ano <span style="font-weight:400;font-size:11px;color:#5B6670">' || v_lbl_ano || '</span>';
    ELSE
        SELECT LISTAGG(DB_CDS.APP.HTML_TOP_LINHA(RANK_VALOR, ITEM, COD_PROD, CUSTO_ATUAL, :v_max, PARTICIPACAO, '#FF1A41'), '')
                 WITHIN GROUP (ORDER BY RANK_VALOR, ITEM)
          INTO :v_top_b FROM DB_CDS.APP.TMP_REL
         WHERE CCUSTO = 'TODOS' AND CUSTO_ATUAL > 0 AND RANK_VALOR BETWEEN 6 AND 10;
        v_tit_top_a := 'Top 10 de maior consumo na semana <span style="font-weight:400;font-size:11px;color:#5B6670">' || v_lbl_per || '</span>';
        v_tit_top_b := '&nbsp;';
    END IF;

    /* ---------- Resumo por centro de custo ---------- */
    SELECT LISTAGG(
             '<tr style="border-bottom:1px solid #E2E4E6">'
          || '<td style="padding:5px 6px">' || CC_DESC || ' <span style="color:#5B6670;font-size:10px">CC ' || CCUSTO || '</span></td>'
          || '<td style="' || :c_td || ';color:#5B6670">' || DB_CDS.APP.FMT_BRL(TOT_ANT) || '</td>'
          || '<td style="' || :c_td || ';font-weight:600">' || DB_CDS.APP.FMT_BRL(TOT) || '</td>'
          || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_ANT) || '">' || DB_CDS.APP.FMT_BRL_SINAL(TOT - TOT_ANT) || '</td>'
          || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_ANT) || '">' || DB_CDS.APP.FMT_PCT(TOT / NULLIF(TOT_ANT, 0) - 1) || '</td>'
          || '<td style="' || :c_td || ';color:#5B6670">'
             || TRANSLATE(TO_CHAR(ROUND(TOT / NULLIF(:v_total, 0) * 100, 1), 'FM990.0'), '.', ',') || '%</td>'
          || IFF(:v_mensal, '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_AA) || '">'
                 || DB_CDS.APP.FMT_PCT(IFF(AA_OK, TOT / NULLIF(TOT_AA, 0) - 1, NULL)) || '</td>', '')
          || IFF(:v_mensal, '<td style="' || :c_td || ';' || :c_sep || '">' || DB_CDS.APP.FMT_BRL(TOT_ANO) || '</td>', '')
          || '</tr>', '')
           WITHIN GROUP (ORDER BY TOT DESC)
      INTO :v_resumo_cc
      FROM (SELECT CCUSTO, MAX(CC_DESC) AS CC_DESC,
                   SUM(CUSTO_ATUAL) AS TOT, SUM(COALESCE(CUSTO_ANT, 0)) AS TOT_ANT, SUM(CUSTO_ACUM_ANO) AS TOT_ANO,
                   SUM(CUSTO_AA) AS TOT_AA, COUNT_IF(CUSTO_AA IS NULL) = 0 AS AA_OK
              FROM DB_CDS.APP.TMP_REL WHERE CCUSTO <> 'TODOS' GROUP BY CCUSTO
             HAVING SUM(CUSTO_ATUAL) <> 0 OR SUM(COALESCE(CUSTO_ANT, 0)) <> 0);

    /* ================================================================
       CHAMADA DE IA: uma única chamada, saída JSON com análise geral + por CC
       ================================================================ */
    CREATE OR REPLACE TEMPORARY TABLE DB_CDS.APP.TMP_ANALISE_CC (CCUSTO VARCHAR, HTML VARCHAR);

    BEGIN
        /* -- Dados gerais (total do CD, top 40 itens por |DELTA_RS|) -- */
        SELECT TO_VARCHAR(OBJECT_CONSTRUCT(
                   'granularidade', :v_nome_per, 'periodo', :v_lbl_per,
                   'valor_total_periodo', :v_total, 'valor_total_periodo_anterior', :v_total_ant,
                   'valor_acumulado_ano', IFF(:v_mensal, :v_total_ano, NULL),
                   'valor_acumulado_mesmo_periodo_ano_anterior', :v_total_ano_ant,
                   'valor_mesmo_mes_ano_anterior', :v_total_aa,
                   'media_4_semanas_anteriores', :v_media4,
                   'efeito_volumetria_total_rs', :v_ef_vol, 'efeito_custo_unitario_total_rs', :v_ef_cu,
                   'variacao_por_itens_consumidos_em_so_um_dos_periodos_rs', :v_ef_outros,
                   'itens', ARRAY_AGG(OBJECT_CONSTRUCT(
                        'item', ITEM, 'codigo', COD_PROD, 'valor', CUSTO_ATUAL, 'valor_anterior', CUSTO_ANT,
                        'delta_valor_rs', DELTA_RS, 'delta_valor_pct', ROUND(DELTA_PCT * 100, 1),
                        'motivo_variacao', MOTIVO_VARIACAO,
                        'flag_exibir_fornecedor', COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE),
                        'fornecedor', IFF(COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE), FORNECEDOR_NOME, NULL),
                        'fornecedor_anterior', IFF(COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE), FORNECEDOR_NOME_PERIODO_ANTERIOR, NULL)))
                     WITHIN GROUP (ORDER BY ABS(DELTA_RS) DESC)))
          INTO :v_dados
          FROM (SELECT * FROM DB_CDS.APP.TMP_REL WHERE CCUSTO = 'TODOS' AND (CUSTO_ATUAL <> 0 OR COALESCE(CUSTO_ANT, 0) <> 0)
                ORDER BY ABS(DELTA_RS) DESC LIMIT 40);

        /* -- Dados por CC: totais sobre TODAS as linhas do CC; RN <= 5 só no array de itens -- */
        WITH BASE AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY CCUSTO ORDER BY ABS(DELTA_RS) DESC) RN
              FROM DB_CDS.APP.TMP_REL WHERE CCUSTO <> 'TODOS' AND (CUSTO_ATUAL <> 0 OR COALESCE(CUSTO_ANT, 0) <> 0)
        ), AA AS (
            SELECT CCUSTO, SUM(CUSTO_AA) AS TOT_AA, COUNT_IF(CUSTO_AA IS NULL) = 0 AS AA_OK
              FROM DB_CDS.APP.TMP_REL WHERE CCUSTO <> 'TODOS' GROUP BY CCUSTO
        ), TOTAIS AS (
            SELECT CCUSTO, MAX(CC_DESC) CC_DESC,
                   SUM(CUSTO_ATUAL) TOT, SUM(COALESCE(CUSTO_ANT, 0)) TOT_ANT,
                   SUM(EFEITO_VOLUMETRIA) EF_VOL, SUM(EFEITO_CUSTO_UNIT) EF_CU,
                   (ABS(SUM(CUSTO_ATUAL) - SUM(COALESCE(CUSTO_ANT, 0))) >= :v_limite
                    OR BOOLOR_AGG(COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE))) AS ELEGIVEL
              FROM BASE GROUP BY CCUSTO
        ), ITENS AS (
            SELECT CCUSTO,
                   ARRAY_AGG(OBJECT_CONSTRUCT(
                       'item', ITEM, 'codigo', COD_PROD, 'delta_valor_rs', DELTA_RS,
                       'motivo_variacao', MOTIVO_VARIACAO,
                       'flag_exibir_fornecedor', COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE),
                       'fornecedor', IFF(COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE), FORNECEDOR_NOME, NULL),
                       'fornecedor_anterior', IFF(COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE), FORNECEDOR_NOME_PERIODO_ANTERIOR, NULL)))
                     WITHIN GROUP (ORDER BY ABS(DELTA_RS) DESC) AS ITENS_JSON
              FROM BASE WHERE RN <= 5 GROUP BY CCUSTO
        )
        SELECT TO_VARCHAR(ARRAY_AGG(OBJECT_CONSTRUCT(
                   'codigo_cc', T.CCUSTO, 'centro_custo', T.CC_DESC,
                   'valor', T.TOT, 'valor_anterior', T.TOT_ANT, 'delta_rs', ROUND(T.TOT - T.TOT_ANT, 2),
                   'efeito_volumetria_rs', T.EF_VOL, 'efeito_custo_unitario_rs', T.EF_CU,
                   'participacao_cd_pct', ROUND(T.TOT / NULLIF(:v_total, 0) * 100, 1),
                   'valor_mesmo_mes_ano_anterior', IFF(:v_mensal AND AA.AA_OK, AA.TOT_AA, NULL),
                   'delta_ano_anterior_pct', IFF(:v_mensal AND AA.AA_OK, ROUND((T.TOT / NULLIF(AA.TOT_AA, 0) - 1) * 100, 1), NULL),
                   'elegivel_ia', T.ELEGIVEL,
                   'itens', IFF(T.ELEGIVEL, I.ITENS_JSON, NULL)))
                 WITHIN GROUP (ORDER BY ABS(T.TOT - T.TOT_ANT) DESC))
          INTO :v_dados_cc
          FROM TOTAIS T LEFT JOIN ITENS I ON I.CCUSTO = T.CCUSTO LEFT JOIN AA ON AA.CCUSTO = T.CCUSTO;

        SELECT COUNT_IF(ELEGIVEL) INTO :v_ia_qtd_cc
          FROM (SELECT CCUSTO, (ABS(SUM(CUSTO_ATUAL) - SUM(COALESCE(CUSTO_ANT, 0))) >= :v_limite
                                OR BOOLOR_AGG(COALESCE(FLAG_EXIBIR_FORNECEDOR, FALSE))) ELEGIVEL
                  FROM DB_CDS.APP.TMP_REL WHERE CCUSTO <> 'TODOS' GROUP BY CCUSTO);

        /* -- Prompt -- */
        v_prompt :=
            'Você é analista de custos de um laboratório. Analise o CONSUMO de insumos do CD ' || v_cd_nome
         || ' na ' || IFF(v_mensal, 'mês', 'semana') || ' de referência (' || v_lbl_per || '). '
         || 'Responda SOMENTE com JSON válido, sem cercas de código, sem explicação fora do JSON. '
         || 'Schema: {"geral": ["<li>...</li>", ...], "centros_custo": [{"codigo_cc": "XXXXXXXX", "topicos": ["<li>...</li>", ...]}, ...]} '
         || 'REGRAS GERAIS: '
         || '- Vocabulário: consumo, valorização (R$), volumetria (quantidade), custo unitário. '
         || 'NUNCA use compra, compras, comprar, comprado, aquisição ou preço. '
         || '- Para explicar variações, use SOMENTE motivo_variacao: '
         || 'VOLUMETRIA = puxada pela quantidade consumida; '
         || 'CUSTO_UNITARIO = puxada pelo custo unitário (mesmo fornecedor); '
         || 'TROCA_FORNECEDOR_CUSTO_UNIT = custo unitário subiu e coincide com troca de fornecedor; '
         || 'ITEM_NOVO = sem consumo no período anterior; '
         || 'SEM_CONSUMO_NO_PERIODO = consumo zerou; '
         || 'AJUSTE_DEVOLUCAO = variação ligada a devolução. '
         || '- Cite fornecedor SOMENTE quando flag_exibir_fornecedor = true, na forma '
         || '"coincide com troca de fornecedor (de X para Y)", sem afirmar causa. '
         || '- Ignore variações menores que R$ ' || v_limite::VARCHAR || '. '
         || 'Não invente causas nem números. Não mencione exames. Sem recomendações. '
         || '- HTML: só <li> e <b> (em nomes de itens, CCs e total). Números brasileiros (R$ 1.234,56; 12,5%). '
         || '- Comparação com o mesmo mês do ano anterior: quando existir valor_mesmo_mes_ano_anterior ou delta_ano_anterior_pct, '
         || 'cite no bloco geral (CD) e nos CCs com |delta_ano_anterior_pct| >= 20. Não atribua causa à variação ano a ano. '
         || 'BLOCO "geral" (até 5 tópicos, 18 palavras cada): '
         || '(a) total e variação (volumetria ou custo unitário); '
         || IFF(v_mensal, 'acumulado do ano vs ano anterior e mês vs mesmo mês do ano anterior; ', 'vs média 4 semanas anteriores; ')
         || '(b) CCs que concentram a variação; '
         || '(c) itens de maior impacto no CD; '
         || '(d) pontos de atenção (trocas de fornecedor com aumento de CU, aumentos >= 30% relevantes em R$, itens novos de valor alto). '
         || 'Não repetir o que já foi dito nos CCs; consolidar. '
         || 'BLOCO "centros_custo": gerar para TODOS os CCs com elegivel_ia = true (um objeto por CC, sem omitir nenhum) '
         || 'e nenhum para elegivel_ia = false. '
         || 'Até 2 tópicos por CC, 18 palavras cada: '
         || '(1) valor do CC e variação, se veio de volumetria ou custo unitário; '
         || '(2) item que mais puxou a variação e o motivo (se houver troca de fornecedor, item novo ou consumo zerado relevante, citar aqui). '
         || 'JSON geral (total do CD, até 40 itens): ' || v_dados
         || ' JSON por CC: ' || COALESCE(v_dados_cc, '[]');

        /* -- Chamada AI_COMPLETE com show_details: texto em choices[0].messages, tokens em usage -- */
        SELECT AI_COMPLETE(
            model            => :P_MODELO,
            prompt           => :v_prompt,
            model_parameters => {'temperature': 0, 'max_tokens': 8192},
            show_details     => TRUE
        ) INTO :v_ia_resp;
        v_ia_tokens_p := v_ia_resp:usage:prompt_tokens::INTEGER;
        v_ia_tokens_c := v_ia_resp:usage:completion_tokens::INTEGER;
        v_ia_tokens_t := v_ia_resp:usage:total_tokens::INTEGER;
        v_ia_raw      := v_ia_resp:choices[0]:messages::VARCHAR;
        v_ia_raw := REGEXP_REPLACE(TRIM(v_ia_raw), '```(json)?', '');
        -- Extrair somente o JSON entre o primeiro { e o último }
        IF (POSITION('{' IN v_ia_raw) > 0) THEN
            v_ia_raw := SUBSTR(v_ia_raw, POSITION('{' IN v_ia_raw));
            v_ia_raw := SUBSTR(v_ia_raw, 1, LENGTH(v_ia_raw) - POSITION('}' IN REVERSE(v_ia_raw)) + 1);
        END IF;
        v_ia_raw := TRIM(v_ia_raw);
        v_ia_json := TRY_PARSE_JSON(v_ia_raw);

        IF (v_ia_json IS NULL) THEN
            v_ia_erro := 'JSON inválido retornado pela IA (' || COALESCE(v_ia_tokens_c::VARCHAR, '?') || ' tokens de saída): '
                      || LEFT(COALESCE(v_ia_raw, 'NULL'), 200);
        ELSE
            v_ia_sucesso := TRUE;
            IF (v_ia_tokens_c >= 8192) THEN v_ia_erro := 'Aviso: resposta atingiu max_tokens (8192)'; END IF;
            /* Análise geral */
            SELECT ARRAY_TO_STRING(ARRAY_AGG(VALUE::VARCHAR), '')
              INTO :v_ia_geral
              FROM TABLE(FLATTEN(INPUT => :v_ia_json, PATH => 'geral'));
            /* Análise por CC -> tabela temporária */
            INSERT INTO DB_CDS.APP.TMP_ANALISE_CC (CCUSTO, HTML)
            SELECT CCUSTO, LISTAGG(TOPICO, '') WITHIN GROUP (ORDER BY IDX) AS HTML
            FROM (
                SELECT F.VALUE:codigo_cc::VARCHAR AS CCUSTO, F2.INDEX IDX, F2.VALUE::VARCHAR AS TOPICO
                FROM TABLE(FLATTEN(INPUT => :v_ia_json, PATH => 'centros_custo')) F,
                     TABLE(FLATTEN(INPUT => F.VALUE, PATH => 'topicos')) F2
            ) GROUP BY CCUSTO;
        END IF;
    EXCEPTION
        WHEN OTHER THEN
            v_ia_sucesso := FALSE;
            v_ia_erro := SQLERRM;
            v_ia_geral := NULL;
    END;

    /* -- Sem usage (falha na chamada): registra ao menos os tokens do prompt -- */
    IF (v_ia_tokens_p IS NULL AND v_prompt IS NOT NULL) THEN
        BEGIN
            v_ia_tokens_p := AI_COUNT_TOKENS('ai_complete', P_MODELO, v_prompt);
        EXCEPTION
            WHEN OTHER THEN v_ia_tokens_p := NULL;
        END;
    END IF;

    /* -- Log de consumo da IA -- */
    INSERT INTO DB_CDS.APP.LOG_RELATORIO_INSUMOS_IA
        (DT_EXECUCAO, CD_CODIGO, GRANULARIDADE, PERIODO, MODELO, QTD_CC_ANALISADOS,
         PROMPT_TOKENS, COMPLETION_TOKENS, TOTAL_TOKENS, SUCESSO, ERRO)
    VALUES (CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, :v_cd, :v_gran, :v_per, :P_MODELO, :v_ia_qtd_cc,
            :v_ia_tokens_p, :v_ia_tokens_c, :v_ia_tokens_t, :v_ia_sucesso, :v_ia_erro);

    /* ---------- Cabeçalho da tabela de itens ---------- */
    v_thead :=
       '<tr style="background:#12212B;color:#ffffff;font-size:10px">'
    || '<th colspan="2"></th>'
    || '<th colspan="3" style="padding:4px 6px;border-left:2px solid #ffffff">VOLUMETRIA (QTD)</th>'
    || '<th colspan="4" style="padding:4px 6px;border-left:2px solid #ffffff">VALORIZAÇÃO (R$)</th>'
    || '<th colspan="2" style="padding:4px 6px;border-left:2px solid #ffffff">CUSTO UNITÁRIO</th>'
    || IFF(v_mensal, '<th colspan="2" style="padding:4px 6px;border-left:2px solid #ffffff">ANO</th>', '')
    || '</tr>'
    || '<tr style="background:#12212B;color:#ffffff">'
    || '<th style="' || c_th || ';text-align:left">Insumo (A–Z)</th>'
    || '<th style="' || c_th || ';text-align:center">UM</th>'
    || '<th style="' || c_th || ';border-left:2px solid #ffffff">' || v_lbl_ant || '</th>'
    || '<th style="' || c_th || '">' || v_lbl_atual || '</th>'
    || '<th style="' || c_th || '">Δ %</th>'
    || '<th style="' || c_th || ';border-left:2px solid #ffffff">' || v_lbl_ant || '</th>'
    || '<th style="' || c_th || '">' || v_lbl_atual || '</th>'
    || '<th style="' || c_th || '">Δ R$</th>'
    || '<th style="' || c_th || '">Δ %</th>'
    || '<th style="' || c_th || ';border-left:2px solid #ffffff">' || v_lbl_atual || '</th>'
    || '<th style="' || c_th || '">Δ %</th>'
    || IFF(v_mensal, '<th style="' || c_th || ';border-left:2px solid #ffffff">Acumulado</th>', '')
    || IFF(v_mensal, '<th style="' || c_th || '">Δ % mês a/a</th>', '')
    || '</tr>';

    /* ---------- Blocos por centro de custo (com análise por CC após subtotal) ---------- */
    SELECT LISTAGG(
             '<tr><td style="padding:14px 20px 2px">'
          || '<table width="100%" cellpadding="0" cellspacing="0"><tr>'
          || '<td style="background:#F6F6F6;border-left:4px solid #FF1A41;padding:7px 12px">'
             || '<span style="font-size:13px;font-weight:700">' || CC_DESC || '</span>'
             || ' <span style="font-size:11px;color:#5B6670">CC ' || CCUSTO || '</span></td>'
          || '<td align="right" style="background:#F6F6F6;padding:7px 12px;font-size:12px;white-space:nowrap">'
             || :v_lbl_atual || ': <b>' || DB_CDS.APP.FMT_BRL(TOT) || '</b> '
             || '<span style="color:' || DB_CDS.APP.COR_VAR(TOT - TOT_ANT) || '">(' || DB_CDS.APP.FMT_PCT(TOT / NULLIF(TOT_ANT, 0) - 1) || ' vs ' || :v_lbl_ant || ')</span></td>'
          || '</tr></table>'
          || '<table width="100%" cellpadding="0" cellspacing="0" style="font-size:11.5px;border-collapse:collapse;margin-top:4px">'
          || :v_thead || LINHAS
          || '<tr style="background:#EAEAEA;font-weight:700">'
          || '<td style="padding:6px" colspan="5">Subtotal ' || CC_DESC || '</td>'
          || '<td style="' || :c_td || ';' || :c_sep || '">' || DB_CDS.APP.FMT_BRL(TOT_ANT) || '</td>'
          || '<td style="' || :c_td || '">' || DB_CDS.APP.FMT_BRL(TOT) || '</td>'
          || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_ANT) || '">' || DB_CDS.APP.FMT_BRL_SINAL(TOT - TOT_ANT) || '</td>'
          || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_ANT) || '">' || DB_CDS.APP.FMT_PCT(TOT / NULLIF(TOT_ANT, 0) - 1) || '</td>'
          || '<td colspan="2" style="' || :c_sep || '"></td>'
          || IFF(:v_mensal, '<td style="' || :c_td || ';' || :c_sep || '">' || DB_CDS.APP.FMT_BRL(TOT_ANO) || '</td>', '')
          || IFF(:v_mensal, '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(TOT - TOT_AA) || '">'
                 || DB_CDS.APP.FMT_PCT(IFF(AA_OK, TOT / NULLIF(TOT_AA, 0) - 1, NULL)) || '</td>', '')
          || '</tr></table>'
          -- Análise do CC (IA ou texto fixo)
          || '<div style="border-left:3px solid #FF1A41;background:#F6F6F6;padding:6px 12px;font-size:12px;margin:4px 0 0 0">'
          || IFF(ANALISE_CC IS NOT NULL,
                '<b>Análise do centro de custo</b> <span style="color:#5B6670;font-size:10.5px">· gerada por IA</span>'
                || '<ul style="margin:2px 0 0;padding-left:18px;line-height:1.5">' || ANALISE_CC || '</ul>',
                IFF(ELEGIVEL,
                    '<span style="color:#5B6670">Análise não disponível para este centro de custo.</span>',
                    '<span style="color:#5B6670">Sem variação relevante no período.</span>'))
          || '</div></td></tr>', '')
           WITHIN GROUP (ORDER BY TOT DESC)
      INTO :v_blocos
      FROM (
            SELECT R.CCUSTO, MAX(R.CC_DESC) AS CC_DESC,
                   SUM(R.CUSTO_ATUAL) AS TOT, SUM(COALESCE(R.CUSTO_ANT, 0)) AS TOT_ANT, SUM(R.CUSTO_ACUM_ANO) AS TOT_ANO,
                   SUM(R.CUSTO_AA) AS TOT_AA, COUNT_IF(R.CUSTO_AA IS NULL) = 0 AS AA_OK,
                   MAX(A.HTML) AS ANALISE_CC,
                   (ABS(SUM(R.CUSTO_ATUAL) - SUM(COALESCE(R.CUSTO_ANT, 0))) >= :v_limite
                    OR BOOLOR_AGG(COALESCE(R.FLAG_EXIBIR_FORNECEDOR, FALSE))) AS ELEGIVEL,
                   LISTAGG(
                     IFF(R.CUSTO_ATUAL <> 0 OR COALESCE(R.CUSTO_ANT, 0) <> 0,
                         '<tr style="border-bottom:1px solid #E2E4E6;'
                      || IFF(R.RANK_VALOR <= 10 AND R.CUSTO_ATUAL > 0, 'background:#FFF4F6', '') || '">'
                       || '<td style="padding:4px 6px">'
                          || R.ITEM || ' <span style="font-size:10px;color:#5B6670">' || R.COD_PROD || '</span>'
                          || IFF(COALESCE(R.FLAG_EXIBIR_FORNECEDOR, FALSE),
                                 '<br><span style="font-size:10px;color:#C8102E;font-weight:700">'
                              || 'Fornecedor: ' || R.FORNECEDOR_NOME
                              || ' (antes: ' || COALESCE(R.FORNECEDOR_NOME_PERIODO_ANTERIOR, '?') || ')'
                              || '</span>', '')
                          || '</td>'
                      || '<td style="padding:4px 6px;text-align:center;color:#5B6670">' || COALESCE(R.UM, '') || '</td>'
                      || '<td style="' || :c_td || ';color:#5B6670;' || :c_sep || '">' || DB_CDS.APP.FMT_QTD(COALESCE(R.QUANT_ANT, 0)) || '</td>'
                      || '<td style="' || :c_td || ';font-weight:600">' || DB_CDS.APP.FMT_QTD(R.QUANT_ATUAL) || '</td>'
                      || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(R.QUANT_DELTA_PCT) || '">' || DB_CDS.APP.FMT_PCT(R.QUANT_DELTA_PCT) || '</td>'
                      || '<td style="' || :c_td || ';color:#5B6670;' || :c_sep || '">' || DB_CDS.APP.FMT_BRL(COALESCE(R.CUSTO_ANT, 0)) || '</td>'
                      || '<td style="' || :c_td || ';font-weight:600">' || DB_CDS.APP.FMT_BRL(R.CUSTO_ATUAL) || '</td>'
                      || '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(R.DELTA_RS) || '">' || DB_CDS.APP.FMT_BRL_SINAL(R.DELTA_RS) || '</td>'
                      || '<td style="' || :c_td || ';'
                         || CASE WHEN R.DELTA_PCT >=  0.30 THEN 'background:#FFE3E8;color:#C8102E;font-weight:700'
                                 WHEN R.DELTA_PCT <= -0.30 THEN 'background:#E3F4E6;color:#2A7A3A;font-weight:700'
                                 WHEN R.DELTA_PCT IS NULL  THEN 'color:#5B6670'
                                 ELSE '' END
                         || '">' || DB_CDS.APP.FMT_PCT(R.DELTA_PCT) || '</td>'
                      || '<td style="' || :c_td || ';' || :c_sep || '">' || DB_CDS.APP.FMT_BRL(R.CUSTO_UNIT) || '</td>'
                      || '<td style="' || :c_td || ';' || IFF(R.FLAG_AUMENTO_CUSTO, 'color:#C8102E;font-weight:700', 'color:#5B6670') || '">' || DB_CDS.APP.FMT_PCT(R.CUSTO_UNIT_DELTA_PCT) || '</td>'
                      || IFF(:v_mensal, '<td style="' || :c_td || ';' || :c_sep || '">' || DB_CDS.APP.FMT_BRL(R.CUSTO_ACUM_ANO) || '</td>', '')
                      || IFF(:v_mensal, '<td style="' || :c_td || ';color:' || DB_CDS.APP.COR_VAR(R.DELTA_AA_PCT) || '">' || DB_CDS.APP.FMT_PCT(R.DELTA_AA_PCT) || '</td>', '')
                      || '</tr>',
                         NULL), '')
                     WITHIN GROUP (ORDER BY R.ITEM, R.COD_PROD) AS LINHAS
              FROM DB_CDS.APP.TMP_REL R
              LEFT JOIN DB_CDS.APP.TMP_ANALISE_CC A ON A.CCUSTO = R.CCUSTO
             WHERE R.CCUSTO <> 'TODOS'
             GROUP BY R.CCUSTO
            HAVING SUM(R.CUSTO_ATUAL) <> 0 OR SUM(COALESCE(R.CUSTO_ANT, 0)) <> 0
           );

    /* ---------- Montagem do e-mail ---------- */
    v_assunto := '[Insumos CD ' || v_cd_nome || '] Consumo ' || IFF(v_mensal, 'mensal', 'semanal') || ' - ' || v_lbl_per || ' · '
              || DB_CDS.APP.FMT_BRL(v_total) || ' (' || DB_CDS.APP.FMT_PCT(v_total / NULLIF(v_total_ant, 0) - 1)
              || ' vs ' || IFF(v_mensal, 'mês anterior', 'semana anterior') || ')';

    v_html :=
       '<html><body style="margin:0;background:#EAEAEA;font-family:Segoe UI,Arial,sans-serif;color:#12212B">'
    || '<table width="100%" cellpadding="0" cellspacing="0" style="background:#EAEAEA"><tr><td style="padding:12px">'
    || '<table width="100%" cellpadding="0" cellspacing="0" style="background:#ffffff">'
    -- Cabeçalho
    || '<tr><td style="padding:16px 20px 12px;border-bottom:4px solid #FF1A41">'
    || '<table width="100%" cellpadding="0" cellspacing="0"><tr>'
    || '<td valign="middle">'
       || IFF(v_logo_url IS NULL, '',
              '<img src="' || v_logo_url || '" width="140" alt="afip" style="display:block;border:0;height:auto">')
       || '</td>'
    || '<td valign="middle" align="right">'
    || '<div style="font-size:10.5px;color:#5B6670;letter-spacing:.06em">RELATÓRIO AUTOMÁTICO DE CONSUMO</div>'
    || '<div style="font-size:19px;font-weight:700;margin-top:2px">' || v_titulo || '</div>'
    || '<div style="font-size:13px;color:#FF1A41;font-weight:700;margin-top:2px">'
       || IFF(v_mensal, '', 'Semana de ') || v_lbl_per || '</div>'
    || '</td></tr></table></td></tr>'
    -- Indicadores
    || '<tr><td style="padding:10px 14px 4px;background:#F6F6F6"><table width="100%" cellpadding="0" cellspacing="0"><tr>'
    || '<td width="50%" valign="top" style="padding:5px 6px"><div style="border-top:3px solid #FF1A41;background:#ffffff;padding:12px 16px">'
       || '<div style="font-size:10px;color:#5B6670">VALOR CONSUMIDO ' || IFF(v_mensal, 'NO MÊS', 'NA SEMANA') || '</div>'
       || '<div style="font-size:22px;font-weight:700;margin-top:4px">' || DB_CDS.APP.FMT_BRL(v_total) || '</div>'
       || '<div style="font-size:12px;color:#5B6670">'
          || '<span style="font-weight:700;color:' || DB_CDS.APP.COR_VAR(v_total - v_total_ant) || '">' || DB_CDS.APP.FMT_PCT(v_total / NULLIF(v_total_ant, 0) - 1) || '</span>'
          || ' vs ' || v_lbl_ant || ' (' || DB_CDS.APP.FMT_BRL(v_total_ant) || ') · ' || v_qtd || ' itens em ' || v_qtd_cc || ' centros de custo</div>'
          || IFF(v_mensal,
                 '<div style="font-size:12px;color:#5B6670;margin-top:2px"><span style="font-weight:700;color:' || DB_CDS.APP.COR_VAR(v_total - v_total_aa) || '">'
                 || DB_CDS.APP.FMT_PCT(v_total / NULLIF(v_total_aa, 0) - 1) || '</span> vs ' || v_lbl_atual || '/' || LEFT(v_per_aa, 4)
                 || ' (' || DB_CDS.APP.FMT_BRL(v_total_aa) || ')</div>', '')
          || '</div></td>'
    || '<td width="50%" valign="top" style="padding:5px 6px"><div style="border-top:3px solid #12212B;background:#ffffff;padding:12px 16px">'
       || v_kpi2 || '</div></td>'
    || '</tr></table></td></tr>'
    -- Top 10
    || '<tr><td style="padding:12px 20px 4px"><table width="100%" cellpadding="0" cellspacing="0"><tr>'
    || '<td width="50%" valign="top" style="padding-right:10px">'
       || '<div style="font-size:13px;font-weight:700;margin-bottom:4px">' || v_tit_top_a || '</div>'
       || '<table width="100%" cellpadding="0" cellspacing="0" style="font-size:12px;border-collapse:collapse">' || COALESCE(v_top_a, '') || '</table></td>'
    || '<td width="50%" valign="top" style="padding-left:10px;border-left:1px solid #E2E4E6">'
       || '<div style="font-size:13px;font-weight:700;margin-bottom:4px">' || v_tit_top_b || '</div>'
       || '<table width="100%" cellpadding="0" cellspacing="0" style="font-size:12px;border-collapse:collapse">' || COALESCE(v_top_b, '') || '</table></td>'
    || '</tr></table></td></tr>'
    -- Resumo por CC
    || '<tr><td style="padding:14px 20px 4px">'
    || '<div style="font-size:13px;font-weight:700;margin:0 0 6px">Resumo por centro de custo '
       || '<span style="font-weight:400;font-size:11px;color:#5B6670">(ordenado pelo valor do período)</span></div>'
    || '<table width="100%" cellpadding="0" cellspacing="0" style="font-size:11.5px;border-collapse:collapse">'
    || '<tr style="background:#12212B;color:#ffffff">'
       || '<th style="' || c_th || ';text-align:left">Centro de custo</th>'
       || '<th style="' || c_th || '">' || v_lbl_ant || '</th>'
       || '<th style="' || c_th || '">' || v_lbl_atual || '</th>'
       || '<th style="' || c_th || '">Δ R$</th>'
       || '<th style="' || c_th || '">Δ %</th>'
       || '<th style="' || c_th || '">Participação</th>'
       || IFF(v_mensal, '<th style="' || c_th || '">Δ % a/a</th>', '')
       || IFF(v_mensal, '<th style="' || c_th || ';border-left:2px solid #ffffff">Acumulado ano</th>', '')
    || '</tr>'
    || COALESCE(v_resumo_cc, '')
    || '<tr style="background:#12212B;color:#ffffff;font-weight:700">'
       || '<td style="padding:6px">Total CD ' || v_cd_nome || '</td>'
       || '<td style="' || c_td || '">' || DB_CDS.APP.FMT_BRL(v_total_ant) || '</td>'
       || '<td style="' || c_td || '">' || DB_CDS.APP.FMT_BRL(v_total) || '</td>'
       || '<td style="' || c_td || '">' || DB_CDS.APP.FMT_BRL_SINAL(v_total - v_total_ant) || '</td>'
       || '<td style="' || c_td || '">' || DB_CDS.APP.FMT_PCT(v_total / NULLIF(v_total_ant, 0) - 1) || '</td>'
       || '<td style="' || c_td || '">100,0%</td>'
       || IFF(v_mensal, '<td style="' || c_td || '">' || DB_CDS.APP.FMT_PCT(v_total / NULLIF(v_total_aa, 0) - 1) || '</td>', '')
       || IFF(v_mensal, '<td style="' || c_td || ';border-left:2px solid #ffffff">' || DB_CDS.APP.FMT_BRL(v_total_ano) || '</td>', '')
    || '</tr></table></td></tr>'
    -- Centros de custo com maior variação contra o mesmo mês do ano anterior (só mensal)
    || IFF(v_mensal AND v_top_aa IS NOT NULL,
        '<tr><td style="padding:14px 20px 4px"><div style="font-size:13px;font-weight:700;margin:0 0 6px">'
        || 'Centros de custo com maior variação contra o mesmo mês do ano anterior '
        || '<span style="font-weight:400;font-size:11px;color:#5B6670">(' || v_lbl_atual || '/' || LEFT(v_per_aa, 4) || ' → '
        || v_lbl_atual || '/' || LEFT(v_per, 4) || ', 5 maiores em R$)</span></div>'
        || '<table width="100%" cellpadding="0" cellspacing="0" style="font-size:11.5px;border-collapse:collapse">'
        || '<tr style="background:#12212B;color:#ffffff">'
        || '<th style="' || c_th || ';text-align:left">Centro de custo</th>'
        || '<th style="' || c_th || '">' || v_lbl_atual || '/' || LEFT(v_per_aa, 4) || '</th>'
        || '<th style="' || c_th || '">' || v_lbl_atual || '/' || LEFT(v_per, 4) || '</th>'
        || '<th style="' || c_th || '">Δ R$</th>'
        || '<th style="' || c_th || '">Δ %</th></tr>'
        || v_top_aa || '</table></td></tr>', '')
    -- Detalhe por CC
    || '<tr><td style="padding:16px 20px 0"><div style="font-size:13px;font-weight:700">Detalhe por centro de custo '
       || '<span style="font-weight:400;font-size:11px;color:#5B6670">itens em ordem alfabética · '
       || '<span style="background:#FFF4F6;border:1px solid #F3C2CB;font-size:9.5px">&nbsp;&nbsp;&nbsp;&nbsp;</span>'
       || ' fundo rosado = top 10 de maior consumo do centro de custo</span></div></td></tr>'
    || COALESCE(v_blocos, '')
    || '<tr><td style="padding:6px 20px 0;font-size:10.5px;color:#5B6670">Vermelho: aumento · Verde: redução · '
       || 'Destaque no Δ % de valor: variação ≥ 30% · n/a: sem consumo no período anterior · '
       || 'Custo unitário = valor ÷ quantidade consumida no período · '
       || 'Δ % a/a = contra o mesmo mês do ano anterior (n/a sem consumo no ano anterior) · '
       || '<span style="color:#C8102E;font-weight:700">Δ % custo unitário em vermelho = aumento acima de 0,5%</span> · '
       || '<span style="color:#C8102E;font-weight:700">Fornecedor: X (antes: Y)</span> = troca de fornecedor '
       || 'com aumento de custo unitário (pela última entrada do item no estoque, em todas as unidades).</td></tr>'
    -- Análise geral do CD
    || '<tr><td style="padding:14px 20px 16px"><div style="border-left:4px solid #FF1A41;background:#F6F6F6;padding:10px 14px">'
    || '<div style="font-size:13px;font-weight:700;margin-bottom:4px">Análise geral do CD ' || v_cd_nome || ' '
       || '<span style="font-weight:400;color:#5B6670;font-size:11px">· gerada por IA</span></div>'
    || IFF(v_ia_sucesso,
           '<ul style="margin:0;padding-left:18px;font-size:12.5px;line-height:1.6">' || COALESCE(v_ia_geral, '') || '</ul>',
           '<p style="color:#5B6670;font-size:12px;margin:4px 0 0">Análise por IA indisponível nesta execução.</p>')
    || '</div></td></tr>'
    -- Rodapé
    || '<tr><td style="padding:12px 20px;background:#12212B;font-size:10.5px;color:#C9CFD4">'
    || 'E-mail automático · Arquitetura de Dados e Soluções – AFIP · Fonte: Protheus (SD3, consumo líquido de devoluções; '
    || 'fornecedor: SD1/SA2, última entrada do item no estoque) · Gerado em '
       || TO_CHAR(CONVERT_TIMEZONE('America/Sao_Paulo', CURRENT_TIMESTAMP()), 'DD/MM/YYYY HH24:MI') || '<br>'
    || 'A análise é gerada por IA a partir dos números acima e deve ser validada antes de ser usada em decisões.</td></tr>'
    || '</table></td></tr></table></body></html>';

    IF (P_ENVIAR) THEN
        SELECT MAX(DESTINATARIOS), BOOLOR_AGG(ATIVO) INTO :v_dest, :v_cfg_ativo
          FROM DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD WHERE CD_CODIGO = :v_cd AND GRANULARIDADE = :v_gran;
        IF (P_DESTINATARIOS IS NULL AND NOT COALESCE(v_cfg_ativo, FALSE)) THEN v_dest := NULL; END IF;
        v_dest := COALESCE(P_DESTINATARIOS, v_dest);
        IF (v_dest IS NULL) THEN
            RETURN 'Não enviado: CD ' || v_cd || ' ' || v_gran || ' sem destinatários ativos na CFG_RELATORIO_INSUMOS_CD';
        END IF;
        CALL SYSTEM$SEND_EMAIL('INT_EMAIL_RELATORIOS', :v_dest, :v_assunto, :v_html, 'text/html');
        RETURN 'Enviado: ' || v_assunto;
    END IF;

    RETURN v_html;
END;
$$;

-- ---------------------------------------------------------------------
-- Lote: roda todos os CDs ativos na CFG (as tasks, quando existirem, chamam esta procedure).
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE DB_CDS.APP.SP_RELATORIO_INSUMOS_CD_LOTE(
    P_GRANULARIDADE VARCHAR DEFAULT 'MES',
    P_PERIODO VARCHAR DEFAULT NULL,
    P_ENVIAR BOOLEAN DEFAULT FALSE)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    c CURSOR FOR
        SELECT CD_CODIGO FROM DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD
         WHERE GRANULARIDADE = UPPER(?) AND ATIVO ORDER BY CD_CODIGO;
    v_cd  VARCHAR;
    v_res VARCHAR;
    v_log VARCHAR DEFAULT '';
BEGIN
    OPEN c USING (P_GRANULARIDADE);
    FOR r IN c DO
        v_cd := r.CD_CODIGO;
        CALL DB_CDS.APP.SP_RELATORIO_INSUMOS_CD(:v_cd, :P_GRANULARIDADE, :P_PERIODO, :P_ENVIAR) INTO :v_res;
        v_log := v_log || v_cd || ': ' || IFF(P_ENVIAR, v_res, 'preview ' || LENGTH(v_res) || ' chars') || CHR(10);
    END FOR;
    RETURN v_log;
END;
$$;

-- Conferência: devem aparecer as duas procedures.
SHOW PROCEDURES LIKE 'SP_RELATORIO_INSUMOS_CD%' IN SCHEMA DB_CDS.APP;
