<#
.SYNOPSIS
    Rend le dossier du projet ecrivable, pour que `astro dev start` fonctionne sous Windows.

.DESCRIPTION
    `astro dev start` ECRIT dans le dossier du projet a chaque demarrage, avant meme de
    construire l'image :
        - il ajoute puis retire la ligne 'astro-run-dag' dans requirements.txt
        - il cree le dossier tests\ pour ses tests d'integrite de DAG
    Si Windows refuse ces ecritures, la commande s'arrete sur :
        ... unsuccessful: open ./requirements.txt: Access is denied.
        Error response from daemon: mkdir ...\tests: Access is denied.

    Ce script ne modifie AUCUN fichier du projet (le contenu de requirements.txt est
    restaure a l'identique apres le test). Il fait quatre choses :
        1. diagnostiquer : emplacement (OneDrive ?), attributs, proprietaire,
           etat de l'acces controle aux dossiers de Windows Defender
        2. retirer les attributs ReadOnly / System du dossier et de son contenu
        3. tester reellement les trois ecritures dont Astro a besoin
        4. donner un verdict et la suite a faire

.PARAMETER Path
    Dossier du projet. Par defaut : le dossier courant.

.PARAMETER TakeOwnership
    Si les etapes normales echouent : reprend la propriete du dossier (necessite une
    PowerShell EN ADMINISTRATEUR) puis redonne le controle total a l'utilisateur courant.
    A n'utiliser qu'en dernier recours.

.EXAMPLE
    PS C:\dev\olist-dw-student> .\scripts\fix_windows_permissions.ps1

.EXAMPLE
    PS C:\dev\olist-dw-student> .\scripts\fix_windows_permissions.ps1 -TakeOwnership
#>
[CmdletBinding()]
param(
    [string]$Path = (Get-Location).Path,
    [switch]$TakeOwnership
)

$ErrorActionPreference = 'Continue'

function Write-Step { param($Number, $Message) Write-Host ""; Write-Host "[$Number] $Message" -ForegroundColor Cyan }
function Write-Ok   { param($Message) Write-Host "    OK    $Message" -ForegroundColor Green }
function Write-Bad  { param($Message) Write-Host "    ECHEC $Message" -ForegroundColor Red }
function Write-Note { param($Message) Write-Host "    ->    $Message" -ForegroundColor Gray }
function Write-Warn { param($Message) Write-Host "    !     $Message" -ForegroundColor Yellow }

Write-Host ""
Write-Host "=== Astro / Windows : verification des droits d'ecriture ===" -ForegroundColor White

# --- 0. est-on a la racine du projet ? ---------------------------------------
Write-Step 0 "Dossier du projet"
try {
    $Path = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).Path
} catch {
    Write-Bad "dossier introuvable : $Path"
    exit 1
}
Write-Note $Path

if (-not (Test-Path -LiteralPath (Join-Path $Path 'Dockerfile'))) {
    Write-Bad "pas de Dockerfile ici : ce n'est pas la racine du projet Astro."
    Write-Note "place-toi dans le dossier qui contient Dockerfile, .astro, dags, include."
    exit 1
}
Write-Ok "Dockerfile trouve : on est a la racine du projet"

# --- 1. diagnostic -----------------------------------------------------------
Write-Step 1 "Diagnostic"

$folder = Get-Item -LiteralPath $Path -Force
Write-Note ("attributs du dossier : " + $folder.Attributes)

try {
    $owner = (Get-Acl -LiteralPath $Path).Owner
    Write-Note ("proprietaire        : " + $owner + "   (toi : " + $env:USERDOMAIN + "\" + $env:USERNAME + ")")
} catch {
    Write-Warn "impossible de lire le proprietaire (droits insuffisants)"
}

