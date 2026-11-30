\pset pager off
\echo === FASE 5: INICIO DOS TESTES DE QUALIDADE ===
BEGIN TRANSACTION READ ONLY;

DO $$
DECLARE
    v_linhas bigint;
    v_ids bigint;
    v_unidades bigint;
    v_receita numeric;
    v_faltantes bigint;
BEGIN
    IF current_database() <> 'dwh_olap' THEN
        RAISE EXCEPTION 'Banco inesperado: %. Esperado: dwh_olap.', current_database();
    END IF;

    SELECT COUNT(*), COUNT(DISTINCT sales_order_detail_id),
           COALESCE(SUM(quantidade), 0), COALESCE(SUM(valor_linha), 0)
    INTO v_linhas, v_ids, v_unidades, v_receita
    FROM dw.fato_vendas;

    IF v_linhas <> 121317 OR v_ids <> 121317
       OR v_unidades <> 274914 OR v_receita <> 109846381.4250 THEN
        RAISE EXCEPTION 'Base divergente: linhas %, ids %, unidades %, receita %',
            v_linhas, v_ids, v_unidades, v_receita;
    END IF;

    SELECT COUNT(*) INTO v_faltantes
    FROM dw.fato_vendas AS f
    LEFT JOIN dw.dim_cliente AS c ON c.cliente_sk = f.cliente_sk
    LEFT JOIN dw.dim_produto AS p ON p.produto_sk = f.produto_sk
    LEFT JOIN dw.dim_territorio AS t ON t.territorio_sk = f.territorio_sk
    LEFT JOIN dw.dim_vendedor AS v ON v.vendedor_sk = f.vendedor_sk
    LEFT JOIN dw.dim_data AS d ON d.data_sk = f.data_sk
    WHERE c.cliente_sk IS NULL OR p.produto_sk IS NULL OR t.territorio_sk IS NULL
       OR v.vendedor_sk IS NULL OR d.data_sk IS NULL;

    IF v_faltantes > 0 THEN
        RAISE EXCEPTION 'Chaves dimensionais sem correspondencia: %', v_faltantes;
    END IF;

    IF EXISTS (
       SELECT 1 FROM dw.fato_vendas
       WHERE quantidade IS NULL OR quantidade <= 0
          OR valor_linha IS NULL OR valor_linha < 0
          OR preco_unitario IS NULL OR preco_unitario < 0
          OR percentual_desconto IS NULL
          OR percentual_desconto < 0 OR percentual_desconto > 1
    ) THEN
        RAISE EXCEPTION 'Valores invalidos em quantidade/preco/desconto/receita';
    END IF;
END $$;

\echo BASE_HISTORICA_E_RELACIONAMENTOS_APROVADOS
\echo === FASE 5: 10 KPIs ===

WITH consolidados AS (
    SELECT
        COUNT(*) AS linhas_venda,
        COALESCE(SUM(f.valor_linha), 0) AS receita,
        COUNT(DISTINCT f.sales_order_id) AS pedidos,
        COALESCE(SUM(f.quantidade), 0) AS unidades,
        COUNT(DISTINCT f.cliente_sk) FILTER (WHERE f.cliente_sk <> 0) AS clientes,
        COUNT(DISTINCT f.produto_sk) FILTER (WHERE f.produto_sk <> 0) AS produtos,
        SUM(f.quantidade * f.preco_unitario) AS bruto_antes_desconto,
        SUM(f.quantidade * f.preco_unitario * f.percentual_desconto) AS desconto_monetario,
        SUM(f.quantidade * f.custo_padrao) AS custo_estimado,
        COUNT(*) FILTER (WHERE f.custo_padrao IS NULL) AS custo_ausente
    FROM dw.fato_vendas f
), ultimo_mes AS (
    SELECT DATE_TRUNC('month', MAX(d.data))::date AS mes
    FROM dw.fato_vendas f
    JOIN dw.dim_data d ON d.data_sk = f.data_sk
), receitas_mes AS (
    SELECT DATE_TRUNC('month', d.data)::date AS mes,
           SUM(f.valor_linha) AS receita
    FROM dw.fato_vendas f
    JOIN dw.dim_data d ON d.data_sk = f.data_sk
    WHERE d.data IS NOT NULL
    GROUP BY 1
), variacao AS (
    SELECT
        (SELECT rm.receita FROM receitas_mes rm WHERE rm.mes = u.mes) AS atual,
        (SELECT rm.receita FROM receitas_mes rm
          WHERE rm.mes = (u.mes - INTERVAL '1 month')::date) AS anterior
    FROM ultimo_mes u
), indicadores AS (
    SELECT 1 AS ordem, 'KPI01' AS codigo, 'Receita de itens apos desconto' AS indicador,
           ROUND(c.receita, 2)::text AS valor, 'unid. monetárias da fonte' AS unidade FROM consolidados c
    UNION ALL
    SELECT 2, 'KPI02', 'Pedidos distintos', c.pedidos::text, 'pedidos' FROM consolidados c
    UNION ALL
    SELECT 3, 'KPI03', 'Unidades vendidas', c.unidades::text, 'unidades' FROM consolidados c
    UNION ALL
    SELECT 4, 'KPI04', 'Clientes compradores distintos', c.clientes::text, 'clientes' FROM consolidados c
    UNION ALL
    SELECT 5, 'KPI05', 'Produtos distintos vendidos', c.produtos::text, 'produtos' FROM consolidados c
    UNION ALL
    SELECT 6, 'KPI06', 'Ticket medio por pedido',
           COALESCE(ROUND(c.receita / NULLIF(c.pedidos, 0), 2)::text, 'N/D'), 'unid. monetárias da fonte' FROM consolidados c
    UNION ALL
    SELECT 7, 'KPI07', 'Receita media por unidade',
           COALESCE(ROUND(c.receita / NULLIF(c.unidades, 0), 2)::text, 'N/D'), 'unid. monetárias da fonte' FROM consolidados c
    UNION ALL
    SELECT 8, 'KPI08', 'Desconto ponderado sobre preco bruto',
           COALESCE(ROUND(100 * c.desconto_monetario / NULLIF(c.bruto_antes_desconto, 0), 2)::text, 'N/D'), '%'
    FROM consolidados c
    UNION ALL
    SELECT 9, 'KPI09', 'Margem bruta estimada (custo padrao)',
           CASE WHEN c.custo_ausente > 0 THEN 'N/D'
                ELSE COALESCE(ROUND(100 * (c.receita - c.custo_estimado) / NULLIF(c.receita, 0), 2)::text, 'N/D')
           END, '%' FROM consolidados c
    UNION ALL
    SELECT 10, 'KPI10', 'Variacao da receita: ultimo mes vs anterior',
           COALESCE(ROUND(100 * (v.atual - v.anterior) / NULLIF(v.anterior, 0), 2)::text, 'N/D'), '%'
    FROM variacao v
)
SELECT codigo, indicador, valor, unidade
FROM indicadores
ORDER BY ordem;

