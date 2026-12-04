-- A valorização do total de cada CD na fato tem que bater com a da trs_consumo_periodo, mês a mês.
-- A fato arredonda cada linha em 2 casas, então aceitamos diferença de até R$ 1,00 por CD e mês.
-- Devolve os CDs e meses em que a diferença passa disso.
with fato as (
    select cd_codigo, periodo, sum(custo_atual) as valor
    from {{ ref('fct_consumo_insumos_cd') }}
    where granularidade = 'MES' and ccusto = 'TODOS'
    group by cd_codigo, periodo
),
trusted as (
    select cd_codigo, periodo, sum(custo_liq) as valor
    from {{ ref('trs_consumo_periodo') }}
    where granularidade = 'MES' and cod_cc = 'TODOS'
    group by cd_codigo, periodo
)
select
    coalesce(f.cd_codigo, t.cd_codigo) as cd_codigo,
    coalesce(f.periodo, t.periodo)     as periodo,
    f.valor                            as valor_fato,
    t.valor                            as valor_trusted
from fato f
full outer join trusted t
    on t.cd_codigo = f.cd_codigo
   and t.periodo = f.periodo
where abs(coalesce(f.valor, 0) - coalesce(t.valor, 0)) > 1
