# 00 — Ouvrir le projet sur un autre PC (ou après une réinstallation)

> Cette page est la **seule** à suivre sur une machine neuve. Elle suit toujours le même
> schéma : **on vérifie d'abord, on installe seulement si le test échoue.** Si un logiciel
> est déjà là, on saute l'étape. Compte 45 à 75 minutes, dont 15 de téléchargements.

**Rappel du contrat du projet.** SQL Server tourne **sur Windows**, hors Docker. Airflow et
dbt tournent **dans un conteneur Docker**. Pour SQL Server, le conteneur est *une autre
machine* : il y accède par `host.docker.internal` sur le port `1433`. Rien de tout cela ne
dépend du nom de ton PC ni de ton compte Windows — c'est pour ça que le projet est
portable d'une machine à l'autre.

---

## Où en suis-je ? Le tableau de bord

Coche au fur et à mesure. Chaque ligne a sa section plus bas.

| # | À vérifier | Si c'est déjà bon |
|---|---|---|
| 0 | `winget --version` répond | passer à 1 |
| 1 | `wsl --version` et `docker version` répondent, Docker Desktop dit *Engine running* | passer à 3 |
| 2 | `docker run --rm hello-world` affiche `Hello from Docker!` | passer à 3 |
| 3 | `astro version` répond | passer à 4 |
| 4 | `sqlcmd -?` répond, ou SSMS se lance | passer à 5 |
| 5 | SSMS se connecte à `localhost,1433` avec `olist_ingest_login` | passer à 9 |
| 6 | `python --version` répond **3.10 ou plus** | passer à 7 |
| 7 | `Get-OdbcDriver` liste *ODBC Driver 18* | passer à 8 |
| 8 | `git --version` répond | passer à 8 (clone) |
| 9 | Le dossier `C:\dev\olist-dw-student\Dockerfile` existe | passer à 11 |
| 10 | `.env` existe à côté du `Dockerfile` | passer à 11 |
| 11 | `Test-NetConnection <adresse LAN> -Port 1433` → `True` (et pas seulement `localhost`) | passer à 13 |
| 12 | La règle de pare-feu existe | passer à 13 |
| 13 | `http://localhost:8080` s'ouvre | passer à 14 |
| 14 | Les connexions `mssql_raw` et `mssql_dbt` existent | passer à 15 |
| 15 | `test_sql_connection` est vert 7/7 | passer à 16 |
| 16 | Les 9 tables `raw` ont le bon nombre de lignes | passer à 17 |
| 17 | `dbt build` finit sur `PASS=147` | c'est terminé |

---

## 0. Ouvrir une PowerShell

Menu Démarrer → tape `powershell` → **Windows PowerShell**.

> Certaines commandes demandent les **droits administrateur** (installation, pare-feu,
> services). Pour celles-là : clic droit sur *Windows PowerShell* → **Exécuter en tant
> qu'administrateur**. C'est indiqué `[ADMIN]` dans la suite.

Vérifie que `winget` est là (c'est le gestionnaire de paquets de Windows, il sert à
installer sans chercher les sites) :

```powershell
winget --version
```

- **Une version s'affiche** → tu peux tout installer avec `winget`, c'est le plus rapide.
- **`winget n'est pas reconnu`** → installe *App Installer* depuis le Microsoft Store, ou
  utilise les liens de téléchargement donnés à chaque étape.

---

## 1. Docker Desktop + WSL 2

### Vérifier

```powershell
wsl --version
docker version
```

Attendu :
- `wsl --version` affiche une version (`WSL version: 2.x`). S'il dit *« option inconnue »*,
  WSL est ancien : lance `[ADMIN] wsl --update`.
- `docker version` affiche **deux** blocs : `Client:` **et** `Server:`. S'il n'y a que
  `Client`, Docker Desktop n'est pas démarré.

### Installer si besoin

```powershell
[ADMIN] wsl --install
```

Puis **redémarre le PC** (obligatoire la première fois).

```powershell
winget install -e --id Docker.DockerDesktop
```

