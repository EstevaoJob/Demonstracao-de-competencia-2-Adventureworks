from datetime import datetime, timezone

from airflow.providers.standard.operators.trigger_dagrun import TriggerDagRunOperator
from airflow.sdk import dag, task

from etl_comum import carregar_stage, conectar_postgres, conectar_sqlserver

CONSULTA_ITENS = """
SELECT d.SalesOrderDetailID, d.SalesOrderID,
       CAST(h.OrderDate AS date) AS data_pedido,
       d.ProductID, h.CustomerID, h.TerritoryID, h.SalesPersonID,
       d.OrderQty, d.UnitPrice, d.UnitPriceDiscount,
       d.LineTotal, p.StandardCost, h.TotalDue,
       CASE WHEN h.ModifiedDate >= d.ModifiedDate
            THEN h.ModifiedDate ELSE d.ModifiedDate END
FROM Sales.SalesOrderDetail AS d
INNER JOIN Sales.SalesOrderHeader AS h ON h.SalesOrderID = d.SalesOrderID
INNER JOIN Production.Product AS p ON p.ProductID = d.ProductID
WHERE d.SalesOrderDetailID > ?
   OR d.ModifiedDate >= ?
   OR h.ModifiedDate >= ?
ORDER BY d.SalesOrderDetailID
"""


@dag(
    dag_id="etl_01_stage",
    description="Extracao da origem para o esquema stg",
    schedule="0 */3 * * *",
    start_date=datetime(2026, 11, 1, tzinfo=timezone.utc),
    catchup=False,
    max_active_runs=1,
    max_active_tasks=2,
    is_paused_upon_creation=True,
    tags=["unisales", "olap", "etl", "stage"],
)
def etl_01_stage():
    @task
    def validar_conexoes():
        origem = conectar_sqlserver()
        destino = conectar_postgres()
        try:
            a = origem.cursor()
            a.execute("SELECT COUNT_BIG(*) FROM Sales.SalesOrderDetail")
            itens_origem = int(a.fetchone()[0])
            b = destino.cursor()
            b.execute("SELECT COUNT(*) FROM dw.fato_vendas")
            return {"origem_itens": itens_origem, "destino_itens_antes": int(b.fetchone()[0])}
        finally:
            origem.close()
            destino.close()

    @task
    def stg_cliente():
        consulta = """
        SELECT DISTINCT c.CustomerID, c.PersonID, c.StoreID,
           CASE WHEN c.PersonID IS NOT NULL THEN 'Pessoa' ELSE 'Loja' END,
           CASE WHEN c.PersonID IS NOT NULL
                THEN NULLIF(LTRIM(RTRIM(CONCAT(p.FirstName,' ',p.LastName))), '')
                ELSE s.Name END
        FROM Sales.Customer AS c
        INNER JOIN Sales.SalesOrderHeader AS h ON h.CustomerID = c.CustomerID
        LEFT JOIN Person.Person AS p ON p.BusinessEntityID = c.PersonID
        LEFT JOIN Sales.Store AS s ON s.BusinessEntityID = c.StoreID
        ORDER BY c.CustomerID
        """
        return carregar_stage(
            "cliente", consulta,
            ["customer_id", "person_id", "store_id", "tipo_cliente", "nome"],
            lambda r: (int(r[0]), r[1], r[2], str(r[3]), r[4]),
        )

    @task
    def stg_produto():
        consulta = """
        SELECT p.ProductID, p.Name, p.ProductNumber,
               pc.Name AS categoria, ps.Name AS subcategoria,
               p.StandardCost, p.ListPrice,
               CAST(p.SellStartDate AS date), CAST(p.SellEndDate AS date)
        FROM Production.Product AS p
        LEFT JOIN Production.ProductSubcategory AS ps
            ON ps.ProductSubcategoryID = p.ProductSubcategoryID
        LEFT JOIN Production.ProductCategory AS pc
            ON pc.ProductCategoryID = ps.ProductCategoryID
        ORDER BY p.ProductID
        """
        return carregar_stage(
            "produto", consulta,
            ["product_id", "nome", "numero_produto", "categoria", "subcategoria",
             "custo_padrao", "preco_lista", "data_inicio_venda", "data_fim_venda"],
            lambda r: (int(r[0]), r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8]),
        )

    @task
    def stg_territorio():
        consulta = """
        SELECT TerritoryID, Name, CountryRegionCode, [Group]
        FROM Sales.SalesTerritory ORDER BY TerritoryID
        """
        return carregar_stage(
            "territorio", consulta,
            ["territory_id", "nome", "pais_codigo", "grupo"],
            lambda r: (int(r[0]), r[1], r[2], r[3]),
        )

    @task
    def stg_vendedor():
        consulta = """
        SELECT sp.BusinessEntityID, sp.TerritoryID,
               NULLIF(LTRIM(RTRIM(CONCAT(p.FirstName, ' ', p.LastName))), ''),
               sp.SalesQuota, sp.CommissionPct
        FROM Sales.SalesPerson AS sp
        LEFT JOIN Person.Person AS p
            ON p.BusinessEntityID = sp.BusinessEntityID
        ORDER BY sp.BusinessEntityID
        """
        return carregar_stage(
            "vendedor", consulta,
            ["business_entity_id", "territory_id", "nome", "quota", "comissao_pct"],
            lambda r: (int(r[0]), r[1], r[2], r[3], r[4]),
        )

    @task
    def stg_data_pedido():
        consulta = """
        SELECT DISTINCT CAST(OrderDate AS date) AS data
        FROM Sales.SalesOrderHeader
        ORDER BY data
        """
        return carregar_stage("data_pedido", consulta, ["data"], lambda r: (r[0],))

    @task
    def stg_pedido_item():
        destino = conectar_postgres()
        try:
            cursor = destino.cursor()
            cursor.execute(
                """
                SELECT COALESCE(MAX(sales_order_detail_id), 0),
                       COALESCE(MAX(data_modificacao_origem), TIMESTAMP '1900-01-01')
                FROM dw.fato_vendas
                """
            )
            maior_id, marca = cursor.fetchone()
        finally:
            destino.close()
        resultado = carregar_stage(
            "pedido_item", CONSULTA_ITENS,
            ["sales_order_detail_id", "sales_order_id", "data_pedido", "product_id",
             "customer_id", "territory_id", "sales_person_id", "quantidade",
             "preco_unitario", "percentual_desconto", "valor_linha", "custo_padrao",
             "total_pedido", "data_modificacao_origem"],
            lambda r: (int(r[0]), int(r[1]), r[2], int(r[3]), int(r[4]), r[5], r[6],
                       int(r[7]), r[8], r[9], r[10], r[11], r[12], r[13]),
            (int(maior_id), marca, marca),
        )
        resultado["marca_dagua_anterior"] = str(marca)
        return resultado

    disparar_dimensoes = TriggerDagRunOperator(
        task_id="disparar_etl_02_dimensoes",
        trigger_dag_id="etl_02_dimensoes",
        wait_for_completion=True,
        deferrable=True,
        poke_interval=5,
    )

    conexoes = validar_conexoes()
    extracoes = [stg_cliente(), stg_produto(), stg_territorio(), stg_vendedor(),
                 stg_data_pedido(), stg_pedido_item()]
    conexoes >> extracoes >> disparar_dimensoes


etl_01_stage()
