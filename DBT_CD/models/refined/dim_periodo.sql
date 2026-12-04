-- Dimensão de períodos (MES e SEMANA) com o período anterior e o mesmo período do ano anterior.
-- Grão: granularidade + periodo. Só existem os períodos que têm consumo (vêm de trs_consumo_analise).
--   * periodo: AAAAMM no mês; AAAA-MM-DD da segunda-feira na semana.
--   * periodo_anterior: mês anterior ou semana anterior. periodo_mesmo_periodo_ano_anterior: mesmo mês um ano antes,
--     ou 52 semanas antes (mantém a segunda-feira).
--   * Quando o período de comparação não existe na tabela (ex.: antes do corte do consumo), vale '-1'.
--   * Membro padrão '-1' (granularidade '-1' e periodo '-1'): chave sem correspondência.
-- Observação: o mês corrente é parcial (os dados do Protheus chegam em D-1).

with

periodos as (
    select distinct granularidade, periodo
    from {{ ref('trs_consumo_analise') }}
),

datas as (
    select
        granularidade,
        periodo,
        iff(granularidade = 'MES', to_date(periodo || '01', 'YYYYMMDD'), to_date(periodo)) as dt_inicio
    from periodos
),

calculado as (
    select
        granularidade,
        periodo,
        dt_inicio,
        iff(granularidade = 'MES', last_day(dt_inicio), dateadd(day, 6, dt_inicio)) as dt_fim,
        iff(granularidade = 'MES',
            to_char(dateadd(month, -1, dt_inicio), 'YYYYMM'),
            to_char(dateadd(week, -1, dt_inicio), 'YYYY-MM-DD'))                    as anterior_calculado,
        iff(granularidade = 'MES',
            to_char(dateadd(year, -1, dt_inicio), 'YYYYMM'),
            to_char(dateadd(week, -52, dt_inicio), 'YYYY-MM-DD'))                   as ano_anterior_calculado
    from datas
),

resolvido as (
    select
        c.granularidade,
        c.periodo,
        iff(c.granularidade = 'MES',
            to_char(c.dt_inicio, 'MM/YYYY'),
            'Semana de ' || to_char(c.dt_inicio, 'DD/MM/YYYY'))  as periodo_rotulo,
        c.dt_inicio,
        c.dt_fim,
        year(c.dt_inicio)                                         as ano,
        month(c.dt_inicio)                                        as mes,
        coalesce(a.periodo, '-1')                                 as periodo_anterior,
        coalesce(y.periodo, '-1')                                 as periodo_mesmo_periodo_ano_anterior
    from calculado c
    left join periodos a
        on a.granularidade = c.granularidade
       and a.periodo = c.anterior_calculado
    left join periodos y
        on y.granularidade = c.granularidade
       and y.periodo = c.ano_anterior_calculado
),

nao_informado as (
    select
        '-1'              as granularidade,
        '-1'              as periodo,
        'NAO INFORMADO'   as periodo_rotulo,
        null::date        as dt_inicio,
        null::date        as dt_fim,
        null::number      as ano,
        null::number      as mes,
        '-1'              as periodo_anterior,
        '-1'              as periodo_mesmo_periodo_ano_anterior
),

final as (
    select * from resolvido
    union all
    select * from nao_informado
)

select * from final
