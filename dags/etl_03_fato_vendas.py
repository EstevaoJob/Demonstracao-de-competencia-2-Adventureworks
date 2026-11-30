from datetime import datetime, timezone

from airflow.providers.standard.operators.trigger_dagrun import TriggerDagRunOperator
from airflow.sdk import dag, task

from etl_comum import conectar_postgres, lote

SQL_LOTE = """
INSERT INTO dw.fato_vendas (venda_sk, data_sk, produto_sk, cliente_sk, territorio_sk,
    vendedor_sk, sales_order_id, sales_order_detail_id, quantidade, preco_unitario,
    percentual_desconto, valor_linha, custo_padrao, total_pedido, data_modificacao_origem)
SELECT sales_order_detail_id, to_char(data_pedido, 'YYYYMMDD')::integer, product_id,
    customer_id, COALESCE(territory_id, 0), COALESCE(sales_person_id, 0),
    sales_order_id, sales_order_detail_id, quantidade, preco_unitario,
    percentual_desconto, valor_linha, custo_padrao, total_pedido, data_modificacao_origem
FROM stg.pedido_item
WHERE sales_order_detail_id BETWEEN %s AND %s
ON CONFLICT (venda_sk) DO UPDATE SET
    data_sk = EXCLUDED.data_sk, produto_sk = EXCLUDED.produto_sk,
    cliente_sk = EXCLUDED.cliente_sk, territorio_sk = EXCLUDED.territorio_sk,
    vendedor_sk = EXCLUDED.vendedor_sk, sales_order_id = EXCLUDED.sales_order_id,
    sales_order_detail_id = EXCLUDED.sales_order_detail_id, quantidade = EXCLUDED.quantidade,
    preco_unitario = EXCLUDED.preco_unitario, percentual_desconto = EXCLUDED.percentual_desconto,
    valor_linha = EXCLUDED.valor_linha, custo_padrao = EXCLUDED.custo_padrao,
    total_pedido = EXCLUDED.total_pedido,
    data_modificacao_origem = EXCLUDED.data_modificacao_origem
"""


@dag(
    dag_id="etl_03_fato_vendas",
    description="Carga incremental da tabela fato_vendas a partir do esquema stg",
    schedule=None,
    start_date=datetime(2026, 11, 1, tzinfo=timezone.utc),
    catchup=False,
    max_active_runs=1,
    is_paused_upon_creation=True,
    tags=["unisales", "olap", "etl", "incremental", "fato"],
)
def etl_03_fato_vendas():
    @task
    def fato_vendas():
        destino = conectar_postgres()
        try:
            cursor = destino.cursor()
            cursor.execute("SELECT sales_order_detail_id FROM stg.pedido_item ORDER BY 1")
            ids = [r[0] for r in cursor.fetchall()]
            tamanho = lote()
            total = 0
            lotes = 0
            for inicio in range(0, len(ids), tamanho):
                faixa = ids[inicio:inicio + tamanho]
                cursor.execute(SQL_LOTE, (faixa[0], faixa[-1]))
                destino.commit()
                total += len(faixa)
                lotes += 1
            return {"registros_processados": total, "lotes": lotes}
        except Exception:
            destino.rollback()
            raise
        finally:
            destino.close()

    disparar_validacao = TriggerDagRunOperator(
        task_id="disparar_etl_04_validacao",
        trigger_dag_id="etl_04_validacao",
        wait_for_completion=True,
        deferrable=True,
        poke_interval=5,
    )

    fato_vendas() >> disparar_validacao


etl_03_fato_vendas()
