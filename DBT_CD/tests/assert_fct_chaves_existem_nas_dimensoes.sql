-- Toda linha da fato precisa ter o centro de custo (do CD) em dim_centro_custo e o período em dim_periodo.
-- O teste "relationships" do dbt só olha uma coluna; aqui as chaves são compostas (cd_codigo + ccusto e
-- granularidade + periodo). Devolve as combinações da fato que não existem na dimensão.
select distinct 'ccusto' as chave, f.cd_codigo || '|' || f.ccusto as valor
from {{ ref('fct_consumo_insumos_cd') }} f
left join {{ ref('dim_centro_custo') }} d
    on d.cd_codigo = f.cd_codigo
   and d.ccusto = f.ccusto
where d.ccusto is null

union all

select distinct 'periodo' as chave, f.granularidade || '|' || f.periodo as valor
from {{ ref('fct_consumo_insumos_cd') }} f
left join {{ ref('dim_periodo') }} p
    on p.granularidade = f.granularidade
   and p.periodo = f.periodo
where p.periodo is null
