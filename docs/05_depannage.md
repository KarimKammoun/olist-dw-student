# 05 — Dépannage

Chaque ligne suit le même schéma : **symptôme exact → cause → correction**.

---

## 0. Docker et la construction de l'image

| Symptôme | Cause | Correction |
|---|---|---|
| `failed to authorize: … TLS handshake timeout` sur `astrocrpublic.azurecr.io` | l'image de base Astro vient d'un registre **distant** : Docker doit le joindre. Réseau lent, VPN, proxy d'entreprise ou antivirus qui inspecte le TLS | relancer `astro dev restart` (§0.1) ; si ça se répète, suivre §0.2 |
| `failed to solve: … i/o timeout` ou `connection reset` sur un `apt-get` ou un `pip install` | même cause, sur un autre serveur (Debian, PyPI, Microsoft) | relancer ; au 3ᵉ échec, changer de réseau (partage de connexion) |
| `port is already allocated` | un conteneur tourne déjà sur 8080 | `astro dev stop`, ou fermer ce qui occupe le port |
| Le build repart de zéro à chaque `restart` | `--no-cache`, ou fichier modifié tôt dans le `Dockerfile` | ne pas mettre `--no-cache` ; l'ordre des couches est déjà optimisé |

### 0.1 Le premier réflexe (suffit dans la majorité des cas)

```powershell
cd C:\dev\olist-dw-student
astro dev restart
```

Le téléchargement de l'image de base est un **`docker pull`** : Docker garde ce qu'il a déjà
téléchargé, donc une relance reprend où elle s'était arrêtée. Deux ou trois tentatives
viennent à bout d'un `TLS handshake timeout`.

Si tu veux le faire à la main, hors d'Astro :

```powershell
docker pull astrocrpublic.azurecr.io/runtime:3.1-24-base
```

Attendu : `Status: Downloaded newer image` (ou `Image is up to date`). Une fois cette ligne
obtenue, `astro dev restart` n'a plus besoin du réseau.

### 0.2 Si le blocage persiste

