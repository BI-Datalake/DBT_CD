-- Dimensão de centros de custo dos CDs, para a procedure de e-mail, a semantic view e o BI.
-- Grão: cd_codigo + ccusto.
--   * Uma linha por CC do seed dim_cd_centro_custo, com a descrição da CTT010 e se está ativo (não bloqueado).
--   * ccusto = 'TODOS': o total de cada CD (a fct_consumo_insumos_cd tem linhas com esse valor).
--   * Membro padrão '-1': para chave sem correspondência (a fato nunca fica com chave nula).
-- Atenção ao nome: o seed já se chama dim_cd_centro_custo (lista bruta enviada pelas áreas), por isso
-- esta dimensão da camada REFINED é dim_centro_custo. O dbt não aceita dois recursos com o mesmo nome.

with

lista as (
    select cd_codigo, cd_nome, ccusto
    from {{ ref('dim_cd_centro_custo') }}
),

ctt as (
    select cod_cc, desc_cc, is_bloqueado
    from {{ ref('stg_ctt_centro_custo') }}
),

centros as (
    select
        l.cd_codigo,
        l.cd_nome,
        l.ccusto,
        coalesce(c.desc_cc, 'SEM DESCRICAO NA CTT010')  as cc_desc,
        not coalesce(c.is_bloqueado, false)             as ativo,
        'SEED'                                          as regra_origem
    from lista l
    left join ctt c
        on c.cod_cc = l.ccusto
),

total_cd as (
    select distinct
        cd_codigo,
        cd_nome,
        'TODOS'         as ccusto,
        'TOTAL DO CD'   as cc_desc,
        true            as ativo,
        'TOTAL_CD'      as regra_origem
    from lista
),

nao_informado as (
    select
        '-1'              as cd_codigo,
        'NAO INFORMADO'   as cd_nome,
        '-1'              as ccusto,
        'NAO INFORMADO'   as cc_desc,
        false             as ativo,
        'MEMBRO_PADRAO'   as regra_origem
),

final as (
    select * from centros
    union all
    select * from total_cd
    union all
    select * from nao_informado
)

select * from final
