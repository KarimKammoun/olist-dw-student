/* ============================================================================
   TP 1 - "Login failed for user 'olist_dbt_login' (18456)" even from SSMS
   ============================================================================
   Run this file connected with WINDOWS AUTHENTICATION, on the instance that
   answers on the TCP port used by Docker/Airflow (1433):

       Server name : localhost,1433          <- the comma forces TCP 1433
       Authentication : Windows Authentication

   It answers the only two questions that matter:
     A. WHICH instance is listening on 1433?  (a second SQL Server installed for
        SSAS can take the port and leave the real one on a dynamic port)
     B. Is SQL authentication even ALLOWED on it?  (Windows-only mode = every SQL
        login fails with 18456, whatever the password)
   ============================================================================ */

PRINT '=== A. who am I talking to? ==========================================';
SELECT @@SERVERNAME                        AS serveur,
       SERVERPROPERTY('InstanceName')      AS nom_instance,      -- NULL = default instance
       SERVERPROPERTY('ProductVersion')    AS version,           -- 16 = 2022, 17 = 2025
       SERVERPROPERTY('ProductLevel')      AS niveau,
       SERVERPROPERTY('Edition')           AS edition,
       SERVERPROPERTY('IsIntegratedSecurityOnly') AS windows_only,  -- 1 = SQL logins REFUSED
       SUSER_SNAME()                       AS mon_login_windows;
GO

PRINT '=== B. ports really listened to by this instance =====================';
SELECT ip_address, port, type_desc, state_desc
FROM sys.dm_tcp_listener_states;
GO

PRINT '=== C. what /etc/hosts-style: TCP settings of the instance ===========';
-- (read from the registry; tolerates a missing key)
EXEC master.dbo.xp_instance_regread
     N'HKEY_LOCAL_MACHINE', N'SOFTWARE\Microsoft\Microsoft SQL Server\MSSQLServer\SuperSocketNetLib\Tcp\IPAll';
GO

PRINT '=== D. SQL logins of this instance ===================================';
SELECT name                               AS login_name,
       is_disabled,
       create_date,
       LOGINPROPERTY(name, 'PasswordLastSetTime') AS password_last_set,
       LOGINPROPERTY(name, 'IsLocked')            AS is_locked,
       LOGINPROPERTY(name, 'IsMustChange')        AS must_change,
       LOGINPROPERTY(name, 'IsExpired')           AS is_expired,
       LOGINPROPERTY(name, 'BadPasswordCount')    AS bad_password_count
FROM sys.server_principals
WHERE type = 'S'
ORDER BY name;
GO

PRINT '=== E. last authentication failures (the real reason of the 18456) ===';
EXEC sp_readerrorlog 0, 1, N'Login failed';
GO

PRINT '=== F. verdict =======================================================';
SELECT CASE
         WHEN SERVERPROPERTY('ProductVersion') LIKE '17.%' THEN 'version 17 = SQL Server 2025'
         WHEN SERVERPROPERTY('ProductVersion') LIKE '16.%' THEN 'version 16 = SQL Server 2022'
         ELSE 'version ' + CAST(SERVERPROPERTY('ProductVersion') AS VARCHAR(20))
       END AS version_lue,
       CASE WHEN SERVERPROPERTY('IsIntegratedSecurityOnly') = 1
            THEN 'MODE WINDOWS SEULEMENT -> TOUT login SQL echoue en 18456 : a corriger en premier'
            ELSE 'mode mixte OK (logins SQL autorises)'
       END AS authentification;
GO

/* ============================================================================
   HOW TO READ IT
   ----------------------------------------------------------------------------
   1. Section A: is `nom_instance` the instance you installed (SQLEXPRESS or
                 SQLEXPRESS01, depending on the installer) and is the version the expected one?
        NO  -> another SQL Server owns port 1433 (typically the 2022 media used
               for SSAS installed a default instance). Then EITHER put the logins
               on that instance, OR give 1433 back to the instance you want to use:
                 SQL Server Configuration Manager -> the OTHER instance ->
                 Protocols -> TCP/IP -> IPAll -> TcpPort = 14330 (or TCP disabled),
                 and the instance you keep -> IPAll -> TcpPort = 1433, Dynamic = empty.
               Restart both services, then `astro dev stop` + `astro dev start`.
        YES -> go to point 2.

   2. Section F says "MODE WINDOWS SEULEMENT"?
               -> SSMS -> right-click the server -> Properties -> Security ->
                  "SQL Server and Windows Authentication mode" -> OK ->
                  restart the service. Without this, no SQL login can ever work.

   3. Section D: is olist_dbt_login missing / disabled / password_last_set old?
               -> run include/sql/91a_fix_logins.sql ON THIS INSTANCE (the one
                  that answers on 1433), then check section D again: the
                  password_last_set must be today.

   4. Section C/D fine but the connection still fails: section E gives the exact
      reason (Password did not match / login not found / disabled / expired).
   ============================================================================ */
