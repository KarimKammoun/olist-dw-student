# Vérification complète : Installation Guide + TP2 + TP3

Ce document répond à : **« est-ce que je fais tout ce que les trois documents demandent ? »**
Il est volontairement honnête : chaque ligne dit *fait / partiel / manquant / à faire par toi*.

Trois supports sont en jeu :

| Support | Rôle |
|---|---|
| `Installation_Setup_Guide_OlistDW.pdf` | installer Docker, Astro, SQL Server, créer `OlistDW` + les logins |
| `TP2_Airflow_Ingestion_OlistDW_2h_EN.pdf` | 8 étapes de connexion, 9 DAGs, 20 questions, mini-défi `run_all_raw_loads` |
| `TP3_dbt_Dimensional_Modeling_OlistDW_2h_EN.pdf` | projet dbt, staging, dimensions, faits, tests, Airflow |

---

# 1. TP2 — partie par partie

## Partie 1 — Connexion SQL Server (8 étapes)

| Étape du sujet | Fait ? | Preuve / remarque |
|---|---|---|
| 1. SQL Server Configuration Manager | ✅ fait par toi | `SQLServerManager17.msc` (SQL Server 2025 / 17.0.1000) |
| 2. Activer TCP/IP | ✅ | instance `SQLEXPRESS` |
| 3. Port statique **1433** | ✅ | `scripts/fix_sql_port.ps1` automatise exactement ces clics (IPAll, port, restart, pare-feu) |
| 4. Authentification mixte + restart + logins *Enabled* | ✅ | `include/sql/03c_enable_mixed_mode.sql`, `03a_fix_logins.sql` |
| 5. Règle de pare-feu (LocalSubnet + Docker) | ✅ | même script (`New-NetFirewallRule … -RemoteAddress LocalSubnet,127.0.0.1,172.16.0.0/12,192.168.65.0/24`) |
| 6. Test `Test-NetConnection localhost -Port 1433` + SSMS `localhost,1433` | ✅ | `TcpTestSucceeded : True` ; `SUSER_NAME()` = `olist_ingest_login`, `DB_NAME()` = `OlistDW` |
| 7. Connexion Airflow **`mssql_raw`** (host.docker.internal, OlistDW, 1433, Extra vide) | ✅ | c'est la connexion utilisée par les 9 DAGs (`CONN_ID = "mssql_raw"` dans `include/olist_raw/loader.py`) |
| 8. DAG `test_sql_connection` : **7 tâches vertes** | ✅ | les 7 tâches existent : `connection`, `odbc_driver`, `dns`, `tcp_port`, `login`, `hook`, `permissions` |

**Tableau « Record your results »** : à remplir avec tes captures → section 4 de ce document.

### Questions 1 à 4 (connexion)

**Q1 — pourquoi `host.docker.internal` et pas `localhost` ?**
`localhost` désigne, *dans* le conteneur, le conteneur lui-même : SQL Server n'y écoute pas. `host.docker.internal` est le nom que Docker fournit pour joindre la machine hôte (ton Windows). C'est donc la seule adresse qui permette au conteneur Airflow d'atteindre le SQL Server installé sur Windows.

**Q2 — pourquoi une instance nommée comme `SQLEXPRESS` a-t-elle besoin d'un port statique ?**
Une instance nommée n'écoute pas sur 1433 : par défaut elle utilise les *ports dynamiques* (TCP Dynamic Ports), un port différent choisi à chaque démarrage, que le client découvre via le service SQL Server Browser (UDP 1434). Depuis Docker, cette découverte UDP ne passe pas de façon fiable : on fixe donc `TCP Port = 1433`, `TCP Dynamic Ports` vide, et on supprime toute la dépendance à SQL Browser.

**Q3 — pourquoi un login dédié plutôt qu'un compte administrateur ?**
Principe du moindre privilège : `olist_ingest_login` ne peut qu'écrire dans `raw`. Si le mot de passe fuit, l'attaquant ne peut ni lire les données personnelles, ni modifier le modèle dimensionnel, ni administrer le serveur. Il permet aussi l'audit (on sait qui a écrit quoi) et la séparation des rôles avec `olist_dbt_login`.