# dossier synchronise ?
$synced = $false
if ($env:OneDrive -and $Path.ToLower().StartsWith($env:OneDrive.ToLower())) { $synced = $true }
foreach ($name in @('OneDrive', 'Dropbox', 'Google Drive', 'iCloudDrive')) {
    if ($Path.ToLower().Contains($name.ToLower())) { $synced = $true }
}
if ($synced) {
    Write-Bad "le projet est dans un dossier SYNCHRONISE (OneDrive / Dropbox / Drive)"
    Write-Note "c'est la cause la plus frequente : la synchronisation verrouille les fichiers"
    Write-Note "deplace le projet vers C:\dev\olist-dw-student"
} else {
    Write-Ok "hors de tout dossier synchronise"
}

# acces controle aux dossiers (Windows Defender)
$cfaBlocking = $false
try {
    $cfa = (Get-MpPreference -ErrorAction Stop).EnableControlledFolderAccess
    if ($cfa -eq 1) {
        Write-Bad "l'Acces controle aux dossiers de Windows Defender est ACTIF (il bloque les ecritures)"
        Write-Note "Securite Windows > Protection contre les virus > Gerer les ransomwares >"
        Write-Note "Acces controle aux dossiers : ajoute astro.exe et Docker Desktop.exe, ou desactive-le"
        $cfaBlocking = $true
    } else {
        Write-Ok "Acces controle aux dossiers : inactif"
    }
} catch {
    Write-Note "acces controle aux dossiers : non disponible (Defender absent ou desactive)"
}

if (Test-Path -LiteralPath (Join-Path $Path 'requirements.txt')) {
    $reqItem = Get-Item -LiteralPath (Join-Path $Path 'requirements.txt') -Force
    if ($reqItem.IsReadOnly) {
        Write-Bad ("requirements.txt est en lecture seule (" + $reqItem.Attributes + ")")
    } else {
        Write-Ok "requirements.txt n'est pas en lecture seule"
    }
} else {
    Write-Warn "requirements.txt est absent (le projet est incomplet ?)"
}

# --- 2. retrait des attributs -----------------------------------------------
Write-Step 2 "Retrait des attributs ReadOnly et System"

$removed = 0
$failed = 0
$targets = @($folder) + @(Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue)

foreach ($item in $targets) {
    try {
        $attr = $item.Attributes
        $new = $attr
        if ($new -band [System.IO.FileAttributes]::ReadOnly) {
            $new = $new -bxor [System.IO.FileAttributes]::ReadOnly
        }
        if ($new -band [System.IO.FileAttributes]::System) {
            $new = $new -bxor [System.IO.FileAttributes]::System
        }
        if ($new -ne $attr) {
            $item.Attributes = $new
            $removed++
        }
    } catch {
        $failed++
    }
}

Write-Note ("elements examines : " + $targets.Count)
if ($removed -gt 0) {
    Write-Ok ("attributs retires sur " + $removed + " element(s)")
} else {
    Write-Ok "aucun attribut ReadOnly / System a retirer"
}
if ($failed -gt 0) {
    Write-Bad ("impossible de changer les attributs de " + $failed + " element(s)")
}

# attrib.exe traite certains cas que .NET ne voit pas (dossiers herites d'un ZIP)
$attrib = Join-Path $env:SystemRoot 'System32\attrib.exe'
if (Test-Path -LiteralPath $attrib) {
    & $attrib -r -s "$Path\*.*" /s /d 2>$null | Out-Null
    Write-Note "attrib -r -s applique en complement"
}

# --- 3. les trois ecritures dont Astro a besoin ------------------------------
Write-Step 3 "Tests d'ecriture reels"
$failures = @()

# 3a. un fichier dans le dossier
$probe = Join-Path $Path ('__astro_write_test_' + [Guid]::NewGuid().ToString('N') + '.tmp')
try {
    Set-Content -LiteralPath $probe -Value 'ok' -ErrorAction Stop
    Remove-Item -LiteralPath $probe -Force -ErrorAction Stop
    Write-Ok "creer un fichier dans le dossier"
} catch {
    Write-Bad "creer un fichier dans le dossier"
    Write-Note $_.Exception.Message
    $failures += 'dossier'
}

