param(
    [string]$Container = "olap_etl_adventureworks_sqlserver",
    [string]$Backup = ""
)

$ErrorActionPreference = "Stop"

if (-not $env:ADW_SQL_SENHA) {
    throw "Defina a variavel de ambiente ADW_SQL_SENHA antes de executar."
}

$sql = Join-Path $PSScriptRoot "..\sql"
$tmp = Join-Path $env:TEMP "adw_preparar_origem"
New-Item -ItemType Directory -Force $tmp | Out-Null

$wrapper = Join-Path $tmp "sqlcmd_sa.sh"
$linhas = "#!/bin/bash`n" +
    "/opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P `"`$MSSQL_SA_PASSWORD`" -C `"`$@`" -v ADW_SQL_SENHA=`"`$ADW_SQL_SENHA`"`n"
[IO.File]::WriteAllText($wrapper, $linhas)

if ($Backup) {
    if (-not (Test-Path $Backup)) { throw "Backup nao encontrado: $Backup" }
    docker exec -u 0 $Container mkdir -p /var/opt/mssql/backup
    docker cp $Backup "${Container}:/var/opt/mssql/backup/AdventureWorks2016.bak"
    docker exec -u 0 $Container chmod 644 /var/opt/mssql/backup/AdventureWorks2016.bak
}

docker cp $wrapper "${Container}:/tmp/sqlcmd_sa.sh"
docker cp (Join-Path $sql "00_origem_restaurar.sql") "${Container}:/tmp/00_origem_restaurar.sql"
docker cp (Join-Path $sql "00_origem_login_leitura.sql") "${Container}:/tmp/00_origem_login_leitura.sql"

$existe = docker exec -e ADW_SQL_SENHA $Container bash /tmp/sqlcmd_sa.sh -h -1 -W -Q "SET NOCOUNT ON; SELECT CASE WHEN DB_ID(N'AdventureWorks2016_olap_lab') IS NULL THEN 'nao' ELSE 'sim' END"
if ($existe -match "sim") {
    Write-Host "Banco AdventureWorks2016_olap_lab ja existe. Restauracao ignorada."
} else {
    docker exec -e ADW_SQL_SENHA $Container bash /tmp/sqlcmd_sa.sh -i /tmp/00_origem_restaurar.sql -b
    if ($LASTEXITCODE -ne 0) { throw "Falha na restauracao." }
}

docker exec -e ADW_SQL_SENHA $Container bash /tmp/sqlcmd_sa.sh -i /tmp/00_origem_login_leitura.sql -b
if ($LASTEXITCODE -ne 0) { throw "Falha ao criar o login de leitura." }

Write-Host "Origem pronta: banco AdventureWorks2016_olap_lab e login olap_etl_reader."