\echo === OLAP A: EVOLUCAO MENSAL (ULTIMOS 18 MESES COM VENDAS) ===
SELECT DATE_TRUNC('month', d.data)::date AS mes,
       ROUND(SUM(f.valor_linha), 2) AS receita,
       COUNT(DISTINCT f.sales_order_id) AS pedidos,
       SUM(f.quantidade) AS unidades
FROM dw.fato_vendas f
JOIN dw.dim_data d ON d.data_sk = f.data_sk
WHERE d.data IS NOT NULL
GROUP BY 1
ORDER BY mes DESC
LIMIT 18;

\echo === OLAP B: EVOLUCAO POR ANO E TRIMESTRE ===
SELECT d.ano, d.trimestre,
       ROUND(SUM(f.valor_linha), 2) AS receita,
       COUNT(DISTINCT f.sales_order_id) AS pedidos,
       SUM(f.quantidade) AS unidades
FROM dw.fato_vendas f
JOIN dw.dim_data d ON d.data_sk = f.data_sk
WHERE d.data IS NOT NULL
GROUP BY d.ano, d.trimestre
ORDER BY d.ano, d.trimestre;

\echo === OLAP C: DESEMPENHO POR CATEGORIA DE PRODUTO ===
SELECT COALESCE(NULLIF(p.categoria, ''), 'Nao informada') AS categoria,
       ROUND(SUM(f.valor_linha), 2) AS receita,
       SUM(f.quantidade) AS unidades,
       COUNT(DISTINCT f.sales_order_id) AS pedidos_distintos
FROM dw.fato_vendas f
JOIN dw.dim_produto p ON p.produto_sk = f.produto_sk
GROUP BY 1
ORDER BY receita DESC, categoria;

\echo === OLAP D: DESEMPENHO POR PAIS E TERRITORIO ===
SELECT COALESCE(NULLIF(t.pais_codigo, ''), 'N/I') AS pais,
       COALESCE(NULLIF(t.grupo, ''), 'Nao informado') AS grupo,
       COALESCE(NULLIF(t.nome, ''), 'Nao informado') AS territorio,
       ROUND(SUM(f.valor_linha), 2) AS receita,
       COUNT(DISTINCT f.sales_order_id) AS pedidos_distintos
FROM dw.fato_vendas f
JOIN dw.dim_territorio t ON t.territorio_sk = f.territorio_sk
GROUP BY 1, 2, 3
ORDER BY pais, receita DESC, territorio;

\echo === OLAP E: TOP 10 PRODUTOS POR RECEITA ===
SELECT p.product_id,
       COALESCE(p.nome, 'Nao informado') AS produto,
       COALESCE(p.categoria, 'Nao informada') AS categoria,
       ROUND(SUM(f.valor_linha), 2) AS receita,
       SUM(f.quantidade) AS unidades
FROM dw.fato_vendas f
JOIN dw.dim_produto p ON p.produto_sk = f.produto_sk
WHERE p.produto_sk <> 0
GROUP BY p.product_id, p.nome, p.categoria
ORDER BY receita DESC, p.product_id
LIMIT 10;

COMMIT;
\echo FASE_5_KPIS_E_OLAP_EXECUTADOS_COM_SUCESSO