# 3b. requirements.txt (Astro y ajoute puis retire une ligne)
$req = Join-Path $Path 'requirements.txt'
if (Test-Path -LiteralPath $req) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($req)
        $probeText = [System.Text.Encoding]::UTF8.GetString($bytes) + "`n# __astro_write_test__`n"
        [System.IO.File]::WriteAllBytes($req, [System.Text.Encoding]::UTF8.GetBytes($probeText))
        [System.IO.File]::WriteAllBytes($req, $bytes)
        Write-Ok "modifier requirements.txt (contenu restaure a l'identique)"
    } catch {
        Write-Bad "modifier requirements.txt"
        Write-Note $_.Exception.Message
        $failures += 'requirements.txt'
    }
}

# 3c. le dossier tests\ (Astro le cree au demarrage)
$testsDir = Join-Path $Path 'tests'
try {
    if (Test-Path -LiteralPath $testsDir) {
        $probe2 = Join-Path $testsDir ('__test_' + [Guid]::NewGuid().ToString('N') + '.tmp')
        Set-Content -LiteralPath $probe2 -Value 'ok' -ErrorAction Stop
        Remove-Item -LiteralPath $probe2 -Force -ErrorAction Stop
        Write-Ok "ecrire dans le dossier tests\ (deja present)"
    } else {
        New-Item -ItemType Directory -Path $testsDir -ErrorAction Stop | Out-Null
        Write-Ok "creer le dossier tests\"
        Write-Note "c'est normal : Astro le cree lui-meme, le projet n'en a pas"
    }
} catch {
    Write-Bad "creer le dossier tests\"
    Write-Note $_.Exception.Message
    $failures += 'tests'
}

# --- 4. reprise de propriete (dernier recours) ------------------------------
$isAdmin = $false
try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {
    $isAdmin = $false
}

if ($failures.Count -gt 0) {
    Write-Step 4 "Reprise de propriete"
    if (-not $TakeOwnership) {
        Write-Note "pas encore tentee. Si les conseils ci-dessous ne suffisent pas :"
        Write-Note ".\scripts\fix_windows_permissions.ps1 -TakeOwnership   (en administrateur)"
    } elseif (-not $isAdmin) {
        Write-Bad "ce mode demande une PowerShell EN ADMINISTRATEUR"
        Write-Note "clic droit sur Windows PowerShell > Executer en tant qu'administrateur"
    } else {
        Write-Note "takeown sur le dossier..."
        & takeown /f "$Path" /r /d y 2>$null | Out-Null
        Write-Note "icacls : controle total pour $env:USERNAME..."
        & icacls "$Path" /grant "$($env:USERNAME):(OI)(CI)F" /t 2>$null | Out-Null
        Write-Ok "propriete et droits redonnes"
        Write-Note "relance ce script sans -TakeOwnership pour reverifier"
    }
}

# --- 5. verdict --------------------------------------------------------------
Write-Step 5 "Verdict"

if ($failures.Count -eq 0) {
    Write-Host ""
    Write-Host "    TOUT EST BON : le dossier accepte les ecritures." -ForegroundColor Green
    Write-Host ""
    Write-Host "    Lance maintenant :" -ForegroundColor White
    Write-Host "        astro dev start" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "    Tu dois voir 'Adding astro-run-dag ...' SANS le mot 'unsuccessful'." -ForegroundColor Gray
    Write-Host ""
    exit 0
}

Write-Host ""
Write-Host ("    ECHEC sur : " + ($failures -join ', ')) -ForegroundColor Red
Write-Host ""
Write-Host "    Ce n'est pas un probleme du projet : Windows bloque l'ecriture." -ForegroundColor White
Write-Host "    Dans cet ordre :" -ForegroundColor White
Write-Host "      1. projet dans OneDrive / Bureau / Documents -> deplacer vers C:\dev\olist-dw-student" -ForegroundColor Yellow
Write-Host "      2. relancer en ADMINISTRATEUR : .\scripts\fix_windows_permissions.ps1 -TakeOwnership" -ForegroundColor Yellow
Write-Host "      3. antivirus : exclure C:\dev (ou autoriser astro.exe et Docker Desktop.exe)" -ForegroundColor Yellow
Write-Host ""
Write-Host "    Detail complet : docs/05_depannage.md section 0.4" -ForegroundColor Gray
Write-Host ""
exit 1
