BEGIN;

CREATE SCHEMA IF NOT EXISTS stg;

CREATE TABLE IF NOT EXISTS stg.cliente (
    customer_id   integer PRIMARY KEY,
    person_id     integer,
    store_id      integer,
    tipo_cliente  varchar(20) NOT NULL,
    nome          varchar(200),
    carregado_em  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS stg.produto (
    product_id         integer PRIMARY KEY,
    nome               varchar(100) NOT NULL,
    numero_produto     varchar(50),
    categoria          varchar(100),
    subcategoria       varchar(100),
    custo_padrao       numeric(19,4),
    preco_lista        numeric(19,4),
    data_inicio_venda  date,
    data_fim_venda     date,
    carregado_em       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS stg.territorio (
    territory_id  integer PRIMARY KEY,
    nome          varchar(100) NOT NULL,
    pais_codigo   char(3),
    grupo         varchar(100),
    carregado_em  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS stg.vendedor (
    business_entity_id  integer PRIMARY KEY,
    territory_id        integer,
    nome                varchar(200),
    quota               numeric(19,4),
    comissao_pct        numeric(9,6),
    carregado_em        timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS stg.data_pedido (
    data          date PRIMARY KEY,
    carregado_em  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS stg.pedido_item (
    sales_order_detail_id    integer PRIMARY KEY,
    sales_order_id           integer NOT NULL,
    data_pedido              date NOT NULL,
    product_id               integer NOT NULL,
    customer_id              integer NOT NULL,
    territory_id             integer,
    sales_person_id          integer,
    quantidade               integer NOT NULL,
    preco_unitario           numeric(19,4) NOT NULL,
    percentual_desconto      numeric(9,6) NOT NULL,
    valor_linha              numeric(19,4) NOT NULL,
    custo_padrao             numeric(19,4),
    total_pedido             numeric(19,4) NOT NULL,
    data_modificacao_origem  timestamp without time zone NOT NULL,
    carregado_em             timestamptz NOT NULL DEFAULT now()
);

COMMIT;
