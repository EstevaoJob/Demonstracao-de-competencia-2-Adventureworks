SELECT 'tabelas' AS teste, COUNT(*) AS encontrado, 6 AS esperado,
       COUNT(*) = 6 AS aprovado
FROM information_schema.tables
WHERE table_schema = 'dw' AND table_type = 'BASE TABLE'

UNION ALL
SELECT 'chaves_primarias', COUNT(*), 6, COUNT(*) = 6
FROM pg_constraint
WHERE connamespace = 'dw'::regnamespace AND contype = 'p'

UNION ALL
SELECT 'chaves_estrangeiras', COUNT(*), 5, COUNT(*) = 5
FROM pg_constraint
WHERE connamespace = 'dw'::regnamespace AND contype = 'f'

UNION ALL
SELECT 'restricoes_unicas', COUNT(*), 6, COUNT(*) = 6
FROM pg_constraint
WHERE connamespace = 'dw'::regnamespace AND contype = 'u'

UNION ALL
SELECT 'indices_totais', COUNT(*), 19, COUNT(*) = 19
FROM pg_indexes
WHERE schemaname = 'dw'

UNION ALL
SELECT 'indices_explicitos_fato', COUNT(*), 7, COUNT(*) = 7
FROM pg_indexes
WHERE schemaname = 'dw' AND indexname LIKE 'ix_fato_%';

SELECT 'dim_data' AS tabela, COUNT(*) AS membros_desconhecidos
FROM dw.dim_data WHERE data_sk = 0
UNION ALL
SELECT 'dim_produto', COUNT(*) FROM dw.dim_produto WHERE produto_sk = 0
UNION ALL
SELECT 'dim_cliente', COUNT(*) FROM dw.dim_cliente WHERE cliente_sk = 0
UNION ALL
SELECT 'dim_territorio', COUNT(*) FROM dw.dim_territorio WHERE territorio_sk = 0
UNION ALL
SELECT 'dim_vendedor', COUNT(*) FROM dw.dim_vendedor WHERE vendedor_sk = 0;
