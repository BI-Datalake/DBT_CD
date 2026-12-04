-- Reconciliação: a soma dos centros de custo tem que ser igual ao total do CD ('TODOS'),
-- em cada CD, granularidade e período. O teste falha se devolver alguma linha.
-- Tolerância de R$ 0,01 para arredondamento.

with

somas as (
    select
        cd_codigo,
        granularidade,
        periodo,
        sum(iff(cod_cc <> 'TODOS', custo_liq, 0)) as soma_ccs,
        sum(iff(cod_cc = 'TODOS', custo_liq, 0))  as total_cd
    from {{ ref('trs_consumo_periodo') }}
    group by cd_codigo, granularidade, periodo
)

select *
from somas
where abs(soma_ccs - total_cd) > 0.01
