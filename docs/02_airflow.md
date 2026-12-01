# 02 — Airflow et la couche raw (TP2)

Objectif : comprendre **comment les 9 fichiers arrivent dans `raw` sans être transformés**,
et **comment Airflow déclenche dbt tout seul** à la fin.

---

## 1. Un DAG, c'est quoi ?

Un **DAG** (Directed Acyclic Graph) est un graphe de tâches orienté et sans cycle. Chaque
flèche est une dépendance. Trois mots à ne pas confondre :

| Mot | Définition |
|---|---|
| **DAG** | le plan (le fichier Python) |
| **tâche** (*task*) | un nœud du plan : une unité de travail |
| **DAG run** | une exécution datée de ce plan |

Le **scheduler** lit `dags/`, crée les runs dus, et place les tâches prêtes dans la file.

Tous les DAGs du projet ont `schedule=None` : **aucun déclenchement automatique**. Ils
démarrent sur *Trigger* dans l'UI (ou, pour `dbt_olist`, quand les données arrivent).

---

## 2. Les 5 tâches de chaque `load_raw_<table>`

```python
path = find()                                  # 1. trouve le fichier
rows = load_to_raw(path)                       # 4. lit et insère (MsSqlHook, lots de 1000)
path >> create_table >> truncate_table >> rows # 2. CREATE TABLE si absente
check_rows(rows)                               # 3. TRUNCATE (idempotence)
                                               # 5. compare le nombre de lignes
```

| Tâche | Type | Rôle |
|---|---|---|
| `find` | tâche Python | retourne le chemin du fichier (parcouru par un motif `*olist_orders_dataset.*`) |
| `create_table` | `SQLExecuteQueryOperator` | exécute `include/sql/raw/<table>.sql` — `CREATE TABLE` **seulement si elle n'existe pas** |
| `truncate_table` | `SQLExecuteQueryOperator` | `TRUNCATE TABLE raw.<table>` : **c'est ce qui rend le DAG idempotent** |
| `load_to_raw` | tâche Python | lit le fichier avec le bon lecteur, écrit par `MsSqlHook` par lots de 1 000 |
| `check_rows` | tâche Python | compare le nombre de lignes écrites et le nombre en base ; échoue si ça diffère |

**Opérateur vs hook** (question 12 du TP2) : un *opérateur* est une tâche du DAG (il dit
*quoi* faire et *où* dans le graphe) ; un *hook* est une bibliothèque de connexion (il dit
*comment* parler au système — ici `MsSqlHook` + `pymssql`).

**Comment le chemin et le compte circulent** (question 14) : par les **XCom**. `find`
renvoie une chaîne, `load_to_raw` la reçoit en argument et renvoie un entier que
`check_rows` reçoit. Le passage est explicite dans les signatures des fonctions.

---

## 3. Comment chaque format est lu, et comment il atterrit

| Format | Lecteur (`include/olist_raw/loader.py`) | Ce qui est stocké |
|---|---|---|
| CSV | `read_csv_as_is` | une colonne par champ, **tout en texte** (`''` conservé) |
| Parquet | `read_parquet_as_is` | une colonne par champ, valeurs typées **écrites en texte** |
| JSON / JSONL | `read_json_records` | **une colonne `record`** contenant le document JSON entier |

Deux colonnes d'audit sont ajoutées à chaque ligne : `_source_file` (nom du fichier) et
`_loaded_at` (heure UTC du chargement).

**Pourquoi tout en `NVARCHAR`, même les prix et les dates** (question 13) : le raw est une
copie **fidèle**. Convertir au chargement détruirait l'information si un format est
inattendu. Si une valeur dépasse la taille déclarée, SQL Server la **tronque
silencieusement** — d'où le soin à apporter aux tailles, et les tests de staging.

**Pourquoi garder le JSON entier** (question 15) : c'est de l'**ELT**, pas de l'ETL. On
charge d'abord, on transforme ensuite, *dans* l'entrepôt. Un champ qu'on n'avait pas prévu
reste extractible plus tard, et on peut rejouer une règle sans recharger.

**Idempotence** (question 16) : rejouer un DAG laisse le **même** nombre de lignes, parce
que `truncate_table` vide la table avant chaque chargement. *Idempotent* = rejouer ne
change pas le résultat.

