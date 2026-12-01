# TP3 — Dimensional Modeling with dbt Core : couverture complète

Ce document répond à une question simple : **le TP3 est-il entièrement fait, et où ?**
Chaque exigence du sujet est reliée au fichier qui la réalise et à la preuve à joindre.

> Rappel : le TP3 s'arrête à **Airflow qui orchestre dbt**. Le TP7 (snapshot SCD2) et
> le TP8 (cube SSAS) viennent d'autres sujets ; ils sont traités à part mais le projet
> les contient aussi, ce qui ne peut que renforcer le rendu.

---

## Partie 1 — Projet dbt et connexion (15 min)

| Exigence | Réalisé par | Preuve à joindre |
|---|---|---|
| dbt-sqlserver dans un virtualenv, credentials par variables d'environnement | `Dockerfile` (`dbt_venv` + `dbt-sqlserver[pyodbc]`), `dags/dbt/olist/profiles.yml` (tout en `env_var`) | sortie de `dbt debug` : `profiles.yml [OK]`, `Connection test: OK` |
| Vérification de la connexion | `dbt debug --target docker` | capture de la sortie |
| Les 4 couches (sources / staging / intermediate / marts) | `dbt_project.yml` (schémas + matérialisations) + `models/` | `dbt list --resource-type model` ou capture de l'arbre du projet |

**Réponses aux questions 1 à 3** : voir la section « Réponses » plus bas.

---

## Partie 2 — Sources et staging (30 min)

| Exigence du sujet | Réalisé par |
|---|---|
| Déclarer les 9 tables `raw` comme sources | `models/staging/_sources.yml` (9 sources, tests `not_null` sur les clés) |
| Un modèle staging par table | `stg_orders`, `stg_order_items`, `stg_payments`, `stg_reviews`, `stg_customers`, `stg_products`, `stg_sellers`, `stg_geolocation`, `stg_category_translation` |
| Aplatir les JSON (OPENJSON + CROSS APPLY) | `stg_orders`, `stg_payments`, `stg_reviews` |
| Trim, `''` → NULL | macro `clean_text()` dans `macros/casting.sql` |
| Supprimer les doublons exacts | `stg_geolocation` (261 831 doublons) |
| Une ligne par (`review_id`, `order_id`), la plus récente | `int_order_reviews` (`row_number() … where rn = 1`) |
| Argent en `DECIMAL(12,2)` arrondi au centime | macro `to_money()` |
| Entiers via FLOAT d'abord (`40.0`) | macro `to_int()` |
| Horodatages en `DATETIME2(0)` | macro `to_ts()` |
| Zip sur 5 chiffres | macro `zip5()` (23 995 préfixes concernés) |
| Fautes `lenght` → `length` | `stg_products` |
| Matérialisation `view` pour staging | `dbt_project.yml` |

**Exception documentée** : `stg_geolocation` est une **table** (1 000 163 → 19 015 lignes par
`GROUP BY` : en vue, ce calcul serait refait par chaque modèle qui la joint). La règle du
sujet est respectée pour les 8 autres.

---

## Partie 3 — Dimensions (25 min)

Le sujet demande 7 dimensions, chacune avec **clé de substitution** et **membre inconnu**.

| Dimension demandée | Modèle | Grain | Statut |
|---|---|---|---|
| `dim_date` | `dim_date` | jour, 2016 → 2019 | ✅ (+ `quarter_key`, `month_key` pour SSAS) |
| `dim_customer` | **`dim_customer`** (nouveau) | **personne** : `customer_unique_id` → **96 096 + 1 unknown** | ✅ checkpoint du sujet atteint |
| `dim_product` | `dim_products` | `product_id` (32 951) | ✅ |
| `dim_seller` | `dim_sellers` | `seller_id` (3 095) | ✅ |
| `dim_geography` | **`dim_geography`** (nouveau) | préfixe postal (19 015) : ville, état, lat/lng moyennes | ✅ |
| `dim_payment_type` | `dim_payment_type` | 5 types **+ 1 unknown** | ✅ |
| `dim_order_status` | `dim_order_status` | 8 statuts **+ 1 unknown**, avec `is_valid_sale` | ✅ |

**Pourquoi `dim_customers` (pluriel) existe-t-il aussi ?** Parce qu'une ligne de fait ne
porte qu'un `customer_id` : `dim_customers` (99 441 lignes, clé = `customer_id`) est la
dimension que les faits joignent. `dim_customer` (96 096 personnes) est la vue « personne »
demandée par le sujet, pour compter de vrais clients. Les deux sont utiles et documentées.

`dim_geography` est la dimension conforme : les faits peuvent atteindre la ville/état du
client ou du vendeur sans dupliquer la géographie dans chaque table de faits.

---

## Partie 4 — Faits et piège du grain (25 min)

