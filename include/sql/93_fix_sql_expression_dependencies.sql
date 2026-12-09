/* ============================================================================
   93_fix_sql_expression_dependencies.sql
   ============================================================================
   FIX THE ERROR THAT MAKES EVERY dbt TABLE MODEL FAIL:

       The SELECT permission was denied on the object
       'sql_expression_dependencies', database 'mssqlsystemresource', schema 'sys'. (229)

   READ THIS FIRST: IT TAKES **TWO** GRANTS, NOT ONE
       Microsoft documents the permissions of sys.sql_expression_dependencies as:

           Requires VIEW DEFINITION permission on the database AND
           SELECT permission on sys.sql_expression_dependencies for the database.

       On its own, VIEW DEFINITION gives the right to see definitions; on its own,
       SELECT gives... zero rows, because without VIEW DEFINITION the rows are
       filtered out. The error 229 appears as soon as ONE of the two is missing,
       and the message always names the same object. That is why a fix that grants
       only VIEW DEFINITION changes nothing.

   WHY ONLY THE TABLE MODELS FAIL
       dbt-sqlserver uses that catalog view in one situation only: before it rebuilds
       a TABLE, it looks for the views that depend on it (sqlserver__get_drop_sql).
       A VIEW model is created with CREATE OR ALTER VIEW and never needs it. The
       marts are tables (dbt_project.yml), so all of them fail; the staging and
       intermediate views build.

       Reminder for the record: a table model first creates <model>__dbt_tmp_vw,
       then drops it - the drop of a VIEW is what triggers the lookup.

   WHAT, IN THE DATABASE, MAKES 229 COME BACK
       229 is 'permission denied', not 'object not found'. It is raised when the
       rights are missing OR when they are not in effect:

         a. sys.sql_expression_dependencies is never granted (the common case)
         b. VIEW DEFINITION is granted on the SCHEMAS only, not on the database:
            the catalog view still filters everything out
         c. dbt connects to ANOTHER database than OlistDW (profiles.yml says
            OlistDW, but a stray DBT_DATABASE or a second profile can change it)
         d. the login is not the user that received the grants: olist_dbt_login ->
            user olist_dbt only (an orphaned user or a second instance breaks it)
         e. a DENY somewhere (a role the user belongs to)

   HOW TO RUN
       SSMS > connect with WINDOWS AUTHENTICATION > open this file > F5.
       Then run block 4 AS olist_dbt (EXECUTE AS LOGIN) at the very end: it checks
       with the login's own eyes, which is the only test that counts.
       Idempotent: granting twice is a no-op.
   ============================================================================ */

USE OlistDW;
GO

/* --------------------------------------------------- 0. before: what is missing */
PRINT '=== 0. etat des droits de olist_dbt AVANT ============================';
SELECT dp.permission_name                                   AS droit,
       dp.state_desc                                        AS etat,
       CASE dp.class WHEN 0 THEN '(base)'
                     WHEN 3 THEN 'schema ' + SCHEMA_NAME(dp.major_id)
                     WHEN 1 THEN OBJECT_SCHEMA_NAME(dp.major_id) + '.' + OBJECT_NAME(dp.major_id)
                     END                                        AS portee
FROM sys.database_permissions dp
JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id
WHERE pr.name = 'olist_dbt'
  AND (dp.permission_name LIKE '%DEFINITION%' OR dp.permission_name = 'SELECT')
ORDER BY dp.permission_name, portee;
GO

PRINT '  Il faut voir les DEUX lignes suivantes pour que 229 disparaisse :';
PRINT '      SELECT           ... portee = (base)              <- grant A';
PRINT '      VIEW DEFINITION  ... portee = (base)              <- grant B';
PRINT '  Si une seule est presente : c''est exactement la cause de l''erreur.';
GO

/* --------------------------------------------------- 0 bis. which database? */
PRINT '=== 0 bis. la base sur laquelle tu travailles ========================';
SELECT DB_NAME() AS base_courante, SUSER_SNAME() AS login_connecte;
PRINT '  base_courante doit valoir OlistDW. Sinon les GRANT ci-dessous ne servent a rien.';
GO

/* --------------------------------------------------- 1. the two grants (baseline) */
PRINT '=== 1. les deux droits, sur la base ==================================';
GRANT SELECT ON sys.sql_expression_dependencies TO olist_dbt;   -- the rows
GRANT VIEW DEFINITION TO olist_dbt;                             -- the right to see them
PRINT '  fait, sur la base courante.';
GO

/* --------------------------------------------------- 2. also on the two schemas */
/* Not needed for the catalog view, but harmless and it makes every metadata lookup
   (SSMS "View Dependencies", sp_help, the adapter) work for this login. */
PRINT '=== 2. en complement, sur les deux schemas ============================';
GRANT VIEW DEFINITION ON SCHEMA::staging TO olist_dbt;
GRANT VIEW DEFINITION ON SCHEMA::marts   TO olist_dbt;
PRINT '  fait.';
GO

/* --------------------------------------------------- 3. after: what is in effect */
PRINT '=== 3. etat des droits APRES =========================================';
SELECT dp.permission_name                                   AS droit,
       dp.state_desc                                        AS etat,
       CASE dp.class WHEN 0 THEN '(base)'
                     WHEN 3 THEN 'schema ' + SCHEMA_NAME(dp.major_id)
                     END                                        AS portee
FROM sys.database_permissions dp
JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id
WHERE pr.name = 'olist_dbt'
  AND (dp.permission_name LIKE '%DEFINITION%' OR dp.permission_name = 'SELECT')
ORDER BY dp.permission_name, portee;

-- a DENY, if any, wins over any GRANT: this must return no row
SELECT pr.name AS principal, dp.permission_name, dp.state_desc
FROM sys.database_permissions dp
JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id
WHERE dp.state = 'D'
  AND pr.name IN ('olist_dbt', 'public', 'olist_dbt_login');
GO

/* --------------------------------------------------- 4. proof, AS the login */
/* The only test that counts: read the catalog view with the login's own rights.
   EXECUTE AS LOGIN does not open a second connection, but SQL Server re-checks the
   permissions of that login, which is exactly the situation dbt is in. */
PRINT '=== 4. preuve : lire la vue systeme EN TANT QUE olist_dbt_login ======';
BEGIN TRY
    EXECUTE AS LOGIN = 'olist_dbt_login';
    SELECT COUNT(*) AS lignes_visibles_dans_sys_sql_expression_dependencies
    FROM sys.sql_expression_dependencies;
    REVERT;
    PRINT '  OK : le login peut lire la vue systeme. Relance dbt.';
END TRY
BEGIN CATCH
    IF ORIGINAL_LOGIN() <> SUSER_SNAME() REVERT;   -- never leave the context switched
    PRINT '  ECHEC -> ' + ERROR_MESSAGE();
    PRINT '  Si le message est encore 229 : les GRANT du bloc 1 n''ont pas ete pris';
    PRINT '  en compte, ou la base n''est pas OlistDW (voir 0 bis).';
END CATCH
GO

/* --------------------------------------------------- 5. next */
PRINT '=== 5. et maintenant =================================================';
PRINT '  cd /tmp/dbtsnap';
PRINT '  /usr/local/airflow/dbt_venv/bin/dbt run  --profiles-dir . --target docker --select marts';
PRINT '  /usr/local/airflow/dbt_venv/bin/dbt test --profiles-dir . --target docker';
PRINT '  Puis le build complet : dbt build --profiles-dir . --target docker';
PRINT '  Attendu : PASS=147 WARN=0 ERROR=0 SKIP=0 TOTAL=147';
GO
