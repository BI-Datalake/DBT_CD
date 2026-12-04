-- Tendência ano a ano: a soma do consumo do ano anterior (custo_aa) dos itens, no total do CD, tem que ser igual
-- ao consumo total do período correspondente do ano anterior. Retorna as linhas com diferença (zero linhas = passou).
-- Só confere períodos em que todos os itens têm comparação (dentro do corte do consumo).

with

itens as (
    select cd_codigo, granularidade, periodo, periodo_ano_anterior, custo_atual, custo_aa
    from {{ ref('trs_consumo_variacao') }}
    where cod_cc = 'TODOS'
),

soma_aa as (
    select
        cd_codigo,
        granularidade,
        periodo,
        periodo_ano_anterior,
        sum(custo_aa)             as soma_custo_aa,
        count_if(custo_aa is null) as itens_sem_comparacao
    from itens
    group by cd_codigo, granularidade, periodo, periodo_ano_anterior
),

total_periodo as (
    select cd_codigo, granularidade, periodo, sum(custo_atual) as total_consumo
    from itens
    group by cd_codigo, granularidade, periodo
)

select
    s.cd_codigo,
    s.granularidade,
    s.periodo,
    s.periodo_ano_anterior,
    s.soma_custo_aa,
    t.total_consumo
from soma_aa s
inner join total_periodo t
    on t.cd_codigo = s.cd_codigo
   and t.granularidade = s.granularidade
   and t.periodo = s.periodo_ano_anterior
where s.itens_sem_comparacao = 0
  and abs(coalesce(s.soma_custo_aa, 0) - t.total_consumo) > 0.05
