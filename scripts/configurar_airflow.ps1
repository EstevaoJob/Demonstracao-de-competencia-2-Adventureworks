param(
    [string]$Container = "olap_etl_airflow_standalone",
    [string]$SqlHost = "olap_etl_adventureworks_sqlserver",
    [string]$PgHost = "olap_etl_dw_postgres"
)

foreach ($nome in "ADW_SQL_USUARIO", "ADW_SQL_SENHA", "ADW_PG_USUARIO", "ADW_PG_SENHA") {
    if (-not [Environment]::GetEnvironmentVariable($nome)) {
        throw "Defina a variavel de ambiente $nome antes de executar."
    }
}

docker exec $Container airflow connections delete adventureworks_sql_leitura 2>$null
docker exec $Container airflow connections add adventureworks_sql_leitura `
    --conn-type mssql --conn-host $SqlHost --conn-port 1433 `
    --conn-login $env:ADW_SQL_USUARIO --conn-password $env:ADW_SQL_SENHA

docker exec $Container airflow connections delete postgres_dw_gravacao 2>$null
docker exec $Container airflow connections add postgres_dw_gravacao `
    --conn-type postgres --conn-host $PgHost --conn-port 5432 `
    --conn-login $env:ADW_PG_USUARIO --conn-password $env:ADW_PG_SENHA

docker exec $Container airflow variables set adw_banco_origem AdventureWorks2016_olap_lab
docker exec $Container airflow variables set adw_banco_destino dwh_olap
docker exec $Container airflow variables set adw_tamanho_lote 1000
