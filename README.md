# Olist DW — TP1 / TP2 / TP3

Entrepôt de données pour le marketplace **Olist**, construit avec **Apache Airflow**,
**dbt Core** et **SQL Server Express**, dans un projet **Astro CLI** (Docker).

Le projet suit exactement les trois supports du cours :

| Support | Contenu | Ce qu'il produit |
|---|---|---|
| **Installation and Setup Guide** | Docker, Astro, SQL Server, logins, schémas | l'environnement |
| **TP2 — Data Ingestion with Airflow** | 9 DAGs qui copient les 9 fichiers dans `raw` | la couche **raw** |
| **TP3 — Dimensional Modeling with dbt** | sources, staging, dimensions, faits, tests | les couches **staging** et **marts** |

```
Fichiers (CSV / JSON / JSONL / Parquet)
        │   Airflow  (dags/load_raw_*.py)
        ▼
   raw.*            copie fidèle, tout en texte, JSON gardé entier
        │   dbt     (models/staging/)
        ▼
   staging.*        9 vues stg_*  +  4 vues int_*  +  1 table stg_geolocation
        │   dbt     (models/marts/)
        ▼
   marts.*          8 dimensions + 3 tables de faits   <- ce que consomme le cube
```

---

## 1. Démarrer (une seule fois)

```powershell
cd C:\dev\olist-dw-student          # la racine du depot EST le projet Astro
Copy-Item .env.example .env
astro dev start
```

Puis dans **http://localhost:8080** → **Admin → Connections → +**, deux connexions
identiques sauf le login (détail : `docs/02_airflow.md`) :

| Connection Id | Type | Host | Schema | Port | Login | Extra |
|---|---|---|---|---|---|---|
| `mssql_raw` | Microsoft SQL Server | `host.docker.internal` | `OlistDW` | `1433` | `olist_ingest_login` | *(vide)* |
| `mssql_dbt` | Microsoft SQL Server | `host.docker.internal` | `OlistDW` | `1433` | `olist_dbt_login` | *(vide)* |

---

## 2. Le projet, dossier par dossier

| Dossier | Rôle | Doc |
|---|---|---|
| `dags/load_raw_*.py` (9) | un DAG par fichier source : `find → create_table → truncate_table → load_to_raw → check_rows` | `docs/02_airflow.md` |
| `dags/run_all_raw_loads.py` | lance les 9 DAGs en parallèle (mini-défi du TP2) | `docs/02_airflow.md` |
| `dags/test_sql_connection.py` | 7 tâches de diagnostic de la connexion SQL Server | `docs/02_airflow.md` |
| `dags/dbt_olist.py` | traduit le projet dbt en DAG (Cosmos), déclenché par les 9 Assets | `docs/02_airflow.md` |
| `dags/dbt/olist/models/staging/` | 9 `stg_*` (nettoyage + typage) et 4 `int_*` (jointures) | `docs/03_dbt.md` |
| `dags/dbt/olist/models/marts/` | 8 dimensions + 3 faits, et leurs tests (`_marts.yml`) | `docs/03_dbt.md` |
| `dags/dbt/olist/tests/` | les 3 tests singuliers (règles métier) | `docs/03_dbt.md` |
| `include/sql/raw/` | un `CREATE TABLE` par table brute (texte uniquement) | `docs/02_airflow.md` |
| `include/olist_raw/loader.py` | helpers fournis par le cours — **ne pas modifier** | `docs/02_airflow.md` |
| `include/data/olist/` | les **9 fichiers sources** du TP2 (versionnés : rien à télécharger) | `docs/02_airflow.md` |
| `include/sql/` (numéroté) | les scripts SSMS : vérifier, contrôler, diagnostiquer | `docs/04_sql.md` |
| `docs/` | les 8 guides, dans l'ordre où on en a besoin | `docs/00_nouveau_PC.md` → `07_connexions_airflow.md` |
| `docs/00_nouveau_PC.md` | **ouvrir le projet sur un autre PC** : une étape = un test qui dit si c'est déjà fait, puis l'installation seulement si besoin | à suivre dans l'ordre sur une machine neuve |
| `docs/07_connexions_airflow.md` | **recréer `mssql_raw` / `mssql_dbt` et les rendre permanentes** : cause de la disparition, et 3 méthodes pour ne plus les perdre | `astro dev kill` a vidé la base Airflow |
| `docs/06_ce_que_git_ignore.md` | **ce que GitHub ne télécharge pas** : `.env`, les artefacts de build, et pourquoi ce n'est pas un problème | à lire si un fichier semble manquer après un `git clone` |
| `docs/GUIDE_COMPLET.md` | **tout le projet expliqué depuis zéro** : vocabulaire, parcours d'une donnée, chaque fichier et son code, et les réponses aux 20 questions du TP3 | à lire en premier si tu veux comprendre, pas seulement exécuter |
| `scripts/fix_windows_permissions.ps1` | **diagnostique `Access is denied`** : OneDrive, attributs, antivirus, tests d'écriture réels, verdict | `requirements.txt` en lecture seule ; **absent des ZIP antérieurs au 9/12** |
| `scripts/export_code.py` | génère `PROJECT_CODE.txt` : **tout le code dans un seul fichier texte**, avec l'arborescence puis le chemin exact avant chaque fichier | `python scripts/export_code.py` |

