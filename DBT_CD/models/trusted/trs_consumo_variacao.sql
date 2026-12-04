-- Variação do consumo contra o período anterior, por CD, granularidade, CC e produto.
-- Grão: cd_codigo + granularidade + periodo + cod_cc + cod_prod (uma linha por período a partir do primeiro consumo do item).
-- Traz: variação em R$ e %, custo unitário (valorização ÷ volumetria), efeito da volumetria e do custo unitário,
-- acumulado do ano, ranking e participação.
-- Equivale à VW_CD_INSUMOS_VARIACAO da produção atual.
--   * Efeito volumetria = (quant - quant_ant) * custo unitário anterior.
--   * Efeito custo unitário = (custo unitário - custo unitário anterior) * quant.
--   * Custo unitário só existe com quantidade > 0 (devolução líquida deixa nulo).
-- Não somar percentuais, custo unitário nem quantidades de itens com UM diferente.
-- Tendência ano a ano (03/12/2026): periodo_ano_anterior (mesmo mês um ano antes; na semana, 52 semanas antes), custo_aa
-- (valorização desse período), delta_aa_rs, delta_aa_pct e o acumulado do ano comparado com o mesmo ponto do ano anterior.
--   * Item sem linha no período do ano anterior: valor 0 se esse período já está dentro do corte do consumo
--     (consumo_inicio); antes do corte, nulo (não há dado para comparar, aparece n/a).

with

m as (
    select * from {{ ref('trs_consumo_periodo') }}
),

periodos as (
    select distinct cd_codigo, granularidade, periodo from m
),

itens as (
    select
        cd_codigo,
        granularidade,
        cod_cc,
        cod_prod,
        max(cd_nome)    as cd_nome,
        max(desc_cc)    as desc_cc,
        max(item)       as item,
        max(um)         as um,
        min(periodo)    as primeiro_periodo
    from m
    group by cd_codigo, granularidade, cod_cc, cod_prod
),

-- grade: o item aparece em todos os períodos a partir do primeiro consumo, mesmo sem consumo (valor zero)
grade as (
    select
        pe.cd_codigo,
        i.cd_nome,
        pe.granularidade,
        pe.periodo,
        i.cod_cc,
        i.desc_cc,
        i.cod_prod,
        i.item,
        i.um
    from periodos pe
    inner join itens i
        on i.cd_codigo = pe.cd_codigo
       and i.granularidade = pe.granularidade
       and pe.periodo >= i.primeiro_periodo
),

base as (
    select
        g.*,
        coalesce(m.custo_liq, 0)   as custo,
        coalesce(m.quant_liq, 0)   as quant
    from grade g
    left join m
        on m.cd_codigo = g.cd_codigo
       and m.granularidade = g.granularidade
       and m.periodo = g.periodo
       and m.cod_cc = g.cod_cc
       and m.cod_prod = g.cod_prod
),

com_anteriores as (
    select
        b.*,
        lag(custo, 1) over (partition by cd_codigo, granularidade, cod_cc, cod_prod order by periodo) as custo_ant,
        lag(quant, 1) over (partition by cd_codigo, granularidade, cod_cc, cod_prod order by periodo) as quant_ant,
        lag(custo, 2) over (partition by cd_codigo, granularidade, cod_cc, cod_prod order by periodo) as custo_2p,
        lag(custo, 3) over (partition by cd_codigo, granularidade, cod_cc, cod_prod order by periodo) as custo_3p,
        sum(custo) over (
            partition by cd_codigo, granularidade, cod_cc, cod_prod, left(periodo, 4)
            order by periodo
            rows between unbounded preceding and current row
        ) as custo_acum
    from base b
),

com_custo_unitario as (
    select
        a.*,
        iff(quant > 0, custo / quant, null)             as cu,
        iff(quant_ant > 0, custo_ant / quant_ant, null) as cu_ant
    from com_anteriores a
),

