from datetime import datetime, timezone

from airflow.sdk import dag, task

from etl_comum import conectar_postgres, conectar_sqlserver


@dag(
    dag_id="etl_04_validacao",
    description="Conciliacao entre origem e destino apos a carga",
    schedule=None,
    start_date=datetime(2026, 11, 1, tzinfo=timezone.utc),
    catchup=False,
    max_active_runs=1,
    is_paused_upon_creation=True,
    tags=["unisales", "olap", "etl", "validacao"],
)
def etl_04_validacao():
    @task
    def validar_resultado():
        origem = conectar_sqlserver()
        destino = conectar_postgres()
        try:
            a = origem.cursor()
            a.execute("SELECT COUNT_BIG(*) FROM Sales.SalesOrderDetail")
            total_origem = int(a.fetchone()[0])
            b = destino.cursor()
            b.execute("SELECT COUNT(*) FROM dw.fato_vendas")
            total_destino = int(b.fetchone()[0])
            b.execute(
                """
                SELECT COUNT(*) FROM (
                    SELECT sales_order_id, sales_order_detail_id
                    FROM dw.fato_vendas
                    GROUP BY sales_order_id, sales_order_detail_id
                    HAVING COUNT(*) > 1
                ) AS repetidos
                """
            )
            repetidos = int(b.fetchone()[0])
            b.execute(
                """
                SELECT COUNT(*) FROM stg.pedido_item AS s
                LEFT JOIN dw.fato_vendas AS f
                    ON f.sales_order_detail_id = s.sales_order_detail_id
                WHERE f.venda_sk IS NULL
                """
            )
            fora_do_dw = int(b.fetchone()[0])
            if total_origem != total_destino or repetidos or fora_do_dw:
                raise RuntimeError(
                    f"Falha de conciliacao: origem={total_origem}, "
                    f"destino={total_destino}, repetidos={repetidos}, fora_do_dw={fora_do_dw}"
                )
            return {"origem": total_origem, "destino": total_destino,
                    "duplicados": repetidos, "stage_fora_do_dw": fora_do_dw, "status": "CONCILIADO"}
        finally:
            origem.close()
            destino.close()

    validar_resultado()


etl_04_validacao()
