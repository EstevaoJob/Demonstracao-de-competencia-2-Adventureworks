DO $validacao_dw$
DECLARE
    falhas text;
BEGIN
    WITH testes(nome, aprovado) AS (
        VALUES
        ('tabelas', (
            SELECT COUNT(*) = 6
            FROM information_schema.tables
            WHERE table_schema = 'dw'
              AND table_type = 'BASE TABLE'
              AND table_name IN (
                'dim_data', 'dim_produto', 'dim_cliente',
                'dim_territorio', 'dim_vendedor', 'fato_vendas'
              )
        )),
        ('chaves_primarias', (
            SELECT COUNT(*) = 6
            FROM pg_constraint
            WHERE connamespace = 'dw'::regnamespace
              AND contype = 'p'
        )),
        ('chaves_estrangeiras', (
            SELECT COUNT(*) = 5
            FROM pg_constraint
            WHERE connamespace = 'dw'::regnamespace
              AND contype = 'f'
              AND convalidated
        )),
        ('restricoes_unicas', (
            SELECT COUNT(*) = 6
            FROM pg_constraint
            WHERE connamespace = 'dw'::regnamespace
              AND contype = 'u'
        )),
        ('indices_totais', (
            SELECT COUNT(*) = 19
            FROM pg_indexes
            WHERE schemaname = 'dw'
        )),
        ('indices_fato', (
            SELECT COUNT(*) = 7
            FROM pg_indexes
            WHERE schemaname = 'dw'
              AND indexname LIKE 'ix_fato_%'
        )),
        ('membros_desconhecidos', (
            SELECT
                (SELECT COUNT(*) FROM dw.dim_data WHERE data_sk = 0) = 1
                AND (SELECT COUNT(*) FROM dw.dim_produto WHERE produto_sk = 0) = 1
                AND (SELECT COUNT(*) FROM dw.dim_cliente WHERE cliente_sk = 0) = 1
                AND (SELECT COUNT(*) FROM dw.dim_territorio WHERE territorio_sk = 0) = 1
                AND (SELECT COUNT(*) FROM dw.dim_vendedor WHERE vendedor_sk = 0) = 1
        )),
        ('territorio_vendedor', NOT EXISTS (
            SELECT 1
            FROM dw.dim_vendedor v
            WHERE v.territory_id IS NOT NULL
              AND NOT EXISTS (
                  SELECT 1 FROM dw.dim_territorio t
                  WHERE t.territory_id = v.territory_id
              )
        ))
    )
    SELECT string_agg(nome, ', ')
    INTO falhas
    FROM testes
    WHERE NOT aprovado;

    IF falhas IS NOT NULL THEN
        RAISE EXCEPTION 'Validacao DW reprovada: %', falhas;
    END IF;

    RAISE NOTICE 'APROVADO: 8 verificacoes estritas do DW';
END
$validacao_dw$;