---

## 3. Ordre de travail (et ce que chaque étape doit produire)

### 3.1 TP1 — environnement

`docs/01_installation.md`. À la fin : SQL Server écoute sur `localhost,1433`, la base
`OlistDW` existe (`raw`, `staging`, `marts`) et les deux logins sont *Enabled*.

### 3.2 TP2 — charger les 9 fichiers

Dans l'UI, déclencher les 9 DAGs `load_raw_*` (ou `run_all_raw_loads`).

```sql
-- doit renvoyer 9 lignes, toutes "OK"
USE OlistDW;
SELECT * FROM (
    SELECT 'orders' AS t, COUNT(*) AS rows FROM raw.orders
    UNION ALL SELECT 'order_items',  COUNT(*) FROM raw.order_items
    UNION ALL SELECT 'payments',     COUNT(*) FROM raw.payments
    UNION ALL SELECT 'reviews',      COUNT(*) FROM raw.reviews
    UNION ALL SELECT 'customers',    COUNT(*) FROM raw.customers
    UNION ALL SELECT 'products',     COUNT(*) FROM raw.products
    UNION ALL SELECT 'sellers',      COUNT(*) FROM raw.sellers
    UNION ALL SELECT 'geolocation',  COUNT(*) FROM raw.geolocation
    UNION ALL SELECT 'category_translation', COUNT(*) FROM raw.category_translation
) x ORDER BY t;
```

Les 6 investigations du TP2 (doublons, catégories vides, zip tronqués…) :
`include/sql/07_raw_exploration.sql`.

### 3.3 TP3 — construire l'entrepôt

```powershell
cd C:\dev\olist-dw-student
astro dev bash
```
```bash
rm -rf /tmp/dbtsnap && cp -r /usr/local/airflow/dags/dbt/olist /tmp/dbtsnap && cd /tmp/dbtsnap
export DBT_USER="olist_dbt_login"
export DBT_PASSWORD="OlistDbt2026!"
/usr/local/airflow/dbt_venv/bin/dbt deps --profiles-dir . >/dev/null
/usr/local/airflow/dbt_venv/bin/dbt build --profiles-dir . --target docker
```
Attendu : `Done. PASS=147 WARN=0 ERROR=0 SKIP=0 TOTAL=147` (24 modèles + 123 tests).

> Travailler sur une copie (`/tmp/dbtsnap`) évite d'écrire `target/` et `dbt_packages/`
> dans `dags/`, ce qui casserait le parsing des DAGs par Airflow.