**Q4 — pourquoi les identifiants dans une connexion Airflow et pas dans le DAG ?**
Le code d'un DAG est versionné dans Git : un mot de passe en clair y serait publié. La connexion Airflow chiffre le secret (`FERNET_KEY`), le masque dans les logs (Airflow remplace la valeur par `***`), et permet de changer le mot de passe sans toucher au code ni redéployer.

## Partie 2 — Découvrir Airflow

| Élément (à décrire en une phrase) | Fait ? |
|---|---|
| `dags/` | ✅ dossier scanné par le scheduler : chaque fichier y contenant un objet `dag` devient un DAG |
| `include/sql/raw/` | ✅ un fichier `.sql` par table, lancé par `SQLExecuteQueryOperator` (CREATE TABLE IF NOT EXISTS, TRUNCATE) |
| `include/olist_raw/loader.py` | ✅ helpers fournis : `find_file`, `read_csv_as_is`, `read_parquet_as_is`, `read_json_records`, `write_raw`, `count_rows`, `raw_asset` |
| `include/data/olist/` | ✅ les 9 fichiers sources (1 JSONL, 2 JSON, 3 Parquet, 3 CSV) |
| `requirements.txt` | ✅ dépendances de l'image Astro (provider Microsoft MSSQL, etc.) |
| UI : liste des DAGs | à capture |
| UI : Graph view | à capture |
| UI : Grid view + logs | à capture |

**Q5 — qu'est-ce qu'un DAG, pourquoi acyclique ?** C'est un graphe orienté de tâches (`Directed Acyclic Graph`) : chaque arête est une dépendance (« ceci après cela »). Il doit être acyclique pour que l'ordonnancement ait toujours une solution ; un cycle (A dépend de B qui dépend de A) rendrait tout démarrage impossible, le scheduler tournant indéfiniment.

**Q6 — DAG, tâche, DAG run ?** Le **DAG** est la définition (le plan). La **tâche** est un nœud de ce plan (une unité de travail). Le **DAG run** est une exécution datée de ce plan, avec ses états propres.

**Q7 — rôle du scheduler ?** Il lit `dags/`, évalue les `schedule`, crée les DAG runs dus, place les tâches prêtes dans la file, et suit leurs états ; l'executor les exécute.