1. **Redémarrer Docker Desktop** (icône de la baleine → *Restart*), puis réessayer.
2. **Changer de réseau** : partage de connexion du téléphone (`TLS handshake timeout` vient
   très souvent d'un Wi-Fi d'entreprise ou d'un proxy).
3. **Vérifier le proxy** : `docker info | findstr -i proxy`. S'il y a un proxy, Docker
   Desktop doit être configuré dans *Settings → Resources → Proxies*.
4. **Antivirus / pare-feu** : Avast, Kaspersky et certains filtres web d'entreprise cassent
   le TLS vers `*.azurecr.io`. Test : désactiver temporairement l'inspection HTTPS.

> **Ce n'est jamais un problème du projet.** Le dépôt ne fait que demander l'image
> `runtime:3.1-24-base` fournie par Astronomer. Aucun fichier du dépôt n'entre en jeu
> avant l'étape 4 du `Dockerfile`.

### 0.3 Ne pas « réparer » avec `kill`

`astro dev kill` ne résout pas un problème de téléchargement d'image, et il **supprime la
base Airflow**, donc les connexions `mssql_raw` et `mssql_dbt` (à recréer ensuite).

---

## 1. Connexion à SQL Server

| Symptôme | Cause | Correction |
|---|---|---|
| `Test-NetConnection` → `TcpTestSucceeded : False` | TCP/IP désactivé, port dynamique, ou service non redémarré | `docs/01_installation.md` §2.1 |
| Fonctionne sur Windows, mais `tcp_port` **rouge** dans Docker | pare-feu, ou `localhost` dans la connexion | règle pare-feu §2.3 ; `host.docker.internal` dans l'UI |
| `Login failed for user '…' (18456)` | mode Windows seul, mot de passe faux, login *Disabled* | `include/sql/91c_enable_mixed_mode.sql`, puis `91a_fix_logins.sql` |
| `Cannot open database "OlistDW" (4060)` | le login n'a pas d'utilisateur dans la base | `include/sql/91a_fix_logins.sql` |
| Tâche `permissions` rouge | le login ne peut pas écrire dans `raw` | les `GRANT` de `01_admin_setup_reference.sql` |
| `connect() got an unexpected keyword argument` | une option ODBC dans le champ **Extra** | vider **Extra** |
| La connexion a disparu de l'UI | `astro dev kill` supprime la base Airflow | recréer `mssql_raw` et `mssql_dbt` |

---

## 2. Airflow et les DAGs

| Symptôme | Cause | Correction |
|---|---|---|
| `DagBag import timeout for …/dbt_olist.py` | `target/` ou `dbt_packages/` dans `dags/` : Cosmos lit tout le projet | supprimer `dags/dbt/olist/target` et `dbt_packages`, ou travailler dans `/tmp/dbtsnap` |
| Le DAG n'apparaît pas dans l'UI | erreur d'import Python | `astro dev logs --scheduler`, et lire la trace |
| `load_to_raw` échoue : « These columns … are missing in raw.<table> » | le fichier a des colonnes que la table n'a pas | corriger `include/sql/raw/<table>.sql`, puis `DROP TABLE raw.<table>;`, puis relancer |
| Une colonne corrigée n'apparaît pas | `CREATE TABLE` ne modifie pas une table existante | `DROP TABLE raw.<table>;` + relancer le DAG |
| `check_rows` échoue : nombres différents | chargement partiel (une transaction est annulée en cas d'erreur) | relire le log de `load_to_raw` |
| Le DAG `run_all_raw_loads` échoue | au moins un des neuf a échoué | ouvrir la branche rouge dans la Graph view |

---

## 3. dbt

| Symptôme | Cause | Correction |
|---|---|---|
| `Invalid column name 'x'` dans un test | fichier local plus ancien que le dépôt | `git diff --stat origin/main -- dags/dbt/olist` puis `git checkout origin/main -- …` |
| `Invalid object name 'OlistDW.marts.x'` | le modèle n'a jamais été construit | c'est un `SKIP` dans le build : relancer `dbt build` |
| Des modèles en **`SKIP`** | un test en amont a échoué | corriger le premier `ERROR`, un `SKIP` n'est pas un succès |
| `Create View failed … no column name was specified for column 1` (4511) | `dbt_utils.expression_is_true` sur SQL Server | utiliser `dbt_utils.accepted_range` |
| `MissingArgumentsPropertyInGenericTestDeprecation` | arguments d'un test générique à la racine | imbriquer sous `arguments:` |
| `unique` échoue sur `month_key` | le grain de `dim_date` est le jour | c'est normal : ne pas déclarer `unique` sur une clé de période |
| `dbt deps` échoue | pas d'accès réseau dans le conteneur | relancer ; `dbt_utils` est déjà en cache après un premier succès |
| Un modèle est très lent | il lit une chaîne de **vues** au-dessus des JSON | lire des **tables** (`dim_customers`, les faits) plutôt que `int_orders_enriched` |
| `Ctrl+C` ne sort pas de `dbt` | le process tourne dans le conteneur | deuxième terminal : `astro dev stop` puis `astro dev start` |

---

## 4. Le réflexe qui règle la moitié des cas

Quand un test échoue sur une colonne qui *devrait* exister :

```powershell
cd C:\dev\olist-dw-student
git fetch origin
git diff --stat origin/main -- dags/dbt/olist
```

Si des fichiers apparaissent, resynchroniser **tout** le projet dbt :

```powershell
git checkout origin/main -- dags/dbt/olist
```

`.env` n'est pas suivi par Git : les secrets ne sont jamais écrasés.

---

## 5. Repartir de zéro (dans l'ordre, du moins cher au plus cher)

```powershell
# 1. relancer les conteneurs
astro dev restart

# 2. tout reconstruire dans dbt
astro dev bash
rm -rf /tmp/dbtsnap && cp -r /usr/local/airflow/dags/dbt/olist /tmp/dbtsnap && cd /tmp/dbtsnap
/usr/local/airflow/dbt_venv/bin/dbt deps  --profiles-dir .
/usr/local/airflow/dbt_venv/bin/dbt build --profiles-dir . --target docker
cd / && rm -rf /tmp/dbtsnap && exit

# 3. recharger les données (SSMS puis UI Airflow)
#    DROP TABLE raw.<table>;  pour les tables dont le .sql a changé, puis rejouer les 9 DAGs

# 4. tout recréer côté base (base supprimée par erreur)
#    include/sql/90_recreate_warehouse.sql
```
