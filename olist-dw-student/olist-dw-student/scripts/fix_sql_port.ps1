<#
.SYNOPSIS
    Pin a SQL Server (Express) named instance to a fixed TCP port and verify it.

.DESCRIPTION
    Symptom this script fixes:
      from an Astro/Docker container, or from Airflow:
        'Login timeout expired' / 'Connection refused (111)' / 'TDS server unavailable'
      while SSMS connects fine on the same machine.

    Cause: a named instance (SQLEXPRESS, SQLEXPRESS01...) listens on a DYNAMIC port
    chosen at every service start (e.g. 49xxx). Docker reaches the host on the port
    written in the Airflow connection (1433), where nothing listens.

    What the script does:
      1. finds the instance id in the registry (MSSQL17.SQLEXPRESS01 ...);
      2. prints the ports the sqlservr process is listening on right now;
      3. sets IPAll -> TcpPort = -Port and TcpDynamicPorts = '' (TCP/IP enabled);
      4. restarts the service;
      5. adds a Windows Firewall inbound rule for that port if it is missing;
      6. proves it works with Test-NetConnection on 127.0.0.1.

    RUN IT IN AN ELEVATED POWERSHELL:
        Start-Process powershell -Verb RunAs
        cd C:\dev\olist-dw-student\olist-dw-student\olist-dw-student\scripts
        Set-ExecutionPolicy -Scope Process Bypass -Force
        .\fix_sql_port.ps1                  # instance SQLEXPRESS01, port 1433
        .\fix_sql_port.ps1 -Instance SQLEXPRESS -Port 1433

    Then restart the containers so the new mapping is used:
        astro dev stop ; astro dev start
#>
[CmdletBinding()]
param(
    [string]$Instance = 'SQLEXPRESS01',
    [int]$Port = 1433
)

$ErrorActionPreference = 'Stop'

# ------------------------------------------------------------------ 0. elevation
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host 'This script must run in an ELEVATED PowerShell (Run as administrator).' -ForegroundColor Red
    Write-Host 'Right-click Windows PowerShell -> Run as administrator, then run it again.' -ForegroundColor Yellow
    exit 1
}

# ------------------------------------------------------------------ 1. service
$svcName = "MSSQL`$$Instance"
$svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
if (-not $svc) {
    Write-Host "Service '$svcName' not found. Installed SQL services:" -ForegroundColor Red
    Get-Service -Name 'MSSQL$*' | Select-Object Name, Status | Format-Table -AutoSize
    exit 1
}
Write-Host "Instance service : $svcName ($($svc.Status))" -ForegroundColor Cyan

# ------------------------------------------------------------------ 2. instance id
$map = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL'
$instanceId = $map.$Instance
if (-not $instanceId) {
    Write-Host "Instance '$Instance' is not in the registry. Known instances:" -ForegroundColor Red
    $map.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } |
        ForEach-Object { "  {0} -> {1}" -f $_.Name, $_.Value }
    exit 1
}
Write-Host "Registry instance id : $instanceId" -ForegroundColor Cyan

$tcpKey  = "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$instanceId\MSSQLServer\SuperSocketNetLib\Tcp"
$ipAll   = Join-Path $tcpKey 'IPAll'

# ------------------------------------------------------------------ 3. current state
Write-Host "`n--- listening ports of sqlservr (before) ---" -ForegroundColor Cyan
$sqlPids = (Get-Process sqlservr -ErrorAction SilentlyContinue).Id
if ($sqlPids) {
    Get-NetTCPConnection -State Listen |
        Where-Object { $sqlPids -contains $_.OwningProcess } |
        Select-Object LocalAddress, LocalPort, OwningProcess |
        Sort-Object LocalPort | Format-Table -AutoSize
} else {
    Write-Host 'sqlservr is not running.' -ForegroundColor Yellow
}

Write-Host '--- TCP/IP configuration (before) ---' -ForegroundColor Cyan
$before = Get-ItemProperty $ipAll
"Enabled          : $((Get-ItemProperty $tcpKey).Enabled)"
"TcpPort (IPAll)  : $($before.TcpPort)"
"Dynamic port     : '$($before.TcpDynamicPorts)'"

# ------------------------------------------------------------------ 4. change
Write-Host "`nPinning the instance to TCP port $Port ..." -ForegroundColor Cyan
Set-ItemProperty -Path $tcpKey -Name Enabled         -Value 1
Set-ItemProperty -Path $ipAll  -Name TcpPort         -Value "$Port"
Set-ItemProperty -Path $ipAll  -Name TcpDynamicPorts -Value ''

# ------------------------------------------------------------------ 5. restart
Write-Host "Restarting $svcName ..." -ForegroundColor Cyan
Restart-Service -Name $svcName -Force
$svc.WaitForStatus('Running', '00:01:00')
"Status after restart : $((Get-Service $svcName).Status)"

# ------------------------------------------------------------------ 6. firewall
$ruleName = "SQL Server $Port"
if (-not (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue)) {
    Write-Host "Adding firewall rule '$ruleName' ..." -ForegroundColor Cyan
    New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Protocol TCP `
        -LocalPort $Port -Action Allow -Profile Any | Out-Null
} else {
    Write-Host "Firewall rule '$ruleName' already exists." -ForegroundColor Green
}

# ------------------------------------------------------------------ 7. proof
Write-Host "`n--- listening ports of sqlservr (after) ---" -ForegroundColor Cyan
$sqlPids = (Get-Process sqlservr -ErrorAction SilentlyContinue).Id
if ($sqlPids) {
    Get-NetTCPConnection -State Listen |
        Where-Object { $sqlPids -contains $_.OwningProcess } |
        Select-Object LocalAddress, LocalPort | Sort-Object LocalPort | Format-Table -AutoSize
}

Write-Host "--- final check on 127.0.0.1:$Port ---" -ForegroundColor Cyan
$ok = (Test-NetConnection -ComputerName 127.0.0.1 -Port $Port -InformationLevel Quiet)
if ($ok) {
    Write-Host "OK - the instance listens on port $Port." -ForegroundColor Green
    Write-Host 'Next: astro dev stop ; astro dev start, then Test both Airflow connections.' -ForegroundColor Green
} else {
    Write-Host "FAILED - nothing listens on $Port. Check the SQL Server error log:" -ForegroundColor Red
    Write-Host "  Get-Content 'C:\Program Files\Microsoft SQL Server\$instanceId\MSSQL\Log\ERRORLOG' -Tail 30"
    exit 1
}
