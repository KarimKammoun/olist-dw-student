/* ============================================================================
   Set the two SQL login passwords to KNOWN values  (SSMS, USE master, as admin)
   ============================================================================
   USE THIS WHEN: you do not remember the passwords any more (new PC, the
   passwords were never written down, or the Airflow connections were lost).
   They cannot be read back: SQL Server only stores a hash. This script SETS
   them, it does not recover them.

   SECURITY - READ THIS FIRST
   This file is in a PUBLIC GitHub repository, so the two passwords below are
   public: anyone can read them. They are for a LOCAL SQL Server Express that
   listens on 127.0.0.1 only, which is the reason it is acceptable here. Two
   rules if that is not enough for you:
     1. change both passwords below before running (any 8+ character value),
        and update the two Airflow connections with the same values;
     2. never expose port 1433 to the Internet (see the firewall rule in
        docs/01_installation.md 2.3: LocalSubnet + Docker only).

   Originally written for: the connection mssql_dbt fails in Airflow ("Login
   failed for user 'olist_dbt_login'") while mssql_raw works.

   Two independent things must be true, and they are checked here:
     1. the LOGIN exists at server level, is ENABLED, and the password is known
        (mssql_ingest works, so its login is fine - mssql_dbt has no reason to
        work if the login was dropped with the database or if its password
        was changed when the .env was updated);
     2. the USER exists inside OlistDW, because the connection points at the
        Schema/Database OlistDW: without the user, a correct login still gives
        "Cannot open database OlistDW requested by the login" (error 4060).

   The two logins are recreated if missing, their password is set to a known
   value, and the users + grants are restored. Re-runnable without error.
   ============================================================================ */

USE master;
GO

/* ---------------------------------------------------------- 1. report */
PRINT '--- 1. before ---------------------------------------------------------';
SELECT name, type_desc, is_disabled,
       LOGINPROPERTY(name, 'IsLocked')     AS is_locked,
       LOGINPROPERTY(name, 'IsMustChange') AS must_change
FROM sys.server_principals
WHERE name IN ('olist_ingest_login', 'olist_dbt_login');
GO

/* ---------------------------------------------------------- 2. create if missing */
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'olist_ingest_login')
    CREATE LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!', CHECK_POLICY = OFF;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'olist_dbt_login')
    CREATE LOGIN olist_dbt_login WITH PASSWORD = 'OlistDbt2026!', CHECK_POLICY = OFF;
GO

/* ---------------------------------------------------------- 2 bis. SAFE MODE
   If PWDCOMPARE still returns 0 after this whole script, the ALTER below did not
   take effect (an error further down, or a domain password policy). Use the
   dedicated script instead: include/sql/92_set_passwords.sql - it contains only
   the six statements that matter, each in its own batch, with a check before and
   after. It changes nothing else. */

/* ---------------------------------------------------------- 3. known password + unlocked
   CHECK_POLICY = OFF avoids "the password must be changed" (error 18487/18488).
   Change the two passwords below if you want your own, and keep .env + Airflow
   connections in sync. */
ALTER LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!', CHECK_POLICY = OFF;
ALTER LOGIN olist_dbt_login    WITH PASSWORD = 'OlistDbt2026!',    CHECK_POLICY = OFF;
GO
ALTER LOGIN olist_ingest_login ENABLE;
ALTER LOGIN olist_dbt_login    ENABLE;
GO
ALTER LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!' UNLOCK;
ALTER LOGIN olist_dbt_login    WITH PASSWORD = 'OlistDbt2026!' UNLOCK;
GO

/* ---------------------------------------------------------- 4. users + grants in OlistDW */
USE OlistDW;
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'olist_ingest')
    CREATE USER olist_ingest FOR LOGIN olist_ingest_login;
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'olist_dbt')
    CREATE USER olist_dbt FOR LOGIN olist_dbt_login;
GO