| Table de faits demandée | Grain | Modèle | Lignes attendues |
|---|---|---|---|
| `fact_sales` | ligne de commande | `fact_sales` | **112 650** ✅ |
| `fact_payments` | enregistrement de paiement | `fact_payments` | **103 886** ✅ |
| `fact_orders` | commande (accumulating snapshot) | `fact_orders` | **99 441** ✅ |

Mesures présentes : `price` / `freight_value` / `total_value` / `item_count` ;
`payment_value` / `payment_installments` ; `orders_count` / `is_late` / `delivery_days` /
`review_score`. Quatre clés de date sur `fact_orders` (rôle de `dim_date`).

### La démonstration du fan-out (à joindre au rendu)

`include/sql/08_fanout_demo.sql` rejoue l'expérience demandée :

| Calcul | Lignes | Total `payment_value` |
|---|---|---|
| à partir des paiements seuls | 103 886 | **16 008 872,12** (le vrai total) |
| après jointure avec les lignes de commande | 111 612 | **11 905 760,79** (faux) |

La jointure **duplique** (une commande à 3 lignes triple ses paiements) et **supprime**
(les 775 commandes sans ligne disparaissent). Le total joint n'est donc même pas « plus
grand » : il ne veut rien dire. C'est pourquoi `fact_sales` et `fact_payments` ne sont
**jamais** jointes l'une à l'autre.

### Les tests singuliers (5 au total)

| Fichier | Ce qu'il prouve |
|---|---|
| `assert_fact_sales_matches_staging.sql` | Σ `fact_sales.price` = Σ `stg_order_items.price` (aucun euro créé ni perdu) |
| `assert_fact_orders_matches_staging.sql` | `fact_orders` = **une** ligne par commande, aucune perdue ni dupliquée |
| `assert_dim_date_calendar_is_correct.sql` | le calendrier est **continu** (1 461 jours, 2016-01-01 → 2019-12-31), sans doublon, et `month_key` / `quarter_key` / `day_of_month` / `is_weekend` sont **cohérents avec la date** |

> Piège rencontré et corrigé : `unique` sur `month_key` / `quarter_key` de `dim_date`
> **ne peut pas** passer, parce que le grain de cette table est le **jour** : une clé de
> mois apparaît une fois par jour de ce mois (48 mois × ~30 jours = 1 461 lignes, et le
> test échouait avec 48 résultats). Seule la clé primaire (`date_key`) doit être unique.
> Ce qui doit être vrai pour les clés de période, c'est qu'elles ne sont **jamais NULL**
> (`not_null`) et qu'elles sont **calculées correctement** — ce que vérifie le test
> singulier ci-dessus.

### Le test singulier demandé

`tests/assert_fact_sales_matches_staging.sql` : il échoue si la somme des lignes de
`fact_sales` diffère de celle de `staging.stg_order_items` (sur `price`, `freight_value` et
le nombre de lignes). C'est exactement le test « le total des faits = le total du staging ».

---

## Partie 5 — Tests, documentation, lignage (10 min)

| Test demandé | Où |
|---|---|
| `unique` + `not_null` sur chaque clé | `models/marts/_marts.yml` (clés de substitution et clés naturelles) |
| `relationships` entre chaque clé étrangère et sa dimension | `_marts.yml` (faits → dimensions) |
| valeurs acceptées pour le statut | `_staging.yml` + `_marts.yml` (`order_status`, `payment_type`, `review_score` 1-5) |
| plage acceptée : score 1-5, montant > 0 | `dbt_utils.accepted_range` (compatible SQL Server, contrairement à `expression_is_true`) |
| test singulier « total faits = total staging » | `tests/assert_fact_sales_matches_staging.sql` |

**Attention** : `dbt_utils.expression_is_true` **casse sur SQL Server**
(`Create View failed … no column name was specified for column 1`), car dbt exécute chaque
test comme une vue avec `select 1 …`. Le projet utilise `accepted_range` / `accepted_values`,
qui compilent en `select *`. C'est un point à mentionner dans le rapport (dépannage).

Documentation et lignage :

```bash
dbt docs generate --profiles-dir .
dbt docs serve    --profiles-dir . --port 8081
```
→ capture de **l'arbre de lignage** : `raw` → `stg_*` → `int_*` → `dim_*` → `fact_*`.

---

## Partie 6 — dbt lancé par Airflow (15 min)

| Exigence | Réalisé par |
|---|---|
| Connexion `mssql_dbt` (login `olist_dbt_login`) | Airflow → Admin → Connections (voir README §1) |
| Un task par nœud dbt, dépendances issues de `ref()` | `dags/dbt_olist.py` (Cosmos `DbtDag`, `TestBehavior.AFTER_EACH`) |
| Démarrage automatique après les 9 chargements | `schedule=[raw_asset(t) for t in TABLES]` : 9 Assets |
| Assets visibles dans l'UI | 9 × `olistdw://raw/<table>` |

