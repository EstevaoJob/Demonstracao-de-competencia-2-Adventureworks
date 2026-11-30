:ON ERROR EXIT
IF DB_ID(N'AdventureWorks2016_olap_lab') IS NOT NULL
    THROW 51020, 'O banco AdventureWorks2016_olap_lab ja existe. Nada foi restaurado.', 1;
GO
RESTORE DATABASE [AdventureWorks2016_olap_lab]
FROM DISK = N'/var/opt/mssql/backup/AdventureWorks2016.bak'
WITH
    MOVE N'AdventureWorks2016_Data' TO N'/var/opt/mssql/data/AdventureWorks2016_olap_lab.mdf',
    MOVE N'AdventureWorks2016_Log' TO N'/var/opt/mssql/data/AdventureWorks2016_olap_lab_log.ldf',
    STATS = 25;
GO
