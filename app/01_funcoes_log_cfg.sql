-- =====================================================================
-- APP, parte 1: funções de formatação, log da IA e configuração de envio.
-- Fora do dbt. Rodar uma vez, com SYSADMIN, no worksheet.
-- Equivale às seções 2, 7 e a tabela de log da seção 8 do script de produção (DOC_AI_DB.LAB),
-- agora em DB_CDS.APP. A produção atual (DOC_AI_DB.LAB) não é alterada.
-- =====================================================================
USE ROLE SYSADMIN;
USE DATABASE DB_CDS;
USE SCHEMA APP;

-- ---------------------------------------------------------------------
-- Funções de formatação do e-mail (moeda, percentual, quantidade, mês por extenso, cor)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION DB_CDS.APP.FMT_BRL(V NUMBER(18,2))
RETURNS VARCHAR
LANGUAGE SQL
AS $$
    IFF(V IS NULL, '-',
        IFF(V < 0, '-R$ ', 'R$ ')
        || TRANSLATE(TO_CHAR(ABS(V), 'FM999,999,990.00'), ',.', '.,'))
$$;

CREATE OR REPLACE FUNCTION DB_CDS.APP.FMT_BRL_SINAL(V NUMBER(18,2))
RETURNS VARCHAR
LANGUAGE SQL
AS $$
    IFF(V > 0, '+', '') || DB_CDS.APP.FMT_BRL(V)
$$;

CREATE OR REPLACE FUNCTION DB_CDS.APP.FMT_PCT(V FLOAT)
RETURNS VARCHAR
LANGUAGE SQL
AS $$
    IFF(V IS NULL, 'n/a',
        IFF(ROUND(V * 100) > 0, '+', '') || TO_CHAR(ROUND(V * 100) + 0, 'FM9999990') || '%')
$$;

CREATE OR REPLACE FUNCTION DB_CDS.APP.FMT_QTD(V NUMBER(18,4))
RETURNS VARCHAR
LANGUAGE SQL
AS $$
    IFF(V IS NULL, '-',
        TRANSLATE(IFF(V = ROUND(V, 0), TO_CHAR(V, 'FM999,999,990'), TO_CHAR(V, 'FM999,999,990.00')), ',.', '.,'))
$$;

