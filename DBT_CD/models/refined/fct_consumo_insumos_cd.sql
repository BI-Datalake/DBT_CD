-- Fato do consumo de insumos dos CDs: é o que a procedure de e-mail, a semantic view e o BI leem.
-- Grão: cd_codigo + granularidade + periodo + ccusto + cod_prod.
-- Vem da trs_consumo_analise; aqui só se dá o nome final às colunas (cod_cc vira ccusto) e se escolhe o que sai.
--   * ccusto = 'TODOS' é o total do CD: ao somar, filtrar ccusto = 'TODOS' OU ccusto <> 'TODOS',
--     uma granularidade por vez. Não somar percentuais, custo unitário nem quantidades de UMs diferentes.
--   * Chaves: (cd_codigo, ccusto) -> dim_centro_custo; (granularidade, periodo) -> dim_periodo.
--   * cd_nome, cc_desc, item e um ficam na fato por compatibilidade com a procedure e a semantic view.
-- Vocabulário: consumo, valorização (R$), volumetria (quantidade), custo unitário.

with

analise as (
    select * from {{ ref('trs_consumo_analise') }}
),

final as (
    select
        cd_codigo,
        cd_nome,
        granularidade,
        periodo,
        cod_cc                      as ccusto,
        desc_cc                     as cc_desc,
        cod_prod,
        item,
        um,
        custo_atual,
        custo_ant,
        custo_2p_atras,
        custo_3p_atras,
        delta_rs,
        delta_pct,
        quant_atual,
        quant_ant,
        quant_delta_pct,
        custo_unit,
        custo_unit_ant,
        custo_unit_delta_pct,
        efeito_volumetria,
        efeito_custo_unit,
        custo_acum_ano,
        rank_valor,
        rank_valor_ano,
        participacao,
        participacao_ano,
        periodo_ano_anterior,
        custo_aa,
        delta_aa_rs,
        delta_aa_pct,
        custo_acum_ano_aa,
        delta_acum_aa_pct,
        fornecedor_cod,
        fornecedor_nome,
        dt_ultima_compra,
        fornecedor_periodo_anterior,
        fornecedor_nome_periodo_anterior,
        flag_troca_fornecedor,
        flag_consumo_no_periodo,
        flag_aumento_custo,
        flag_exibir_fornecedor,
        flag_top10_valor,
        motivo_variacao
    from analise
)

select * from final