⚠️ Nom de DAG : le sujet mentionne `run_all_raw_loads` ; ce projet a **9 DAGs indépendants**
`load_raw_*` (même effet : les 9 Assets sont produits). À signaler dans le rapport.

---

## Checkpoints du sujet

| Checkpoint | Attendu | Vérification |
|---|---|---|
| `fact_sales` | 112 650 | `include/sql/07_checkpoint.sql` §3 |
| `fact_payments` | 103 886 | idem |
| `fact_orders` | 99 441 | idem |
| `dim_customer` (personnes) | 96 096 + 1 | `SELECT COUNT(*) FROM marts.dim_customer` → **96 097** |

---

## Réponses aux 20 questions du sujet

**1.** `profiles.yml` = **où et comment se connecter** (cible, hôte, port, login, mot de
passe) ; il n'appartient pas au projet. `dbt_project.yml` = **ce qu'est le projet** : nom,
chemins, schémas, matérialisations, tags, hooks.

**2.** Un mot de passe écrit dans le profil finit dans Git. Les variables d'environnement
sortent le secret du dépôt, permettent plusieurs environnements (dev/docker/prod) avec un
seul profil, et changent le mot de passe sans modifier un fichier versionné.

**3.** dbt **concatène** le schéma cible (`staging`) et le schéma personnalisé (`marts`) →
`staging_marts`. Le projet le neutralise avec une macro `generate_schema_name` qui renvoie
le schéma personnalisé tel quel (`macros/generate_schema_name.sql`).

**4.** `OPENJSON(record)` transforme **un document JSON** en un ensemble de lignes
clé/valeur ; `CROSS APPLY` l'applique à **chaque** ligne de `raw.orders`. Chaque document
est un objet unique (pas un tableau) → **exactement une ligne** en sortie. `WITH (…)` donne
les noms et types des colonnes. On extrait ensuite chaque valeur par un `PIVOT` implicite
(`MAX(CASE WHEN [key] = '…' THEN [value] END)`) ou par `JSON_VALUE`.

**5.** Doublons exacts : `SELECT DISTINCT` sur toutes les colonnes (ou
`row_number() over (partition by <toutes les colonnes>)`). Une ligne par clé métier :
`row_number() over (partition by <clé> order by <date desc>) = 1`. Le premier retire des
lignes **identiques** ; le second choisit **une** ligne parmi des lignes qui **diffèrent**
(ici deux avis pour la même commande : on garde le plus récent, départage par `review_id`).

**6.** `TRY_CAST` renvoie **NULL** au lieu de lever une erreur. C'est dangereux parce que la
donnée invalide **disparaît silencieusement** (et NULL se propage dans les sommes). On la
détecte par un test `not_null` sur la colonne typée, un `accepted_values`, ou une
comparaison de comptages source/staging.

**7.** `DECIMAL(12,2)` est **exact** (virgule fixe, 2 décimales garanties) ; `FLOAT` est une
approximation binaire : `0.1 + 0.2 <> 0.3`. Pour de l'argent, on veut des sommes exactes et
comparables au centime, sans dérive cumulée.

**8.** Une clé de substitution est une clé **technique, sans signification**, stable,
courte et indexable (ici MD5 du naturel, 32 caractères). On n'utilise pas la clé naturelle
car elle peut être longue, composite ou changer (re-codification côté source). On n'utilise
pas `IDENTITY` car elle dépend de **l'ordre de chargement** : un rebuild produirait d'autres
valeurs, donc des historiques incohérents. MD5 est déterministe.

**9.** `customer_unique_id` identifie la **personne** ; `customer_id` est une clé de
commande (une personne qui commande 3 fois a 3 `customer_id`). Il y a **96 096 personnes**
pour 99 441 `customer_id`.

**10.** Parce qu'un calendrier doit être **complet** : les jours sans commande doivent
exister, sinon les cumuls (YTD, YoY, moyennes par jour) sautent des périodes et les
graphiques sont faux. Généré, il est aussi indépendant des données (aucun trou si un jour
manque) et reproductible.

**11.** Après suppression des doublons exacts, `GROUP BY zip_code_prefix` avec
`AVG(lat)`, `AVG(lng)`, et une ville/état représentatif (`MAX`). Perdu : la dispersion
autour de la moyenne (précision), le **nombre** de points par préfixe (la pondération), et
les variantes d'orthographe de la ville.

**12.** Le total joint est plus grand (ou différent) à cause de l'**éclatement** : une
commande à *n* lignes fait compter chaque paiement *n* fois. Dans nos données le total joint
vaut **11 905 760,79** contre **16 008 872,12** réels : il est plus **petit** (‑25,6 %) car
la jointure **supprime aussi** les 775 commandes sans ligne. Un total faux n'est pas
forcément plus grand — c'est bien le signe qu'il ne veut rien dire.

