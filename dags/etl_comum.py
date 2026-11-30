from airflow.sdk import BaseHook, Variable

SQL_CONN_ID = "adventureworks_sql_leitura"
PG_CONN_ID = "postgres_dw_gravacao"


def variavel(nome, padrao):
    return Variable.get(nome, default=padrao)


def lote():
    return int(variavel("adw_tamanho_lote", "1000"))


def conectar_sqlserver():
    import pyodbc

    c = BaseHook.get_connection(SQL_CONN_ID)
    if not (c.host and c.login and c.password):
        raise RuntimeError("Conexao SQL Server incompleta no Airflow")
    banco = variavel("adw_banco_origem", "AdventureWorks2016_olap_lab")
    return pyodbc.connect(
        "DRIVER={ODBC Driver 18 for SQL Server};"
        f"SERVER=tcp:{c.host},{c.port or 1433};"
        f"DATABASE={banco};"
        f"UID={c.login};PWD={{{c.password}}};"
        "Encrypt=yes;TrustServerCertificate=yes;",
        timeout=30,
        autocommit=False,
    )


def conectar_postgres():
    import psycopg2

    c = BaseHook.get_connection(PG_CONN_ID)
    if not (c.host and c.login and c.password):
        raise RuntimeError("Conexao PostgreSQL incompleta no Airflow")
    banco = variavel("adw_banco_destino", "dwh_olap")
    return psycopg2.connect(
        host=c.host,
        port=c.port or 5432,
        dbname=banco,
        user=c.login,
        password=c.password,
        connect_timeout=30,
        application_name="unisales_olap_etl",
    )


def carregar_stage(tabela, consulta, colunas, transformacao, parametros=()):
    from psycopg2.extras import execute_values

    origem = conectar_sqlserver()
    destino = conectar_postgres()
    total = 0
    try:
        leitura = origem.cursor()
        leitura.execute(consulta, parametros)
        escrita = destino.cursor()
        escrita.execute(f"TRUNCATE stg.{tabela}")
        comando = f"INSERT INTO stg.{tabela} ({', '.join(colunas)}) VALUES %s"
        while True:
            bloco = leitura.fetchmany(lote())
            if not bloco:
                break
            execute_values(escrita, comando, [transformacao(r) for r in bloco], page_size=lote())
            total += len(bloco)
        destino.commit()
        return {"tabela": f"stg.{tabela}", "linhas_extraidas": total}
    except Exception:
        destino.rollback()
        raise
    finally:
        origem.close()
        destino.close()


def executar_no_dw(nome, comando):
    destino = conectar_postgres()
    try:
        cursor = destino.cursor()
        cursor.execute(comando)
        afetadas = cursor.rowcount
        destino.commit()
        return {"tabela": nome, "linhas_gravadas": afetadas}
    except Exception:
        destino.rollback()
        raise
    finally:
        destino.close()
