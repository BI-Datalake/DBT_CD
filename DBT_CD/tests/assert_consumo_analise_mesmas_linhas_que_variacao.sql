-- A análise só acrescenta colunas à variação: o número de linhas tem que ser igual.
-- Se o join com o fornecedor duplicar ou perder linhas, este teste devolve uma linha e falha.
with a as (select count(*) as n from {{ ref('trs_consumo_analise') }}),
     v as (select count(*) as n from {{ ref('trs_consumo_variacao') }})
select a.n as linhas_analise, v.n as linhas_variacao
from a cross join v
where a.n <> v.n
