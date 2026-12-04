-- Fornecedor da ÚLTIMA COMPRA de cada item, por CD, granularidade (MES ou SEMANA) e período.
-- Grão: cd_codigo + granularidade + periodo + cod_prod.
--
-- Regra (decidida em 02/12/2026, seguindo o padrão do trs_produtos_ultima_compra do Bruno; a confirmar com a área em 04/12):
--   1. A última compra do item vale para todas as unidades juntas: NÃO olhamos a filial.
--   2. Só entram compras: SD1 com D1_TIPO = 'N' e TES de compra do seed tes_entrada (001, 002).
--      Transferência (TES 029, 030, 033, 130) não é compra e fica de fora, assim como fornecedor do grupo AFIP.
--   3. Para cada período, vale a última compra com data de entrada até o último dia do período
--      (empate no mesmo dia: maior recno).
--   4. O item aparece em todos os períodos a partir do primeiro consumo, para os períodos sem consumo
--      também mostrarem a última compra conhecida.
--   5. Troca de fornecedor = o fornecedor da última compra do período é diferente do fornecedor do período anterior.
-- Sem compra encontrada: fornecedor SEM_ENTRADA.

with

consumo as (
    select distinct cd_codigo, granularidade, periodo, cod_prod
    from {{ ref('trs_consumo_periodo') }}
    where cod_cc = 'TODOS'
),

fornecedores as (
    select cod_fornecedor, loja, nome_reduzido
    from {{ ref('stg_sa2_fornecedor') }}
    where not coalesce(is_afip, false)
),

-- só compras (sem transferência e sem fornecedor do grupo)
compras as (
    select
        e.recno,
        e.cod_prod,
        e.dt_entrada,
        e.cod_fornecedor || '-' || e.loja   as fornecedor_cod,
        f.nome_reduzido                     as fornecedor_nome
    from {{ ref('stg_sd1_entradas') }} e
    inner join fornecedores f
        on f.cod_fornecedor = e.cod_fornecedor
       and f.loja = e.loja
    where e.tipo_entrada = 'COMPRA'
),

periodos_cd as (
    select distinct cd_codigo, granularidade, periodo from consumo
),

primeiro_consumo as (
    select cd_codigo, granularidade, cod_prod, min(periodo) as primeiro_periodo
    from consumo
    group by cd_codigo, granularidade, cod_prod
),

-- grade: o item em todos os períodos desde o primeiro consumo
grade as (
    select pe.cd_codigo, pe.granularidade, pe.periodo, i.cod_prod
    from periodos_cd pe
    inner join primeiro_consumo i
        on i.cd_codigo = pe.cd_codigo
       and i.granularidade = pe.granularidade
       and pe.periodo >= i.primeiro_periodo
),

-- último dia de cada período
grade_datas as (
    select
        g.*,
        iff(g.granularidade = 'MES',
            last_day(to_date(g.periodo || '01', 'YYYYMMDD')),
            dateadd(day, 6, to_date(g.periodo))) as dt_fim_periodo
    from grade g
),

-- a última compra não depende do CD: calcula uma vez por item e data de corte
chaves as (
    select distinct cod_prod, dt_fim_periodo from grade_datas
),

ultima_compra as (
    select
        k.cod_prod,
        k.dt_fim_periodo,
        c.fornecedor_cod,
        c.fornecedor_nome,
        c.dt_entrada as dt_ultima_compra
    from chaves k
    inner join compras c
        on c.cod_prod = k.cod_prod
       and c.dt_entrada <= k.dt_fim_periodo
    qualify row_number() over (
        partition by k.cod_prod, k.dt_fim_periodo
        order by c.dt_entrada desc, c.recno desc
    ) = 1
),

base as (
    select
        g.cd_codigo,
        g.granularidade,
        g.periodo,
        g.cod_prod,
        (co.cod_prod is not null)                                   as flag_consumo_no_periodo,
        coalesce(u.fornecedor_cod, 'SEM_ENTRADA')                   as fornecedor_cod,
        coalesce(u.fornecedor_nome, u.fornecedor_cod, 'SEM ENTRADA NA SD1') as fornecedor_nome,
        u.dt_ultima_compra
    from grade_datas g
    left join ultima_compra u
        on u.cod_prod = g.cod_prod
       and u.dt_fim_periodo = g.dt_fim_periodo
    left join consumo co
        on co.cd_codigo = g.cd_codigo
       and co.granularidade = g.granularidade
       and co.periodo = g.periodo
       and co.cod_prod = g.cod_prod
),

final as (
    select
        cd_codigo,
        granularidade,
        periodo,
        cod_prod,
        fornecedor_cod,
        fornecedor_nome,
        dt_ultima_compra,
        lag(fornecedor_cod)  over (partition by cd_codigo, granularidade, cod_prod order by periodo) as fornecedor_periodo_anterior,
        lag(fornecedor_nome) over (partition by cd_codigo, granularidade, cod_prod order by periodo) as fornecedor_nome_periodo_anterior,
        coalesce(
            fornecedor_cod <> lag(fornecedor_cod) over (partition by cd_codigo, granularidade, cod_prod order by periodo)
            and fornecedor_cod <> 'SEM_ENTRADA'
            and lag(fornecedor_cod) over (partition by cd_codigo, granularidade, cod_prod order by periodo) <> 'SEM_ENTRADA',
            false
        )                                                            as flag_troca_fornecedor,
        flag_consumo_no_periodo
    from base
)

select * from final
