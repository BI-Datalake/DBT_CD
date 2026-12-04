-- Análise do consumo: variação (trs_consumo_variacao) + fornecedor da última compra (trs_fornecedor) + classificação do motivo.
-- Grão: cd_codigo + granularidade + periodo + cod_cc + cod_prod (o mesmo da variação; uma linha por linha da variação).
-- Equivale à VW_CD_INSUMOS_ANALISE da produção atual. É a tabela que a procedure de e-mail, a semantic view e a IA vão ler.
--
-- Regras (calculadas aqui em SQL; a IA só redige a partir delas):
--   * flag_aumento_custo        = custo unitário subiu contra o período anterior, acima do mínimo da variável
--     aumento_custo_minimo (0,5%, a confirmar com a área). A variação é arredondada em 4 casas antes da comparação
--     para o ruído de ponto flutuante (ex.: 2e-16) não contar como aumento.
--   * flag_exibir_fornecedor  = houve troca de fornecedor E o custo unitário subiu. Só nesse caso o e-mail cita o fornecedor.
--     A troca é coincidência temporal, não causa.
--   * motivo_variacao (nulo quando delta_rs = 0):
--       ITEM_NOVO                    sem consumo no período anterior
--       SEM_CONSUMO_NO_PERIODO       o consumo zerou
--       AJUSTE_DEVOLUCAO             os dois efeitos são nulos (quantidade zerada ou negativa em um dos períodos)
--       TROCA_FORNECEDOR_CUSTO_UNIT  troca + custo unitário subiu + |efeito custo unitário| >= 30% de |delta_rs|
--       CUSTO_UNITARIO               |efeito custo unitário| >= |efeito volumetria|
--       VOLUMETRIA                   nos demais casos
--   * flag_top10_valor = está entre os 10 de maior valorização do período (no total do CD ou no CC, conforme cod_cc).
-- Ao somar: filtrar cod_cc = 'TODOS' (total do CD) OU cod_cc <> 'TODOS' (por CC), uma granularidade por vez.

with

variacao as (
    select * from {{ ref('trs_consumo_variacao') }}
),

fornecedor as (
    select
        cd_codigo,
        granularidade,
        periodo,
        cod_prod,
        fornecedor_cod,
        fornecedor_nome,
        dt_ultima_compra,
        fornecedor_periodo_anterior,
        fornecedor_nome_periodo_anterior,
        flag_troca_fornecedor,
        flag_consumo_no_periodo
    from {{ ref('trs_fornecedor') }}
),

juntas as (
    select
        v.*,
        f.fornecedor_cod,
        f.fornecedor_nome,
        f.dt_ultima_compra,
        f.fornecedor_periodo_anterior,
        f.fornecedor_nome_periodo_anterior,
        coalesce(f.flag_troca_fornecedor, false)       as flag_troca_fornecedor,
        f.flag_consumo_no_periodo,
        coalesce(round(v.custo_unit_delta_pct, 4) > {{ var('aumento_custo_minimo') }}, false) as flag_aumento_custo
    from variacao v
    left join fornecedor f
        on f.cd_codigo = v.cd_codigo
       and f.granularidade = v.granularidade
       and f.periodo = v.periodo
       and f.cod_prod = v.cod_prod
),

final as (
    select
        j.*,
        (j.flag_troca_fornecedor and j.flag_aumento_custo) as flag_exibir_fornecedor,
        coalesce(j.rank_valor <= 10, false)              as flag_top10_valor,
        case
            when j.delta_rs is null or j.delta_rs = 0
                then null
            when coalesce(j.custo_ant, 0) = 0 and j.custo_atual <> 0
                then 'ITEM_NOVO'
            when j.custo_atual = 0 and coalesce(j.custo_ant, 0) <> 0
                then 'SEM_CONSUMO_NO_PERIODO'
            when j.efeito_custo_unit is null and j.efeito_volumetria is null
                then 'AJUSTE_DEVOLUCAO'
            when j.flag_troca_fornecedor and j.flag_aumento_custo
                 and abs(j.efeito_custo_unit) >= abs(j.delta_rs) * 0.3
                then 'TROCA_FORNECEDOR_CUSTO_UNIT'
            when abs(coalesce(j.efeito_custo_unit, 0)) >= abs(coalesce(j.efeito_volumetria, 0))
                then 'CUSTO_UNITARIO'
            else 'VOLUMETRIA'
        end                                              as motivo_variacao
    from juntas j
)

select * from final
