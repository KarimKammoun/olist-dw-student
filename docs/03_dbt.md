# 03 — dbt : de `raw` au schéma en étoile (TP3)

Objectif : comprendre **chaque règle de nettoyage**, **chaque choix de modélisation** et
**comment les tests prouvent que c'est juste**.

---

## 1. Les quatre couches, et qui fait quoi

| Couche | Schéma SQL | Matérialisation | Rôle | Préfixe |
|---|---|---|---|---|
| Sources | `raw` | — | déclarer les 9 tables brutes | — |
| Staging | `staging` | **vue** | nettoyer, typer, dédoublonner | `stg_` |
| Intermediate | `staging` | **vue** | jointures et changements de grain | `int_` |
| Marts | `marts` | **table** | dimensions et faits | `dim_`, `fact_` |

Ce sont exactement les quatre couches demandées par le TP3 (partie 1), configurées dans
`dbt_project.yml`.

**Exception assumée** : `stg_geolocation` est une **table**. Réduire 1 000 163 lignes à
19 015 par un `GROUP BY` coûte cher ; en vue, ce calcul serait refait par chaque modèle qui
la joint. En table, il est fait **une fois par run**.

### `profiles.yml` vs `dbt_project.yml` (question 1)

| Fichier | Répond à | Contient |
|---|---|---|
| `profiles.yml` | **où** et **comment** se connecter | serveur, port, base, login, mot de passe (par variables d'environnement) |
| `dbt_project.yml` | **ce qu'est** le projet | nom, chemins, schémas, matérialisations, tags |

Le mot de passe n'est **jamais** écrit dans le fichier : il vient de `DBT_USER` /
`DBT_PASSWORD` (question 2). Un secret dans un fichier versionné finit dans Git, et
changer d'environnement obligerait à modifier un fichier suivi.

### Pourquoi `staging_marts` apparaît parfois (question 3)

dbt **concatène** le schéma cible (`staging`) et le schéma personnalisé (`marts`). La macro
`macros/generate_schema_name.sql` renvoie le schéma personnalisé **tel quel**, ce qui donne
bien `marts` et non `staging_marts`.

---

## 2. Staging : les 9 modèles

Trois opérations, toujours dans cet ordre : **aplatir → nettoyer → typer**.

| Modèle | Grain | Règle notable |
|---|---|---|
| `stg_orders` | 1 ligne / commande | JSONL aplati par `OPENJSON … WITH`, puis `TRY_CAST` des dates |
| `stg_order_items` | 1 ligne / ligne de commande | `to_money()` sur `price` et `freight_value` |
| `stg_payments` | 1 ligne / paiement | JSON aplati ; `payment_value` arrondi au centime |
| `stg_reviews` | 1 ligne / avis | score vérifié 1-5 |
| `stg_customers` | 1 ligne / client | `zip5()` : `1037` → `01037` |
| `stg_products` | 1 ligne / produit | `product_name_lenght` → `product_name_length`, `''` → NULL |
| `stg_sellers` | 1 ligne / vendeur | `zip5()` |
| `stg_geolocation` | 1 ligne / **préfixe postal** | doublons supprimés, lat/lng moyennées — **table** |
| `stg_category_translation` | 1 ligne / catégorie | jointure PT → EN |

### Les macros de `macros/casting.sql`

| Macro | Ce qu'elle fait | Pourquoi |
|---|---|---|
| `clean_text(col)` | `NULLIF(TRIM(col), '')` | un `''` n'est pas une valeur : il devient NULL |
| `to_money(col)` | `CAST(ROUND(TRY_CAST(col AS FLOAT), 2) AS DECIMAL(12,2))` | tout passe par `FLOAT` d'abord, puis arrondi au centime |
| `to_int(col)` | `TRY_CAST(TRY_CAST(col AS FLOAT) AS INT)` | `'40.0'` arrive depuis Parquet : il faut le `FLOAT` intermédiaire |
| `to_ts(col)` | `TRY_CAST(col AS DATETIME2(0))` | seconde près, pas de fraction inutile |
| `zip5(col)` | `RIGHT('00000' + …, 5)` | les zéros de tête ont été perdus à l'export |
| `date_key(col)` | `COALESCE(CAST(CONVERT(CHAR(8), col, 112) AS INT), -1)` | clé `AAAAMMJJ`, `-1` si la date manque |

**Pourquoi `OPENJSON` + `CROSS APPLY`** (question 4) : `OPENJSON` transforme **un**
document JSON en un ensemble de lignes clé/valeur ; `CROSS APPLY` l'applique à **chaque**
ligne de `raw.orders`. Chaque document est un objet unique, donc on obtient exactement
**une** ligne par commande. La clause `WITH (…)` donne les noms et les types des colonnes.

**Pourquoi `TRY_CAST` et pas `CAST`** (question 6) : `TRY_CAST` renvoie **NULL** au lieu de
lever une erreur. Le danger est que la donnée invalide **disparaît silencieusement**. On la
détecte par un test `not_null` sur la colonne typée, ou en comparant les comptages
source/staging.

**Pourquoi `DECIMAL(12,2)` et pas `FLOAT`** (question 7) : `DECIMAL` est **exact** (virgule
fixe, 2 décimales garanties) ; `FLOAT` est une approximation binaire (`0.1 + 0.2 <> 0.3`).
Pour de l'argent, on veut des sommes exactes au centime.

### Déduplication : deux règles différentes (question 5)

| Cas | Technique | Exemple |
|---|---|---|
| Doublons **exacts** | `SELECT DISTINCT` sur toutes les colonnes | `geolocation` : 261 831 lignes identiques |
| Une ligne par **clé métier** | `row_number() over (partition by <clé> order by <date desc>) = 1` | `reviews` : 814 `review_id` en double → on garde l'avis le plus récent |

Le premier retire des lignes **identiques** ; le second **choisit** parmi des lignes qui
**diffèrent**. `int_order_reviews` implémente le second, avec un départage par `review_id`
pour être déterministe.

---

## 3. Intermediate : les 4 modèles

| Modèle | Grain | Rôle |
|---|---|---|
| `int_order_reviews` | 1 avis par commande | la déduplication ci-dessus |
| `int_order_payments` | 1 ligne / commande | `sum(payment_value)`, `count(*)`, `max(payment_installments)` |
| `int_orders_enriched` | 1 ligne / commande | joint client + avis + paiement, calcule `is_late` et `delivery_days` |
| `int_sales_enriched` | 1 ligne / ligne de commande | le grain exact de `fact_sales` |

`int_*` vit dans le schéma `staging` **volontairement** : le login dbt ne possède que
`staging` et `marts`, et séparer `int_` dans un troisième schéma n'apporterait rien.

---

## 4. Les dimensions (TP3 partie 3)

Chaque dimension a **une clé de substitution** et **un membre *unknown***.

| Dimension | Grain | Lignes | Points à savoir |
|---|---|---|---|
| `dim_date` | jour | 1 462 | généré 2016-01-01 → 2019-12-31 (1 461 jours) + 1 *unknown* |
| `dim_customers` | `customer_id` | 99 441 | **la dimension que joignent les faits** |
| `dim_customer` | **personne** | 96 097 | 96 096 `customer_unique_id` + 1 *unknown* |
| `dim_products` | produit | 32 951 | catégorie PT + EN, taille, poids |
| `dim_sellers` | vendeur | 3 095 | ville, état |
| `dim_geography` | préfixe postal | 19 016 | ville, état, lat/lng moyennes |
| `dim_payment_type` | type de paiement | 6 | 5 types + *unknown* |
| `dim_order_status` | statut | 9 | 8 statuts + *unknown*, avec `is_valid_sale` |

### Pourquoi deux dimensions client ? (question 9)

`customer_id` est une clé **de commande** : une personne qui commande trois fois a trois
`customer_id`. `customer_unique_id` identifie la **personne**. Le TP3 demande la dimension
au grain **personne** (96 096), mais une ligne de fait ne porte qu'un `customer_id` : les
faits joignent donc `dim_customers`, et `dim_customer` sert à compter de **vrais clients**.

Le pont entre les deux est `dim_customers`, qui contient **les deux colonnes**. C'est ce qui
a causé une erreur en cours de route (`Invalid column name 'customer_id'`) : `fact_orders`
ne garde que des **clés de substitution**, jamais la clé naturelle.

### Pourquoi un calendrier généré ? (question 10)

Parce qu'un calendrier doit être **complet** : les jours sans commande doivent exister,
sinon les cumuls (mois, trimestre, année) sautent des périodes et les graphiques sont faux.
Généré, il ne dépend d'aucune donnée et il est reproductible.

### Pourquoi agréger la geolocation ? (question 11)

Après suppression des doublons exacts, un `GROUP BY zip_code_prefix` avec `AVG(lat)` et
`AVG(lng)` donne une ligne par préfixe. Ce qu'on perd : la dispersion autour de la moyenne,
le nombre de points (la pondération) et les variantes d'orthographe de la ville.

### Clé de substitution : pourquoi MD5 et pas `IDENTITY` ? (question 8)

Une clé de substitution est **technique, stable et sans signification**. MD5 de la clé
naturelle est **déterministe** : la même entrée donne la même clé à chaque reconstruction.
`IDENTITY` dépend de l'**ordre de chargement** : un rebuild produirait d'autres valeurs et
casserait l'historique. Et on n'utilise pas la clé naturelle parce qu'elle peut être
longue, composite, ou changer côté source.

---

## 5. Les tables de faits (TP3 partie 4)

| Table | Grain | Lignes | Mesures |
|---|---|---|---|
| `fact_sales` | ligne de commande | **112 650** | `price`, `freight_value`, `total_value`, `item_count` |
| `fact_payments` | paiement | **103 886** | `payment_value`, `payment_installments` |
| `fact_orders` | commande | **99 441** | `item_count`, `sales_amount`, `payment_value`, `delivery_days`, `delay_days`, `is_late`, `review_score`, `orders_count` |

`fact_orders` porte **quatre clés de date** (achat, approbation, remise au transporteur,
livraison) : c'est une **dimension à rôles multiples** (question 14). Dans le cube, elle est
reliée quatre fois à `dim_date`.

`fact_orders` est un **accumulating snapshot** : la commande avance par jalons (achetée →
approuvée → remise au transporteur → livrée) et la ligne est mise à jour à chaque étape.

Les trois mesures demandées par le sujet y sont, avec leur additivité (question 13) :

| Mesure | Additivité | Pourquoi |
|---|---|---|
| `sales_amount` | additive | une somme par mois ou par client a un sens |
| `payment_value` | additive | somme des paiements de la commande |
| `delay_days` | **non additive** | signé : positif = en retard, négatif = en avance. On ne l'additionne jamais, on en fait une **moyenne** |
| `item_count`, `orders_count` | additives | ce sont des compteurs |
| `is_late` | additive | 0/1 : sa somme est le nombre de commandes en retard |
| `delivery_days`, `review_score` | semi / non additives | jours et notes : on calcule une moyenne, pas une somme |

`sales_amount` et `item_count` sont calculés dans `int_orders_enriched` par un `GROUP BY`
sur les lignes de commande : **une ligne en entrée, une ligne en sortie**. Joindre
directement `stg_order_items` dans `fact_orders` aurait recréé le fan-out (112 650 lignes
au lieu de 99 441).

### Le piège du grain (questions 12 et 13)

`include/sql/06_fanout_demo.sql` rejoue l'expérience demandée :

| Calcul | Lignes | Total `payment_value` |
|---|---|---|
| à partir des paiements seuls | 103 886 | **16 008 872,12** ← le vrai total |
| après jointure avec les lignes de commande | 111 612 | **11 905 760,79** ← faux |

La jointure **duplique** (une commande à 3 lignes triple ses paiements) et **supprime** (les
775 commandes sans ligne disparaissent). Le total joint n'est donc même pas « plus grand » :
il ne veut rien dire. **C'est pourquoi `fact_sales` et `fact_payments` ne sont jamais
jointes l'une à l'autre.**

### Additivité (question 13)

| Mesure | Additive ? | Pourquoi |
|---|---|---|
| `price`, `freight_value`, `payment_value` | **oui** | des montants s'additionnent |
| `item_count` | oui | un compteur |
| `is_late` | **comme compteur** | la somme = nombre de commandes en retard ; le **taux** qui en dérive ne l'est pas |
| `delivery_days` | **non** | une durée ne s'additionne pas : on la moyenne |
| `review_score` | **non** | une note : on la moyenne |

Règle pratique : on stocke les **composantes additives** (retards, livrées), et on calcule
le ratio à l'affichage.

### `LEFT JOIN` + membre *unknown* (question 15)

Un `INNER JOIN` supprimerait **silencieusement** les lignes dont la clé n'existe pas dans la
dimension, et changerait les totaux. Un `LEFT JOIN` vers une clé `-1` garantit qu'aucune
ligne de fait n'est perdue.

---

## 6. Les tests (TP3 partie 5)

123 tests : `not_null` et `unique` sur chaque clé, **`relationships` (14)** des clés
étrangères des trois faits vers leurs dimensions, `accepted_values` sur les statuts, les
scores et le drapeau `is_late`, `accepted_range` sur les montants, les délais et les notes,
plus **3 tests singuliers**.

| Faits | Clés étrangères testées en `relationships` |
|---|---|
| `fact_sales` | `date_key`, `customer_key`, `product_key`, `seller_key`, `order_status_key` |
| `fact_payments` | `date_key`, `customer_key`, `payment_type_key` |
| `fact_orders` | les **4** clés de date, `customer_key`, `order_status_key` |

La géographie n'est **pas** une clé directe des faits : elle est atteinte par
`dim_customers` → `dim_geography` (dimension conforme), ce qui évite une jointure de plus
dans les faits et donc tout risque de fan-out.

**Générique vs singulier** (question 16) : un test **générique** est réutilisable et déclaré
dans un YAML avec des arguments (`not_null`, `unique`, `relationships`, `accepted_values`,
`accepted_range`). Un test **singulier** est un fichier `.sql` de `tests/` qui renvoie les
lignes **en échec** : il exprime une règle métier propre au projet.

| Test singulier | Règle prouvée |
|---|---|
| `assert_fact_sales_matches_staging` | Σ `fact_sales.price` = Σ `stg_order_items.price` |
| `assert_fact_orders_matches_staging` | `fact_orders` = **une** ligne par commande |
| `assert_dim_date_calendar_is_correct` | calendrier continu, clés cohérentes avec la date |

**Les tests tournent après la construction** (question 17) : entre les deux, une table
fausse est lisible. On réduit le risque avec `dbt build` (chaque modèle est testé juste
après sa construction, et les modèles suivants sont bloqués si un test échoue) et un
périmètre ciblé sur les modèles touchés.

### Deux pièges rencontrés (à raconter)

1. **`unique` sur `month_key` / `quarter_key` ne peut pas passer.** Le grain de `dim_date`
   est le **jour** : une clé de mois apparaît une fois par jour de ce mois (48 mois × ~30
   jours). Seule la clé primaire doit être unique ; ce qui doit être vrai pour une clé de
   période, c'est qu'elle n'est jamais NULL et qu'elle est bien calculée.
2. **`dbt_utils.expression_is_true` casse sur SQL Server** (`Create View failed … no column
   name was specified for column 1`), parce que dbt exécute chaque test comme une vue avec
   `select 1 …`. On utilise `accepted_range`, qui compile en `select *`.

---

## 7. Lancer et lire un build

```bash
export DBT_USER="olist_dbt_login"
export DBT_PASSWORD="OlistDbt2026!"   # hors du projet : profiles.yml lit $DBT_PASSWORD
/usr/local/airflow/dbt_venv/bin/dbt build --profiles-dir . --target docker
```

À lire dans la sortie :

| Champ | Sens |
|---|---|
| `PASS` | tests réussis |
| `ERROR` | test ou modèle en échec |
| **`SKIP`** | modèle **jamais construit**, parce qu'un test en amont a échoué — c'est le piège : un `SKIP` n'est pas un succès |
| `Done. PASS=147 ERROR=0 SKIP=0` | l'objectif |

> **`--select <dossier>` ne construit QUE ce dossier.** `dbt run --select marts` sur une base où
> `staging` n'existe pas encore échoue sur `Invalid object name 'staging.stg_geolocation'` :
> une vue manquante n'empêche pas de créer une table, mais `stg_geolocation` est le seul modèle
> `staging` en **table**, et 3 dimensions le lisent. Trois façons de faire dans le bon ordre :
> `staging` → `intermediate` → `marts`, ou `--select marts+`, ou simplement `dbt build`.

`dbt docs generate` produit la documentation et le **graphe de lignage** (`dbt docs serve`
pour l'ouvrir) : `raw` → `stg_*` → `int_*` → `dim_*` → `fact_*`.

---

## 7 bis. Vérifier les 24 modèles sans dbt (script généré)

Quand `dbt_olist` échoue, l'erreur réelle est dans le log d'**une** tâche, et dbt **s'arrête au
premier** échec. Le script `include/sql/09_check_dbt_models.sql` fait mieux : il contient le SQL
des 24 modèles et les vérifie **tous**, en une exécution SSMS.

| Étape du script | Ce qu'il fait |
|---|---|
| 0 | vérifie que les schémas `staging` et `marts` existent |
| **0 bis** | teste les **3 droits** de dbt : `CREATE VIEW` (staging), `CREATE TABLE` (marts), `SELECT` (raw) |
| 1 | liste les objets réellement présents dans `staging` / `marts` |
| **2** | pour chaque modèle : `CREATE VIEW staging.__dbt_check__ AS <SQL du modèle>`, puis `SELECT TOP 0` (compilation), puis `DROP VIEW` |
| 3 | comment lire le résultat |

Le message affiché est **celui de SQL Server**, donc celui que dbt montre. Rien n'est modifié
dans l'entrepôt : la vue de travail est supprimée dans tous les cas, y compris en cas d'erreur.

### Il est généré, pas écrit à la main

Le script contient le SQL des 24 modèles : il deviendrait faux dès la première modification d'un
modèle. Il est produit par `scripts/render_dbt_to_sql.py`, qui relit `models/`, évalue le Jinja,
résout `ref()` et `source()`, puis écrit le fichier.

```powershell
cd C:\Users\khale\dev\olist-dw-student-main
python scripts\render_dbt_to_sql.py
```

Attendu : `include/sql/09_check_dbt_models.sql wrote: 24 models, … lines`. À relancer après
toute modification d'un modèle, sinon le script vérifie l'ancienne version.

| Point technique | Pourquoi |
|---|---|
| `CREATE VIEW` passe par `EXEC(...)` | en T-SQL, `CREATE VIEW` doit être la **première** instruction de son lot |
| `SELECT TOP 0` et non `SELECT *` | aucune ligne n'est lue, mais la requête est compilée : c'est là que SQL Server vérifie les noms |
| l'ordre suit les dépendances | `stg_*` → `int_*` → `dim_*` / `fact_*` : le premier `ECHEC` est la cause, les suivants sont la cascade |
| l'ordre du script ≠ l'ordre de la grille | la vue **Grid** d'Airflow trie les colonnes par ordre alphabétique (`dim_`, `fact_`, `int_`, `stg_`), pas par dépendance : c'est pourquoi un `stg_*` rouge tout à droite peut être la cause |
| le script utilise l'utilisateur connecté | connecté en **authentification Windows**, il teste les droits de l'admin ; connecté avec `olist_dbt_login`, il teste les vrais |

> Le script ne remplace pas `dbt build` : il dit **pourquoi** un modèle est rouge. La
> reconstruction, elle, se fait avec `--select <modele>` (§7).

### Cas particulier : les modèles `table` échouent, les vues passent

Un message comme `The SELECT permission was denied on the object
'sql_expression_dependencies', database 'mssqlsystemresource'` ne vient **pas** d'`OlistDW` :
c'est le catalogue système de SQL Server. `dbt-sqlserver` le lit **uniquement** avant de
reconstruire une **table** (il cherche les vues qui en dépendent). Les vues de `staging` se
construisent donc, et les 11 tables de `marts` échouent toutes avec le même message : ce n'est
pas 11 bugs.

Il faut **deux** droits, et c'est là que tout le monde se trompe (documentation Microsoft) :

```sql
GRANT SELECT ON sys.sql_expression_dependencies TO olist_dbt;   -- lire les lignes
GRANT VIEW DEFINITION TO olist_dbt;                             -- voir les definitions
```

`VIEW DEFINITION` **seul** ne change rien : la vue système renvoie alors 0 ligne, sans erreur.
Correctif complet et vérification : `include/sql/93_fix_sql_expression_dependencies.sql`,
détail dans `docs/05_depannage.md` §3.2.

---

## 8. Le TP3, section par section

| Partie du sujet | Où la réponse est dans le projet |
|---|---|
| 1. Projet, couches et connexion | `dbt_project.yml`, `profiles.yml` (cibles `dev` / `docker`) |
| 2. Sources et staging | `models/staging/_sources.yml`, `stg_*.sql`, `_staging.yml` |
| 3. Dimensions | `models/marts/dimensions/` (8 tables), `_marts.yml` |
| 4. Faits, grain et fan-out | `models/marts/facts/`, `include/sql/06_fanout_demo.sql`, `tests/assert_*` |
| 5. Tests, doc et lignage | `_staging.yml`, `_marts.yml`, `tests/`, `dbt docs generate` |
| 6. dbt depuis Airflow | `dags/dbt_olist.py` (Cosmos, 9 Assets, connexion `mssql_dbt`) |

### Les réponses courtes aux 20 questions du sujet

| # | Question | Réponse en une ligne |
|---|---|---|
| 1 | `profiles.yml` vs `dbt_project.yml` | `dbt_project.yml` = *ce qu'est* le projet (chemins, schémas, matérialisations), versionné. `profiles.yml` = *où se connecter* (serveur, base, login), hors du projet versionné |
| 2 | Pourquoi des variables d'environnement | pour ne jamais écrire un mot de passe dans Git |
| 3 | Pourquoi `staging_marts` par défaut | dbt préfixe le schéma d'un modèle par le schéma du profil ; la macro `generate_schema_name` rend `marts` tel quel |
| 4 | `OPENJSON` et `CROSS APPLY` | `OPENJSON` transforme un document JSON en lignes de champs ; `CROSS APPLY` l'applique **par ligne** de `raw.orders`, donc un document = une ligne |
| 5 | Doublons exacts vs doublons de clé | `DISTINCT`/`ROW_NUMBER()` sur toutes les colonnes = exact ; `ROW_NUMBER() PARTITION BY clé ORDER BY date` = une ligne par clé, on garde la plus récente |
| 6 | `TRY_CAST` sur une valeur invalide | renvoie `NULL`, en silence : c'est pour cela qu'on teste `not_null` sur la clé, sinon des lignes disparaissent sans bruit |
| 7 | `DECIMAL(12,2)` vs `FLOAT` | `FLOAT` est binaire (0,1 n'existe pas) : sur des millions de lignes la somme dérive. `DECIMAL` est exact et arrondi au centime |
| 8 | Clé de substitution | un entier/MD5 stable, indépendant de la source, qui gère les changements d'attributs ; un `IDENTITY` dépend de l'ordre d'insertion et casse au rechargement |
| 9 | Combien de clients | `customer_id` = une commande (99 441) ; `customer_unique_id` = une **personne** → 96 096 |
| 10 | Pourquoi générer les dates | pour avoir **tous** les jours (même sans vente), un membre *unknown* et des hiérarchies prêtes à l'emploi |
| 11 | Réduire la géolocalisation | `GROUP BY` sur le préfixe postal + moyenne lat/lng, après suppression des 261 831 doublons ; on perd les points individuels |
| 12 | Pourquoi le total joint est plus petit | la jointure ne garde que les paiements qui ont une ligne de commande (111 612 lignes au lieu de 103 886) : du **fan-out** |
| 13 | Additivité | cf. le tableau de la section 5 |
| 14 | Quatre clés de date | dimension à **rôles multiples** : une même `dim_date` reliée quatre fois, une par jalon |
| 15 | `LEFT JOIN` + *unknown* | un `INNER JOIN` supprimerait les lignes sans correspondance et fausserait les totaux |
| 16 | Générique vs singulier | générique = déclaré en YAML, réutilisable ; singulier = un `.sql` qui renvoie les lignes en échec |
| 17 | Le risque des tests après coup | les tables existent avant d'être validées ; on réduit le risque avec `TestBehavior.AFTER_EACH` (Cosmos teste chaque modèle juste après son `run`) |
| 18 | Comment Cosmos ordonne | il lit le `manifest` dbt : `ref()` et `source()` donnent le graphe, chaque nœud devient une tâche |
| 19 | Pourquoi un Asset | il déclenche dbt **quand les données sont prêtes**, quelle que soit l'heure, au lieu d'un horaire fixe qui tourne parfois sur du vide |
| 20 | Pourquoi deux connexions | moindre privilège : `olist_ingest_login` écrit dans `raw`, `olist_dbt_login` ne lit que `raw` et n'écrit que dans `staging`/`marts` |
