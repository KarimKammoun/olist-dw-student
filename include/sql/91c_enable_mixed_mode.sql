/* ============================================================================
   TP 1 - enable "SQL Server and Windows Authentication mode" (mixed mode)
   ============================================================================
   Symptom
     Every SQL login fails with "Login failed for user '...' (18456)", even from
     SSMS with the right password, even `sa`, and even though:
       - the login exists          (sys.server_principals)
       - it is enabled             (is_disabled = 0)
       - it is not locked          (LOGINPROPERTY 'IsLocked' = 0)
       - its password was just set (LOGINPROPERTY 'PasswordLastSetTime' = today)
     and this query returns 1:
       SELECT SERVERPROPERTY('IsIntegratedSecurityOnly');

   Cause
     IsIntegratedSecurityOnly = 1 means the instance only accepts WINDOWS
     authentication: no SQL login can ever connect, whatever its password.

   Fix: set LoginMode = 2 (mixed) and restart the service. Two ways.
   ---------------------------------------------------------------------------- */

/* ---- sanity check: you are on the right instance? ------------------------- */
SELECT @@SERVERNAME                          AS serveur,
       SERVERPROPERTY('InstanceName')        AS nom_instance,
       SERVERPROPERTY('ProductVersion')      AS version,
       SERVERPROPERTY('IsIntegratedSecurityOnly') AS windows_only;   -- 1 = to fix
GO

/* ============================================================================
   WAY 1 - the GUI (recommended: no restart of the wrong service)
   ----------------------------------------------------------------------------
   SSMS -> right-click the instance (your-PC\SQLEXPRESS01 : see @@SERVERNAME)
        -> Properties -> Security
        -> Server authentication: "SQL Server and Windows Authentication mode"
        -> OK
   Then restart the engine service (PowerShell, ELEVATED):
        Restart-Service 'MSSQL$SQLEXPRESS01' -Force     # MSSQL$<your instance>
   ============================================================================ */

/* ============================================================================
   WAY 2 - registry, from this query (instance-aware procedure, no GUI)
   The value only takes effect after the service restarts.
   ============================================================================ */
-- EXEC master.dbo.xp_instance_regwrite
--      N'HKEY_LOCAL_MACHINE',
--      N'SOFTWARE\Microsoft\Microsoft SQL Server\MSSQLServer\LoginMode',
--      N'REG_DWORD', 2;
-- EXEC master.dbo.xp_instance_regread
--      N'HKEY_LOCAL_MACHINE',
--      N'SOFTWARE\Microsoft\Microsoft SQL Server\MSSQLServer\LoginMode';
-- GO
-- then, in an ELEVATED PowerShell:   Restart-Service 'MSSQL$SQLEXPRESS01' -Force     # MSSQL$<your instance>

/* ============================================================================
   AFTER THE RESTART - verify, in this order
   ============================================================================ */
-- 1. the mode is 0 now (0 = mixed, 1 = Windows only)
-- SELECT SERVERPROPERTY('IsIntegratedSecurityOnly') AS windows_only;   -- expect 0
-- GO

-- 2. the password of the dbt login, set to a known value (idempotent)
-- ALTER LOGIN olist_dbt_login WITH PASSWORD = 'OlistDbt2026!', CHECK_POLICY = OFF;
-- GO
-- ALTER LOGIN olist_dbt_login ENABLE;
-- GO

-- 3. the database user and its grants
-- USE OlistDW;
-- GO
-- IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'olist_dbt')
--     CREATE USER olist_dbt FOR LOGIN olist_dbt_login;
-- GO
-- GRANT CONNECT TO olist_dbt;
-- GRANT SELECT ON SCHEMA::raw TO olist_dbt;
-- GRANT CREATE TABLE, CREATE VIEW TO olist_dbt;
-- GRANT ALTER, SELECT, INSERT, UPDATE, DELETE ON SCHEMA::staging TO olist_dbt;
-- GRANT ALTER, SELECT, INSERT, UPDATE, DELETE ON SCHEMA::marts   TO olist_dbt;
-- GRANT SELECT ON sys.sql_expression_dependencies TO olist_dbt;
-- GRANT VIEW DEFINITION ON DATABASE::OlistDW TO olist_dbt;
-- GO

/* Then, outside SQL:
     astro dev restart
     - Airflow: Test on mssql_raw and mssql_dbt  -> must be green
     - container: dbt debug --target docker      -> "Connection test: OK"
   ============================================================================ */
