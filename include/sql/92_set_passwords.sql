/* ============================================================================
   92 - SET THE TWO LOGIN PASSWORDS  (the 6 lines that fix 18456)
   ============================================================================
   USE THIS WHEN PWDCOMPARE proves the stored password is not the expected one:

       name              ingest_ok  dbt_ok  is_locked  is_expired  must_change
       olist_ingest_login    0        0        0          0           0
       olist_dbt_login       0        0        0          0           0

   0 / 0 with no lock, no expiry and no must-change means exactly one thing:
   the password stored in SQL Server is NOT OlistIngest2026! / OlistDbt2026!.
   The login exists (91b / the control table prove it), mixed mode is on
   (windows_only = 0), the instance is the right one: only the password differs.

   HOW TO RUN: SSMS > connect with WINDOWS AUTHENTICATION > USE master > F5.
   Every statement is in its own batch (GO), so one failure cannot hide the next.
   Re-runnable: no error if the password is already that value.
   ============================================================================ */

USE master;
GO

/* ---------------------------------------------------------- 0. before */
PRINT '--- 0. BEFORE --------------------------------------------------------';
SELECT name,
       PWDCOMPARE('OlistIngest2026!', password_hash) AS ingest_ok,
       PWDCOMPARE('OlistDbt2026!',    password_hash) AS dbt_ok,
       LOGINPROPERTY(name, 'BadPasswordCount')       AS bad_attempts
FROM sys.sql_logins
WHERE name IN ('olist_ingest_login', 'olist_dbt_login');
GO

/* ---------------------------------------------------------- 1. set the password
   CHECK_POLICY = OFF removes the Windows password policy for these two logins,
   and therefore also removes the "must change at next login" flag that gives
   error 18487/18488 instead of a working connection. */
ALTER LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!', CHECK_POLICY = OFF;
GO
ALTER LOGIN olist_dbt_login WITH PASSWORD = 'OlistDbt2026!', CHECK_POLICY = OFF;
GO

/* ---------------------------------------------------------- 2. make them usable */
ALTER LOGIN olist_ingest_login ENABLE;
ALTER LOGIN olist_dbt_login    ENABLE;
GO
ALTER LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!' UNLOCK;
ALTER LOGIN olist_dbt_login    WITH PASSWORD = 'OlistDbt2026!' UNLOCK;
GO

/* ---------------------------------------------------------- 3. after: must be 1 1 */
PRINT '--- 3. AFTER (expect ingest_ok = 1, dbt_ok = 1) ----------------------';
SELECT name,
       PWDCOMPARE('OlistIngest2026!', password_hash) AS ingest_ok,
       PWDCOMPARE('OlistDbt2026!',    password_hash) AS dbt_ok,
       is_disabled,
       LOGINPROPERTY(name, 'IsLocked')        AS is_locked,
       LOGINPROPERTY(name, 'IsExpired')       AS is_expired,
       LOGINPROPERTY(name, 'IsMustChange')    AS must_change,
       LOGINPROPERTY(name, 'BadPasswordCount') AS bad_attempts
FROM sys.sql_logins
WHERE name IN ('olist_ingest_login', 'olist_dbt_login');
GO

/* ---------------------------------------------------------- 4. real TCP login test
   This is the only test that proves what Airflow will get: a new connection over
   TCP 1433 with SQL authentication. Do it from SSMS or from PowerShell:

     SSMS > Connect > Database Engine
        Server name    : localhost,1433
        Authentication : SQL Server Authentication
        Login          : olist_ingest_login
        Password       : OlistIngest2026!

     PowerShell:
        sqlcmd -S localhost,1433 -U olist_ingest_login -P "OlistIngest2026!" -d OlistDW -C -Q "SELECT SUSER_NAME(), DB_NAME()"

   Expected: olist_ingest_login | OlistDW
   ---------------------------------------------------------------------------- */
PRINT '--- 4. next: test the login over TCP (see the comment in this file) ------';
GO
