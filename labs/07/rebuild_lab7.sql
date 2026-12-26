DROP TABLE retail_raw, customers, products, invoices, invoice_lines CASCADE;

CREATE TABLE retail_raw (
    invoice_no    text,
    stock_code    text,
    description   text,
    quantity      integer,
    invoice_date  timestamp,
    unit_price    numeric(10,3),
    customer_id   integer,
    country       text
);

\copy retail_raw FROM 'retail.csv' CSV HEADER

CREATE VIEW retail_uniq AS
SELECT DISTINCT
    trim(invoice_no)            AS invoice_no,
    upper(trim(stock_code))     AS stock_code,
    description, quantity, invoice_date, unit_price, customer_id,
    trim(country)                AS country
FROM retail_raw;

CREATE VIEW retail_uniq_key AS
SELECT
    invoice_no, stock_code,
    min(description)  AS description,
    sum(quantity)      AS quantity,
    min(invoice_date)  AS invoice_date,
    unit_price, customer_id, country
FROM retail_uniq
GROUP BY invoice_no, stock_code, unit_price, customer_id, country;

CREATE VIEW retail_uniq_key_clean AS
SELECT
    invoice_no, stock_code,
    NULLIF(trim(description), '')        AS description,
    quantity::integer                     AS quantity,
    invoice_date, unit_price, customer_id, country,
    invoice_no LIKE 'C%'                  AS is_cancellation,
    quantity <= 0                         AS quantity_not_positive,
    unit_price <= 0                       AS price_not_positive,
    stock_code !~ '^[0-9]{5}[A-Z]{0,2}$'  AS not_a_product,
    customer_id IS NULL                   AS customer_missing
FROM retail_uniq_key;

CREATE VIEW product_description AS
SELECT stock_code, description
FROM (
  SELECT stock_code, description,
    row_number() OVER (PARTITION BY stock_code ORDER BY count(*) DESC, description) AS rn
  FROM retail_uniq_key_clean
  WHERE description IS NOT NULL
  GROUP BY stock_code, description
) AS t
WHERE rn = 1;

BEGIN;

CREATE TABLE customers (
    id integer PRIMARY KEY
);

CREATE TABLE products (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    stock_code text NOT NULL UNIQUE,
    description text
);

CREATE TABLE invoices (
    invoice_no text PRIMARY KEY,
    invoice_date timestamp NOT NULL,
    customer_id integer REFERENCES customers(id),
    country text NOT NULL
);

CREATE TABLE invoice_lines (
    invoice_no text REFERENCES invoices(invoice_no),
    product_id integer REFERENCES products(id),
    unit_price numeric(10,3),
    quantity integer NOT NULL,
    PRIMARY KEY (invoice_no, product_id, unit_price)
);

COMMIT;

INSERT INTO customers (id)
SELECT DISTINCT customer_id FROM retail_uniq_key_clean WHERE customer_id IS NOT NULL;

INSERT INTO products (stock_code, description)
SELECT stock_code, description FROM product_description;

INSERT INTO products (stock_code, description)
SELECT DISTINCT stock_code, NULL
FROM retail_uniq_key_clean
WHERE stock_code NOT IN (SELECT stock_code FROM product_description);

INSERT INTO invoices (invoice_no, invoice_date, customer_id, country)
SELECT invoice_no, min(invoice_date), customer_id, country
FROM retail_uniq_key_clean
GROUP BY invoice_no, customer_id, country;

INSERT INTO invoice_lines (invoice_no, product_id, unit_price, quantity)
SELECT
    r.invoice_no,
    (SELECT p.id FROM products AS p WHERE p.stock_code = r.stock_code),
    r.unit_price, r.quantity
FROM retail_uniq_key_clean AS r;

ANALYZE customers;
ANALYZE products;
ANALYZE invoices;
ANALYZE invoice_lines;