### 3.4 Vérifier que tout est juste

```sql
USE OlistDW;
SELECT 'dim_date'      AS objet, COUNT(*) AS lignes, '1 462'   AS attendu FROM marts.dim_date
UNION ALL SELECT 'dim_customer',  COUNT(*), '96 097'  FROM marts.dim_customer
UNION ALL SELECT 'dim_customers', COUNT(*), '99 441'  FROM marts.dim_customers
UNION ALL SELECT 'dim_geography', COUNT(*), '19 016'  FROM marts.dim_geography
UNION ALL SELECT 'dim_products',  COUNT(*), '32 951'  FROM marts.dim_products
UNION ALL SELECT 'dim_sellers',   COUNT(*), '3 095'   FROM marts.dim_sellers
UNION ALL SELECT 'fact_sales',    COUNT(*), '112 650' FROM marts.fact_sales
UNION ALL SELECT 'fact_payments', COUNT(*), '103 886' FROM marts.fact_payments
UNION ALL SELECT 'fact_orders',   COUNT(*), '99 441'  FROM marts.fact_orders;
```

Script complet (idempotent, ne casse jamais sur un objet manquant) :
`include/sql/04_checkpoint.sql`.

---

## 4. Les modèles dbt (24 au total)

### Staging — 9 `stg_*` + 4 `int_*`

| Modèle | Grain | Règle de nettoyage principale |
|---|---|---|
| `stg_orders` | 1 ligne / commande (99 441) | JSONL aplati par `OPENJSON` |
| `stg_order_items` | 1 ligne / ligne de commande (112 650) | `DECIMAL(12,2)`, dates en `DATETIME2(0)` |
| `stg_payments` | 1 ligne / paiement (103 886) | JSON aplati, `payment_value` arrondi au centime |
| `stg_reviews` | 1 ligne / avis (99 224) | score `accepted_values` 1-5 |
| `stg_customers` | 1 ligne / client (99 441) | `zip5()` : `1037` → `01037` |
| `stg_products` | 1 ligne / produit (32 951) | fautes `lenght` → `length`, `''` → NULL |
| `stg_sellers` | 1 ligne / vendeur (3 095) | `zip5()` |
| `stg_geolocation` | 1 ligne / **préfixe postal** (19 015) | doublons supprimés, lat/lng moyennes — **table** |
| `stg_category_translation` | 1 ligne / catégorie (71) | PT → EN |
| `int_order_reviews` | 1 avis par commande | `row_number()` : on garde le plus récent |
| `int_order_payments` | 1 ligne / commande | `sum`, `count`, `max(installments)` |
| `int_orders_enriched` | 1 ligne / commande | joint client + avis + paiement + `is_late` |
| `int_sales_enriched` | 1 ligne / ligne de commande | le grain exact de `fact_sales` |

### Marts — 8 dimensions + 3 faits

| Table | Grain | Lignes | Note |
|---|---|---|---|
| `dim_date` | jour | 1 462 | 2016-01-01 → 2019-12-31 + membre *unknown* |
| `dim_customers` | `customer_id` | 99 441 | la dimension que joignent les faits |
| `dim_customer` | **personne** (`customer_unique_id`) | **96 097** | exigé par le TP3 : 96 096 personnes + 1 *unknown* |
| `dim_products` | produit | 32 951 | catégorie traduite |
| `dim_sellers` | vendeur | 3 095 | |
| `dim_geography` | préfixe postal | 19 016 | dimension géographique conforme |
| `dim_payment_type` | type de paiement | 6 | 5 types + *unknown* |
| `dim_order_status` | statut | 9 | 8 statuts + *unknown*, avec `is_valid_sale` |
| `fact_sales` | ligne de commande | **112 650** | `price`, `freight_value`, `total_value`, `item_count` |
| `fact_payments` | paiement | **103 886** | `payment_value`, `payment_installments` |
| `fact_orders` | commande | **99 441** | 4 clés de date, `is_late`, `delivery_days`, `review_score` |

