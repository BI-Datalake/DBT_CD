-- Consumo líquido (requisições - devoluções) por CD, granularidade (MES ou SEMANA), período, CC e produto.
-- Grão: cd_codigo + granularidade + periodo + cod_cc + cod_prod.
--   * cod_cc = 'TODOS' é o total do CD (soma de todos os CCs). Quem soma precisa filtrar um OU outro, nunca os dois.
--   * periodo: AAAAMM no mês; AAAA-MM-DD da segunda-feira no semana.
-- Equivale à VW_CD_INSUMOS_PERIODO da produção atual, mas lê a stg_sd3_consumo (já com corte e regra do SD3 nova).
-- Limite conhecido: a primeira semana de 2025 pode ser parcial, porque o corte (consumo_inicio) é mensal.

with

consumo as (
    select * from {{ ref('stg_sd3_consumo') }}
),

produtos as (
    select cod_prod, desc_prod from {{ ref('stg_sb1_produto') }}
),

centros_custo as (
    select cod_cc, desc_cc from {{ ref('stg_ctt_centro_custo') }}
),

-- cada movimento aparece duas vezes: uma para o mês e outra para a semana
periodos as (
    select 'MES' as granularidade, to_char(dt_emissao, 'YYYYMM') as periodo, c.*
    from consumo c

    union all

    select 'SEMANA' as granularidade, to_char(date_trunc('week', dt_emissao), 'YYYY-MM-DD') as periodo, c.*
    from consumo c
),

-- grouping sets: um nível por CC e um nível total do CD (cod_cc = 'TODOS')
agregado as (
    select
        cd_codigo,
        cd_nome,
        granularidade,
        periodo,
        iff(grouping(cod_cc) = 1, 'TODOS', cod_cc)   as cod_cc,
        cod_prod,
        max(um)                                      as um,
        sum(total_quant)                             as quant_liq,
        sum(total_custo)                             as custo_liq
    from periodos
    group by grouping sets (
        (cd_codigo, cd_nome, granularidade, periodo, cod_prod),
        (cd_codigo, cd_nome, granularidade, periodo, cod_cc, cod_prod)
    )
),

final as (
    select
        a.cd_codigo,
        a.cd_nome,
        a.granularidade,
        a.periodo,
        a.cod_cc,
        iff(a.cod_cc = 'TODOS',
            'CD ' || a.cd_nome || ' – todos os CCs',
            coalesce(ct.desc_cc, a.cod_cc))          as desc_cc,
        a.cod_prod,
        coalesce(p.desc_prod, a.cod_prod)            as item,
        a.um,
        a.quant_liq,
        a.custo_liq
    from agregado a
    left join produtos p
        on p.cod_prod = a.cod_prod
    left join centros_custo ct
        on ct.cod_cc = a.cod_cc
)

select * from final