calculado as (
    select
        cd_codigo,
        cd_nome,
        granularidade,
        periodo,
        cod_cc,
        desc_cc,
        cod_prod,
        item,
        um,
        round(custo, 2)                                   as custo_atual,
        round(custo_ant, 2)                               as custo_ant,
        round(custo_2p, 2)                                as custo_2p_atras,
        round(custo_3p, 2)                                as custo_3p_atras,
        round(custo - coalesce(custo_ant, 0), 2)          as delta_rs,
        iff(custo_ant > 0, custo / custo_ant - 1, null)   as delta_pct,
        quant                                             as quant_atual,
        quant_ant,
        iff(quant_ant > 0, quant / quant_ant - 1, null)   as quant_delta_pct,
        cu                                                as custo_unit,
        cu_ant                                            as custo_unit_ant,
        iff(cu_ant > 0, cu / cu_ant - 1, null)            as custo_unit_delta_pct,
        round((quant - quant_ant) * cu_ant, 2)            as efeito_volumetria,
        round((cu - cu_ant) * quant, 2)                   as efeito_custo_unit,
        round(custo_acum, 2)                              as custo_acum_ano,
        rank() over (
            partition by cd_codigo, granularidade, periodo, cod_cc
            order by custo desc
        )                                                 as rank_valor,
        rank() over (
            partition by cd_codigo, granularidade, periodo, cod_cc
            order by custo_acum desc
        )                                                 as rank_valor_ano,
        custo / nullif(sum(custo) over (
            partition by cd_codigo, granularidade, periodo, cod_cc
        ), 0)                                             as participacao,
        custo_acum / nullif(sum(custo_acum) over (
            partition by cd_codigo, granularidade, periodo, cod_cc
        ), 0)                                             as participacao_ano
    from com_custo_unitario
),

-- primeiro período com dado de cada CD e granularidade: define até onde dá para comparar com o ano anterior
primeiro_periodo_cd as (
    select cd_codigo, granularidade, min(periodo) as primeiro_periodo
    from periodos
    group by cd_codigo, granularidade
),

com_periodo_aa as (
    select
        c.*,
        iff(c.granularidade = 'MES',
            to_char(dateadd(year, -1, to_date(c.periodo || '01', 'YYYYMMDD')), 'YYYYMM'),
            to_char(dateadd(week, -52, to_date(c.periodo)), 'YYYY-MM-DD')) as periodo_ano_anterior
    from calculado c
),

com_ano_anterior as (
    select
        c.*,
        pp.primeiro_periodo,
        a.periodo        as periodo_aa_encontrado,
        a.custo_atual    as custo_aa_encontrado,
        a.custo_acum_ano as custo_acum_ano_aa_encontrado
    from com_periodo_aa c
    inner join primeiro_periodo_cd pp
        on pp.cd_codigo = c.cd_codigo
       and pp.granularidade = c.granularidade
    left join calculado a
        on a.cd_codigo = c.cd_codigo
       and a.granularidade = c.granularidade
       and a.cod_cc = c.cod_cc
       and a.cod_prod = c.cod_prod
       and a.periodo = c.periodo_ano_anterior
),

final as (
    select
        * exclude (primeiro_periodo, periodo_aa_encontrado, custo_aa_encontrado, custo_acum_ano_aa_encontrado),
        iff(periodo_aa_encontrado is not null, custo_aa_encontrado,
            iff(periodo_ano_anterior >= primeiro_periodo, 0, null))                   as custo_aa,
        iff(periodo_aa_encontrado is not null, custo_acum_ano_aa_encontrado,
            iff(periodo_ano_anterior >= primeiro_periodo, 0, null))                   as custo_acum_ano_aa,
        round(custo_atual - custo_aa, 2)                                              as delta_aa_rs,
        iff(custo_aa > 0, custo_atual / custo_aa - 1, null)                           as delta_aa_pct,
        iff(custo_acum_ano_aa > 0, custo_acum_ano / custo_acum_ano_aa - 1, null)      as delta_acum_aa_pct
    from com_ano_anterior
)

select * from final