Toutes les dimensions ont une **clé de substitution** (MD5 de la clé naturelle) et un
**membre *unknown*** (`-1`) : aucune ligne de fait ne pointe dans le vide.

### Tests — 87

`not_null` et `unique` sur chaque clé, `relationships` des faits vers les dimensions,
`accepted_values` sur les statuts et les scores, `accepted_range` sur les montants, plus
**3 tests singuliers** (`tests/`) :

| Test | Ce qu'il prouve |
|---|---|
| `assert_fact_sales_matches_staging` | Σ `fact_sales.price` = Σ `stg_order_items.price` (aucun euro créé ni perdu) |
| `assert_fact_orders_matches_staging` | `fact_orders` = exactement une ligne par commande |
| `assert_dim_date_calendar_is_correct` | le calendrier est continu et ses clés sont cohérentes |

---

## 5. Commandes du quotidien

```bash
# dans /tmp/dbtsnap (voir 3.3), avec DBT_PASSWORD exporté
export DBT_USER="olist_dbt_login"
export DBT_PASSWORD="OlistDbt2026!"

# tout construire + tester
/usr/local/airflow/dbt_venv/bin/dbt build --profiles-dir . --target docker

# un seul modèle, puis ses tests
/usr/local/airflow/dbt_venv/bin/dbt run  --profiles-dir . --target docker --select fact_sales
/usr/local/airflow/dbt_venv/bin/dbt test --profiles-dir . --target docker --select fact_sales

# lignage et documentation
/usr/local/airflow/dbt_venv/bin/dbt docs generate --profiles-dir .

# lister les modèles avec leur schéma et leur matérialisation (livrable du TP3)
/usr/local/airflow/dbt_venv/bin/dbt list --profiles-dir . --target docker --resource-type model --output json
```

```powershell
# état des conteneurs
astro dev ps
astro dev logs --scheduler
```

---

## 6. Dépannage express

