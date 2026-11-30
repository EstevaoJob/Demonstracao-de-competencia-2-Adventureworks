\getenv senha_escrita ADW_PG_SENHA

SELECT format('CREATE ROLE olap_etl_writer LOGIN PASSWORD %L', :'senha_escrita')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'olap_etl_writer')
\gexec

GRANT USAGE ON SCHEMA dw TO olap_etl_writer;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA dw TO olap_etl_writer;
