# TP3 — où chaque exigence est réalisée

Le TP3 demande six parties, 20 questions et un mini-défi. Ce tableau dit, pour chaque
exigence, **le fichier qui la réalise** et **la preuve à montrer**.

Le TP3 s'arrête à **Airflow qui orchestre dbt**. Le cube SSAS et le snapshot SCD2
appartiennent à d'autres séances : ils sont rangés (voir `RANGER.md`).

---

## Partie 1 — Projet dbt et connexion (15 min)

| Exigence | Réalisé par | Preuve |
|---|---|---|
| dbt-sqlserver dans un virtualenv, identifiants par variables d'environnement | `Dockerfile` (`dbt_venv`), `dags/dbt/olist/profiles.yml` (tout en `env_var`) | `dbt debug` → `Connection test: OK` |
| Vérifier la connexion | `dbt debug --target docker` | la ligne `profiles.yml [OK]` |
| Les 4 couches (sources / staging / intermediate / marts) | `dbt_project.yml` + `models/` | `dbt list --resource-type model` |

---

## Partie 2 — Sources et staging (30 min)

| Exigence | Réalisé par |
|---|---|
| 9 tables `raw` déclarées comme sources | `models/staging/_sources.yml` |
| Un modèle de staging par table | `stg_orders`, `stg_order_items`, `stg_payments`, `stg_reviews`, `stg_customers`, `stg_products`, `stg_sellers`, `stg_geolocation`, `stg_category_translation` |
| Aplatir les JSON (`OPENJSON` + `CROSS APPLY`) | `stg_orders`, `stg_payments`, `stg_reviews` |
| `trim`, `''` → NULL | macro `clean_text()` |
| Supprimer les doublons exacts | `stg_geolocation` (261 831 doublons) |
| Une ligne par (`review_id`, `order_id`), la plus récente | `int_order_reviews` (`row_number() … where rn = 1`) |
| `DECIMAL(12,2)` arrondi au centime | macro `to_money()` |
| Entiers via `FLOAT` d'abord | macro `to_int()` |
| Horodatages en `DATETIME2(0)` | macro `to_ts()` |
| Zip sur 5 chiffres | macro `zip5()` |
| Fautes `lenght` → `length` | `stg_products` |
| Matérialisation `view` | `dbt_project.yml` |

**Exception documentée** : `stg_geolocation` est une **table** (1 000 163 → 19 015 lignes
par `GROUP BY`). En vue, ce calcul serait refait par chaque modèle qui la joint.

---

## Partie 3 — Dimensions (25 min)

| Dimension demandée | Modèle | Grain | Lignes |
|---|---|---|---|
| `dim_date` | `dim_date` | jour, 2016 → 2019 | 1 462 |
| `dim_customer` | `dim_customer` | **personne** (`customer_unique_id`) | **96 097** = 96 096 + 1 |
| `dim_product` | `dim_products` | produit | 32 951 |
| `dim_seller` | `dim_sellers` | vendeur | 3 095 |
| `dim_geography` | `dim_geography` | préfixe postal | 19 016 |
| `dim_payment_type` | `dim_payment_type` | type de paiement | 6 = 5 + 1 |
| `dim_order_status` | `dim_order_status` | statut (+ `is_valid_sale`) | 9 = 8 + 1 |

Toutes ont une **clé de substitution** (MD5) et un **membre *unknown*** (`-1`).

`dim_customers` (99 441, clé = `customer_id`) existe **en plus** : c'est la dimension que
joignent les faits, parce qu'une ligne de fait ne porte qu'un `customer_id`.
`dim_customer` est la vue « personne » demandée par le sujet.

---

## Partie 4 — Faits et piège du grain (25 min)

| Table demandée | Grain | Modèle | Lignes |
|---|---|---|---|
| `fact_sales` | ligne de commande | `fact_sales` | **112 650** |
| `fact_payments` | enregistrement de paiement | `fact_payments` | **103 886** |
| `fact_orders` | commande (accumulating snapshot) | `fact_orders` | **99 441** |

### La démonstration du fan-out

`include/sql/06_fanout_demo.sql` rejoue l'expérience du sujet :

| Calcul | Lignes | Total `payment_value` |
|---|---|---|
| à partir des paiements seuls | 103 886 | **16 008 872,12** (le vrai total) |
| après jointure avec les lignes de commande | 111 612 | **11 905 760,79** (faux) |

La jointure **duplique** (une commande à 3 lignes triple ses paiements) et **supprime** (les
775 commandes sans ligne disparaissent). C'est pourquoi `fact_sales` et `fact_payments` ne
sont **jamais** jointes l'une à l'autre.

---

## Partie 5 — Tests, documentation, lignage (10 min)