**Q8 — `schedule=None` ?** Le DAG n'a aucun déclenchement automatique : il ne démarre que sur *Trigger* manuel dans l'UI (ou via l'API). C'est voulu ici : aucune dépendance à une heure fixe et aucun risque de charger des fichiers absents.

## Partie 3 — Profiler les 9 fichiers

| Fichier | Format | Clé métier | Lignes | Remarque |
|---|---|---|---|---|
| orders | JSONL | `order_id` | 99 441 | dates parfois NULL (commandes non livrées) |
| order_items | Parquet | `order_id` + `order_item_id` | 112 650 | typé (int/double/timestamp) |
| payments | JSON | `order_id` + `payment_sequential` | 103 886 | un tableau JSON par commande |
| reviews | JSON | `review_id` + `order_id` | 99 224 | 814 `review_id` en double |
| customers | Parquet | `customer_id` | 99 441 | zip en int64 → zéros de tête perdus |
| products | CSV | `product_id` | 32 951 | 610 catégories `''`, en-tête `lenght` |
| sellers | CSV | `seller_id` | 3 095 | zip en int64 |
| geolocation | Parquet | aucun (le préfixe se répète) | 1 000 163 | 261 831 doublons exacts, 19 015 préfixes |
| category_translation | CSV | `product_category_name` | 71 | traduction PT → EN |

**Q9 — JSON vs JSONL ?** Un JSON est un seul document pouvant contenir un tableau de N objets (il faut tout charger pour le lire). Un JSONL a **un objet JSON par ligne** : on peut lire ligne par ligne, en flux, ce qui est idéal pour de gros volumes et résiste à une ligne corrompue.

**Q10 — ce que Parquet garde et que le CSV ne garde pas ?** Les **types** (int32/int64, double, timestamp, booléen), les **statistiques** par bloc (min/max, utiles pour sauter des données), le **schéma** (noms et nullabilité), la **compression** et l'encodage par colonnes. Un CSV ne garde que du texte.

**Q11 — taille sur disque vs nombre de lignes ?** Le fichier geolocation fait quelques Mo pour 1 000 163 lignes : Parquet est **columnar** et **compressé**, il ne stocke chaque colonne que dans son type réel. Un CSV équivalent ferait des dizaines de Mo. C'est ce qui explique qu'on puisse lire un million de lignes vite.

## Partie 4 — Les 9 DAGs de chargement

| Exigence | Fait ? | Où |
|---|---|---|
| 9 DAGs `load_raw_<table>` | ✅ | `dags/load_raw_*.py` (9 fichiers) |
| 5 tâches : `find` → `create_table` → `truncate_table` → `load_to_raw` → `check_rows` | ✅ | vérifié dans les 9 fichiers |
| `create_table` / `truncate_table` = `SQLExecuteQueryOperator` | ✅ | lisent `include/sql/raw/<table>.sql` |
| `load_to_raw` / `check_rows` = tâches Python via `MsSqlHook` (pymssql), lots de 1 000 | ✅ | `loader.write_raw(..., batch_size=1000)` |
| 9 fichiers SQL dans `include/sql/raw/` | ✅ | 9 fichiers, une colonne `NVARCHAR` par champ + `_source_file`, `_loaded_at` |
| JSON/JSONL : une colonne `record` | ✅ | `raw.orders`, `raw.payments`, `raw.reviews` |
| Ne pas modifier `loader.py` | ✅ | intact, seulement appelé |
| Rejouer un DAG → compteur identique (idempotence) | ✅ | `truncate_table` avant chaque chargement |

**Q12 — opérateur vs hook ?** Un **opérateur** est une tâche du DAG (il définit *quoi* faire et où dans le graphe) ; un **hook** est une bibliothèque de connexion réutilisable (il définit *comment* parler au système : `MsSqlHook` ouvre la connexion pymssql). L'opérateur s'appuie sur le hook.

**Q13 — pourquoi tout en NVARCHAR ? et si une valeur est trop longue ?** Le raw doit être une copie **fidèle** : convertir un prix ou une date au chargement détruirait l'information en cas de format inattendu. NVARCHAR accepte tout. Si une valeur dépasse la taille déclarée, SQL Server **tronque silencieusement** (aucune erreur avec `ANSI_WARNINGS` off) : la donnée est perdue, ce qui est exactement le risque à couvrir par un test de longueur en staging.

**Q14 — comment le chemin et le compte de lignes circulent ?** Par les **XCom** : `find` renvoie `str` (le chemin) que le scheduler stocke ; `load_to_raw(path)` le reçoit en argument et renvoie le nombre de lignes ; `check_rows(rows_written)` le reçoit. Le passage est explicite par la signature des fonctions.

**Q15 — pourquoi tout en texte et les JSON en documents entiers ? (ELT vs ETL)** Parce que c'est de l'**ELT** : on charge *tel quel* (Extract → Load), puis on transforme **dans** l'entrepôt (Transform, en SQL, en staging). Un ETL aurait transformé avant de charger : perte de l'original, impossibilité de rejouer une règle différente. Garder le document JSON entier permet d'extraire plus tard un champ qu'on n'avait pas prévu.

**Q16 — le compte a-t-il doublé au 2ᵉ run ? idempotent ?** Non : `truncate_table` vide la table avant chaque chargement, donc le deuxième run laisse le **même** nombre de lignes. *Idempotent* = rejouer la même opération donne le même résultat, sans effet cumulatif.

## Partie 5 — Explorer le raw (SSMS)

Les 6 investigations sont écrites, prêtes à exécuter, dans **`include/sql/09_raw_exploration.sql`** :
`JSON_VALUE` sur `raw.orders`, catégories `''`, zip de moins de 5 caractères, doublons exacts de geolocation, `review_id` en double, commandes non livrées.

**Q17 — pourquoi corriger en staging et pas au chargement ?** Parce que le raw est la **preuve** de ce qui est arrivé : si on corrige au chargement, on ne peut plus ni auditer la source, ni changer d'avis sur une règle, ni rejouer. Le staging est la couche des règles, versionnée dans Git, testable et modifiable sans recharger.

**Q18 — doublon exact vs même clé métier ?** Un **doublon exact** a toutes les colonnes identiques (rien ne distingue les deux lignes, on en supprime une). Deux lignes de **même clé métier** diffèrent sur au moins un attribut (deux avis pour la même commande, avec des textes différents) : il faut **choisir** une règle de priorité (le plus récent), pas supprimer au hasard.

**Q19 — `''` vs NULL dans un COUNT/GROUP BY ?** `COUNT(col)` **ignore** les NULL mais **compte** les `''` (une chaîne vide est une valeur). `GROUP BY` fait une ligne de plus pour `''`. D'où des écarts de comptage et des catégories fantômes : c'est pourquoi `clean_text()` transforme `''` en NULL dès le staging.

## Mini-défi TP2 — `run_all_raw_loads`

✅ **Créé : `dags/run_all_raw_loads.py`**

- **Opérateur** : `TriggerDagRunOperator` avec `wait_for_completion=True` → la tâche ne finit que lorsque le DAG déclenché a fini, et **échoue** s'il a échoué (c'est la définition de « ne réussit que si les neuf ont réussi »).
- **Séquentiel ou parallèle ?** **Parallèle.** Les neuf chargements sont indépendants (chacun son fichier, chacun sa table) : aucun n'a besoin de la sortie d'un autre. En parallèle, la durée totale = celle du plus lent ; en séquence, elle serait la somme des neuf, pour aucun bénéfice. Les neuf tâches sont dans un `TaskGroup` **sans dépendance entre elles**, donc Airflow les démarre ensemble (dans la limite du pool), puis une tâche `all_done` clôt le DAG.
- Remarque à mettre dans le rapport : ce DAG est un confort de TP2 ; l'orchestration réelle du projet reste **les Assets** (`raw_asset(<table>)`) qui déclenchent `dbt_olist` (TP3).

