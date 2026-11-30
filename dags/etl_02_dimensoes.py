from datetime import datetime, timezone

from airflow.providers.standard.operators.trigger_dagrun import TriggerDagRunOperator
from airflow.sdk import dag, task

from etl_comum import executar_no_dw

SQL_CLIENTE = """
INSERT INTO dw.dim_cliente (cliente_sk, customer_id, tipo_cliente, nome, person_id, store_id)
SELECT customer_id, customer_id, tipo_cliente, nome, person_id, store_id
FROM stg.cliente
ON CONFLICT (customer_id) DO UPDATE SET
    tipo_cliente = EXCLUDED.tipo_cliente, nome = EXCLUDED.nome,
    person_id = EXCLUDED.person_id, store_id = EXCLUDED.store_id
"""

SQL_PRODUTO = """
INSERT INTO dw.dim_produto (produto_sk, product_id, nome, numero_produto, categoria,
    subcategoria, custo_padrao, preco_lista, data_inicio_venda, data_fim_venda)
SELECT product_id, product_id, nome, numero_produto, categoria,
    subcategoria, custo_padrao, preco_lista, data_inicio_venda, data_fim_venda
FROM stg.produto
ON CONFLICT (product_id) DO UPDATE SET
    nome = EXCLUDED.nome, numero_produto = EXCLUDED.numero_produto,
    categoria = EXCLUDED.categoria, subcategoria = EXCLUDED.subcategoria,
    custo_padrao = EXCLUDED.custo_padrao, preco_lista = EXCLUDED.preco_lista,
    data_inicio_venda = EXCLUDED.data_inicio_venda, data_fim_venda = EXCLUDED.data_fim_venda
"""

SQL_TERRITORIO = """
INSERT INTO dw.dim_territorio (territorio_sk, territory_id, nome, pais_codigo, grupo)
SELECT territory_id, territory_id, nome, pais_codigo, grupo
FROM stg.territorio
ON CONFLICT (territory_id) DO UPDATE SET
    nome = EXCLUDED.nome, pais_codigo = EXCLUDED.pais_codigo, grupo = EXCLUDED.grupo
"""

SQL_VENDEDOR = """
INSERT INTO dw.dim_vendedor (vendedor_sk, business_entity_id, territory_id, nome, quota, comissao_pct)
SELECT business_entity_id, business_entity_id, territory_id, nome, quota, comissao_pct
FROM stg.vendedor
ON CONFLICT (business_entity_id) DO UPDATE SET
    territory_id = EXCLUDED.territory_id, nome = EXCLUDED.nome,
    quota = EXCLUDED.quota, comissao_pct = EXCLUDED.comissao_pct
"""

SQL_DATA = """
INSERT INTO dw.dim_data (data_sk, data, ano, trimestre, mes, nome_mes, semana, dia_semana)
SELECT to_char(data, 'YYYYMMDD')::integer, data,
    EXTRACT(YEAR FROM data)::smallint, EXTRACT(QUARTER FROM data)::smallint,
    EXTRACT(MONTH FROM data)::smallint,
    (ARRAY['Janeiro','Fevereiro','Marco','Abril','Maio','Junho','Julho','Agosto',
           'Setembro','Outubro','Novembro','Dezembro'])[EXTRACT(MONTH FROM data)::integer],
    EXTRACT(WEEK FROM data)::smallint, EXTRACT(ISODOW FROM data)::smallint
FROM stg.data_pedido
ON CONFLICT (data_sk) DO UPDATE SET
    data = EXCLUDED.data, ano = EXCLUDED.ano, trimestre = EXCLUDED.trimestre,
    mes = EXCLUDED.mes, nome_mes = EXCLUDED.nome_mes, semana = EXCLUDED.semana,
    dia_semana = EXCLUDED.dia_semana
"""


@dag(
    dag_id="etl_02_dimensoes",
    description="Carga integral das cinco dimensoes a partir do esquema stg",
    schedule=None,
    start_date=datetime(2026, 11, 1, tzinfo=timezone.utc),
    catchup=False,
    max_active_runs=1,
    max_active_tasks=2,
    is_paused_upon_creation=True,
    tags=["unisales", "olap", "etl", "dimensoes"],
)
def etl_02_dimensoes():
    @task
    def dim_cliente():
        return executar_no_dw("dim_cliente", SQL_CLIENTE)

    @task
    def dim_produto():
        return executar_no_dw("dim_produto", SQL_PRODUTO)

    @task
    def dim_territorio():
        return executar_no_dw("dim_territorio", SQL_TERRITORIO)

    @task
    def dim_vendedor():
        return executar_no_dw("dim_vendedor", SQL_VENDEDOR)

    @task
    def dim_data():
        return executar_no_dw("dim_data", SQL_DATA)

    disparar_fato = TriggerDagRunOperator(
        task_id="disparar_etl_03_fato_vendas",
        trigger_dag_id="etl_03_fato_vendas",
        wait_for_completion=True,
        deferrable=True,
        poke_interval=5,
    )

    [dim_cliente(), dim_produto(), dim_territorio(), dim_vendedor(), dim_data()] >> disparar_fato


etl_02_dimensoes()
