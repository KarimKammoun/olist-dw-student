-- ============================================================================
-- 08_dbt_triage.sql   -   why is a dbt model red?
-- ============================================================================
-- Run it in SSMS on OlistDW, connected as olist_dbt_login (or as admin).
-- It answers three questions, in this order:
--   1. does the model EXIST, and with how many rows?
--   2. is the DATA the cause (bad input), or the CODE (the SQL itself)?
--   3. which input table is empty / wrong?
--
-- Understand one thing first: in dbt, a red model makes everything DOWNSTREAM
-- red too (they cannot be built without it). The order of appearance in the
-- Airflow grid is the dependency order, not the order of the failures. Always
-- fix the FIRST red model from the top; the rest usually turn green by
-- themselves.
-- ============================================================================

USE OlistDW;
GO

/* ---------------------------------------------------------- 1. what exists, and how big */
PRINT '=== 1. objects and row counts =========================================';
SELECT 'raw.orders'        AS objet, COUNT(*) AS lignes FROM raw.orders
UNION ALL SELECT 'raw.payments',      COUNT(*) FROM raw.payments
UNION ALL SELECT 'raw.order_items',   COUNT(*) FROM raw.order_items
UNION ALL SELECT 'raw.customers',     COUNT(*) FROM raw.customers
UNION ALL SELECT 'raw.products',      COUNT(*) FROM raw.products
UNION ALL SELECT 'raw.sellers',       COUNT(*) FROM raw.sellers
UNION ALL SELECT 'raw.reviews',       COUNT(*) FROM raw.reviews
UNION ALL SELECT 'raw.geolocation',   COUNT(*) FROM raw.geolocation
ORDER BY objet;
GO

/* The staging / marts objects may or may not exist: OBJECT_ID returns NULL when
   the model was never built (a red model that failed at CREATE). */
PRINT '=== 2. staging and marts objects that exist ==========================';
SELECT o.name AS objet,
       s.name AS schema_name,
       CASE WHEN o.type = 'V' THEN 'vue' ELSE 'table' END AS type
FROM sys.objects o
JOIN sys.schemas s ON s.schema_id = o.schema_id
WHERE s.name IN ('staging', 'marts') AND o.type IN ('U', 'V')
ORDER BY s.name, o.name;
GO

/* ---------------------------------------------------------- 3. is raw.orders usable? */
PRINT '=== 3. raw.orders: JSON documents ====================================';
-- raw.orders has ONE column "record" (the whole order as JSON). If this is 0,
-- every staging model built on orders is red and NOTHING downstream can work.
SELECT COUNT(*) AS documents,
       SUM(CASE WHEN record IS NULL THEN 1 ELSE 0 END) AS documents_vides
FROM raw.orders;
GO

PRINT '=== 3 bis. first document, and the fields dbt reads ===================';
SELECT TOP 3
       ISJSON(record)                       AS est_du_json,      -- 1 attendu
       JSON_VALUE(record, '$.order_id')     AS order_id,
       JSON_VALUE(record, '$.order_status') AS order_status,
       LEN(record)                          AS longueur
FROM raw.orders;
GO

PRINT '=== 3 ter. what stg_orders would return, without building it ==========';
-- This is the same OPENJSON as the model. If this fails, the error message is
-- the one dbt shows, and the cause is the DATA (raw.orders), not the model.
SELECT COUNT(*) AS lignes_attendues_dans_stg_orders
FROM raw.orders
CROSS APPLY OPENJSON(record) WITH (
    order_id nvarchar(50) '$.order_id'
) AS j;
GO

/* ---------------------------------------------------------- 4. other staging inputs */
PRINT '=== 4. other sources: does the expected column exist? ================';
-- stg_customers reads columns directly (it is a CSV source), stg_payments reads
-- the JSON column "record". A column that does not exist gives
-- "Invalid column name", which is a CODE/SOURCE problem, not a data problem.
SELECT o.name AS table_name, c.name AS colonne, t.name AS type
FROM sys.columns c
JOIN sys.objects o ON o.object_id = c.object_id
JOIN sys.types   t ON t.user_type_id = c.user_type_id
WHERE SCHEMA_NAME(o.schema_id) = 'raw'
ORDER BY o.name, c.column_id;
GO

/* ---------------------------------------------------------- 5. the marts, if built */
PRINT '=== 5. marts that exist and their row counts (skipped if missing) =====';
IF OBJECT_ID('marts.dim_date') IS NOT NULL
    SELECT COUNT(*) AS dim_date FROM marts.dim_date
ELSE PRINT '  marts.dim_date does not exist (model never built)';
IF OBJECT_ID('marts.fact_sales') IS NOT NULL
    SELECT COUNT(*) AS fact_sales FROM marts.fact_sales
ELSE PRINT '  marts.fact_sales does not exist (model never built)';
GO

PRINT '=== 6. how to read the result ========================================';
PRINT '  a. fix the FIRST red model, from the top of the grid';
PRINT '  b. if step 3 ter fails -> the data in raw.orders is the cause';
PRINT '  c. if step 3 ter works but the model is red -> the model SQL is the cause';
PRINT '  d. if step 1 shows an empty raw table -> reload that DAG first';
PRINT '  e. a model that is SKIPPED is not a success: an upstream test failed';
GO