---

# 2. TP3 — partie par partie

Le détail exhaustif (exigence → fichier → preuve, plus les 20 questions) est dans **`docs/TP3_coverage.md`**. Résumé :

| Partie | Exigence | État |
|---|---|---|
| 1 | dbt + `dbt debug`, 4 couches | ✅ |
| 2 | 9 sources, 9 staging, OPENJSON, `TRY_CAST`, `zip5`, dédoublonnage, `DECIMAL(12,2)`, `DATETIME2(0)`, `lenght`→`length` | ✅ |
| 3 | 7 dimensions + clé de substitution + membre *unknown* | ✅ (`dim_customer` = 96 096 + 1, `dim_geography` ajoutée) |
| 4 | 3 faits au bon grain + démo du fan-out | ✅ (`include/sql/08_fanout_demo.sql`) |
| 5 | tests génériques + **2 tests singuliers** + docs + lignage | ✅ |
| 6 | Airflow → dbt par les Assets | ✅ |
| — | 20 questions | ✅ `docs/TP3_coverage.md` |
| — | mini-défi « vendeur × mois » | ✅ `docs/mini-challenge_seller_fact.md` |

### Les deux tests singuliers (ce que le sujet demande en Partie 5)

| Fichier | Ce qu'il prouve |
|---|---|
| `tests/assert_fact_sales_matches_staging.sql` | Σ `fact_sales.price` = Σ `stg_order_items.price` (aucun euro créé ni perdu) |
| `tests/assert_fact_orders_matches_staging.sql` | `fact_orders` = **une** ligne par commande, aucune perdue ni dupliquée |

---

# 3. Ce qui reste à faire — et par qui

## 3.1 À faire par toi (aucune de ces actions n'est automatisable à distance)

| # | Action | Où | Durée |
|---|---|---|---|
| 1 | `git fetch` + `git checkout <ref> -- <chemins>` pour récupérer les nouveaux fichiers | PowerShell | 3 min |
| 2 | `dbt run --select dim_customer dim_geography dim_payment_type dim_order_status` | `astro dev bash` | 2 min |
| 3 | `dbt test --select dim_customer dim_geography` + les 2 tests singuliers | idem | 2 min |
| 4 | `dbt build` complet (24 modèles + tests) | idem ou Airflow | 5 min |
| 5 | `Trigger` le DAG `run_all_raw_loads` et vérifier les 9 branches | Airflow UI | 3 min |
| 6 | Exécuter `include/sql/09_raw_exploration.sql` et noter les 6 résultats | SSMS | 10 min |
| 7 | Exécuter `include/sql/08_fanout_demo.sql` et noter les 2 totaux | SSMS | 5 min |
| 8 | Captures : connexion `mssql_raw`, `test_sql_connection` (7/7), liste des DAGs, Graph, Grid+logs, lignage dbt | Airflow + dbt docs | 15 min |
| 9 | Rédiger le rapport à partir de `docs/TP2_TP3_verification.md` et `docs/TP3_coverage.md` | Word | 1 h |