| Test demandé | Où |
|---|---|
| `unique` + `not_null` sur chaque clé | `models/marts/_marts.yml` |
| `relationships` des clés étrangères vers les dimensions | `_marts.yml` |
| `accepted_values` sur le statut et le type de paiement | `_staging.yml` + `_marts.yml` |
| plage acceptée : score 1-5, montant > 0 | `dbt_utils.accepted_range` |
| **test singulier « total faits = total staging »** | `tests/assert_fact_sales_matches_staging.sql` |

### Les 3 tests singuliers

| Fichier | Règle prouvée |
|---|---|
| `assert_fact_sales_matches_staging.sql` | Σ `fact_sales.price` = Σ `stg_order_items.price` : aucun euro créé ni perdu |
| `assert_fact_orders_matches_staging.sql` | `fact_orders` = **une** ligne par commande, aucune perdue ni dupliquée |
| `assert_dim_date_calendar_is_correct.sql` | calendrier continu (1 461 jours), sans doublon, clés cohérentes avec la date |

### Deux pièges rencontrés et corrigés

1. **`unique` sur `month_key` / `quarter_key` ne peut pas passer** : le grain de `dim_date`
   est le **jour**, donc une clé de mois apparaît une fois par jour de ce mois (48 mois ×
   ~30 jours). Seule la clé primaire doit être unique. Ce qui doit être vrai pour une clé de
   période : `not_null` + cohérence avec la date (test singulier ci-dessus).
2. **Arguments de test génériques** : dbt 1.10+ exige de les imbriquer sous `arguments:`,
   sinon `MissingArgumentsPropertyInGenericTestDeprecation`.

### Documentation et lignage

```bash
dbt docs generate --profiles-dir .
dbt docs serve    --profiles-dir . --port 8081
```
→ l'arbre `raw` → `stg_*` → `int_*` → `dim_*` → `fact_*`.

---

## Partie 6 — dbt lancé par Airflow (15 min)

| Exigence | Réalisé par |
|---|---|
| Connexion `mssql_dbt` (login `olist_dbt_login`) | Airflow → Admin → Connections |
| Un task par nœud dbt, dépendances issues de `ref()` | `dags/dbt_olist.py` (Cosmos `DbtDag`) |
| Démarrage automatique après les 9 chargements | `schedule=[raw_asset(t) for t in TABLES]` |
| Assets visibles dans l'UI | 9 × `olistdw://raw/<table>` |

> Le sujet parle d'un DAG `run_all_raw_loads` : ce projet a **9 DAGs indépendants**
> `load_raw_*` **et** un DAG `run_all_raw_loads` (mini-défi du TP2) qui les déclenche en
> parallèle. Les deux sont donc disponibles.

---

## Checkpoints du sujet

| Checkpoint | Attendu | Vérification |
|---|---|---|
| `fact_sales` | 112 650 | `include/sql/04_checkpoint.sql` §3 |
| `fact_payments` | 103 886 | idem |
| `fact_orders` | 99 441 | idem |
| `dim_customer` | 96 096 + 1 = **96 097** | idem |
| `dim_geography` | 19 015 + 1 = **19 016** | idem |

---

## Réponses aux 20 questions du sujet

**1.** `profiles.yml` = **où et comment se connecter** (cible, hôte, port, login, mot de
passe) ; il n'appartient pas au projet. `dbt_project.yml` = **ce qu'est le projet** : nom,
chemins, schémas, matérialisations, tags, hooks.

**2.** Un mot de passe écrit dans le profil finit dans Git. Les variables d'environnement
sortent le secret du dépôt, permettent plusieurs environnements (dev/docker/prod) avec un
seul profil, et changent le mot de passe sans modifier un fichier versionné.

**3.** dbt **concatène** le schéma cible (`staging`) et le schéma personnalisé (`marts`) →
`staging_marts`. Le projet le neutralise avec la macro `generate_schema_name`, qui renvoie
le schéma personnalisé tel quel.

**4.** `OPENJSON(record)` transforme **un document JSON** en un ensemble de lignes
clé/valeur ; `CROSS APPLY` l'applique à **chaque** ligne de `raw.orders`. Chaque document
est un objet unique (pas un tableau) → **exactement une ligne** en sortie. `WITH (…)` donne
les noms et types des colonnes ; on extrait ensuite chaque valeur par `JSON_VALUE` ou par un
`MAX(CASE WHEN [key] = '…')`.

**5.** Doublons exacts : `SELECT DISTINCT` sur toutes les colonnes. Une ligne par clé métier :
`row_number() over (partition by <clé> order by <date desc>) = 1`. Le premier retire des
lignes **identiques** ; le second **choisit** parmi des lignes qui **diffèrent** (deux avis
pour une commande : on garde le plus récent, départage par `review_id`).

**6.** `TRY_CAST` renvoie **NULL** au lieu de lever une erreur. Dangereux parce que la
donnée invalide **disparaît silencieusement** (et NULL se propage dans les sommes). On la
détecte par un test `not_null` sur la colonne typée, un `accepted_values`, ou une
comparaison de comptages source/staging.