Ouvre **Docker Desktop** et attends que le coin inférieur gauche dise **Engine running**
(la baleine est stable). C'est ce qui compte : sans *Engine running*, tout le reste échoue.

> **Pourquoi Docker ?** Airflow ne s'installe pas « comme un logiciel » : il tourne dans un
> **conteneur**, une sorte de mini-ordinateur logiciel isolé, qui contient sa propre version
> de Python et de Linux. Docker Desktop est le programme qui fait tourner ces conteneurs sur
> Windows.

### Vérifier que ça marche vraiment

```powershell
docker run --rm hello-world
```

Attendu : un message qui se termine par `Hello from Docker!`.

Si tu vois `error during connect` ou `open //./pipe/dockerDesktopLinuxEngine` : Docker
Desktop n'est pas démarré, ou WSL est cassé. Ouvre Docker Desktop, puis `wsl --shutdown`
et relance-le.

### (Recommandé) Limiter la mémoire de WSL

Sans ça, WSL peut prendre la moitié de ta RAM et le PC devient lent. Crée le fichier
`C:\Users\<ton_nom>\.wslconfig` :

```ini
[wsl2]
memory=6GB
swap=4GB
```

(4 Go si le PC a 8 Go de RAM.) Puis `wsl --shutdown` et rouvre Docker Desktop.

---

## 2. Astro CLI

### Vérifier

```powershell
astro version
```

### Installer si besoin

```powershell
winget install -e --id Astronomer.Astro
```

