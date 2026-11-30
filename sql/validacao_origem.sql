:ON ERROR EXIT
IF DB_ID(N'AdventureWorks2016_olap_lab') IS NULL
    THROW 51010, 'Banco AdventureWorks2016_olap_lab nao encontrado.', 1;
IF (SELECT state FROM sys.databases WHERE name = N'AdventureWorks2016_olap_lab') <> 0
    THROW 51011, 'Banco nao esta ONLINE.', 1;
GO
USE [AdventureWorks2016_olap_lab];
GO
SET NOCOUNT ON;
DECLARE @Obrigatorias TABLE (Esquema sysname, Tabela sysname, Coluna sysname);
INSERT INTO @Obrigatorias (Esquema, Tabela, Coluna) VALUES
('Sales','SalesOrderHeader','SalesOrderID'),
('Sales','SalesOrderHeader','CustomerID'),
('Sales','SalesOrderHeader','SalesPersonID'),
('Sales','SalesOrderHeader','TerritoryID'),
('Sales','SalesOrderHeader','OrderDate'),
('Sales','SalesOrderHeader','ModifiedDate'),
('Sales','SalesOrderHeader','TotalDue'),
('Sales','SalesOrderDetail','SalesOrderID'),
('Sales','SalesOrderDetail','SalesOrderDetailID'),
('Sales','SalesOrderDetail','ProductID'),
('Sales','SalesOrderDetail','OrderQty'),
('Sales','SalesOrderDetail','UnitPrice'),
('Sales','SalesOrderDetail','UnitPriceDiscount'),
('Sales','SalesOrderDetail','LineTotal'),
('Sales','SalesOrderDetail','ModifiedDate'),
('Production','Product','ProductID'),
('Production','Product','Name'),
('Production','Product','ProductSubcategoryID'),
('Production','Product','ModifiedDate'),
('Production','ProductSubcategory','ProductSubcategoryID'),
('Production','ProductSubcategory','ProductCategoryID'),
('Production','ProductSubcategory','Name'),
('Production','ProductCategory','ProductCategoryID'),
('Production','ProductCategory','Name'),
('Sales','Customer','CustomerID'),
('Sales','Customer','PersonID'),
('Sales','Customer','StoreID'),
('Sales','Customer','TerritoryID'),
('Person','Person','BusinessEntityID'),
('Person','Person','FirstName'),
('Person','Person','LastName'),
('Sales','Store','BusinessEntityID'),
('Sales','Store','Name'),
('Sales','SalesTerritory','TerritoryID'),
('Sales','SalesTerritory','Name'),
('Sales','SalesPerson','BusinessEntityID'),
('Sales','SalesPerson','TerritoryID');

PRINT '=== CAMPOS AUSENTES (ideal: nenhuma linha) ===';
SELECT o.Esquema, o.Tabela, o.Coluna
FROM @Obrigatorias AS o
LEFT JOIN sys.schemas AS s ON s.name = o.Esquema
LEFT JOIN sys.tables AS t ON t.schema_id = s.schema_id AND t.name = o.Tabela
LEFT JOIN sys.columns AS c ON c.object_id = t.object_id AND c.name = o.Coluna
WHERE c.column_id IS NULL
ORDER BY o.Esquema, o.Tabela, o.Coluna;

IF EXISTS (
    SELECT 1
    FROM @Obrigatorias AS o
    LEFT JOIN sys.schemas AS s ON s.name = o.Esquema
    LEFT JOIN sys.tables AS t ON t.schema_id = s.schema_id AND t.name = o.Tabela
    LEFT JOIN sys.columns AS c ON c.object_id = t.object_id AND c.name = o.Coluna
    WHERE c.column_id IS NULL
)
    THROW 51012, 'Uma ou mais tabelas/colunas esperadas nao existem.', 1;
SELECT COUNT(*) AS CamposObrigatoriosConferidos FROM @Obrigatorias;
GO
PRINT '=== CONTAGENS DAS TABELAS DE ORIGEM ===';
SELECT 'Sales.SalesOrderHeader' AS Tabela, COUNT_BIG(*) AS Registros FROM Sales.SalesOrderHeader
UNION ALL SELECT 'Sales.SalesOrderDetail', COUNT_BIG(*) FROM Sales.SalesOrderDetail
UNION ALL SELECT 'Production.Product', COUNT_BIG(*) FROM Production.Product
UNION ALL SELECT 'Production.ProductSubcategory', COUNT_BIG(*) FROM Production.ProductSubcategory
UNION ALL SELECT 'Production.ProductCategory', COUNT_BIG(*) FROM Production.ProductCategory
UNION ALL SELECT 'Sales.Customer', COUNT_BIG(*) FROM Sales.Customer
UNION ALL SELECT 'Person.Person', COUNT_BIG(*) FROM Person.Person
UNION ALL SELECT 'Sales.Store', COUNT_BIG(*) FROM Sales.Store
UNION ALL SELECT 'Sales.SalesTerritory', COUNT_BIG(*) FROM Sales.SalesTerritory
UNION ALL SELECT 'Sales.SalesPerson', COUNT_BIG(*) FROM Sales.SalesPerson;
GO
PRINT '=== VALIDACAO DO GRAO DE FATO E DOS RELACIONAMENTOS PRINCIPAIS ===';
SELECT
    COUNT_BIG(*) AS LinhasItens,
    COUNT_BIG(DISTINCT d.SalesOrderDetailID) AS DetalhesDistintos,
    SUM(CASE WHEN h.SalesOrderID IS NULL THEN 1 ELSE 0 END) AS ItensSemPedido,
    SUM(CASE WHEN p.ProductID IS NULL THEN 1 ELSE 0 END) AS ItensSemProduto,
    SUM(CASE WHEN h.SalesOrderID IS NOT NULL AND c.CustomerID IS NULL THEN 1 ELSE 0 END) AS ItensSemCliente,
    SUM(CASE WHEN h.OrderDate IS NULL THEN 1 ELSE 0 END) AS ItensSemData,
    MIN(h.OrderDate) AS PrimeiraDataPedido,
    MAX(h.OrderDate) AS UltimaDataPedido
FROM Sales.SalesOrderDetail AS d
LEFT JOIN Sales.SalesOrderHeader AS h ON h.SalesOrderID = d.SalesOrderID
LEFT JOIN Production.Product AS p ON p.ProductID = d.ProductID
LEFT JOIN Sales.Customer AS c ON c.CustomerID = h.CustomerID;

SELECT COUNT_BIG(*) AS ParesDuplicados
FROM (
    SELECT SalesOrderID, SalesOrderDetailID
    FROM Sales.SalesOrderDetail
    GROUP BY SalesOrderID, SalesOrderDetailID
    HAVING COUNT_BIG(*) > 1
) AS duplicidades;
GO