GRANT CONNECT TO olist_ingest;
GRANT CONNECT TO olist_dbt;
GRANT CREATE TABLE TO olist_ingest;
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::raw TO olist_ingest;
GRANT ALTER ON SCHEMA::raw TO olist_ingest;
GRANT SELECT ON SCHEMA::raw TO olist_dbt;
GRANT CREATE TABLE, CREATE VIEW TO olist_dbt;
GRANT ALTER, SELECT, INSERT, UPDATE, DELETE ON SCHEMA::staging TO olist_dbt;
GRANT ALTER, SELECT, INSERT, UPDATE, DELETE ON SCHEMA::marts   TO olist_dbt;
-- dbt-sqlserver reads sys.sql_expression_dependencies before rebuilding a TABLE model
-- (it looks for the views depending on it). Microsoft documents TWO permissions for
-- that catalog view, and BOTH are required:
--     VIEW DEFINITION on the DATABASE
--     SELECT on sys.sql_expression_dependencies
-- With only one of them, every table model fails with
--     The SELECT permission was denied on the object 'sql_expression_dependencies',
--     database 'mssqlsystemresource', schema 'sys'. (229)
-- while the view models build fine (CREATE OR ALTER VIEW needs no lookup).
GRANT SELECT ON sys.sql_expression_dependencies TO olist_dbt;
GRANT VIEW DEFINITION ON DATABASE::OlistDW TO olist_dbt;
-- in addition, so that every metadata lookup (SSMS, sp_help) works for this login:
GRANT VIEW DEFINITION ON SCHEMA::staging TO olist_dbt;
GRANT VIEW DEFINITION ON SCHEMA::marts   TO olist_dbt;
GO

/* ---------------------------------------------------------- 5. proof: become olist_dbt
   If this block fails, the message says exactly what is wrong:
     18456 -> the password of the login is not OlistDbt2026!
     4060  -> the user olist_dbt is missing in OlistDW
     229   -> the grants are missing */
EXECUTE AS USER = 'olist_dbt';
    SELECT SUSER_SNAME() AS login_effectif, USER_NAME() AS user_effectif, DB_NAME() AS base_effective;
    SELECT COUNT(*) AS objets_visibles_dans_raw FROM sys.objects WHERE SCHEMA_NAME(schema_id) = 'raw';
REVERT;
GO

EXECUTE AS USER = 'olist_ingest';
    SELECT SUSER_SNAME() AS login_effectif, USER_NAME() AS user_effectif, DB_NAME() AS base_effective;
REVERT;
GO

PRINT '--- 5 bis. password really stored? -----------------------------------';
-- The decisive check: PWDCOMPARE returns 1 only if the stored hash is exactly
-- that password. If it returns 0 (or NULL), the ALTER LOGIN did not take effect
-- and Airflow will keep failing with 18456 whatever the connection says.
SELECT name,
       PWDCOMPARE('OlistIngest2026!', password_hash) AS ingest_ok,   -- expect 1
       PWDCOMPARE('OlistDbt2026!',    password_hash) AS dbt_ok,      -- expect 1
       LOGINPROPERTY(name, 'IsLocked')      AS is_locked,            -- expect 0
       LOGINPROPERTY(name, 'IsExpired')     AS is_expired,           -- expect 0
       LOGINPROPERTY(name, 'IsMustChange')  AS must_change,          -- expect 0
       LOGINPROPERTY(name, 'BadPasswordCount') AS bad_password_count -- expect 0
FROM sys.sql_logins
WHERE name IN ('olist_ingest_login', 'olist_dbt_login');
GO

PRINT '--- 6. after ---------------------------------------------------------';
SELECT name, is_disabled FROM sys.server_principals
WHERE name IN ('olist_ingest_login', 'olist_dbt_login');
GO

/* ---------------------------------------------------------- 7. what this script does NOT prove
   EXECUTE AS and the GRANT checks above only prove the USERS and the GRANTS
   inside this database. They do NOT authenticate the logins over TCP, so they
   can all succeed while Airflow still receives 18456.

   The real test is a separate connection to THIS instance over TCP, with the
   same login and password Airflow uses. Two ways:

   a) SSMS > Connect > Database Engine
        Server name    : localhost,1433        (the comma forces TCP 1433)
        Authentication : SQL Server Authentication
        Login          : olist_ingest_login
        Password       : OlistIngest2026!
      If SSMS also refuses, the password or the mixed mode is wrong.
      If SSMS accepts but Airflow refuses, then port 1433 is served by ANOTHER
      instance: run 91b_identify_instance.sql and compare @@SERVERNAME.

   b) in PowerShell (SQL Server 2022/2025 tools):
        sqlcmd -S localhost,1433 -U olist_ingest_login -P "OlistIngest2026!" -d OlistDW -C -Q "SELECT SUSER_NAME(), DB_NAME()"
   ---------------------------------------------------------------------------- */