**Ferme et rouvre la PowerShell** (le `PATH`, la liste des dossiers où Windows cherche les
programmes, n'est relu qu'au démarrage d'un terminal), puis revérifie `astro version`.

> **À quoi ça sert ?** Astro est la télécommande d'Airflow : `astro dev start` construit
> l'image Docker du projet et lance Airflow dedans ; `astro dev stop` l'arrête ;
> `astro dev bash` ouvre un terminal à l'intérieur du conteneur.

---

## 3. SQL Server Express + SSMS

### Vérifier

```powershell
sqlcmd -?
```

ou simplement : le menu Démarrer contient-il **SQL Server Management Studio** ?

Test plus précis, qui dit aussi quelle instance tu as :

```powershell
Get-Service | Where-Object Name -like "MSSQL*" | Select-Object Name, Status
```

Tu verras par exemple `MSSQL$SQLEXPRESS01` ou `MSSQL$SQLEXPRESS`. **Note ce nom** : il
contient le nom de ton instance, et tu en auras besoin au §5. `Status` doit être `Running`.

### Installer si besoin

```powershell
winget install -e --id Microsoft.SQLServer.2025.Express
```

Cette commande crée l'instance `SQLEXPRESS` en **authentification Windows seule** : il
faudra activer le mode mixte au §4.

> Alternative, si `winget` échoue (cela arrive sur un Windows en français ou en arabe) :
> télécharge l'installeur sur `microsoft.com/sql-server/sql-server-downloads`, choisis
> **Custom**, puis *New SQL Server stand-alone installation*, et à l'étape *Database Engine
> Configuration* choisis **Mixed Mode** avec un mot de passe `sa` solide. Tu gagnes une
> étape.

Puis SSMS :

```powershell
winget install -e --id Microsoft.SQLServerManagementStudio
```

> **Pourquoi deux logiciels ?** SQL Server Express est le **moteur** : il stocke les tables
> et répond aux requêtes, mais on ne le voit pas. SSMS est l'**interface** : c'est là qu'on
> tape du SQL et qu'on lit les résultats.

---

## 4. Python + pilote ODBC 18 (pour dbt hors conteneur)

### Vérifier

```powershell
python --version
Get-OdbcDriver -Name "ODBC Driver 18 for SQL Server" -Platform "64-bit"
```

- `python --version` doit afficher **3.10** ou plus. Si ça ouvre le Microsoft Store, c'est
  un alias : *Paramètres → Applications → Paramètres avancés des applications → Alias
  d'exécution d'application*, désactive `python.exe` et `python3.exe`, puis rouvre la
  PowerShell.
- `Get-OdbcDriver` doit afficher une ligne avec `Name : ODBC Driver 18 for SQL Server`.

### Installer si besoin

```powershell
winget install -e --id Python.Python.3.12
winget install -e --id Microsoft.msodbcsql.18
```

Puis **ferme et rouvre la PowerShell**.

> **À quoi sert le pilote ODBC ?** C'est le **traducteur** entre un programme (Python, dbt)
> et SQL Server. Sans lui, dbt s'arrête sur `Can't open lib 'ODBC Driver 18 for SQL Server'`.
> Il y a le même pilote **dans** le conteneur (installé par le `Dockerfile`) : les deux sont
> nécessaires, ils servent des programmes différents.

---

## 5. Git, puis récupérer le projet

### Vérifier

```powershell
git --version
```

### Installer si besoin

```powershell
winget install -e --id Git.Git
```

Ferme et rouvre la PowerShell.

### Récupérer le projet

```powershell
cd C:\dev
git clone https://github.com/KarimKammoun/olist-dw-student.git C:\dev\olist-dw-student
```

Si `C:\dev` n'existe pas :

```powershell
New-Item -ItemType Directory -Path C:\dev -Force
```

> **Vérifie tout de suite que le dossier accepte l'écriture** — Astro écrit dans le projet à
> chaque `astro dev start` (il crée `tests\` et modifie `requirements.txt`). Si Windows
> refuse, le démarrage échoue sur `Access is denied` :
>
> ```powershell
> cd C:\dev\olist-dw-student
> Set-Content .\__test.txt "ok"; Remove-Item .\__test.txt
> ```
>
> Aucun message = c'est bon. Sinon :
>
> ```powershell
> .\scripts\fix_windows_permissions.ps1
> ```
>
> Il diagnostique et corrige (attributs lecture seule, dossier synchronisé, accès contrôlé
> aux dossiers) et affiche un verdict. Détail : `docs/05_depannage.md` §0.4.

> **Règle absolue : pas dans OneDrive.** Ni dans *Bureau*, ni dans *Documents* s'ils sont
> synchronisés : OneDrive verrouille et remplace les fichiers pendant que Docker les lit. Les
> symptômes sont des démarrages très lents, des fichiers manquants, des plantages Docker.
> `C:\dev\...` est en dehors de toute synchronisation.

> **Pas de Git ?** Tu peux aussi utiliser l'archive *Download ZIP* de GitHub : le contenu est
> identique (121 entrées, les 9 fichiers de données compris), seul `.env` manque comme
> toujours. La procédure spécifique au ZIP est dans `docs/05_depannage.md` §0.6.

Vérifie que tu es bien à la racine du projet (et non dans un sous-dossier) :

```powershell
cd C:\dev\olist-dw-student
Get-ChildItem Dockerfile, .astro, dags, include, docs
```

Les cinq doivent s'afficher. Si `Dockerfile` est introuvable, tu n'es pas au bon endroit.

---

## 6. Créer le fichier `.env`

### Vérifier

```powershell
cd C:\dev\olist-dw-student
Get-ChildItem -Force .env.example, .env -ErrorAction SilentlyContinue
```

- **Seul `.env.example` apparaît** → normal, c'est le modèle. `.env` n'existe pas encore : crée-le.
- **Les deux apparaissent** → cette étape est déjà faite.

### Créer (une seule commande)

```powershell
cd C:\dev\olist-dw-student
Copy-Item .env.example .env
```

### Vérifier que la copie est bonne

```powershell
Get-Content .env | Select-String "TEST_CONNECTION"
```

Attendu : `AIRFLOW__CORE__TEST_CONNECTION=Enabled`.

### Pourquoi `.env` n'est pas sur GitHub

Ce n'est pas un oubli : **`.env` est volontairement exclu du dépôt**, par la ligne 2 de
`.gitignore`. Il est fait pour contenir des **secrets** (mots de passe, clés), et un secret
poussé sur GitHub l'est pour toujours : il reste dans l'historique même après suppression.
La règle est donc universelle : on versionne le **modèle** (`.env.example`, sans aucun
secret), jamais le fichier réel.

> **Aucun lien entre `.env` et tes mots de passe SQL.** `.env` ne contient **aucun** mot de
> passe dans ce projet : uniquement des réglages Airflow (le bouton *Test*, les délais
> d'import des DAGs) et, en commentaire, la façon de définir les variables dbt. Si tu oublies
> `.env`, rien ne casse côté base — tu perds seulement le bouton **Test** dans l'interface et
> les délais augmentés.

> **Ne renomme pas `.env.example`.** `Copy-Item` (copier) garde le modèle en place pour la
> prochaine machine ; un renommage le détruit. Et si Explorer cache les extensions, prends
> `.env.example` et **pas** `.env.txt` ou `.env.example.txt`.

### Ce que `.env` change concrètement

| Variable | Sans `.env` |
|---|---|
| `AIRFLOW__CORE__TEST_CONNECTION=Enabled` | le bouton **Test** de *Admin → Connections* est **grisé** |
| `AIRFLOW__CORE__DAGBAG_IMPORT_TIMEOUT=180` | `dbt_olist` peut disparaître de l'interface avec `DagBag import timeout` |

Et ce qu'il **ne** change pas : les connexions `mssql_raw` / `mssql_dbt` (elles vivent dans
la base Airflow, pas dans `.env`), ni les chargements, ni dbt.

> `.env` n'est lu **qu'au démarrage des conteneurs**. Créé après le premier
> `astro dev start` → `astro dev restart` une fois, sinon il est ignoré.

---

## 7. Configurer SQL Server (4 réglages)

C'est la partie qui bloque la majorité des installations. Quatre réglages, dans cet ordre.
**À faire une fois par machine.**

### 7.1 Activer TCP/IP et fixer le port 1433

1. `Win + R`, puis selon ta version :
   - SQL Server 2025 → `SQLServerManager17.msc`
   - SQL Server 2022 → `SQLServerManager16.msc`
   - SQL Server 2019 → `SQLServerManager15.msc`

   Si rien ne s'ouvre : `compmgmt.msc` → *Services et applications* → *SQL Server
   Configuration Manager*.
2. **SQL Server Network Configuration** → **Protocols for `<ton_instance>`** → clic droit
   sur **TCP/IP** → **Enable**.
3. Double-clic sur **TCP/IP** → onglet **IP Addresses** → tout en bas, section **IPAll** :
   - **TCP Dynamic Ports** : **vider** le champ (le laisser vide) ;
   - **TCP Port** : `1433`.
4. **SQL Server Services** → clic droit sur **SQL Server (`<ton_instance>`)** → **Restart**.

> **Pourquoi ?** Une instance nommée utilise par défaut un port **dynamique** : il change à
> chaque redémarrage. Or la connexion Airflow dit « port 1433 ». Si le port change, ça
> marche aujourd'hui et plus demain — d'où le port fixe.

### 7.2 Activer l'authentification SQL Server (mode mixte)

SSMS connecté en *Windows Authentication* → clic droit sur le serveur (la première ligne,
`TON-PC\<ton_instance>`) → **Properties** → **Security** → **SQL Server and Windows
Authentication mode** → OK.

Puis, en **PowerShell administrateur**, redémarre le moteur :

```powershell
[ADMIN] Restart-Service 'MSSQL$SQLEXPRESS01' -Force
```

(remplace `SQLEXPRESS01` par le nom trouvé à l'étape 3 : `Restart-Service 'MSSQL$SQLEXPRESS'`).

> **Pourquoi ?** Par défaut SQL Server n'accepte que les comptes Windows. Airflow, lui,
> n'a pas de compte Windows : il lui faut un **login SQL**. Sans le mode mixte, toute
> connexion Airflow échoue avec `Login failed (18456)`.

### 7.3 Ouvrir le port dans le pare-feu

Vérifie d'abord si la règle existe :

```powershell
Get-NetFirewallRule -DisplayName "SQL Server 1433*" -ErrorAction SilentlyContinue
```

Si le résultat est vide, crée-la :

```powershell
[ADMIN] New-NetFirewallRule -DisplayName "SQL Server 1433 (local + Docker)" `
  -Direction Inbound -Protocol TCP -LocalPort 1433 -Action Allow `
  -RemoteAddress LocalSubnet,127.0.0.1,172.16.0.0/12,192.168.65.0/24
```

> **Ne mets jamais `-RemoteAddress Any`.** Cela exposerait ta base à tout le réseau (et à
> Internet si le port est redirigé). La liste ci-dessus couvre ta machine, ton réseau local
> et les réseaux Docker.

### 7.4 Vérifier depuis Windows

```powershell
Test-NetConnection localhost -Port 1433
```

Attendu : la dernière ligne est `TcpTestSucceeded : True`.

**Puis le test qui compte vraiment** (celui que Docker utilise) :

```powershell
Get-NetIPAddress -AddressFamily IPv4 |
  Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
  Select-Object InterfaceAlias, IPAddress
Test-NetConnection 192.168.1.20 -Port 1433      # remplace par TON adresse
```

`False` sur cette deuxième commande alors que `localhost` est `True` = SQL Server n'écoute
qu'en local, et le conteneur ne pourra jamais le joindre (`docs/05_depannage.md` §1.0).

Prends l'adresse de la carte **`Wi-Fi` ou `Ethernet`** : une adresse `VMware Network Adapter
VMnet*` ou `vEthernet (WSL)` est une carte virtuelle et ne prouve rien.

Si c'est `False` : le service n'est pas redémarré, ou le port n'est pas fixé, ou le pare-feu
bloque. Reprends 7.1 dans l'ordre.

> La commande `scripts/fix_sql_port.ps1` n'est **plus fournie** avec le dépôt : sur une
> machine neuve, autant faire les quatre réglages à la main, on comprend ce qu'on fait. Si
> tu veux la version automatique et que tu travailles sur le PC d'origine, le fichier y est
> peut-être encore dans l'historique Git.

---

## 8. Créer la base, les schémas, les logins et les droits

### 8.1 Vérifier ce qui existe déjà

Dans SSMS, connecté en **Windows Authentication**, ouvre une nouvelle requête et exécute :

```sql
SELECT name FROM sys.databases WHERE name = 'OlistDW';
SELECT name FROM sys.server_principals WHERE name IN ('olist_ingest_login','olist_dbt_login');
```

- **Aucune ligne** → il faut tout créer : §8.2.
- **`OlistDW` + les 2 logins** → la base existe. Passe directement au §9 (le conteneur).

### 8.2 Créer

Ouvre `include/sql/01_admin_setup_reference.sql` dans SSMS, **remplace les deux mots de
passe** par les tiens (c'est la seule modification à faire), puis exécute (`F5`).

```sql
-- les deux lignes à modifier
CREATE LOGIN olist_ingest_login WITH PASSWORD = 'Replace-With-Unique-Strong-Password-1!';
CREATE LOGIN olist_dbt_login    WITH PASSWORD = 'Replace-With-Unique-Strong-Password-2!';
```

Règles pour les mots de passe : 8 caractères ou plus, majuscule, minuscule, chiffre, symbole.
**Évite** `"`, `'`, `\` et les espaces : ils cassent les chaînes de connexion.

> **Note ces deux mots de passe.** Tu vas les retaper dans Airflow au §10, et ils ne sont
> nulle part dans le dépôt (par conception).
>
> **Tu les as oubliés ?** Ils ne peuvent pas être relus (SQL Server ne garde qu'un hachage).
> `include/sql/91a_fix_logins.sql` les remet à des valeurs connues :
> `OlistIngest2026!` et `OlistDbt2026!` — détail et avertissement de sécurité dans
> `docs/07_connexions_airflow.md` §0.

Le script est **rejouable** : il teste l'existence de chaque objet avant de le créer.

### 8.3 Vérifier

```sql
-- dans SSMS, USE master
SELECT name, is_disabled FROM sys.server_principals
WHERE name IN ('olist_ingest_login','olist_dbt_login');   -- is_disabled = 0

-- puis, connecté sur OlistDW avec olist_ingest_login
SELECT SUSER_NAME(), DB_NAME();                            -- olist_ingest_login | OlistDW
```

Et le contrôle complet :

```
include/sql/02_verify_environment.sql     -- édition, port, mode d'auth, schémas, users, droits
```

Attendu : `auth_mode = Mixed Mode OK`, les 3 schémas `raw`/`staging`/`marts`, les 2
utilisateurs, et les droits listés.

---

## 9. Lancer Airflow

```powershell
cd C:\dev\olist-dw-student
astro dev start
```

**La première fois : 5 à 15 minutes.** Docker doit télécharger l'image de base d'Astronomer,
installer le pilote ODBC 18, `sqlcmd` et dbt. Les démarrages suivants prennent une minute.

### Vérifier

```powershell
astro dev ps
```

Trois conteneurs doivent être `running` (`postgres`, `scheduler`, `api-server` — les noms
peuvent varier selon la version d'Airflow). Puis ouvre **http://localhost:8080**.

### Si ça échoue

| Message | Cause | Correction |
|---|---|---|
| `failed to authorize ... TLS handshake timeout` sur `astrocrpublic.azurecr.io` | Docker n'atteint pas le registre d'images (réseau, VPN, proxy, antivirus) | relancer `astro dev start` (Docker reprend où il s'est arrêté) ; sinon `docker pull astrocrpublic.azurecr.io/runtime:3.1-24-base` ; sinon changer de réseau |
| `Ports are not available: ... 5432` | un PostgreSQL local ou Windows occupe le port | `astro config set postgres.port 5433` puis `astro dev start` |
| `Ports are not available: ... 8080` | un autre programme occupe 8080 | `astro config set api-server.port 8090` puis ouvre `http://localhost:8090` |
| `error during connect` / `dockerDesktopLinuxEngine` | Docker Desktop éteint, ou WSL cassé | ouvrir Docker Desktop, `wsl --shutdown`, relancer |
| `Access is denied` / `mkdir ...\tests: Access is denied` | Astro écrit dans le dossier à chaque démarrage. Deux cas distincts : attribut lecture seule (§0.4) ou partage de dossiers Docker Desktop (§0.5) | `docs/05_depannage.md` §0.4 et §0.5 |
| `this is not an Astro project directory` | tu n'es pas à la racine du projet | `cd C:\dev\olist-dw-student` et vérifie `Dockerfile` |

---

## 10. Créer les deux connexions Airflow

### 10.1 Vérifier

Dans l'interface : **Admin → Connections**. Cherche `mssql_raw` et `mssql_dbt`.

- **Les deux sont là** → passe au §11.
- **Il en manque une** → crée-la.

### 10.2 Créer

Si elles **disparaissent** régulièrement (après un `astro dev kill` ou un déplacement du
dossier), la cause et les trois façons de les rendre permanentes sont dans
`docs/07_connexions_airflow.md`.

Bouton **+** (Add Connection), puis :

| Champ | `mssql_raw` | `mssql_dbt` |
|---|---|---|
| Connection Id | `mssql_raw` | `mssql_dbt` |
| Connection Type | `Microsoft SQL Server` | `Microsoft SQL Server` |
| Host | `host.docker.internal` | `host.docker.internal` |
| Schema | `OlistDW` | `OlistDW` |
| Login | `olist_ingest_login` | `olist_dbt_login` |
| Password | *(ton mot de passe du §8.2)* | *(l'autre)* |
| Port | `1433` | `1433` |
| Extra | **vide** | **vide** |

Clique **Test** (message vert), puis **Save**.

> **`host.docker.internal`, jamais `localhost`.** `localhost`, vu depuis le conteneur,
> désigne le conteneur lui-même — qui n'a pas de SQL Server. `host.docker.internal` est le
> nom que Docker donne à ta machine vue du conteneur.
>
> **Extra doit rester vide.** Les opérateurs utilisent le pilote `pymssql`, qui transmet
> tout le contenu d'Extra au pilote : une option ODBC y provoque
> `connect() got an unexpected keyword argument`.

Si le bouton **Test** est grisé : `TEST_CONNECTION=Enabled` manque dans `.env` (§6), ou
`.env` a été créé **après** le démarrage → `astro dev restart`.

---

## 11. Charger les 9 fichiers

Dans l'interface : **DAGs**, puis déclenche `run_all_raw_loads` (▶).

> Ne cherche pas à télécharger les données : les 9 fichiers **sont dans le dépôt**, dans
> `include/data/olist/`. Rien à faire de ce côté.

### Vérifier

Après quelques minutes, dans SSMS :

```sql
USE OlistDW;
SELECT t.name, SUM(p.rows) AS row_count
FROM sys.tables t
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0,1)
WHERE SCHEMA_NAME(t.schema_id) = 'raw'
GROUP BY t.name ORDER BY t.name;
```

| Table | Lignes attendues |
|---|---|
| `category_translation` | 71 |
| `customers` | 99 441 |
| `geolocation` | 1 000 163 |
| `order_items` | 112 650 |
| `orders` | 99 441 |
| `payments` | 103 886 |
| `products` | 32 951 |
| `reviews` | 99 224 |
| `sellers` | 3 095 |

Si une table est vide, ouvre le DAG correspondant et lis le log de la tâche rouge.

---

## 12. Construire l'entrepôt (dbt)

Deux façons. La seconde est la plus simple sur une machine neuve.

### 12.1 Depuis Airflow (automatique)

Normalement `dbt_olist` démarre **tout seul** dès que les 9 tables `raw` sont chargées (les
9 *Assets*). Regarde le DAG `dbt_olist` : s'il tourne, attends la fin.

### 12.2 En ligne de commande (recommandé pour vérifier les chiffres)

```powershell
astro dev bash
```

```bash
rm -rf /tmp/dbtsnap && cp -r /usr/local/airflow/dags/dbt/olist /tmp/dbtsnap && cd /tmp/dbtsnap
export DBT_USER="olist_dbt_login"
export DBT_PASSWORD="OlistDbt2026!"
/usr/local/airflow/dbt_venv/bin/dbt deps --profiles-dir . >/dev/null
/usr/local/airflow/dbt_venv/bin/dbt build --profiles-dir . --target docker
```

Attendu, à la dernière ligne :

```
Done. PASS=147 WARN=0 ERROR=0 SKIP=0 TOTAL=147
```

Puis vérifie les compteurs :

```sql
USE OlistDW;
SELECT 'dim_date' AS objet, COUNT(*) AS lignes, '1 462' AS attendu FROM marts.dim_date
UNION ALL SELECT 'dim_customer',  COUNT(*), '96 097'  FROM marts.dim_customer
UNION ALL SELECT 'dim_customers', COUNT(*), '99 441'  FROM marts.dim_customers
UNION ALL SELECT 'dim_geography', COUNT(*), '19 016'  FROM marts.dim_geography
UNION ALL SELECT 'dim_products',  COUNT(*), '32 951'  FROM marts.dim_products
UNION ALL SELECT 'dim_sellers',   COUNT(*), '3 095'   FROM marts.dim_sellers
UNION ALL SELECT 'dim_payment_type', COUNT(*), '6'    FROM marts.dim_payment_type
UNION ALL SELECT 'dim_order_status', COUNT(*), '9'    FROM marts.dim_order_status
UNION ALL SELECT 'fact_sales',    COUNT(*), '112 650' FROM marts.fact_sales
UNION ALL SELECT 'fact_payments', COUNT(*), '103 886' FROM marts.fact_payments
UNION ALL SELECT 'fact_orders',   COUNT(*), '99 441'  FROM marts.fact_orders;
```

Une ligne qui diffère = le problème est dans le modèle, pas dans la base. Le script complet
et sans risque : `include/sql/04_checkpoint.sql`.

> **Pourquoi copier dans `/tmp` ?** dbt écrit `target/` et `dbt_packages/` à côté du projet.
> Laissés dans `dags/`, Airflow les lit à chaque parsing et finit par expirer
> (`DagBag import timeout`).

---

## 13. Les commandes du quotidien (à retenir une fois pour toutes)

| Commande | Effet sur tes données |
|---|---|
| `astro dev start` | démarre ; les connexions sont **conservées** |
| `astro dev stop` | arrête ; les connexions sont **conservées** |
| `astro dev restart` | reconstruit l'image ; nécessaire seulement après un changement de `Dockerfile`, `requirements.txt` ou `.env` |
| `astro dev ps` | est-ce que ça tourne ? |
| `astro dev logs --scheduler` | les logs (pourquoi un DAG n'apparaît pas) |
| `astro dev bash` | terminal **dans** le conteneur |
| `astro dev kill` | ⚠️ **supprime la base Airflow, donc tes 2 connexions** |

Deux choses à retenir :

1. **`stop`/`start`, jamais `kill`.** `kill` oblige à recréer les connexions.
2. **Un changement de DAG, de `.sql` ou de modèle dbt ne demande aucun redémarrage** :
   `dags/` et `include/` sont montés dans le conteneur, la modification est vue en une
   trentaine de secondes.

---

## Récapitulatif : ce qui est propre à une machine et ce qui ne l'est pas

Ce qui **change** d'un PC à l'autre :

| Élément | Pourquoi |
|---|---|
| Le nom de l'instance SQL Server (`SQLEXPRESS01`, `SQLEXPRESS`…) | dépend de l'installation |
| Le nom du PC (ex. `KHALEDKAMMOUN`) | dépend de Windows |
| Les deux mots de passe des logins | tu les choisis au §8.2 |
| Les 2 connexions Airflow | elles vivent dans la base Airflow, recréée sur chaque machine |
| `.env` | non versionné |
| Le contenu de la base (`raw`, `staging`, `marts`) | recréé par les §11 et §12 |

Ce qui **ne change pas** — et c'est pour ça que la procédure est courte :

| Élément | Pourquoi |
|---|---|
| Les 96 fichiers du projet | ils viennent de Git |
| `host.docker.internal` | c'est un nom Docker, identique partout |
| Le port `1433` | c'est toi qui le fixes au §7.1 |
| Les noms `mssql_raw` / `mssql_dbt` | imposés par le code |
| Les logins `olist_ingest_login` / `olist_dbt_login` | imposés par les scripts et la doc |
| Les 9 fichiers de données | versionnés dans le dépôt |
| Les 11 tables et leurs compteurs | recalculés à l'identique (le pipeline est déterministe) |

---

## Si quelque chose bloque

| Symptôme | Section à relire |
|---|---|
| Docker ne démarre pas, ou `error during connect` | §1 |
| `astro` n'est pas reconnu | §2 (fermer/rouvrir la PowerShell) |
| `Test-NetConnection` → `False` | §7.1 et §7.3 |
| `Login failed (18456)` | §7.2, puis `include/sql/91a_fix_logins.sql` |
| `Cannot open database (4060)` | §8.2 (l'utilisateur manque dans `OlistDW`) |
| `tcp_port` rouge dans `test_sql_connection` | §7.3, et vérifier `host.docker.internal` |
| `dbt debug` échoue sur Windows | `DBT_PASSWORD` n'est pas défini dans ce terminal |
| Un DAG n'apparaît pas | `astro dev logs --scheduler` |
| Un total ne correspond pas | comparer le **grain** avant de chercher un bug de calcul |

Le guide complet sur les erreurs : `docs/05_depannage.md`. Et pour comprendre le code plutôt
que le faire tourner : `docs/GUIDE_COMPLET.md`.