## 3.2 Ce qui n'existe pas encore dans le dépôt (et qui est hors TP2/TP3)

| Sujet | Statut |
|---|---|
| TP8 — cube SSAS | non demandé par TP2/TP3 ; supports prêts dans `cube/`, installation à faire |
| TP7 — snapshot SCD2 | ✅ fait (`snap_customers`) |

---

# 3.3 Garder tes fichiers synchronisés avec le dépôt (piège vécu)

Symptôme rencontré :

```text
Invalid column name 'month_key'. (207)   -- test not_null_dim_date_month_key
Invalid column name 'quarter_key'. (207) -- test not_null_dim_date_quarter_key
```

Cause : la **définition des tests** (`_marts.yml`) venait d'être récupérée à jour, mais
`dim_date.sql` était resté l'ancienne version locale, qui ne créait pas encore
`quarter_key` / `month_key`. dbt testait donc des colonnes inexistantes. Aucun bug de
modèle : seulement une copie locale incomplète.

**Diagnostic** (montre exactement les fichiers qui divergent) :

```powershell
cd C:\dev\olist-dw-student
git fetch origin
git diff --stat origin/arena/cd901bc6-olist-dw-student -- olist-dw-student/olist-dw-student/dags/dbt/olist
```

**Correction** : resynchroniser **tout** le projet dbt d'un coup (les fichiers suivis par
Git seulement — `.env`, qui contient les secrets, n'est pas dans le dépôt et n'est jamais
touché) :

```powershell
Copy-Item -Recurse olist-dw-student\olist-dw-student\dags\dbt\olist "$HOME\dbtsnap_backup_$(Get-Date -Format yyyyMMdd_HHmmss)"
git checkout origin/arena/cd901bc6-olist-dw-student -- olist-dw-student/olist-dw-student/dags/dbt/olist
```

Règle à retenir pour la suite : quand un `dbt build` échoue sur une colonne qui *devrait*
exister, comparer d'abord les fichiers locaux avec le dépôt (`git diff --stat`) avant de
chercher une erreur SQL.

---

# 4. Tableaux à remplir (recopiés des sujets)

## 4.1 TP2 Partie 1 — « Record your results »

| Check | Ton résultat |
|---|---|
| `Test-NetConnection localhost -Port 1433` | `TcpTestSucceeded : True` |
| SSMS avec `localhost,1433` et `olist_ingest_login` | `olist_ingest_login` / `OlistDW` |
| Bouton *Test* de la connexion `mssql_raw` | vert |
| DAG `test_sql_connection` | … / 7 en vert |
| `sqlcmd` depuis Docker : `SUSER_NAME()` / `DB_NAME()` | `olist_ingest_login` / `OlistDW` |

## 4.2 TP2 Partie 5 — résultats des 6 investigations

| Investigation | Table | Résultat |
|---|---|---|
| 5 commandes (`order_id`, `order_status`) | `raw.orders` | à noter |
| produits à catégorie vide `''` | `raw.products` | 610 |
| zip de moins de 5 caractères | `raw.customers` | 23 995 |
| doublons exacts | `raw.geolocation` | 261 831 |
| `review_id` en double | `raw.reviews` | 814 (en trop) |
| commandes non livrées | `raw.orders` | à noter |

## 4.3 TP3 — checkpoints

| Objet | Attendu | Ton résultat |
|---|---|---|
| `fact_sales` | 112 650 | |
| `fact_payments` | 103 886 | |
| `fact_orders` | 99 441 | |
| `dim_customer` (personnes) | 96 096 + 1 = **96 097** | |
| `dim_geography` | 19 015 + 1 = **19 016** | |

> Si `dbt run` échoue sur `dim_customer` (`Invalid column name 'customer_id'`), lis
> `docs/dim_customer_debug.md` : la cause est que `fact_orders` ne porte que des clés de
> substitution (`customer_key`), jamais la clé naturelle. Le pont est `dim_customers`.
