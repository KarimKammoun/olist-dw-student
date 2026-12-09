# 01 — Installation et vérification (TP1)

Objectif : à la fin, **Airflow tourne**, **SQL Server écoute sur le port 1433** et
**`test_sql_connection` est vert 7/7**.

---

## 1. Ce qui doit être installé

| Logiciel | Version utilisée ici | À quoi ça sert |
|---|---|---|
| Docker Desktop | 4.x + WSL 2 | fait tourner Airflow dans des conteneurs |
| Astro CLI | 1.x | `astro dev start` construit et lance le projet |
| SQL Server Express | 17.0.1000 (exemple d'instance : `SQLEXPRESS01`) | la base de données, **hors Docker** |
| SSMS | 20.x | écrire et exécuter le SQL |
| Python 3.10+ | — | uniquement si on lance dbt hors conteneur |

Vérifier Docker :

```powershell
docker version
docker ps        # doit répondre sans erreur
```

---

## 2. Les quatre réglages de SQL Server

C'est la partie qui bloque 90 % des étudiants. Quatre réglages, dans cet ordre.

### 2.1 Activer TCP/IP et fixer le port 1433

1. `Win + R` → `SQLServerManager17.msc` (SQL Server 2022 → `16`, 2019 → `15`).
   Si rien ne s'ouvre : `compmgmt.msc` → *Services et applications* → *SQL Server
   Configuration Manager*.
2. **SQL Server Network Configuration → Protocols for SQLEXPRESS** → clic droit sur
   **TCP/IP** → **Enable**.
3. Double-clic sur **TCP/IP** → onglet **IP Addresses** → tout en bas, section **IPAll** :
   - **TCP Dynamic Ports** : vider le champ (le laisser **vide**) ;
   - **TCP Port** : `1433`.
4. **SQL Server Services** → clic droit sur **SQL Server (SQLEXPRESS)** → **Restart**.

### 2.2 Activer l'authentification SQL Server

SSMS connecté en *Windows Authentication* → clic droit sur le serveur (la première ligne,
`...\SQLEXPRESS`) → **Properties** → **Security** → **SQL Server and Windows
Authentication mode** → OK → redémarrer le service (ou le serveur).

> Piège : *Outils → Options* n'est **pas** l'endroit. C'est bien *Propriétés du serveur →
> Sécurité*.

### 2.3 Ouvrir le port dans le pare-feu

PowerShell **en administrateur** :

```powershell
New-NetFirewallRule -DisplayName "SQL Server 1433 (local + Docker)" `
  -Direction Inbound -Protocol TCP -LocalPort 1433 -Action Allow `
  -RemoteAddress LocalSubnet,127.0.0.1,172.16.0.0/12,192.168.65.0/24
```

Ne jamais utiliser `-RemoteAddress Any` : SQL Server resterait exposé au réseau public.

> **Sur une machine neuve**, la procédure complète et vérifiable étape par étape est dans
> `docs/00_nouveau_PC.md` (§7) : un test dit à chaque fois si le réglage est déjà fait.

### 2.4 Vérifier

```powershell
Test-NetConnection localhost -Port 1433     # TcpTestSucceeded : True (mais voir la note)
```

> **Attention, ce test ne suffit pas pour Docker.** `localhost` passe par l'interface de
> bouclage (`::1` ou `127.0.0.1`) : il peut réussir alors que SQL Server n'écoute **que** en
> local, et Docker ne peut alors pas le joindre. Le vrai test utilise l'adresse réseau de la
> machine :
>
> ```powershell
> Get-NetIPAddress -AddressFamily IPv4 |
>   Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
>   Select-Object InterfaceAlias, IPAddress
> Test-NetConnection 192.168.1.20 -Port 1433      # remplace par TON adresse
> ```
>
> `False` ici alors que `localhost` est `True` = SQL Server n'écoute qu'en local
> (`docs/05_depannage.md` §1.0, étape 1 bis).
>
> **Prends l'adresse de la carte `Wi-Fi` ou `Ethernet`**, jamais `VMware Network Adapter
> VMnet*` ni `vEthernet (WSL)` : une adresse de carte virtuelle ne prouve rien.

Dans SSMS : *Connect → Database Engine*, serveur **`localhost,1433`** (la virgule force
TCP), authentification **SQL Server**, login `olist_ingest_login`.

```sql
SELECT SUSER_NAME(), DB_NAME();     -- olist_ingest_login | OlistDW
```

---

## 3. La base et les logins

Le professeur les a créés. Pour les recréer ou les réparer :
`include/sql/01_admin_setup_reference.sql` (référence) ou
`include/sql/90_recreate_warehouse.sql` (tout d'un coup).

Les droits sont volontairement séparés :

| Login | Droit | Pourquoi |
|---|---|---|
| `olist_ingest_login` | `SELECT/INSERT/UPDATE/DELETE` + `CREATE TABLE` sur **`raw`** | charger, rien d'autre |
| `olist_dbt_login` | lecture de `raw`, tout sur `staging` et `marts` | transformer, pas charger |

`olist_dbt` a aussi besoin de deux droits système que dbt utilise pour lister puis
recréer ses vues :

```sql
GRANT SELECT ON sys.sql_expression_dependencies TO olist_dbt;
GRANT VIEW DEFINITION ON DATABASE::OlistDW      TO olist_dbt;
```

Vérification complète : `include/sql/02_verify_environment.sql`.

---

## 4. Lancer Airflow

```powershell
cd C:\dev\olist-dw-student
Copy-Item .env.example .env        # active le bouton "Test" des connexions
Get-Content .env | Select-String "TEST_CONNECTION"   # doit afficher ...=Enabled
astro dev start                    # première fois : quelques minutes
```

`http://localhost:8080` → **Admin → Connections → +** :

| Champ | `mssql_raw` | `mssql_dbt` |
|---|---|---|
| Connection Id | `mssql_raw` | `mssql_dbt` |
| Connection Type | Microsoft SQL Server | Microsoft SQL Server |
| Host | `host.docker.internal` | `host.docker.internal` |
| Schema | `OlistDW` | `OlistDW` |
| Login | `olist_ingest_login` | `olist_dbt_login` |
| Password | *(ton mot de passe)* | *(ton mot de passe)* |
| Port | `1433` | `1433` |
| Extra | **vide** | **vide** |

Bouton **Test** → message vert → **Save**.

> **Mots de passe oubliés ?** Ils ne sont pas dans le dépôt et ne peuvent pas être relus
> (SQL Server ne stocke qu'un hachage). Exécute `include/sql/91a_fix_logins.sql` : il les
> remet à `OlistIngest2026!` et `OlistDbt2026!`. Détail :
> `docs/07_connexions_airflow.md` §0.

> `Extra` doit rester **vide** : les opérateurs utilisent le driver `pymssql`, qui refuse
> les options ODBC (`TrustServerCertificate`, `driver`…) avec un message
> `connect() got an unexpected keyword argument`.

> `astro dev kill` **supprime** la base Airflow, donc les deux connexions : il faut les
> recréer. `astro dev stop` / `start` les conservent. Pour ne plus jamais les perdre :
> `docs/07_connexions_airflow.md` (fichier `airflow_settings.yaml` ou variables
> `AIRFLOW_CONN_*`).

---

## 5. Vérifier la connexion : `test_sql_connection`

Déclencher le DAG. Ses 7 tâches testent, dans l'ordre :

| Tâche | Ce qu'elle vérifie |
|---|---|
| `connection` | la connexion existe et est joignable |
| `odbc_driver` | le driver ODBC 18 est présent dans l'image |
| `dns` | `host.docker.internal` se résout |
| `tcp_port` | le port 1433 répond depuis le conteneur |
| `login` | le login et le mot de passe sont acceptés |
| `hook` | `MsSqlHook` arrive à ouvrir une connexion |
| `permissions` | le login peut écrire dans `raw` |

Les 7 doivent être vertes. Sinon, ouvrir le log de la tâche rouge : il nomme le problème.

Le même diagnostic en ligne de commande. **Il doit être lancé dans le conteneur**, jamais
directement dans PowerShell (Airflow n'y est pas installé, et le script s'arrête alors sur
`Airflow is not installed here`) :

```powershell
cd C:\dev\olist-dw-student          # la RACINE du projet
astro dev bash                       # le prompt devient astro@...:/usr/local/airflow$
python include/olist_raw/diagnose.py
sqlcmd -S host.docker.internal,1433 -U olist_ingest_login -P '<motdepasse>' -d OlistDW -C -Q "SELECT SUSER_NAME(), DB_NAME()"
exit
```

---

## 6. Checklist de fin d'installation

- [ ] `docker ps` répond
- [ ] `Test-NetConnection <adresse LAN> -Port 1433` → `True` (le test sur `localhost` ne suffit pas pour Docker, voir §2.4)
- [ ] SSMS sur `localhost,1433` avec `olist_ingest_login` → `OlistDW`
- [ ] `astro dev start` → `http://localhost:8080` s'ouvre
- [ ] connexions `mssql_raw` et `mssql_dbt` créées, **Test** vert
- [ ] `test_sql_connection` → 7/7 en vert
