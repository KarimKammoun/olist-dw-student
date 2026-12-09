/* ============================================================================
   93_fix_sql_expression_dependencies.sql
   ============================================================================
   FIX THE ERROR THAT MAKES EVERY dbt TABLE MODEL FAIL:

       The SELECT permission was denied on the object
       'sql_expression_dependencies', database 'mssqlsystemresource', schema 'sys'. (229)

   WHAT THE ERROR MEANS, IN PLAIN WORDS
       The object named in the message is NOT in OlistDW. It is inside
       mssqlsystemresource, the hidden database that SQL Server uses for its own
       catalog (sys.*). The login olist_dbt_login therefore lacks one single right:
       the possibility to read which views depend on which tables.

   WHY ONLY SOME MODELS FAIL
       dbt-sqlserver 1.12 uses that catalog view in two different situations:

         - a VIEW model   -> CREATE OR ALTER VIEW     (no lookup: the staging views
                             and the intermediate views work, as observed)
         - a TABLE model  -> before rebuilding a table, dbt looks for the views that
                             depend on it, so it can drop and recreate them. That
                             lookup reads sys.sql_expression_dependencies. The marts
                             are TABLES (dbt_project.yml), so they all fail with 229.

       The SQL of the models is fine: 8 staging views out of 9 already built.

   WHICH MISSING RIGHT?
       In SQL Server, reading the body of another schema's objects needs
       VIEW DEFINITION on that object (or on the schema). Two candidate grants:

         A. custom schema (this script's block 1) -> grant VIEW DEFINITION on staging
            and marts to olist_dbt. Minimal, but it depends on how the adapter's
            lookup filters its rows: if it filters on references to schemas the login
            cannot see, the error can come back.
         B. baseline (block 2) -> grant VIEW DEFINITION on the WHOLE database. This is
            the documented, unconditional cure: it removes the error for all the
            tables dbt may ever rebuild, whatever the adapter's query.

       Run block 1, retry dbt, and if the error is still there run block 2.

   HOW TO RUN
       SSMS > connect with WINDOWS AUTHENTICATION > this script > F5.
       Idempotent: GRANT on an already granted permission is a no-op.
   ============================================================================ */

USE OlistDW;
GO

/* ------------------------------------------------------------------ 0. before */
PRINT '=== 0. ce que olist_dbt possede deja =================================';
SELECT dp.class_desc,
       dp.permission_name,
       CASE dp.class WHEN 3 THEN SCHEMA_NAME(dp.major_id)
                     WHEN 1 THEN OBJECT_SCHEMA_NAME(dp.major_id) + '.' + OBJECT_NAME(dp.major_id)
                     WHEN 0 THEN '(base)' END           AS objet
FROM sys.database_permissions dp
JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id
WHERE pr.name = 'olist_dbt'
  AND dp.state IN ('G', 'W')
  AND dp.permission_name LIKE '%DEFINITION%'
ORDER BY dp.class_desc, dp.permission_name;
GO

PRINT '  Aucune ligne = aucun VIEW DEFINITION : c''est la cause du message 229.';
GO

/* ------------------------------------------------------------------ 1. minimum */
PRINT '=== 1. correction minimale : VIEW DEFINITION sur staging et marts ====';
GRANT VIEW DEFINITION ON SCHEMA::staging TO olist_dbt;
GRANT VIEW DEFINITION ON SCHEMA::marts   TO olist_dbt;
PRINT '  fait : relance maintenant dbt (les 11 modeles marts).';
PRINT '  Si le message 229 revient, execute le bloc 2 ci-dessous.';
GO

/* ------------------------------------------------------------------ 2. baseline */
/* The reference behaviour of SQL Server: a user that owns or manages objects in the
   database can see their definitions. Without it, every lookup of dependencies made
   by a tool (dbt, SSMS "View Dependencies", sp_help) fails for this login. */
PRINT '=== 2. correction de fond : VIEW DEFINITION sur toute la base ========';
GRANT VIEW DEFINITION TO olist_dbt;
PRINT '  fait.';
GO

/* ------------------------------------------------------------------ 3. after */
PRINT '=== 3. apres =========================================================';
SELECT dp.state_desc, dp.permission_name,
       CASE dp.class WHEN 3 THEN SCHEMA_NAME(dp.major_id)
                     WHEN 0 THEN '(base)' END AS portee
FROM sys.database_permissions dp
JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id
WHERE pr.name = 'olist_dbt'
  AND dp.permission_name LIKE '%DEFINITION%'
ORDER BY dp.permission_name, portee;
GO

PRINT '=== 4. et maintenant ? ===============================================';
PRINT '  a. relancer dbt, cote conteneur :';
PRINT '       cd /tmp/dbtsnap';
PRINT '       /usr/local/airflow/dbt_venv/bin/dbt run  --profiles-dir . --target docker --select marts';
PRINT '       /usr/local/airflow/dbt_venv/bin/dbt test --profiles-dir . --target docker';
PRINT '  b. si le message 229 persiste MEME avec VIEW DEFINITION sur la base :';
PRINT '     ce n''est plus un droit de olist_dbt mais de son login. Verifier que';
PRINT '     olist_dbt_login n''est pas dans un role DENY, puis relancer 91a.';
PRINT '  c. attendu a la fin : PASS=147 ERROR=0 SKIP=0 TOTAL=147 (24 modeles + 123 tests).';
GO
