# ETL incremental e OLAP com AdventureWorks

Demonstração de competência (UniSales): carga do AdventureWorks 2016 (SQL Server) em um Data Warehouse em esquema estrela no PostgreSQL 16, orquestrada pelo Apache Airflow 3.3.2.

![Modelo de integração e etapas](diagramas/modelo_integracao_etapas.png)

## Estrutura

- `dags/etl_comum.py`: conexões, leitura de Variables, carga das tabelas de stage e execução de comandos SQL no destino.
- `dags/etl_01_stage.py`: extrai as tabelas da origem para o esquema `stg` (as tabelas de stage são truncadas a cada execução) e dispara a DAG 02.
- `dags/etl_02_dimensoes.py`: carga integral das cinco dimensões a partir do stage, com UPSERT, e disparo da DAG 03.
- `dags/etl_03_fato_vendas.py`: carga incremental da `fato_vendas` a partir do stage, em lotes, e disparo da DAG 04.
- `dags/etl_04_validacao.py`: conciliação entre origem, stage e destino.
- `sql/00_origem_restaurar.sql` e `sql/00_origem_login_leitura.sql`: restauram o backup no SQL Server de origem e criam o login de leitura.
- `sql/01_schema.sql`: DDL do esquema `dw`. Contém `DROP SCHEMA dw CASCADE`, então só deve ser aplicado em um banco novo.
- `sql/02_role_e_permissoes_dw.sql`: cria a role de gravação `olap_etl_writer` e concede as permissões no esquema `dw`.
- `sql/02_stage.sql` e `sql/02_stage_permissoes.sql`: DDL do esquema `stg` e permissões da role de gravação.
- `sql/05_kpis_olap.sql`: dez KPIs e cinco consultas OLAP (a análise por território é ordenada por país).
- `sql/03_verificar_dw.sql`, `sql/04_validacao_estrita_dw.sql`, `sql/validacao_origem.sql`: verificações.
- `sqlserver_origem/compose.yaml`: container do SQL Server de origem.
- `airflow_local/compose.yaml`: container do Airflow.
- `docker-compose.yml`: container do PostgreSQL de destino.
- `scripts/preparar_origem.ps1`: restaura o backup e cria o login de leitura na origem.
- `scripts/configurar_airflow.ps1`: cria as Connections e Variables do Airflow.

## Pré-requisitos

- Docker Desktop com Compose e PowerShell. Os comandos abaixo são para PowerShell, executados na raiz do repositório.
- Memória para o SQL Server (limite de 3 GB no compose) e para o Airflow (limite de 2,5 GB).
- O arquivo `AdventureWorks2016.bak`, que não é versionado e vem do exemplo oficial da Microsoft.
- Portas livres no computador: 14333 (SQL Server), 54329 (PostgreSQL) e 8080 (Airflow). As três são publicadas só em `127.0.0.1`.
- Nenhum Dockerfile é necessário. A imagem oficial `apache/airflow:3.3.2` já traz `pyodbc`, `psycopg2` e o ODBC Driver 18 for SQL Server.

O compose do SQL Server define `ACCEPT_EULA: "Y"`. Subir esse container significa aceitar os termos de licença do SQL Server.

## Contas e senhas

Nenhuma credencial fica no código. As senhas entram por variáveis de ambiente da sessão do PowerShell e por um arquivo `.env` local, que não é versionado.

| Conta | Onde existe | Para que serve |
|---|---|---|
| `sa` | SQL Server de origem | administração do container, usada só pelo script de preparo |
| `olap_etl_reader` | SQL Server de origem | leitura (`db_datareader`) no banco `AdventureWorks2016_olap_lab`, usada pela DAG |
| `olap_dw` | PostgreSQL de destino | administrador do banco `dwh_olap`, criado pelo compose |
| `olap_etl_writer` | PostgreSQL de destino | gravação nos esquemas `dw` e `stg`, usada pela DAG |

A senha da conta `olap_etl_reader` deve atender à política de senhas do SQL Server (comprimento e complexidade). Use senhas diferentes para cada conta.

## Instalação do zero

1. Defina as variáveis da sessão:

```powershell
$env:MSSQL_SA_PASSWORD = "<senha do sa>"
$env:ADW_SQL_USUARIO = "olap_etl_reader"
$env:ADW_SQL_SENHA = "<senha do olap_etl_reader>"
$env:ADW_PG_USUARIO = "olap_etl_writer"
$env:ADW_PG_SENHA = "<senha do olap_etl_writer>"
```

2. Copie `.env.example` para `.env` e preencha `POSTGRES_PASSWORD` (senha do `olap_dw`).

3. Suba o SQL Server de origem e o PostgreSQL de destino. O primeiro compose cria a rede `olap_etl_adventureworks` e o segundo cria a rede `olap_etl_dw_network`, que o Airflow usa como redes externas:

```powershell
docker compose -f sqlserver_origem/compose.yaml up -d
docker compose up -d
```

4. Restaure o backup na origem e crie o login de leitura. O script ignora a restauração se o banco já existir:

```powershell
.\scripts\preparar_origem.ps1 -Backup "C:\caminho\AdventureWorks2016.bak"
```

5. Aplique os scripts no banco `dwh_olap`, nesta ordem:

```powershell
foreach ($f in "01_schema", "02_role_e_permissoes_dw", "02_stage", "02_stage_permissoes") {
    docker cp "sql\$f.sql" "olap_etl_dw_postgres:/tmp/$f.sql"
    docker exec -e ADW_PG_SENHA olap_etl_dw_postgres psql -U olap_dw -d dwh_olap -v ON_ERROR_STOP=1 -q -f "/tmp/$f.sql"
}
```

6. Suba o Airflow e aguarde cerca de um minuto até a interface responder em `http://localhost:8080`:

```powershell
docker compose -f airflow_local/compose.yaml up -d
```

A senha do usuário administrador é gerada na primeira inicialização e fica em `/opt/airflow/simple_auth_manager_passwords.json.generated`, dentro do container.

7. Crie as Connections e Variables do Airflow:

```powershell
.\scripts\configurar_airflow.ps1
```

8. Ative as quatro DAGs e dispare a primeira:

```powershell
foreach ($d in "etl_01_stage", "etl_02_dimensoes", "etl_03_fato_vendas", "etl_04_validacao") {
    docker exec olap_etl_airflow_standalone airflow dags unpause $d
}
docker exec olap_etl_airflow_standalone airflow dags trigger etl_01_stage
```

A `etl_01_stage` dispara a `etl_02_dimensoes`, que dispara a `etl_03_fato_vendas`, que dispara a `etl_04_validacao`. Nenhuma DAG tem agendamento (`schedule=None`). O acompanhamento pode ser feito na interface do Airflow.

9. Consulte os resultados com `sql/05_kpis_olap.sql` no DBeaver ou no SSMS.

## Connections e Variables do Airflow

Connections: `adventureworks_sql_leitura` (SQL Server) e `postgres_dw_gravacao` (PostgreSQL).

Variables: `adw_banco_origem` (`AdventureWorks2016_olap_lab`), `adw_banco_destino` (`dwh_olap`) e `adw_tamanho_lote` (padrão 1000).

## Observações

- Arquitetura: origem SQL Server, área de stage (`stg`) e esquema estrela (`dw`) no mesmo PostgreSQL. Só a extração incremental da fato usa a marca d'água (maior `sales_order_detail_id` e maior data de modificação já carregados).
- Grão da fato: um item de pedido (`sales_order_detail_id`).
- `total_pedido` se repete em cada item do pedido e não deve ser somado.
- A moeda da origem não foi confirmada; os valores são unidades monetárias da fonte.