CREATE OR REPLACE FUNCTION DB_CDS.APP.MES_EXTENSO(AAAAMM VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
AS $$
    DECODE(SUBSTR(AAAAMM, 5, 2),
        '01','Janeiro','02','Fevereiro','03','Março','04','Abril',
        '05','Maio','06','Junho','07','Julho','08','Agosto',
        '09','Setembro','10','Outubro','11','Novembro','12','Dezembro')
    || '/' || LEFT(AAAAMM, 4)
$$;

CREATE OR REPLACE FUNCTION DB_CDS.APP.COR_VAR(V FLOAT)
RETURNS VARCHAR
LANGUAGE SQL
AS $$
    CASE WHEN V > 0 THEN '#C8102E' WHEN V < 0 THEN '#2A7A3A' ELSE '#5B6670' END
$$;

CREATE OR REPLACE FUNCTION DB_CDS.APP.HTML_TOP_LINHA(POS NUMBER(38,0), ITEM VARCHAR, COD VARCHAR, VALOR NUMBER(18,2), MAXV NUMBER(18,2), PART FLOAT, COR VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
AS $$
    '<tr><td style="padding:4px 6px;color:#5B6670;width:18px;font-size:11px">' || POS || '</td>'
 || '<td style="padding:4px 6px">' || ITEM || ' <span style="color:#5B6670;font-size:10px">' || COD || '</span>'
 || '<table width="100%" cellpadding="0" cellspacing="0" style="margin-top:3px"><tr>'
 || '<td width="' || GREATEST(ROUND(VALOR / NULLIF(MAXV, 0) * 100), 1) || '%" style="background:' || COR
 || ';height:5px;font-size:0;line-height:0">&nbsp;</td>'
 || '<td style="background:#EAEAEA;height:5px;font-size:0;line-height:0">&nbsp;</td></tr></table></td>'
 || '<td style="padding:4px 6px;text-align:right;white-space:nowrap;font-weight:600">' || DB_CDS.APP.FMT_BRL(VALOR) || '</td>'
 || '<td style="padding:4px 6px;text-align:right;white-space:nowrap;color:#5B6670">'
 || TRANSLATE(TO_CHAR(ROUND(PART * 100, 1), 'FM990.0'), '.', ',') || '%</td></tr>'
$$;

-- ---------------------------------------------------------------------
-- Log de cada execução da IA (tokens, sucesso, erro)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS DB_CDS.APP.LOG_RELATORIO_INSUMOS_IA (
    DT_EXECUCAO       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    CD_CODIGO         VARCHAR,
    GRANULARIDADE     VARCHAR,
    PERIODO           VARCHAR,
    MODELO            VARCHAR,
    QTD_CC_ANALISADOS INTEGER,
    PROMPT_TOKENS     INTEGER,
    COMPLETION_TOKENS INTEGER,
    TOTAL_TOKENS      INTEGER,
    SUCESSO           BOOLEAN,
    ERRO              VARCHAR
);

-- ---------------------------------------------------------------------
-- Configuração de envio: destinatários e ativo, por CD e granularidade.
-- Contém e-mails: NÃO colocar destinatários neste arquivo (ele vai para o git).
-- Nasce com ATIVO = FALSE e sem destinatários: nada é enviado até a área validar.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD (
    CD_CODIGO     VARCHAR NOT NULL,
    GRANULARIDADE VARCHAR NOT NULL,
    DESTINATARIOS VARCHAR,
    ATIVO         BOOLEAN DEFAULT FALSE,
    DT_ALTERACAO  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    CONSTRAINT PK_CFG_RELATORIO_INSUMOS_CD PRIMARY KEY (CD_CODIGO, GRANULARIDADE)
);

-- Uma linha por CD e granularidade (só cria as que ainda não existem).
MERGE INTO DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD T
USING (
    SELECT C.CD_CODIGO, G.GRANULARIDADE
    FROM (SELECT DISTINCT CD_CODIGO FROM DB_CDS.STG.DIM_CD_CENTRO_CUSTO) C
    CROSS JOIN (SELECT 'MES' AS GRANULARIDADE UNION ALL SELECT 'SEMANA') G
) S
ON T.CD_CODIGO = S.CD_CODIGO AND T.GRANULARIDADE = S.GRANULARIDADE
WHEN NOT MATCHED THEN INSERT (CD_CODIGO, GRANULARIDADE, DESTINATARIOS, ATIVO) VALUES (S.CD_CODIGO, S.GRANULARIDADE, NULL, FALSE);

-- Consultar:
--   SELECT * FROM DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD ORDER BY 1, 2;
-- Alterar destinatários (só depois da validação das áreas):
--   UPDATE DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD
--      SET DESTINATARIOS = 'a@afip.com.br,b@afip.com.br', ATIVO = TRUE, DT_ALTERACAO = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
--    WHERE CD_CODIGO = 'JUNDIAI' AND GRANULARIDADE = 'MES';
-- Copiar os destinatários da produção (opcional, mantém ATIVO = FALSE; só lê DOC_AI_DB.LAB):
--   UPDATE DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD N
--      SET DESTINATARIOS = O.DESTINATARIOS
--     FROM DOC_AI_DB.LAB.CFG_RELATORIO_INSUMOS_CD O
--    WHERE O.CD_CODIGO = N.CD_CODIGO AND O.GRANULARIDADE = N.GRANULARIDADE;

-- Conferência: deve listar as 6 funções, a tabela de log e a CFG com 6 linhas.
SHOW USER FUNCTIONS IN SCHEMA DB_CDS.APP;
SELECT * FROM DB_CDS.APP.CFG_RELATORIO_INSUMOS_CD ORDER BY 1, 2;