| Symptôme | Cause | Correction |
|---|---|---|
| `TLS handshake timeout` sur `astrocrpublic.azurecr.io` | Docker n'arrive pas au registre distant (réseau, VPN, antivirus) | relancer `astro dev restart` ; sinon `docs/05_depannage.md` §0 |
| `dbt_olist` : beaucoup de modèles rouges | un modèle rouge rend rouges **tous ceux qui en dépendent** (la vue Grid trie les colonnes par ordre alphabétique, pas par dépendance) | `include/sql/09_check_dbt_models.sql` : message exact des 24 modèles + contrôle des **droits** (`docs/05_depannage.md` §3.0) |
| `env_var: DBT_PASSWORD not found` | `dbt` lancé à la main dans le conteneur : Airflow ne met pas les mots de passe dans l'environnement | `export DBT_PASSWORD="OlistDbt2026!"` avant `dbt` (`docs/05_depannage.md` §3.0) |
| `The SELECT permission was denied on the object 'sql_expression_dependencies'` (229) | **tous les modèles `table`**, et **eux seuls**, échouent : il manque **les deux** droits `SELECT` sur la vue système **et** `VIEW DEFINITION` sur la base | `include/sql/93_fix_sql_expression_dependencies.sql` (`docs/05_depannage.md` §3.2) |
| `CREATE VIEW permission denied` | droits manquants pour `olist_dbt_login` : **tous** les modèles échouent | `include/sql/91a_fix_logins.sql` |
| `Invalid column name` dans un test | fichier local plus ancien que le dépôt | `git diff --stat origin/main -- dags/dbt/olist` |
| `Invalid object name 'marts.x'` | le modèle n'a jamais été construit (`SKIP` dans le build) | relancer `dbt build` |
| `Invalid object name 'staging.stg_geolocation'` après `--select marts` | `--select marts` ne construit que `marts` ; `stg_geolocation` est le seul modèle `staging` en **table**, donc il n'avait pas été créé | `dbt run --select staging` puis `--select marts` (`docs/05_depannage.md` §3.1 bis) |
| `Login failed (18456)` (réseau OK dans `diagnose.py`) | mot de passe différent, login désactivé, ou mode Windows seul | `include/sql/91a_fix_logins.sql` traite les trois (`docs/05_depannage.md` §1.2.1) |
| `No module named 'airflow'` sur `diagnose.py` | lancé dans PowerShell au lieu du conteneur | `astro dev bash` puis relancer (`docs/05_depannage.md` §1.2.2) |
| `PWDCOMPARE` = `0` (le mot de passe stocké n'est pas celui de la connexion) | les logins existent et le mode mixte est bon, seul le mot de passe diffère | `include/sql/92_set_passwords.sql`, puis `PWDCOMPARE` doit valoir `1` (`docs/05_depannage.md` §1.2.6) |
| `18456` alors que `PWDCOMPARE` = `1` | le champ **Password** de la connexion Airflow contient autre chose (espace, `!` tapé `1`) | vider le champ, retaper, Save, Test (`docs/05_depannage.md` §1.2.5) |
| `18456` et `nb_logins_ici = 0` | **deux instances SQL Server** : 1433 appartient à l'autre | se connecter en `localhost,1433` et relancer `91a` (`docs/05_depannage.md` §1.2.4) |
| `Cannot open database (4060)` | le login n'a pas d'utilisateur dans `OlistDW` | `include/sql/91a_fix_logins.sql` |
| `tcp_port` rouge dans `test_sql_connection` | TCP/IP désactivé ou port dynamique | `docs/01_installation.md` §2.1 (PowerShell **administrateur**) |
| `20002 ... TDS server connection failed (host.docker.internal)` | FreeTDS ne joint pas SQL Server (le `18456` joint est un leurre, ce n'est pas le mot de passe) | `docs/05_depannage.md` §1.0 |
| `mkdir ...\tests: Access is denied` (les fichiers s'écrivent, `IsReadOnly` = `False`) | le partage de dossiers de Docker Desktop refuse la création du dossier | `docs/05_depannage.md` §0.5 : Docker Settings → Resources → File sharing, ajouter `C:\dev` |
| `Access is denied` sur `requirements.txt` | attribut lecture seule hérité d'un ZIP | `scripts\fix_windows_permissions.ps1`, puis `docs/05_depannage.md` §0.4 |
| Un chargement « prend beaucoup de temps » | **normal** : 1 550 922 lignes au total, dont 1 000 163 pour `geolocation` ; 5 à 20 min | lire les logs de `load_to_raw` (`docs/02_airflow.md` §1 bis) |
| `DagBag import timeout` | `target/` ou `dbt_packages/` dans `dags/` | travailler dans `/tmp/dbtsnap` |
| La connexion a disparu de l'UI | `astro dev kill`, un déplacement du dossier, ou `docker volume prune` supprime la base Airflow | `docs/07_connexions_airflow.md` (recréation + les rendre permanentes) |

Détail complet : `docs/05_depannage.md`.

---

## 7. Le dépôt en un coup d'œil

```
Dockerfile .env.example .gitignore .dockerignore docker-compose.override.yml
requirements.txt .astro/config.yaml                     <- TP1 (l'environnement)

dags/load_raw_*.py (9) dags/run_all_raw_loads.py         <- TP2 (Airflow)
dags/test_sql_connection.py dags/dbt_olist.py
include/data/olist/ (9 fichiers) include/sql/raw/ (9)

dags/dbt/olist/                                          <- TP3 (dbt)
  models/staging/ 9 stg_* + 4 int_*
  models/marts/   8 dimensions + 3 faits
  tests/          3 tests singuliers

include/sql/       01..07, 90, 91a..91c   <- les scripts SSMS
docs/              00, 01..07, GUIDE_COMPLET  <- les 8 guides
```

Rien d'autre : pas de brouillon, pas de fichier d'une autre séance.