**13.** `sales_amount` : **additif**. `delay_days` : **non additif** (une durée ne s'additionne
pas ; on moyenne). `review_score` : **non additif** (une note moyenne). `is_late` : **additif
comme compteur** (la somme = nombre de commandes en retard), mais le **taux** qui en dérive
(non additif) doit être recalculé à chaque niveau.

**14.** Parce que la même dimension `dim_date` décrit **quatre événements** d'une commande :
achat, approbation, remise au transporteur, livraison au client. Une dimension jouant
plusieurs rôles s'appelle une **dimension à rôles multiples** (*role-playing dimension*) ;
chaque rôle est une « vue » de `dim_date` (dans le cube : Purchase Date, Approved Date…).

**15.** Un `LEFT JOIN` + une clé inconnue (-1) garantissent qu'**aucune ligne de fait n'est
perdue** quand la dimension ne contient pas la clé. Un `INNER JOIN` supprimerait
silencieusement ces lignes et **changerait les totaux** (exactement le problème du fan-out,
en sens inverse).

**16.** Un **test générique** est réutilisable et déclaré dans un YAML avec des arguments
(`not_null`, `unique`, `relationships`, `accepted_values`, `accepted_range`) : il s'applique
à une colonne/modèle. Un **test singulier** est un fichier `.sql` du dossier `tests/` qui
renvoie les lignes **en échec** : il exprime une règle métier propre au projet (ici
« le total des faits = le total du staging »).

**17.** Les tests tournent **après** la construction : entre les deux, un utilisateur peut
lire une table fausse. On réduit le risque avec `dbt build` (chaque modèle est testé
immédiatement après sa construction, et les modèles suivants sont bloqués si le test
échoue), un `select` ciblé sur les modèles touchés, et en stockant les échecs
(`store_failures`) pour les analyser.

**18.** Cosmos lit le **manifest** produit par dbt : il traduit `ref()` et `source()` en
dépendances entre tâches. L'ordre d'exécution du DAG est donc **le lignage dbt**, sans
déclaration manuelle.

**19.** Un **Asset** est un objet de données produit par une tâche (ici
`olistdw://raw/<table>`). Planifier sur les Assets fait démarrer dbt **quand les données
sont réellement fraîches** : pas de calcul sur des données périmées, pas de calcul inutile
si le chargement a échoué, et aucun couplage à une heure fixe.

**20.** **Moindre privilège et séparation des rôles** : `olist_ingest` écrit uniquement dans
`raw` ; `olist_dbt` lit `raw` et possède `staging` + `marts`. Un mot de passe compromis
côté chargement ne permet pas de modifier le modèle dimensionnel, et les audits sont plus
simples (deux identités, deux usages).

---

## Mini-défi final — dimension de faits « performance vendeur »

Le sujet demande une **conception** (pas forcément l'implémentation). La conception
complète est dans **`docs/mini-challenge_seller_fact.md`** :

- nom : `fct_seller_monthly`
- grain : **un vendeur × un mois**
- type : **snapshot périodique** (photo mensuelle, réexécutable)
- dimensions : Vendeur, Date (mois), Catégorie (optionnelle)
- mesures : `revenue` (additive), `items_sold` (additive), `orders_count` (additive),
  `avg_review_score` (non additive), `late_order_rate` (non additive)
- dépendances dbt : `fact_sales`, `fact_orders`, `dim_sellers`, `dim_date`
- au moins 3 tests : `unique` sur (`seller_key`, `month_key`) via
  `dbt_utils.unique_combination_of_columns`, `relationships` vers `dim_sellers` et
  `dim_date`, `accepted_range` sur `late_order_rate` (0-100) et `avg_review_score` (1-5)

---

## À rendre (checklist du sujet)

| Élément demandé par le sujet | Où le trouver |
|---|---|
| sortie de `dbt debug` | terminal (capture) |
| liste des modèles avec schéma et matérialisation | `dbt list` ou capture de `dbt docs` |
| les deux totaux de la partie 4 + explication | `include/sql/08_fanout_demo.sql` + `dags/dbt/olist/tests/notes_fanout.md` |
| résumé d'un `dbt build` réussi | sortie Airflow de `dbt_olist` (22 modèles, 69+ tests verts) |
| capture du graphe de lignage | `dbt docs serve` → onglet *Lineage* |
| capture d'un run `dbt_olist` déclenché par les Assets | Airflow → `dbt_olist` → Graph (déclenché par les 9 `load_raw_*`) |
| conception de la table de faits vendeur | `docs/mini-challenge_seller_fact.md` |
