/* ============================================================================
   TP2 - Part 5: explore the raw layer  (SSMS, database OlistDW)
   ============================================================================
   Six investigations, each one becoming a cleaning rule in the staging layer (TP3).
   Fill the result column of the table in docs/TP2_TP3_verification.md with what
   these queries return on your machine.
   ============================================================================ */

USE OlistDW;
GO

/* --- 1. Read order_id and order_status of 5 orders from their JSON document ----
   raw.orders stores the whole JSONL record in the column "record": JSON_VALUE
   reads one field out of it, without modifying the data.                       */
SELECT TOP (5)
       JSON_VALUE(record, '$.order_id')      AS order_id,
       JSON_VALUE(record, '$.order_status')  AS order_status
FROM raw.orders;
GO

/* --- 2. How many products have an EMPTY category ('') instead of NULL? --------
   The CSV keeps empty cells as empty strings; that is why the count matters:
   '' is a value, NULL is the absence of a value.                               */
SELECT COUNT(*)                                                    AS products_with_empty_category
FROM raw.products
WHERE product_category_name = '';

SELECT COUNT(*)                                                    AS products_with_null_category
FROM raw.products
WHERE product_category_name IS NULL;
GO

/* --- 3. How many customer zip prefixes have fewer than 5 characters? And why? --
   The Parquet file stores the zip prefix as an integer, so the leading zero is
   LOST: '01037' becomes 1037 and the text has 4 characters.                     */
SELECT COUNT(*)                                                    AS zip_prefixes_shorter_than_5
FROM raw.customers
WHERE LEN(customer_zip_code_prefix) < 5;

SELECT TOP (10) customer_zip_code_prefix, LEN(customer_zip_code_prefix) AS length
FROM raw.customers
WHERE LEN(customer_zip_code_prefix) < 5
ORDER BY customer_zip_code_prefix;
GO

/* --- 4. How many geolocation rows are exact duplicates of another row? --------
   "Exact duplicate" = every business column identical. 1,000,163 rows for 19,015
   distinct zip prefixes: the file is a list of GPS points, not a list of places. */
SELECT COUNT(*)                                                    AS total_rows,
       COUNT(*) - COUNT(DISTINCT CONCAT_WS('|',
             geolocation_zip_code_prefix, geolocation_lat, geolocation_lng,
             geolocation_city, geolocation_state))                 AS exact_duplicate_rows
FROM raw.geolocation;
GO

/* --- 5. How many review_id values appear more than once? ----------------------
   Key question of TP3 Part 2: one row per review_id, latest answer.             */
SELECT COUNT(*)                                                    AS review_ids_seen_more_than_once
FROM (
    SELECT JSON_VALUE(record, '$.review_id') AS review_id
    FROM raw.reviews
    GROUP BY JSON_VALUE(record, '$.review_id')
    HAVING COUNT(*) > 1
) d;
GO

/* --- 6. How many orders have not been delivered to the customer yet? ----------
   No order_delivered_customer_date in the JSON document. Note that the answer
   depends on how you test it (IS NULL vs = ''): another reason to clean in staging. */
SELECT COUNT(*)                                                    AS orders_not_delivered_yet
FROM raw.orders
WHERE JSON_VALUE(record, '$.order_delivered_customer_date') IS NULL;

SELECT COUNT(*)                                                    AS orders_with_empty_delivery_date
FROM raw.orders
WHERE JSON_VALUE(record, '$.order_delivered_customer_date') = '';
GO

/* --- Bonus: what landed where, and when (audit columns added by the loader) --- */
SELECT 'orders'    AS raw_table, COUNT(*) AS rows, MAX(_source_file) AS source_file, MAX(_loaded_at) AS loaded_at FROM raw.orders
UNION ALL SELECT 'order_items',   COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.order_items
UNION ALL SELECT 'payments',      COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.payments
UNION ALL SELECT 'reviews',       COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.reviews
UNION ALL SELECT 'customers',     COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.customers
UNION ALL SELECT 'products',      COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.products
UNION ALL SELECT 'sellers',       COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.sellers
UNION ALL SELECT 'geolocation',   COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.geolocation
UNION ALL SELECT 'category_translation', COUNT(*), MAX(_source_file), MAX(_loaded_at) FROM raw.category_translation
ORDER BY raw_table;
GO
