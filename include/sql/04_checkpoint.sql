/* ============================================================================
   TP 1..3 - checkpoint: "is my warehouse complete?"
   ============================================================================
   Run in SSMS on OlistDW (any login that can read). It never fails on a missing
   object: every block tests OBJECT_ID first, so it can be run at any moment,
   including right after a database recreation.

   Every line of the "expected" column comes from the source files, not from the
   course document (two numbers of the document are wrong, see section 5).
   ============================================================================ */

USE OlistDW;
GO

PRINT '=== 1. the nine raw tables ===========================================';
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql = @sql
     + CASE WHEN OBJECT_ID('raw.' + t.name) IS NULL
            THEN 'SELECT ''' + t.name + ''' AS raw_table, NULL AS row_count, ''MISSING'' AS state;'
            ELSE 'SELECT ''' + t.name + ''', COUNT(*), ''OK'' FROM raw.' + t.name + ';'
       END
     + CHAR(10)
FROM (VALUES ('orders'), ('order_items'), ('payments'), ('reviews'), ('customers'),
             ('products'), ('sellers'), ('geolocation'), ('category_translation')) AS t(name);
SET @sql = N'SELECT raw_table, row_count, state INTO #r FROM (' + LEFT(@sql, LEN(@sql) - 2) + N') x;'
         + N' SELECT raw_table, row_count, state FROM #r ORDER BY raw_table;'
         + N' DROP TABLE #r;';
EXEC sp_executesql @sql;
GO

PRINT '=== 2. staging views and marts tables ================================';
SELECT SCHEMA_NAME(schema_id) AS schema_name, type_desc, COUNT(*) AS objects
FROM sys.objects
WHERE type IN ('U', 'V') AND SCHEMA_NAME(schema_id) IN ('staging', 'marts')
GROUP BY SCHEMA_NAME(schema_id), type_desc
ORDER BY schema_name, type_desc;
-- expected: staging = 13 views (9 stg_* + 4 int_*) + 1 table (stg_geolocation)
--           marts   = 11 tables (8 dimensions + 3 facts)
GO

PRINT '=== 3. row counts of the marts =======================================';
SELECT 'dim_date'      AS object_name, COUNT(*) AS row_count FROM marts.dim_date
UNION ALL SELECT 'dim_customers',      COUNT(*) FROM marts.dim_customers
UNION ALL SELECT 'dim_customer',       COUNT(*) FROM marts.dim_customer
UNION ALL SELECT 'dim_geography',      COUNT(*) FROM marts.dim_geography
UNION ALL SELECT 'dim_products',       COUNT(*) FROM marts.dim_products
UNION ALL SELECT 'dim_sellers',        COUNT(*) FROM marts.dim_sellers
UNION ALL SELECT 'dim_payment_type',   COUNT(*) FROM marts.dim_payment_type
UNION ALL SELECT 'dim_order_status',   COUNT(*) FROM marts.dim_order_status
UNION ALL SELECT 'fact_sales',         COUNT(*) FROM marts.fact_sales
UNION ALL SELECT 'fact_payments',      COUNT(*) FROM marts.fact_payments
UNION ALL SELECT 'fact_orders',        COUNT(*) FROM marts.fact_orders
ORDER BY object_name;
GO

PRINT '=== 4. the five numbers of the course ===============================';
SELECT 'Sales Amount'  AS kpi, CAST(SUM(price) AS DECIMAL(12, 2)) AS value, '13591643.70' AS expected FROM marts.fact_sales
UNION ALL SELECT 'Freight Amount', CAST(SUM(freight_value) AS DECIMAL(12, 2)), '2251909.54' FROM marts.fact_sales
UNION ALL SELECT 'Payment Value',  CAST(SUM(payment_value) AS DECIMAL(12, 2)), '16008872.12' FROM marts.fact_payments
UNION ALL SELECT 'Installments',   CAST(SUM(payment_installments) AS DECIMAL(12, 2)), '296423.00' FROM marts.fact_payments
UNION ALL SELECT 'Item Count',     CAST(SUM(item_count) AS DECIMAL(12, 2)), '112650.00' FROM marts.fact_sales;
GO

PRINT '=== 5. the two numbers where the course document is wrong ============';
SELECT COUNT(DISTINCT order_id) AS distinct_orders_in_fact_sales,      -- 98,666
       (SELECT COUNT(*) FROM marts.fact_orders) AS orders_in_fact_orders, -- 99,441
       (SELECT COUNT(*) FROM marts.fact_orders) - COUNT(DISTINCT order_id) AS orders_without_line -- 775
FROM marts.fact_sales;
GO

PRINT '=== 6. late rate (delivered orders only) ============================';
SELECT SUM(CASE WHEN s.order_status = 'delivered' THEN 1 ELSE 0 END)         AS delivered_orders,  -- 96,478
       SUM(CASE WHEN s.order_status = 'delivered' THEN f.is_late ELSE 0 END) AS late_orders,       -- 6,534
       CAST(100.0 * SUM(CASE WHEN s.order_status = 'delivered' THEN f.is_late ELSE 0 END)
            / NULLIF(SUM(CASE WHEN s.order_status = 'delivered' THEN 1 ELSE 0 END), 0)
            AS DECIMAL(6, 2))                                                AS late_rate_pct      -- 6.77
FROM marts.fact_orders f
JOIN marts.dim_order_status s ON s.order_status_key = f.order_status_key;
GO

/* ----------------------------------------------------------------------------
   Sections 7 (snapshot SCD2) and 8 (cube prerequisites) belonged to TP7 and TP8:
   they are out of scope here. The snapshot lives in archive/dbt/snap_customers.sql,
   the cube in cube/ (see RANGER.md).
   ---------------------------------------------------------------------------- */