**7.** `DECIMAL(12,2)` est **exact** (virgule fixe, 2 décimales garanties) ; `FLOAT` est une
approximation binaire : `0.1 + 0.2 <> 0.3`. Pour de l'argent, on veut des sommes exactes et
comparables au centime.

**8.** Une clé de substitution est une clé **technique, sans signification**, stable,
courte, indexable (ici MD5 du naturel). On n'utilise pas la clé naturelle car elle peut être
longue, composite ou changer côté source. On n'utilise pas `IDENTITY` car elle dépend de
l'**ordre de chargement** : un rebuild produirait d'autres valeurs, donc des historiques
incohérents. MD5 est déterministe.

**9.** `customer_unique_id` identifie la **personne** ; `customer_id` est une clé de
commande (une personne qui commande 3 fois a 3 `customer_id`). Il y a **96 096 personnes**
pour 99 441 `customer_id`.

**10.** Parce qu'un calendrier doit être **complet** : les jours sans commande doivent
exister, sinon les cumuls (YTD, YoY, moyennes par jour) sautent des périodes et les
graphiques sont faux. Généré, il est aussi indépendant des données et reproductible.

**11.** Après suppression des doublons exacts, `GROUP BY zip_code_prefix` avec `AVG(lat)`,
`AVG(lng)`, et une ville/état représentatif (`MAX`). Perdu : la dispersion autour de la
moyenne, le **nombre** de points par préfixe (la pondération), et les variantes
d'orthographe de la ville.

**12.** Le total joint est différent à cause de l'**éclatement** : une commande à *n* lignes
fait compter chaque paiement *n* fois. Ici il vaut **11 905 760,79** contre
**16 008 872,12** réels : il est plus **petit** (−25,6 %) car la jointure **supprime aussi**
les 775 commandes sans ligne. Un total faux n'est pas forcément plus grand — c'est le signe
qu'il ne veut rien dire.

**13.** `sales_amount` : **additif**. `delay_days` : **non additif** (une durée ne
s'additionne pas ; on moyenne). `review_score` : **non additif**. `is_late` : **additif
comme compteur** (la somme = nombre de commandes en retard), mais le **taux** qui en dérive
doit être recalculé à chaque niveau.

**14.** Parce que la même dimension `dim_date` décrit **quatre événements** d'une commande :
achat, approbation, remise au transporteur, livraison. Une dimension jouant plusieurs rôles
est une **dimension à rôles multiples** (*role-playing dimension*) ; chaque rôle est une vue
de `dim_date` (dans le cube : Purchase Date, Approved Date…).

**15.** Un `LEFT JOIN` + une clé inconnue (`-1`) garantissent qu'**aucune ligne de fait n'est
perdue** quand la dimension ne contient pas la clé. Un `INNER JOIN` supprimerait
silencieusement ces lignes et **changerait les totaux**.

**16.** Un **test générique** est réutilisable et déclaré dans un YAML avec des arguments
(`not_null`, `unique`, `relationships`, `accepted_values`, `accepted_range`). Un **test
singulier** est un fichier `.sql` de `tests/` qui renvoie les lignes **en échec** : il
exprime une règle métier propre au projet.

**17.** Les tests tournent **après** la construction : entre les deux, un utilisateur peut
lire une table fausse. On réduit le risque avec `dbt build` (chaque modèle est testé
immédiatement après sa construction, et les modèles suivants sont bloqués si le test
échoue), un `select` ciblé sur les modèles touchés, et `store_failures` pour analyser les
échecs.

**18.** Cosmos lit le **manifest** produit par dbt : il traduit `ref()` et `source()` en
dépendances entre tâches. L'ordre d'exécution du DAG est donc **le lignage dbt**, sans
déclaration manuelle.

**19.** Un **Asset** est un objet de données produit par une tâche (ici
`olistdw://raw/<table>`). Planifier sur les Assets fait démarrer dbt **quand les données
sont réellement fraîches** : pas de calcul sur des données périmées, pas de calcul inutile
si le chargement a échoué, et aucun couplage à une heure fixe.

**20.** **Moindre privilège et séparation des rôles** : `olist_ingest` écrit uniquement dans
`raw` ; `olist_dbt` lit `raw` et possède `staging` + `marts`. Un mot de passe compromis côté
chargement ne permet pas de modifier le modèle dimensionnel, et les audits sont plus simples
(deux identités, deux usages).

---

## Mini-défi final

Le sujet demande de **concevoir** une table de faits « performance vendeur mois par mois » :
nom, grain, type, dimensions, mesures avec additivité, modèles dbt dont elle dépend, au moins
3 tests.

La conception complète — avec le SQL et les tests prêts à ajouter — est dans
**`docs/mini-challenge_seller_fact.md`**.
