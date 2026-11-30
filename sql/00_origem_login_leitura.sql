:ON ERROR EXIT
IF SUSER_ID(N'olap_etl_reader') IS NULL
    CREATE LOGIN [olap_etl_reader] WITH PASSWORD = N'$(ADW_SQL_SENHA)', CHECK_POLICY = ON;
GO
USE [AdventureWorks2016_olap_lab];
GO
IF USER_ID(N'olap_etl_reader') IS NULL
    CREATE USER [olap_etl_reader] FOR LOGIN [olap_etl_reader];
GO
IF IS_ROLEMEMBER(N'db_datareader', N'olap_etl_reader') <> 1
    ALTER ROLE [db_datareader] ADD MEMBER [olap_etl_reader];
GO