> Piège : `CREATE TABLE` ne modifie **pas** une table existante. Si on corrige
> `include/sql/raw/<table>.sql` après un premier chargement, il faut
> `DROP TABLE raw.<table>;` dans SSMS puis relancer le DAG.

---

## 4. Le DAG `run_all_raw_loads` (mini-défi du TP2)

```python
TriggerDagRunOperator(
    trigger_dag_id=f"load_raw_{table}",
    wait_for_completion=True,     # la tâche ne finit qu'avec le DAG déclenché
)
```

- **Quel opérateur ?** `TriggerDagRunOperator` avec `wait_for_completion=True` : la tâche
  attend la fin du DAG déclenché et **échoue** s'il a échoué. C'est la définition de
  « ne réussit que si les neuf ont réussi ».
- **Séquentiel ou parallèle ?** **Parallèle.** Les neuf chargements sont indépendants :
  chacun lit son fichier et écrit sa table, aucun n'a besoin de la sortie d'un autre. La
  durée totale est celle du plus lent, pas la somme des neuf. Les neuf tâches sont dans un
  `TaskGroup` **sans dépendance entre elles**, et une tâche `all_done` clôt le DAG.

---

## 5. Les Assets : comment dbt démarre tout seul

Chaque DAG de chargement déclare une sortie :

```python
@task(outlets=[raw_asset(TABLE)])      # Asset "olistdw://raw/<table>"
def check_rows(rows_written: int) -> None: ...
```

et `dbt_olist` attend les neuf :

```python
schedule=[raw_asset(t) for t in TABLES]
```

Conséquence visible dans l'UI (**Assets**) : 9 assets, chacun avec son DAG **producteur**
(`load_raw_*`) et son DAG **consommateur** (`dbt_olist`). Quand les nine tables ont été
rafraîchies, `dbt_olist` démarre — **sans heure fixe et sans risque de calculer sur des
données périmées**.

---

## 6. Le DAG `dbt_olist` (Cosmos)

Cosmos lit le fichier `manifest.json` produit par dbt et transforme chaque modèle en
**tâche Airflow**, avec les dépendances issues des `ref()` et `source()`. L'ordre du graphe
Airflow **est** le lignage dbt.

Conséquence pratique : si `stg_sellers` casse, les tâches en aval sont **skipped**, et
l'UI permet de ne relancer que la tâche en échec (`Clear`), sans tout recalculer.

---

## 7. La couche raw, et ce qu'on y trouve

| Table `raw` | Source | Lignes | Problème à corriger plus tard |
|---|---|---|---|
| `orders` | JSONL | 99 441 | dates parfois absentes |
| `order_items` | Parquet | 112 650 | — |
| `payments` | JSON | 103 886 | plusieurs paiements par commande |
| `reviews` | JSON | 99 224 | 814 `review_id` en double |
| `customers` | Parquet | 99 441 | zip en entier → zéros de tête perdus |
| `products` | CSV | 32 951 | 610 catégories `''`, en-têtes `lenght` |
| `sellers` | CSV | 3 095 | zip tronqué |
| `geolocation` | Parquet | 1 000 163 | 261 831 doublons exacts |
| `category_translation` | CSV | 71 | — |

Les six investigations demandées par le TP2 sont prêtes dans
**`include/sql/07_raw_exploration.sql`** : `JSON_VALUE` sur les commandes, catégories
vides, zip courts, doublons de geolocation, `review_id` en double, commandes non livrées.

**Pourquoi corriger en staging et pas dans les DAGs** (question 17) : le raw est la
**preuve** de ce qui est arrivé. Corriger au chargement rend l'audit impossible et oblige à
recharger pour changer une règle. Le staging est la couche des règles : versionnée,
testable, rejouable.

**Doublon exact vs même clé métier** (question 18) : un doublon exact a toutes ses
colonnes identiques (on en supprime un) ; deux lignes de même clé métier diffèrent sur au
moins un attribut (deux avis pour une commande) : il faut **choisir** une règle de priorité,
pas supprimer au hasard.

**`''` vs NULL** (question 19) : `COUNT(col)` ignore les NULL mais **compte** les `''`.
Un `GROUP BY` crée donc une ligne de plus pour `''` — d'où les catégories fantômes. C'est
pourquoi `clean_text()` transforme `''` en NULL dès le staging.
