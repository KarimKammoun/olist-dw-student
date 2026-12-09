# Le projet Olist, expliqué de A à Z

> Ce guide part de zéro. Il ne suppose **aucune** connaissance en entrepôt de données, en
> Airflow, en dbt, en SQL Server ou en Docker. Chaque mot technique est défini **avant**
> d'être utilisé, et une notion n'apparaît que si tout ce dont elle a besoin a déjà été
> expliqué. Si tu lis dans l'ordre, tu ne trouveras jamais de trou.

---

## Table des matières

**Partie 0 — Le vocabulaire avant tout le reste**
0.1 Ce qu'on cherche à construire
0.2 Les cinq mots du métier
0.3 Les trois logiciels
0.4 Les fichiers de données et leurs formats
0.5 Le jargon technique, un mot à la fois

**Partie 1 — Le parcours d'une donnée**
1.1 Vue d'ensemble
1.2 Étape A : le fichier arrive
1.3 Étape B : Airflow le copie dans `raw`
1.4 Étape C : dbt nettoie dans `staging`
1.5 Étape D : dbt modélise dans `marts`
1.6 Étape E : l'enchaînement automatique

**Partie 2 — Le projet, étape par étape** (TP1, TP2, TP3)

**Partie 3 — Les fichiers, un par un, avec leur code**

**Partie 4 — Les relations entre les fichiers**

**Partie 5 — Les erreurs à éviter et ce qu'elles t'apprennent**

---

# Partie 0 — Le vocabulaire avant tout le reste

## 0.1 Ce qu'on cherche à construire

Une entreprise brésilienne, **Olist**, met en relation des vendeurs et des acheteurs. Elle
veut **piloter** son activité : combien elle vend, dans quelles villes, quels vendeurs
livrent en retard, quels clients reviennent.

Pour piloter, il faut des chiffres. Et pour avoir des chiffres fiables, il faut ranger les
données dans un endroit unique, propre, et vérifié. Ce rangement s'appelle un **entrepôt de
données** (*data warehouse*).

Le projet que tu ouvres fait exactement ça : il prend les données brutes d'Olist (9
fichiers) et les transforme en un entrepôt interrogeable, avec des contrôles automatiques
qui prouvent que les chiffres sont justes.

## 0.2 Les cinq mots du métier

Avant les logiciels, il y a cinq notions. Tout le reste du guide s'appuie dessus.

**1. Un entrepôt de données** — une base de données organisée pour l'analyse, pas pour la
saisie. On y lit beaucoup, on y écrit par gros blocs, une fois par jour ou par heure.

**2. Une ligne et une colonne** — dans une table, une **ligne** est un enregistrement (« la
commande numéro X »), une **colonne** est un attribut (« la date d'achat »). Une table
`orders` a 99 441 lignes et une quinzaine de colonnes.

**3. Le grain** — c'est la question la plus importante de tout le projet : **« une ligne de
ma table, elle représente quoi, exactement ? »**

| Table | Une ligne = |
|---|---|
| `orders` | une commande |
| `order_items` | une **ligne** de commande (une commande peut contenir 3 articles différents) |

Retiens tout de suite la conséquence, parce que tout le TP3 tourne autour d'elle : si une
commande contient 3 articles, elle apparaît **1 fois** dans `orders` mais **3 fois** dans
`order_items`. Additionner des montants venus des deux tables en les joignant donne donc
des chiffres faux. On y reviendra (section 1.5, « le fan-out »).

**4. Une dimension et un fait** — c'est la façon standard d'organiser un entrepôt :
- une **dimension** décrit le *qui / quoi / où / quand*. Ce sont des mots : un client, un
  produit, une ville, une date. Exemple : `dim_products` (32 951 lignes, une par produit).
- un **fait** mesure le *combien*. Ce sont des nombres : un prix, un montant payé, une
  quantité. Exemple : `fact_sales` (112 650 lignes, une par ligne de commande).

Le dessin obtenu — plusieurs dimensions reliées à une ou plusieurs tables de faits —
s'appelle un **schéma en étoile** (*star schema*). Le nom vient de la forme : le fait au
centre, les dimensions autour.

**5. La clé** — une colonne qui identifie une ligne de façon unique.
- La **clé naturelle** est celle que la source fournit : `order_id`, `product_id`.
- La **clé de substitution** (*surrogate key*) est une clé **calculée** par nous. Dans ce
  projet, c'est un condensé MD5 de la clé naturelle, sur 32 caractères hexadécimaux :
  `product_key`. On verra pourquoi (section 3, `dim_products`) — en résumé : elle ne
  dépend pas de la source et ne change jamais, même si on recharge tout.

## 0.3 Les trois logiciels

Trois logiciels suffisent pour tout ce projet. Voici leur rôle, sans détail technique.

**SQL Server Express** — c'est la **base de données**. Un programme qui stocke des tables
et répond à des questions écrites en SQL. Il tourne directement sur ton Windows, comme un
service. On l'appelle « Express » parce que c'est la version gratuite. On l'interroge avec
un outil séparé, **SSMS** (SQL Server Management Studio), où l'on tape du SQL et où l'on
voit les résultats.

> **SQL**, au passage : c'est le langage des bases de données. `SELECT * FROM raw.orders`
> veut dire « donne-moi toutes les colonnes de la table `orders`, qui est dans l'ensemble
> nommé `raw` ». Ce dernier point est important : dans SQL Server, une table s'appelle
> `ensemble.table`. `raw.orders` = la table `orders` de l'ensemble `raw`.

**Apache Airflow** — c'est l'**orchestrateur**. Son métier n'est pas de transformer les
données, mais de **lancer des tâches dans le bon ordre, au bon moment, et de garder une
trace de ce qui a réussi ou échoué**. Il affiche une interface web (`http://localhost:8080`)
où l'on voit la liste des traitements et où on les déclenche d'un clic.

**dbt Core** — c'est le **transformateur**. Son métier : prendre des fichiers `.sql` que tu
écris, les exécuter dans le bon ordre sur la base, et **tester** le résultat. « dbt » veut
dire *data build tool*. C'est le cœur du TP3.

Et un quatrième, qui n'est qu'un outil de confort :

**Astro CLI** — la **télécommande** d'Airflow. Airflow tourne dans Docker (voir plus bas) et
Astro est le programme qui le démarre, l'arrête et t'ouvre un terminal dedans : `astro dev
start`, `astro dev stop`, `astro dev bash`.

## 0.4 Les fichiers de données et leurs formats

Les 9 fichiers sources sont dans `include/data/olist/`. Il y a quatre formats, et **c'est
le format qui décide comment on lit le fichier**. C'est l'un des objectifs du TP2.

Un format de fichier, c'est la façon dont les données sont écrites dans le fichier. Comme
`.docx` pour un texte : le contenu est là, mais il faut le bon outil pour le lire.

**1. CSV** (*comma-separated values*) — du texte, une ligne par enregistrement, les
colonnes séparées par des virgules :

```
product_id,product_category_name,product_name_lenght
abc123,beleza_saude,40
def456,,32
```

Deux pièges visibles ici, et ils sont réels dans tes données :
- la 2ᵉ ligne a une catégorie **vide** (deux virgules qui se suivent) : c'est une chaîne
  vide `''`, pas la valeur « rien » (`NULL`). La différence compte, on verra pourquoi.
- la colonne s'appelle `product_name_lenght` : c'est une **faute de frappe** dans la source
  (« lenght » au lieu de « length »). On la corrige en staging, on ne la laisse pas passer.

Dans un CSV, **tout est du texte**, même `40`. Le lecteur ne le sait pas : c'est nous qui
décidons plus tard que `40` est un nombre.

**2. JSON** — une structure à accolades, où chaque champ a un nom :

```json
{"order_id": "abc123", "payment_type": "credit_card", "payment_value": 58.9}
```

Un fichier `.json` contient souvent **un tableau** de tels objets : `[ {...}, {...} ]`.

**3. JSONL** (*JSON Lines*) — même format, mais **un objet par ligne**, sans tableau :

```
{"order_id": "abc1", "order_status": "delivered"}
{"order_id": "abc2", "order_status": "shipped"}
```

C'est plus pratique pour de gros fichiers : on peut le lire ligne par ligne sans tout
charger en mémoire.

**4. Parquet** — un format **binaire** et **typé**. Binaire veut dire « pas lisible dans un
éditeur de texte ». Typé veut dire que le fichier **sait déjà** que telle colonne est un
entier, telle autre un nombre à virgule, telle autre une date. C'est aussi un format **en
colonnes** : les valeurs d'une même colonne sont stockées ensemble, ce qui rend la lecture
d'une colonne très rapide et le fichier bien plus petit.

Le TP2 pose la question « compare la taille du fichier geolocation avec son nombre de
lignes » : 1 000 163 lignes pour 17 Mo en Parquet, alors qu'un CSV équivalent pèserait plus
de 100 Mo. C'est l'effet du format en colonnes.

> **Conséquence pratique sur les données d'Olist** : le fichier clients était un Parquet où
> le préfixe postal était un **entier**. Un code postal brésilien `01037` s'écrit donc
> `1037` dans le fichier — le zéro de tête a disparu, parce qu'un entier n'a pas de zéro de
> tête. On le répare en staging avec une fonction `zip5()`. C'est un cas concret de
> « pourquoi la staging existe ».

## 0.5 Le jargon technique, un mot à la fois

Maintenant les mots que tu vas croiser dans le code. Aucun n'est difficile si on le prend
seul.

**Docker et les conteneurs.** Un **conteneur** est une sorte de mini-ordinateur logiciel,
isolé, qui contient un programme et tout ce dont il a besoin pour tourner (la bonne version
de Python, les bonnes bibliothèques). On le crée à partir d'une **image**, qui est le
modèle figé : « Debian + Python 3.12 + ces paquets ». Le fichier `Dockerfile` est la
**recette** de l'image.

Pourquoi c'est important ici : Airflow tourne dans un conteneur. Et **un conteneur est
comme un autre ordinateur sur le réseau**. Donc :

| Depuis où | « ta machine » s'appelle |
|---|---|
| un programme sur Windows (SSMS, dbt en local) | `localhost` |
| un programme dans le conteneur (Airflow) | `host.docker.internal` |

Si tu mets `localhost` dans une connexion Airflow, le conteneur cherche SQL Server **en
lui-même** — et il n'y en a pas. C'est l'erreur numéro un du cours.

**Une connexion Airflow.** Airflow n'écrit jamais un mot de passe dans le code. Il le range
dans un objet appelé **connexion**, que tu crées dans l'interface web (menu *Admin >
Connections*) : un identifiant (`mssql_raw`), un serveur, une base, un login, un mot de
passe. Le code dit seulement « utilise la connexion `mssql_raw` ». Deux raisons : le secret
n'est pas dans Git, et on peut changer la cible sans toucher au code.

**Un DAG.** *Directed Acyclic Graph* — « graphe orienté sans cycle ». Ça fait peur, mais
c'est simplement **une chaîne de tâches avec des flèches, sans retour en arrière**. Exemple,
le DAG du projet :

```
find → create_table → truncate_table → load_to_raw → check_rows
```

Chaque boîte est une **tâche** (*task*). La flèche veut dire « après ». Sans cycle veut dire
qu'aucune flèche ne revient en arrière : c'est ce qui garantit qu'un traitement se termine.

Airflow distingue trois choses :
- le **DAG** : le plan de travail (la chaîne de tâches, écrite dans un fichier `.py`) ;
- la **tâche** : une boîte du plan ;
- le **DAG run** : une **exécution** du plan, à une date donnée. Le même DAG peut avoir
  cent exécutions, une par jour.

**Un opérateur et un hook.** Deux façons d'agir dans Airflow :
- un **opérateur** (*operator*) est une tâche prête à l'emploi : « exécute ce SQL »,
  « déclenche ce DAG ». On le configure, on ne l'écrit pas. Exemple dans le projet :
  `SQLExecuteQueryOperator`, qui exécute un fichier `.sql` ou une requête.
- un **hook** est une **connexion réutilisable** que l'on appelle depuis du code Python :
  « donne-moi un canal vers SQL Server », puis on exécute ce qu'on veut dessus.
  Exemple : `MsSqlHook`.

En résumé : l'opérateur est une tâche finie, le hook est un tuyau qu'on utilise soi-même.

**Une tâche Python** (`@task`). Airflow permet d'écrire une tâche comme une simple fonction
Python, en mettant `@task` au-dessus. Airflow l'enregistre comme une boîte du DAG.

**Les XCom.** Comment une tâche transmet-elle une valeur à la suivante ? Par un mécanisme
appelé **XCom** (pour *cross-communication*). Si la fonction `find()` renvoie
`"/usr/local/airflow/include/data/olist/olist_orders_dataset.jsonl"`, Airflow range cette
chaîne, et la tâche suivante la reçoit. C'est ainsi que le **chemin du fichier** voyage du
début à la fin du DAG, sans variable globale.

**dbt : modèle, source, ref, macro.** Quatre mots, tous simples :
- un **modèle** (*model*) est un fichier `.sql` qui contient **un seul** `SELECT`. dbt
  l'exécute et range le résultat dans une table ou une vue. Un modèle = une table.
- une **source** est une table qui n'est pas construite par dbt mais existe déjà (nos
  tables `raw.*`). On la déclare pour pouvoir la référencer proprement.
- un **`ref()`** est un appel, dans un modèle, qui dit « j'ai besoin de tel autre modèle » :
  `{{ ref('stg_orders') }}`. dbt s'en sert pour **calculer l'ordre d'exécution** et pour
  construire le graphe de lignage. C'est le cœur du fonctionnement de dbt.
- une **macro** est une fonction réutilisable en Jinja (voir juste après) : on l'écrit une
  fois, on l'appelle partout. Exemple : `to_money(col)`.

**Jinja.** Le `{{ ... }}` que tu vois dans les fichiers `.sql` de dbt. C'est un
**générateur de texte** : avant d'exécuter le SQL, dbt remplace `{{ ref('stg_orders') }}`
par le vrai nom de la table (`OlistDW.staging.stg_orders`). On écrit donc du SQL
paramétré, sans copier-coller.

**Une vue et une table.** Deux façons de stocker un résultat :
- une **vue** (*view*) ne stocke **rien** : elle garde la requête et la rejoue à chaque
  lecture. Toujours à jour, mais recalculée à chaque fois.
- une **table** stocke **les lignes**. Rapide à lire, mais il faut la reconstruire pour
  l'actualiser.

Dans ce projet : staging = vues (peu coûteuses, toujours fraîches), marts = tables (lues
souvent, on veut la vitesse). Une exception raisonnée : `stg_geolocation` est une table,
parce qu'elle résume un million de lignes en 19 015 — on ne veut pas refaire ce calcul à
chaque lecture (expliqué au fil du code).

**Un test dbt.** Une requête SQL qui **ne doit rien renvoyer**. Si elle renvoie des lignes,
c'est qu'il y a un problème, et `dbt build` s'arrête. Deux familles :
- **générique** : réutilisable, déclaré dans un fichier `.yml` avec des arguments —
  `not_null`, `unique`, `relationships`, `accepted_values`, `accepted_range` ;
- **singulier** : un fichier `.sql` dans `tests/` qui exprime une règle métier propre au
  projet.

**Le fan-out.** Le mot le plus important du TP3. Il désigne ce qui se passe quand une
jointure **duplique des lignes** et **fausse les totaux**. Le nom vient de l'image : une
ligne part vers plusieurs (*fan out*). On le verra en détail avec des chiffres réels.

**Idempotent.** Se dit d'un traitement qu'on peut relancer **autant de fois qu'on veut avec
le même résultat**. C'est une propriété capitale : si un chargement échoue à 80 %, on le
relance sans avoir à « nettoyer » avant. Le projet y arrive par le `TRUNCATE` (vider la
table avant de la remplir).

**Un Asset.** Dans Airflow 3, un **Asset** est un objet nommé qui représente « telle donnée
a été rafraîchie ». Un DAG peut **publier** un Asset (dire « j'ai fini ») et un autre DAG
peut être **programmé sur** cet Asset (démarrer quand il est publié). C'est ainsi que le
projet enchaîne les chargements et dbt, sans horaire fixe.

**Une clé étrangère et une jointure.** Une **clé étrangère** est une colonne qui pointe
vers la clé d'une autre table : `fact_sales.customer_key` pointe vers
`dim_customers.customer_key`. Une **jointure** (`JOIN`) sert à rapprocher deux tables par
cette clé. `LEFT JOIN` garde toutes les lignes de gauche même sans correspondance ;
`INNER JOIN` ne garde que les lignes qui ont une correspondance des deux côtés. Cette
différence change les totaux — d'où le membre *unknown* (section 1.5).

---

# Partie 1 — Le parcours d'une donnée

## 1.1 Vue d'ensemble

Le projet transforme des fichiers en chiffres, en quatre étapes. Chaque étape a **un seul
travail**, et c'est délibéré : si quelque chose est faux, on sait dans quelle étape
chercher.

```
  ÉTAPE A            ÉTAPE B                ÉTAPE C              ÉTAPE D
  9 fichiers   →   raw.*  (9 tables)  →  staging.*  (13 objets) → marts.* (11 tables)
  CSV/JSON/         tout en texte,        nettoyé, typé,        dimensions + faits
  JSONL/Parquet     copie fidèle          une vue par source    prêts pour l'analyse
                        ↑                      ↑                     ↑
                   AIRFLOW (TP2)          dbt (TP3)             dbt (TP3)
```

Trois idées à retenir, et tout le reste en découle.

**Idée 1 — la couche `raw` ne transforme rien.** C'est une photocopie. Tout y est en texte,
les documents JSON y restent entiers. Pourquoi ? Parce que si demain on change une règle de
nettoyage, on la rejoue **sans recharger les fichiers**. Et parce qu'en cas de doute sur un
chiffre, on peut revenir à la donnée d'origine, intacte. Le nom du principe est **ELT**
(*Extract, Load, Transform*) : on charge d'abord, on transforme ensuite — par opposition à
ETL, où l'on transforme avant de charger.

**Idée 2 — chaque couche a un seul travail.** `raw` copie. `staging` nettoie et type.
`marts` modélise. On ne joint jamais deux tables de faits entre elles. On ne corrige jamais
une donnée dans `raw`.

**Idée 3 — le grain décide de tout.** Une ligne de `fact_sales` = une ligne de commande. Une
ligne de `fact_orders` = une commande. Se tromper de grain fausse **tous** les totaux, sans
message d'erreur. C'est pour cela que le projet contient des tests qui comparent les totaux
entre deux étapes.

## 1.2 Étape A : le fichier arrive

Rien à faire : les 9 fichiers sont **dans le dépôt**, dans `include/data/olist/`. Ils sont
volontairement dans des formats différents (CSV, JSON, JSONL, Parquet), parce que
reconnaître le format et choisir la bonne lecture est un des objectifs du TP2.

| Fichier | Format | Lignes | Particularité |
|---|---|---|---|
| `olist_orders_dataset.jsonl` | JSONL | 99 441 | une commande par ligne |
| `olist_order_items_dataset.parquet` | Parquet | 112 650 | une **ligne de commande** par ligne |
| `olist_order_payments_dataset.json` | JSON | 103 886 | un paiement par enregistrement |
| `olist_order_reviews_dataset.json` | JSON | 99 224 | 814 `review_id` en double |
| `olist_customers_dataset.parquet` | Parquet | 99 441 | codes postaux tronqués |
| `olist_products_dataset.csv` | CSV | 32 951 | 610 catégories vides, colonnes mal orthographiées |
| `olist_sellers_dataset.csv` | CSV | 3 095 | |
| `olist_geolocation_dataset.parquet` | Parquet | 1 000 163 | 261 831 doublons exacts |
| `product_category_name_translation.csv` | CSV | 71 | 2 catégories non traduites |

## 1.3 Étape B : Airflow le copie dans `raw`

C'est le TP2. Neuf DAGs, un par fichier, tous construits sur le **même squelette de cinq
tâches** :

| Tâche | Rôle | Comment |
|---|---|---|
| `find` | trouver le fichier | une tâche Python qui renvoie le chemin |
| `create_table` | créer la table si elle n'existe pas | un **opérateur** qui exécute `include/sql/raw/<table>.sql` |
| `truncate_table` | vider la table | un **opérateur** qui exécute `TRUNCATE TABLE raw.<table>` |
| `load_to_raw` | lire le fichier et insérer | une tâche Python, via le **hook** `MsSqlHook` |
| `check_rows` | vérifier le nombre de lignes | une tâche Python ; publie l'**Asset** |

Pourquoi ces cinq-là, et pas une seule ? Pour trois raisons très concrètes :

1. **`create_table` séparé** : la table doit exister avant l'insertion, et sa définition est
   un fichier SQL lisible, versionné, modifiable.
2. **`truncate_table` séparé** : c'est lui qui rend le DAG **idempotent**. On vide avant de
   remplir. Sans lui, relancer un DAG doublerait les lignes.
3. **`check_rows` séparé** : une tâche ne doit pas être « je crois que ça a marché ». Elle
   **compte** ce qu'il y a dans la table et compare au nombre de lignes insérées. Si les
   deux diffèrent, elle échoue.

**Comment la donnée arrive dans la table.** Une fois `raw.orders` créée, `load_to_raw` lit
le fichier et insère les lignes par paquets de 1 000 (un millier est le maximum de valeurs
que SQL Server accepte dans un seul `INSERT`). Tout est validé à la fin : si un paquet
échoue, rien n'est gardé et on peut relancer.

**Ce qui sort de `raw`.** Neuf tables, avec cette forme :
- pour un CSV ou un Parquet : **une colonne par champ, en texte** ;
- pour un JSON ou un JSONL : **une seule colonne `record`** qui contient le document
  entier, en texte.

Plus deux colonnes ajoutées par le code : `_source_file` (le nom du fichier d'origine) et
`_loaded_at` (l'heure du chargement). Elles répondent à la question « d'où vient cette
ligne, et quand est-elle arrivée ? ».

## 1.4 Étape C : dbt nettoie dans `staging`

C'est le début du TP3. Neuf vues, une par table brute, plus quatre modèles intermédiaires.

Le nettoyage, ce sont toujours les mêmes gestes :

| Geste | Pourquoi | Outil du projet |
|---|---|---|
| aplatir un JSON en colonnes | `record` est inutilisable pour calculer | `OPENJSON` |
| enlever les espaces autour du texte | `" delivered"` n'est pas `"delivered"` | `TRIM` |
| transformer `''` en `NULL` | un vide et un « rien » ne se comptent pas pareil | macro `clean_text` |
| convertir le texte en nombre | `'58.9'` devient `58.90` | macros `to_int`, `to_money` |
| convertir le texte en date | `'2017-09-19 09:45:35'` devient une vraie date | macro `to_ts` |
| remettre les zéros de tête | `1037` doit redevenir `01037` | macro `zip5` |
| supprimer les doublons | 1 000 163 lignes de géolocalisation pour 19 015 préfixes | `GROUP BY` |
| garder un seul avis par commande | 547 commandes ont plusieurs avis | `ROW_NUMBER()` |

**Pourquoi une couche séparée, et pas le faire pendant le chargement ?** Parce que les
règles viennent de ce qu'on a **observé** dans les données (le TP2 se termine par six
investigations). Corriger dans `raw` rendrait l'observation impossible ensuite. Et parce
qu'une règle qui change se corrige à un seul endroit.

## 1.5 Étape D : dbt modélise dans `marts`

Onze tables : 8 dimensions et 3 faits. C'est là que le schéma en étoile apparaît.

Trois techniques y reviennent :

**La clé de substitution.** Chaque dimension a une colonne `*_key`, calculée en MD5 de la
clé naturelle. Elle ne dépend jamais de l'ordre d'insertion, et elle est identique à chaque
reconstruction.

**Le membre *unknown*.** Chaque dimension contient une ligne supplémentaire dont la clé
vaut `-1` et dont les attributs valent `'unknown'`. À quoi ça sert ? À ce qu'une ligne de
fait ne pointe **jamais** dans le vide. Sans cette ligne, voici ce qui se passe :

```
fact_orders a 3 commandes. La 3ᵉ a une date de livraison NULL.
Le fait calcule alors une clé = -1.
Jointure INNER avec dim_date  →  la commande disparaît. Total : 2 commandes. FAUX.
Jointure LEFT  avec dim_date  →  la commande reste. Total : 3 commandes. JUSTE.
```

**Le `LEFT JOIN` et le fan-out.** Ce sont les deux faces d'une même pièce. Regarde ces deux
tables :

```
payments                                     order_items
order_id | value                             order_id | price
A        | 100                               A        | 40
A        | 50                                A        | 30
                                              A        | 30
```

`SELECT SUM(value) FROM payments` donne **150**. `SELECT SUM(price) FROM order_items` donne
**100**. Si on joint les deux sur `order_id`, chaque paiement rencontre **trois** lignes de
commande, donc :

```
jointure → 6 lignes (2 paiements × 3 lignes)
SUM(value) → 100 + 100 + 100 + 50 + 50 + 50 = 450   ← trois fois le vrai total
```

C'est le **fan-out**. Et tes données réelles en donnent une version encore plus vicieuse,
que le script `include/sql/06_fanout_demo.sql` rejoue :

| Calcul | Lignes | Total `payment_value` |
|---|---|---|
| les paiements seuls | 103 886 | **16 008 872,12** ← le vrai total |
| après jointure avec les lignes de commande | 111 612 | **11 905 760,79** ← faux, **et plus petit** |

Plus petit, ici, parce que la jointure **élimine** les paiements des 775 commandes sans
ligne d'article. Le fan-out ne fait donc pas toujours grossir : il fait **n'importe quoi**.
La règle qui en découle est absolue : **on ne joint jamais deux faits entre eux ; on les
rapproche par les dimensions**, et on choisit une seule table de faits comme source de
vérité pour chaque mesure (`fact_payments` pour les montants payés, `fact_sales` pour les
montants vendus).

## 1.6 Étape E : l'enchaînement automatique

Tu as maintenant deux séries de traitements : les 9 chargements (Airflow) et le TP3 (dbt).
En production, personne ne va cliquer sur neuf boutons puis sur un dixième. Le projet
enchaîne donc tout seul, avec le mécanisme des **Assets** :

```
load_raw_orders ─── publie olistdw://raw/orders ────┐
load_raw_order_items ─ publie olistdw://raw/order_items ─┤
…                                                       ├──→ dbt_olist démarre
load_raw_category_translation ─ publie … ───────────────┘    (quand les 9 sont publiés)
```

Pourquoi pas « tous les jours à 6 h » ? Parce qu'à 6 h les tables peuvent être vides si le
chargement a échoué. L'Asset, lui, dit « la donnée est prête, maintenant » — quelle que soit
l'heure. C'est la réponse à la question 19 du TP3.

Et le lien avec dbt : le DAG `dbt_olist` utilise **Cosmos**, une bibliothèque qui lit le
projet dbt et transforme **chaque modèle en une tâche Airflow**, avec les dépendances
calculées à partir des `ref()`. Tu vois donc dans l'interface Airflow exactement le lignage
dbt.

---

# Partie 2 — Le projet, étape par étape

Trois travaux pratiques, dans l'ordre. On ne passe au suivant que si les vérifications de
fin sont vertes.

## TP1 — L'environnement

**Objectif :** avoir SQL Server qui écoute, une base avec trois ensembles (`raw`, `staging`,
`marts`), deux logins, et Airflow qui démarre.

**Les étapes, et pourquoi chacune existe :**

1. **Installer** SQL Server Express, SSMS, Docker, Astro CLI, Python, le pilote ODBC 18.
2. **Activer TCP/IP et fixer le port 1433.** Une instance nommée comme `SQLEXPRESS01`
   (le nom dépend de chaque installation : `SQLEXPRESS` si tu as utilisé `winget`)
   utilise par défaut un **port dynamique** : il change à chaque redémarrage du service. Or
   la connexion Airflow dit « port 1433 ». On fixe donc le port, sinon la connexion
   fonctionnera un jour sur deux.
3. **Activer l'authentification mixte.** Par défaut, SQL Server n'accepte que les comptes
   Windows. Airflow n'a pas de compte Windows : il lui faut un **login SQL**.
4. **Ouvrir le port dans le pare-feu**, en limitant aux adresses locales et aux réseaux
   Docker. Jamais `-RemoteAddress Any` : cela exposerait la base à Internet.
5. **Créer la base, les ensembles, les logins, les droits.** Script :
   `include/sql/01_admin_setup_reference.sql`. Le principe : chaque login a **le minimum de
   droits nécessaires**. `olist_ingest_login` ne peut écrire que dans `raw`.
   `olist_dbt_login` lit `raw` et n'écrit que dans `staging` et `marts`.
6. **Créer les deux connexions Airflow**, `mssql_raw` et `mssql_dbt`, avec
   `host.docker.internal` comme serveur et le champ **Extra vide** (une option ODBC dans ce
   champ fait échouer les tâches avec un message obscur).
7. **Vérifier** avec le DAG `test_sql_connection`, qui a sept tâches :
   `connection`, `odbc_driver`, `dns`, `tcp_port`, `login`, `hook`, `permissions`. Elles
   testent les maillons **dans l'ordre** : c'est un diagnostic, pas un simple test. La
   première tâche rouge désigne la cause.

**Ce qui doit être vrai à la fin :** `Test-NetConnection localhost -Port 1433` répond
`True`, SSMS se connecte sur `localhost,1433` avec les deux logins, les deux connexions
Airflow affichent un « Test » vert, et les 7 tâches sont vertes.

## TP2 — Charger les 9 fichiers

**Objectif :** les 9 fichiers dans `raw`, en copie fidèle, avec une vérification par fichier.

Le TP2 fournit un **DAG de référence**, `load_raw_orders`, et demande d'écrire les huit
autres. C'est pour cela que les neuf fichiers `dags/load_raw_*.py` se ressemblent : seul le
lecteur change, selon le format.

**Puis deux travaux d'observation**, qui sont la vraie valeur du TP :

- **Partie 3 — profiler les fichiers.** Pour chacun : format, clé métier, nombre de lignes,
  remarques. C'est ce tableau qui deviendra les règles de nettoyage du TP3.
- **Partie 5 — six investigations dans `raw`**, réunies dans
  `include/sql/07_raw_exploration.sql` :

| Investigation | Ce qu'on découvre |
|---|---|
| 5 `order_id` / `order_status` avec `JSON_VALUE` | comment lire un champ dans un document JSON |
| catégories vides | 610 produits avec `''` au lieu de `NULL` |
| codes postaux trop courts | 23 995 codes tronqués, le zéro de tête perdu |
| doublons de géolocalisation | 261 831 lignes exactement identiques |
| `review_id` répétés | 814 répétitions |
| commandes non livrées | 775 commandes sans date de livraison |

**Le mini-défi final** est déjà résolu : `dags/run_all_raw_loads.py`, qui lance les neuf
chargements **en parallèle**. En parallèle et pas l'un après l'autre, parce que les neuf
sont indépendants — chacun lit son fichier et écrit sa table. En série, on prendrait la
somme des neuf durées au lieu de la plus longue.

**Ce qui doit être vrai à la fin :** chaque DAG a cinq tâches vertes, les neuf tables ont
les bons nombres de lignes, et relancer un DAG ne double pas les lignes (idempotence).

## TP3 — Construire l'entrepôt

**Objectif :** passer de `raw` (tout en texte) à un schéma en étoile testé.

Six parties dans le sujet, auxquelles le projet répond ainsi :

| Partie du sujet | Ce que ça veut dire | Où c'est dans le projet |
|---|---|---|
| 1. Projet et connexion | installer dbt, configurer les couches | `dags/dbt/olist/` (`dbt_project.yml`, `profiles.yml`) |
| 2. Sources et staging | déclarer les tables brutes, en écrire neuf | `models/staging/` |
| 3. Dimensions | 7 dimensions avec clé de substitution et membre *unknown* | `models/marts/dimensions/` |
| 4. Faits et grain | 3 faits + l'expérience du fan-out | `models/marts/facts/`, `include/sql/06_fanout_demo.sql` |
| 5. Tests, doc, lignage | 123 tests, `dbt docs` | `_staging.yml`, `_marts.yml`, `tests/` |
| 6. dbt depuis Airflow | Cosmos, Assets, connexion `mssql_dbt` | `dags/dbt_olist.py` |

**Le résultat attendu du TP3, en chiffres :**

| Objet | Lignes attendues |
|---|---|
| `dim_date` | 1 462 (1 461 jours + le membre *unknown*) |
| `dim_customers` | 99 441 (une par `customer_id`) |
| `dim_customer` | **96 097** (96 096 personnes + *unknown*) — demandé par le sujet |
| `dim_products` | 32 951 |
| `dim_sellers` | 3 095 |
| `dim_geography` | 19 016 (19 015 préfixes + *unknown*) |
| `dim_payment_type` | 6 (5 types + *unknown*) |
| `dim_order_status` | 9 (8 statuts + *unknown*) |
| `fact_sales` | **112 650** |
| `fact_payments` | **103 886** |
| `fact_orders` | **99 441** |

Et `dbt build` doit finir sur `PASS=147 WARN=0 ERROR=0 SKIP=0`.

---

# Partie 3 — Les fichiers, un par un, avec leur code

C'est la partie la plus longue. On suit l'ordre du parcours de la donnée (Partie 1), parce
que c'est l'ordre dans lequel il faut comprendre.

---

## 3.1 Les fichiers de configuration (la racine du projet)

### `Dockerfile`

**Rôle :** la recette de l'image Docker dans laquelle tourne Airflow.

```dockerfile
FROM astrocrpublic.azurecr.io/runtime:3.1-24-base

USER root
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl gnupg2 ca-certificates \
 && ACCEPT_EULA=Y apt-get install -y --no-install-recommends msodbcsql18 mssql-tools18 unixodbc
USER astro

RUN python -m venv dbt_venv \
 && dbt_venv/bin/pip install --no-cache-dir "dbt-sqlserver[pyodbc]>=1.10,<2.0"

COPY --chown=astro:0 requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY --chown=astro:0 . .
```

**Ligne par ligne :**

- `FROM ...` : l'image de départ. C'est l'image officielle d'Astronomer, avec Airflow 3.1
  déjà installé. La variante `-base` n'exécute rien automatiquement : c'est **nous** qui
  contrôlons l'ordre des étapes.
- `USER root` : on passe en administrateur du conteneur, parce qu'installer des paquets
  système l'exige.
- `apt-get install ... msodbcsql18` : le **pilote ODBC 18**, le traducteur entre Python et
  SQL Server. `mssql-tools18` fournit `sqlcmd`, l'outil en ligne de commande pour interroger
  SQL Server — utile pour vérifier depuis le conteneur.
- `USER astro` : on repasse en utilisateur normal. Bon réflexe de sécurité : ne pas tourner
  en root sans nécessité.
- `python -m venv dbt_venv` : on crée un **environnement virtuel** nommé `dbt_venv`. Un
  environnement virtuel est un dossier isolé contenant ses propres paquets Python. On isole
  dbt d'Airflow parce que les deux ont des dépendances qui se disputeraient les mêmes
  bibliothèques.
- `pip install "dbt-sqlserver[pyodbc]"` : dbt **pour SQL Server**, avec le support `pyodbc`.
  Ce dernier point est nécessaire depuis la version 1.12 : sans lui, chaque tâche dbt
  échouerait avec « the optional dependency `pyodbc` is not installed ».
- `COPY requirements.txt` puis `pip install` : les paquets Python d'Airflow (dont le
  provider Microsoft SQL Server, qui fait apparaître « Microsoft SQL Server » dans la liste
  des types de connexion).
- `COPY . .` : **tout le projet** entre dans l'image. C'est la dernière étape, et c'est
  volontaire — voir juste après.

**Pourquoi cet ordre ?** Docker construit une image **couche par couche** et met chaque
couche en cache. Si un fichier copié par une couche n'a pas changé, la couche est reprise du
cache. En mettant d'abord ce qui change rarement (le pilote ODBC, dbt), et en dernier ce qui
change souvent (ton code), on obtient : première construction longue (5 à 15 minutes), puis
redémarrages d'environ une minute.

### `requirements.txt`

**Rôle :** la liste des paquets Python installés dans Airflow.

```
apache-airflow-providers-microsoft-mssql
astronomer-cosmos>=1.10,<2.0
pyodbc>=5.1
pandas>=2.0
pyarrow>=14
sqlalchemy>=1.4
```

- `providers-microsoft-mssql` : le provider Airflow pour SQL Server. **Sans lui, le type de
  connexion « Microsoft SQL Server » n'existe pas** dans l'interface.
- `astronomer-cosmos` : transforme un projet dbt en DAG (utilisé par `dbt_olist.py`).
- `pyodbc` : le pilote Python vers ODBC (utilisé par dbt).
- `pandas` : lit les CSV et les Parquet en tableaux.
- `pyarrow` : le moteur qui sait lire le **Parquet** (pandas en a besoin pour ce format).
- `sqlalchemy` : une couche d'abstraction de base de données, dont Cosmos a besoin.

### `.env.example` et `.env`

**Rôle :** des **variables d'environnement** lues par Airflow au démarrage.

```bash
AIRFLOW__CORE__TEST_CONNECTION=Enabled
AIRFLOW__CORE__DAGBAG_IMPORT_TIMEOUT=180
AIRFLOW__DAG_PROCESSOR__DAGBAG_IMPORT_TIMEOUT=180
AIRFLOW__DAG_PROCESSOR__DAG_FILE_PROCESSOR_TIMEOUT=300
```

- `TEST_CONNECTION=Enabled` : affiche le bouton **Test** dans la page des connexions. Sans
  cette ligne, le bouton est grisé et l'on ne peut pas vérifier une connexion avant de la
  sauver.
- les trois `TIMEOUT` : combien de temps Airflow laisse à un fichier de DAG pour être lu.
  Cosmos lit tout le projet dbt à chaque lecture ; les 30 secondes par défaut ne suffisent
  pas. Le symptôme, quand c'est trop court, est `DagBag import timeout`.

`.env.example` est **versionné** (c'est le modèle). `.env` ne l'est pas (il peut contenir
des secrets) : on le crée avec `Copy-Item .env.example .env`.

Le fichier contient aussi des lignes **commentées** (précédées de `#`) :
`AIRFLOW_CONN_MSSQL_RAW=...`. Elles doivent **le rester**. Une connexion définie dans
`.env` **écrase** celle de l'interface et devient invisible dedans.

### `.gitignore` et `.dockerignore`

Deux fichiers différents, souvent confondus :

- `.gitignore` : ce que Git **ne versionne pas** — `.env`, `.venv/`, `__pycache__/`,
  `dags/dbt/olist/target/`, `dags/dbt/olist/dbt_packages/`.
- `.dockerignore` : ce que Docker **n'envoie pas dans l'image** — `.git`, `docs`,
  `*.pyc`, `.venv`. Utile pour la taille, et **indispensable** ici pour une raison précise :
  si un dossier `target/` ou `dbt_packages/` se trouvait dans `dags/`, Cosmos le lirait à
  chaque parsing et Airflow finirait par expirer.

### `docker-compose.override.yml`

**Rôle :** des réglages Docker qui complètent ceux d'Astro. Il ne contient presque que des
commentaires — et ce sont eux, la valeur.

Le fichier explique, preuve à l'appui, **pourquoi il ne faut PAS ajouter**
`extra_hosts: host.docker.internal:host-gateway`. Docker Desktop écrit déjà la bonne adresse
dans `/etc/hosts` du conteneur. Une entrée ajoutée à la main passe **avant** la bonne, et
`getent` renvoie la première : la connexion part alors vers une adresse IPv6 sans route, ou
vers une IP qui ne mène nulle part, et l'on obtient `HYT00 Login timeout expired`. Autrement
dit : la « correction » que l'on trouve partout sur Internet casse ce projet.

Il commente aussi le mapping de port 8081, qui sert à publier la documentation dbt mais
empêche `astro dev start` de démarrer quand le port est déjà pris.

### `.astro/config.yaml`

```yaml
project:
  name: olist-dw
```

Le nom du projet Astro. C'est ce nom qui apparaît dans les noms de conteneurs Docker.

---

## 3.2 Les fichiers SQL de `include/sql/raw/` (créés par Airflow)

### `orders.sql`

**Rôle :** créer `raw.orders` si elle n'existe pas. Exécuté par la tâche `create_table`.

```sql
IF OBJECT_ID(N'raw.orders', N'U') IS NULL
BEGIN
    CREATE TABLE raw.orders (
        record        NVARCHAR(4000),
        _source_file  NVARCHAR(260),
        _loaded_at    NVARCHAR(30)
    );
END;
```

**Ligne par ligne :**

- `IF OBJECT_ID(N'raw.orders', N'U') IS NULL` : « si la table n'existe pas encore ».
  `OBJECT_ID` renvoie l'identifiant interne d'un objet ; `N'U'` veut dire « de type table
  utilisateur » (`U` pour *user table*). `NULL` = elle n'existe pas. Le `N` devant la chaîne
  signifie « chaîne Unicode », nécessaire pour les noms accentués.
- `NVARCHAR(4000)` : une colonne de texte Unicode, jusqu'à 4 000 caractères. `NVARCHAR` et
  non `VARCHAR`, pour les accents portugais ; 4 000 parce que c'est la limite d'une chaîne
  indexable, largement suffisante pour un document de commande.
- `_source_file`, `_loaded_at` : les deux colonnes de traçabilité ajoutées par `loader.py`.

**Le choix de conception, à bien comprendre :** pour ce fichier, qui est un JSONL, on ne
crée **pas** une colonne par champ. On crée **une seule colonne `record`** qui contient le
document entier. L'aplatissement se fera en staging, avec `OPENJSON`. C'est le principe de
la couche `raw` : copie fidèle, aucune interprétation.

### `order_items.sql`

```sql
IF OBJECT_ID(N'raw.order_items', N'U') IS NULL
BEGIN
    CREATE TABLE raw.order_items (
        order_id             NVARCHAR(50),
        order_item_id        NVARCHAR(20),
        product_id           NVARCHAR(50),
        seller_id            NVARCHAR(50),
        shipping_limit_date  NVARCHAR(40),
        price                NVARCHAR(40),
        freight_value        NVARCHAR(40),
        _source_file         NVARCHAR(260),
        _loaded_at           NVARCHAR(30)
    );
END;
```

Ici, une colonne par champ, parce que la source est un **Parquet** : les colonnes existent
déjà dans le fichier. Mais remarque les types : `price` est un `NVARCHAR(40)`, **pas** un
`DECIMAL`. Dans `raw`, **tout est texte**, même les prix. La conversion se fera en staging.

Pourquoi 40 caractères pour un prix ? Parce que le Parquet donne des flottants, et qu'un
flottant écrit en texte peut être long (`58.899999999999999`). On prend de la marge ; le
typage propre viendra après.

### Les 7 autres fichiers `raw/*.sql`

Même principe, adapté à chaque fichier : `customers.sql`, `sellers.sql`, `products.sql`,
`category_translation.sql` (une colonne par champ, source CSV ou Parquet),
`payments.sql`, `reviews.sql`, `geolocation.sql` (une colonne `record`, source JSON ou
JSONL).

---

## 3.3 `include/olist_raw/loader.py` — le fichier central du TP2

**Rôle :** les fonctions fournies par le cours. On ne les modifie pas. Les neuf DAGs les
appellent. C'est ici que se trouve toute la mécanique d'accès aux données.

### `find_file`

```python
DATA_DIR = AIRFLOW_HOME / "include" / "data" / "olist"

def find_file(pattern: str) -> str:
    matches = sorted(DATA_DIR.glob(pattern))
    if not matches:
        raise FileNotFoundError(f"No file matching {pattern} in {DATA_DIR}")
    print(f"Found {matches[0].name} ({matches[0].stat().st_size / 1e6:.1f} MB)")
    return str(matches[0])
```

- `AIRFLOW_HOME` est une variable qui vaut `/usr/local/airflow` dans le conteneur. Donc
  `DATA_DIR` = `/usr/local/airflow/include/data/olist`. C'est **là** que les fichiers
  doivent être — et c'est pour cela qu'ils sont dans le dépôt, à cet endroit précis.
- `DATA_DIR.glob(pattern)` : cherche les fichiers dont le nom correspond au motif. Le motif
  `*olist_orders_dataset.*` accepte un préfixe (`*`) et n'importe quelle extension (`.*`).
  Surprenant mais voulu : le fichier peut s'appeler `olist_orders_dataset.jsonl` chez l'un
  et `1793_olist_orders_dataset.jsonl` chez un autre.
- `sorted(...)` : trie pour que le choix soit **déterministe** (toujours le même fichier,
  pas « au hasard selon l'ordre du disque »).
- `stat().st_size / 1e6` : la taille en mégaoctets, pour l'afficher dans le log.

**Le point essentiel :** cette fonction renvoie une **chaîne de caractères** (le chemin). Ce
n'est pas un détail — c'est le mécanisme des XCom dont on a parlé. Le chemin voyage de
`find` à `load_to_raw`.

### Les trois lecteurs

```python
def read_csv_as_is(path: str):
    import pandas as pd
    return pd.read_csv(path, dtype=str, encoding="utf-8-sig", keep_default_na=False)

def read_parquet_as_is(path: str):
    import pandas as pd
    df = pd.read_parquet(path)
    return df.apply(lambda col: col.map(lambda v: None if pd.isna(v) else str(v)))

def read_json_records(path: str):
    import json
    import pandas as pd
    with open(path, encoding="utf-8") as f:
        if path.lower().endswith(".jsonl"):
            records = [json.loads(line) for line in f if line.strip()]
        else:
            records = json.load(f)
    return pd.DataFrame({"record": [json.dumps(r, ensure_ascii=False) for r in records]})
```

**`read_csv_as_is`** — pour les CSV. Trois arguments à comprendre :
- `dtype=str` : **tout** est lu comme du texte. Même `40` devient la chaîne `'40'`. C'est le
  principe de `raw` (« tout en texte »), appliqué dès la lecture.
- `encoding="utf-8-sig"` : `utf-8` est l'encodage standard ; `-sig` gère en plus le **BOM**,
  ces trois octets invisibles que certains outils mettent au début d'un fichier. Sans ça, le
  premier nom de colonne deviendrait `"\ufeffproduct_id"` — et la colonne ne serait pas
  trouvée.
- `keep_default_na=False` : **ne pas** transformer automatiquement `'NA'`, `'N/A'` ou `''` en
  valeur manquante. Une cellule vide reste la chaîne vide `''`. Pourquoi ? Parce que `raw`
  doit refléter le fichier ; c'est staging qui décidera que `''` vaut `NULL`.

**`read_parquet_as_is`** — pour les Parquet. Le principe est le même (tout en texte), mais en
deux temps, à cause du typage :
- `pd.read_parquet(path)` charge avec les **vrais types** (entier, flottant, date) ;
- ensuite on convertit **chaque valeur en texte** : `str(v)`, et une valeur manquante
  (`pd.isna(v)`) devient `None`, c'est-à-dire `NULL` à l'insertion.

C'est ici que le `1037` du code postal est déjà « perdu » : le fichier disait `1037` depuis le
début, parce que c'était un entier. Staging le réparera.

**`read_json_records`** — pour JSON et JSONL. Un seul travail : produire **une colonne
`record`** contenant le document complet.
- `.endswith(".jsonl")` : si le fichier est du JSONL, on lit ligne par ligne ; sinon, on lit
  le fichier entier comme un tableau d'objets.
- `json.dumps(r, ensure_ascii=False)` : on **re-sérialise** l'objet en texte. `ensure_ascii=False`
  est important : sans lui, `"São Paulo"` deviendrait `"S\u00e3o Paulo"`, illisible et
  différent de la source.

### `write_raw` — l'insertion

C'est la fonction la plus technique du fichier. On la lit en trois blocs.

```python
def write_raw(df, table: str, path: str, batch_size: int = 1000) -> int:
    df = df.copy()
    df["_source_file"] = Path(path).name
    df["_loaded_at"] = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")
```

On ajoute les deux colonnes de traçabilité. `Path(path).name` extrait le nom du fichier
(`olist_orders_dataset.jsonl`), sans son dossier. `utc` : on stocke l'heure **UTC**, pas
l'heure locale, pour éviter les ambiguïtés.

```python
    hook = mssql_hook()
    table_cols = {r[0].lower() for r in hook.get_records(
        "SELECT name FROM sys.columns WHERE object_id = OBJECT_ID(%s)", parameters=(f"raw.{table}",))}
    if not table_cols:
        raise RuntimeError(f"raw.{table} does not exist: the task create_table must run first.")
    missing = [c for c in df.columns if c.lower() not in table_cols]
    if missing:
        raise RuntimeError(
            f"These columns of the file are missing in raw.{table}: {missing}. "
            f"Fix include/sql/raw/{table}.sql, then DROP TABLE raw.{table} in SSMS ...")
```

Ce bloc est un **garde-fou**, et il vaut la peine d'être compris : avant d'insérer, on demande
à SQL Server la liste des colonnes de la table, et on compare avec les colonnes du fichier. Si
une colonne du fichier n'existe pas dans la table, on s'arrête **avec un message utile**.

Pourquoi est-ce nécessaire ? Parce qu'un `CREATE TABLE ... IF NOT EXISTS` **ne modifie pas**
une table existante. Si tu corriges un `.sql` après une première exécution, la table reste
l'ancienne version, et l'insertion échouerait sur une erreur SQL obscure. Ce contrôle
transforme l'erreur obscure en message explicite : « la colonne X manque, corrige le fichier
et fais DROP TABLE ».

`sys.columns` est une vue système qui liste les colonnes ; `OBJECT_ID('raw.orders')` en
donne l'identifiant. La compréhension d'ensemble `{...}` construit un **ensemble** (une
collection sans doublon) — d'où `c.lower() not in table_cols`, une recherche rapide.

```python
    columns = ", ".join(f"[{c}]" for c in df.columns)
    one_row = "(" + ", ".join(["%s"] * len(df.columns)) + ")"
    rows = list(df.astype(object).where(df.notna(), None).itertuples(index=False, name=None))

    conn = hook.get_conn()
    try:
        cursor = conn.cursor()
        for start in range(0, len(rows), batch_size):
            batch = rows[start:start + batch_size]
            sql = f"INSERT INTO raw.[{table}] ({columns}) VALUES " + ", ".join([one_row] * len(batch))
            cursor.execute(sql, tuple(value for row in batch for value in row))
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()
```

- `columns` : la liste des noms de colonnes, entre crochets `[...]`. Les crochets sont une
  protection : un nom de colonne qui contient un espace ou un mot réservé ne casse pas la
  requête.
- `one_row` : la forme d'une ligne dans un `INSERT`, c'est-à-dire `(%s, %s, %s, ...)`. Le
  `%s` est un **paramètre** : on ne colle pas les valeurs dans le texte SQL, on les passe à
  part. C'est à la fois plus sûr (pas d'injection SQL) et plus rapide.
- `rows` : le tableau pandas transformé en liste de tuples, avec les valeurs manquantes
  remplacées par `None` (`where(df.notna(), None)` = « là où ce n'est pas manquant, garde,
  sinon mets None »). `itertuples(..., name=None)` donne un tuple par ligne, sans l'index.
- la boucle `for start in range(0, len(rows), batch_size)` : avance de 1 000 en 1 000.
  `rows[start:start + batch_size]` découpe le paquet. On construit alors `INSERT ... VALUES (...), (...), ...`
  avec 1 000 groupes de valeurs — le maximum accepté par SQL Server.
- `conn.commit()` **une seule fois, à la fin** : tout réussit ou rien n'est gardé. C'est ce
  qui garantit qu'un chargement interrompu ne laisse pas une table à moitié remplie.
- `except: conn.rollback(); raise` : en cas d'erreur, on annule et on relance l'exception
  (pour qu'Airflow marque la tâche en échec). `finally: conn.close()` : on ferme la connexion
  dans tous les cas.

### `count_rows` et `raw_asset`

```python
def count_rows(table: str) -> int:
    return mssql_hook().get_first(f"SELECT COUNT(*) FROM raw.[{table}]")[0]

def raw_asset(table: str):
    try:
        from airflow.sdk import Asset
    except ImportError:
        from airflow.datasets import Dataset as Asset
    return Asset(f"olistdw://raw/{table}")
```

- `count_rows` : `COUNT(*)` renvoie une ligne et une colonne ; `get_first(...)` renvoie le
  premier enregistrement ; `[0]` en extrait la valeur. Résultat : un entier.
- `raw_asset` : fabrique l'objet **Asset** nommé `olistdw://raw/orders`. Le `try/except`
  gère les deux versions d'Airflow : en Airflow 3 l'objet s'appelle `Asset`, en Airflow 2 il
  s'appelait `Dataset` (on l'importe sous le nom `Asset` pour que le reste du code soit
  identique).

### `diagnose.py` et `get_connection` / `odbc_string`

`diagnose.py` est la version en ligne de commande du DAG `test_sql_connection` : il exécute
les mêmes sept contrôles et affiche, pour chaque échec, **les corrections possibles**.

```python
def odbc_string(conn) -> str:
    password = (conn.password or "").replace("}", "}}")
    return (
        f"DRIVER={{{DRIVER}}};"
        f"SERVER={conn.host},{conn.port or 1433};DATABASE={conn.schema};"
        f"UID={conn.login};PWD={{{password}}};"
        "Encrypt=yes;TrustServerCertificate=yes;Connection Timeout=10;"
    )
```

C'est une **chaîne de connexion ODBC** : le texte que le pilote ODBC comprend. On la lit
morceau par morceau :
- `DRIVER={ODBC Driver 18 for SQL Server}` : quel pilote utiliser ;
- `SERVER=host,port` : où est la base ;
- `DATABASE=...` : quelle base ;
- `UID=` / `PWD=` : le login et le mot de passe ;
- `Encrypt=yes;TrustServerCertificate=yes` : chiffrer la connexion, **mais** accepter le
  certificat auto-signé de SQL Server Express. Sans cette seconde option, on obtiendrait
  « SSL / certificate verify failed » en local ;
- `Connection Timeout=10` : abandonner après 10 secondes (au lieu d'attendre indéfiniment).

Le `.replace("}", "}}")` est une subtilité : dans une chaîne de connexion ODBC, une accolade
fermante dans un mot de passe doit être doublée. Sans ça, un mot de passe contenant `}`
casserait la connexion.

---

## 3.4 Les neuf DAGs de chargement

### `dags/load_raw_orders.py` — le DAG de référence

C'est le fichier que le cours fournit en exemple, et que les huit autres imitent. On le lit
en entier.

**Les imports**

```python
from datetime import datetime
from airflow.providers.common.sql.operators.sql import SQLExecuteQueryOperator

try:  # Airflow 3
    from airflow.sdk import dag, task
except ImportError:  # Airflow 2
    from airflow.decorators import dag, task

from include.olist_raw.loader import CONN_ID, SQL_DIR, count_rows, raw_asset, find_file, read_json_records, write_raw
```

- `datetime` : pour la date de départ du DAG, un champ obligatoire.
- `SQLExecuteQueryOperator` : l'**opérateur** qui exécute du SQL (vu en 0.5).
- `dag` et `task` : les **décorateurs**. Un décorateur est une fonction qui transforme la
  fonction qui la suit. `@dag` transforme une fonction Python en DAG Airflow ; `@task`
  transforme une fonction en tâche. Le `try/except` gère les deux versions d'Airflow.
- le dernier import prend sept objets dans `loader.py` — on connaît maintenant chacun d'eux.

**Les deux constantes**

```python
TABLE = "orders"
FILE_PATTERN = "*olist_orders_dataset.*"
```

Tout le DAG tourne autour de ces deux lignes. Changer de table = changer ces deux valeurs et
le lecteur. C'est pour cela que les neuf DAGs se ressemblent autant.

**La décoration du DAG**

```python
@dag(
    dag_id="load_raw_orders",
    start_date=datetime(2025, 1, 1),
    schedule=None,
    catchup=False,
    template_searchpath=[str(SQL_DIR)],
    tags=["olist", "raw", "jsonl"],
)
def load_raw_orders():
```

- `dag_id` : le nom affiché dans l'interface. Convention : `load_raw_<table>`.
- `start_date` : **obligatoire**, même sans planification. C'est la date à partir de laquelle
  Airflow « sait » que le DAG existe. On met une date passée.
- `schedule=None` : **pas de déclenchement automatique**. On le lance à la main (bouton ▶).
  C'est la réponse à la question 8 du TP2.
- `catchup=False` : ne rattrape pas les exécutions manquées depuis `start_date`. Sans ça,
  Airflow lancerait des dizaines d'exécutions rétroactives.
- `template_searchpath=[str(SQL_DIR)]` : dit à Airflow **où chercher les fichiers `.sql`**
  référencés par les opérateurs. `SQL_DIR` est l'`include` du projet. Sans cette ligne,
  `sql="sql/raw/orders.sql"` échouerait.
- `tags` : des étiquettes, pour filtrer dans l'interface.

**Les cinq tâches**

```python
    @task
    def find() -> str:
        return find_file(FILE_PATTERN)
```

La tâche `find` appelle la fonction du loader. Le `-> str` est une **annotation de type** :
elle documente que la fonction renvoie une chaîne. Airflow s'en sert pour savoir quoi
transmettre.

```python
    create_table = SQLExecuteQueryOperator(
        task_id="create_table",
        conn_id=CONN_ID,
        sql="sql/raw/orders.sql",
    )
```

Un opérateur, pas une fonction. `conn_id=CONN_ID` = la connexion `mssql_raw`. `sql=` reçoit
une chaîne qui **finit par `.sql`** : c'est le signal qui dit à l'opérateur « ne l'exécute
pas comme une requête, **lis le fichier** ». C'est pour cela que `template_searchpath` était
nécessaire.

```python
    truncate_table = SQLExecuteQueryOperator(
        task_id="truncate_table",
        conn_id=CONN_ID,
        sql="TRUNCATE TABLE raw.orders;",
    )
```

Ici `sql=` reçoit une **vraie requête** (elle ne finit pas par `.sql`), donc elle est exécutée
directement. `TRUNCATE TABLE` vide la table en une opération, bien plus vite qu'un `DELETE`.

```python
    @task
    def load_to_raw(path: str) -> int:
        df = read_json_records(path)
        return write_raw(df, TABLE, path)
```

- `path: str` : la tâche **reçoit** le chemin produit par `find`. Airflow relie
  automatiquement la tâche `find` à celle-ci parce que le nom du paramètre correspond à la
  valeur qu'elle a renvoyée. C'est le XCom, en pratique.
- `read_json_records(path)` : le lecteur qui correspond au format **JSONL**.
- `write_raw(...)` : insère et renvoie le nombre de lignes. Ce nombre part à son tour vers
  `check_rows`.

```python
    @task(outlets=[raw_asset(TABLE)])
    def check_rows(rows_written: int) -> None:
        rows_in_db = count_rows(TABLE)
        print(f"written: {rows_written:,} | in raw.{TABLE}: {rows_in_db:,}")
        if rows_in_db != rows_written:
            raise ValueError("Row counts differ")
```

- `outlets=[raw_asset(TABLE)]` : **c'est la ligne qui déclenche tout le reste**. Quand cette
  tâche réussit, Airflow enregistre que l'Asset `olistdw://raw/orders` a été rafraîchi. Quand
  les neuf l'ont été, `dbt_olist` démarre (étape E).
- `rows_written` : le nombre reçu de `load_to_raw`.
- `count_rows(TABLE)` : on redemande à la base combien de lignes elle contient réellement.
- `raise ValueError(...)` : **lever une exception**, c'est-à-dire provoquer volontairement
  une erreur pour que la tâche soit marquée en échec. Une tâche Airflow réussit si elle ne
  lève pas d'exception. Donc on compare les deux nombres, et si ça ne colle pas, on échoue.
- `f"{rows_written:,}"` : le `:,` insère des séparateurs de milliers (`99,441`), pour lire
  les logs plus facilement.

**Les dépendances** — la partie la plus déroutante du fichier :

```python
    path = find()
    rows = load_to_raw(path)
    path >> create_table >> truncate_table >> rows
    check_rows(rows)
```

Lis-la comme ceci :
- on **appelle** `find()`, ce qui crée la tâche et renvoie la valeur `path` ;
- on appelle `load_to_raw(path)`, ce qui crée la tâche `load_to_raw` **et la lie à `find`**
  (parce qu'elle consomme la valeur `path`) ;
- `path >> create_table >> truncate_table >> rows` : l'opérateur `>>` veut dire « puis ».
  La valeur `path` sert d'**ancre** : on enchaîne `create_table` après `find`,
  `truncate_table` après `create_table`, `load_to_raw` après `truncate_table` ;
- `check_rows(rows)` lie la dernière tâche à `load_to_raw`.

Résultat, le graphe attendu :

```
find → create_table → truncate_table → load_to_raw → check_rows
```

Cet ordre est la **signature** du DAG de référence : le professeur l'impose, et les huit
autres DAGs doivent avoir exactement le même. C'est aussi vérifiable dans l'interface, en
vue *Graph* : cinq boîtes, quatre flèches, aucune croisée.

**Pourquoi `load_to_raw` est déclaré avant d'être enchaîné ?** Parce que Python exécute le
corps de haut en bas : il faut créer la tâche avant de pouvoir la placer dans la chaîne. La
dernière ligne, `load_raw_orders()`, appelle la fonction décorée : c'est ce qui **construit**
le DAG. Sans elle, Airflow ne verrait rien.

### Les huit autres DAGs

Ils sont copiés de celui-ci. La seule chose qui change est le **lecteur**, selon le format :

| DAG | Lecteur | Pourquoi |
|---|---|---|
| `load_raw_orders` | `read_json_records` | JSONL |
| `load_raw_payments` | `read_json_records` | JSON |
| `load_raw_reviews` | `read_json_records` | JSON |
| `load_raw_order_items` | `read_parquet_as_is` | Parquet |
| `load_raw_customers` | `read_parquet_as_is` | Parquet |
| `load_raw_geolocation` | `read_parquet_as_is` | Parquet |
| `load_raw_products` | `read_csv_as_is` | CSV |
| `load_raw_sellers` | `read_csv_as_is` | CSV |
| `load_raw_category_translation` | `read_csv_as_is` | CSV |

`TABLE` et `FILE_PATTERN` changent aussi. `FILE_PATTERN` pour la traduction est un peu
différent, parce que le fichier ne commence pas par `olist_` :
`"*product_category_name_translation.*"`.

### `dags/run_all_raw_loads.py` — le mini-défi

**Rôle :** lancer les neuf chargements et ne réussir que si les neuf réussissent.

```python
    with TaskGroup(group_id="load_all") as load_all:
        for table in TABLES:
            TriggerDagRunOperator(
                task_id=f"load_raw_{table}",
                trigger_dag_id=f"load_raw_{table}",
                wait_for_completion=True,
                poke_interval=10,
                failed_states=["failed"],
            )
```

- `TaskGroup` : un **groupe** de tâches, pour ranger l'interface. Il ne crée pas de
  dépendance : c'est purement visuel.
- `for table in TABLES:` : on crée neuf tâches **identiques à une variable près**. C'est là
  que l'on voit l'intérêt de la liste `TABLES`.
- `TriggerDagRunOperator` : l'opérateur qui **déclenche un autre DAG**.
- `wait_for_completion=True` : la tâche ne se termine pas avant que le DAG déclenché soit
  fini. C'est ce qui donne le « ne réussit que si les neuf réussissent ».
- `failed_states=["failed"]` : si le DAG déclenché échoue, cette tâche échoue.
- **aucun `>>` entre les neuf** : c'est délibéré. Sans flèche, elles sont **indépendantes**,
  donc Airflow les lance **en parallèle**. C'est la réponse justifiée du mini-défi.

```python
    @task(trigger_rule="all_done")
    def all_done() -> None:
        print("run_all_raw_loads finished: see the nine branches of the load_all group.")

    load_all >> all_done()
```

`trigger_rule="all_done"` : cette tâche s'exécute quand toutes les précédentes sont
terminées, **qu'elles aient réussi ou échoué**. C'est une tâche de résumé, pas de contrôle.

### `dags/test_sql_connection.py` — le diagnostic

**Rôle :** sept tâches, chacune testant un maillon.

```python
    @task
    def login():
        d.check_login(d.get_connection()).close()

    @task
    def permissions():
        d.check_permissions(d.check_login(d.get_connection()))

    connection() >> odbc_driver() >> dns() >> tcp_port() >> login() >> hook() >> permissions()
```

Chaque fonction appelle une fonction de `diagnose.py`. La chaîne `>>` impose l'**ordre** et
c'est le point clé : si la tâche `dns` échoue, les suivantes ne sont pas exécutées, et l'on
sait que la cause est **avant** le login.

Le `.close()` ferme la connexion ouverte par `check_login` — sinon elle resterait occupée.

### `dags/dbt_olist.py` — le pont entre Airflow et dbt

**Rôle :** exécuter tout le projet dbt depuis Airflow, avec un groupe `run` → `test` par
modèle.

```python
profile_config = ProfileConfig(
    profile_name="olist",
    target_name="airflow",
    profile_mapping=StandardSQLServerAuth(
        conn_id="mssql_dbt",
        profile_args={
            "database": "OlistDW",
            "schema": "staging",
            "driver": "ODBC Driver 18 for SQL Server",
            "encrypt": True,
            "trust_cert": True,
        },
    ),
)
```

- `ProfileConfig` : Cosmos a besoin de savoir quel profil dbt utiliser. Or il n'y a **pas**
  de fichier de profil pour ce cas : les identifiants viennent de la **connexion Airflow**.
- `StandardSQLServerAuth(conn_id="mssql_dbt", ...)` : Cosmos prend l'hôte, le port, le login
  et le mot de passe **dans la connexion** `mssql_dbt`, et complète avec ce qui manque
  (base, schéma par défaut, pilote). C'est pour cela que le champ **Extra** de la connexion
  doit rester vide : tout ce qu'il faudrait y mettre est déjà ici.
- `target_name="airflow"` : le nom de la cible, imposé par Cosmos pour cette construction.

```python
dbt_olist = DbtDag(
    dag_id="dbt_olist",
    schedule=[raw_asset(t) for t in TABLES],
    ...
    render_config=RenderConfig(test_behavior=TestBehavior.AFTER_EACH),
)
```

- `schedule=[raw_asset(t) for t in TABLES]` : une liste de **neuf Assets**. Le DAG démarre
  quand **les neuf** ont été rafraîchis. C'est l'étape E, en une ligne.
- `DBT_EXECUTABLE` pointe vers `/usr/local/airflow/dbt_venv/bin/dbt` : le dbt installé dans
  son environnement virtuel par le `Dockerfile`.
- `TestBehavior.AFTER_EACH` : après chaque modèle, exécuter ses tests. C'est la réponse à la
  question 17 : au lieu de tout construire puis tout tester (période pendant laquelle les
  tables sont fausses), on teste au fur et à mesure.

---

## 3.5 Le projet dbt : `dags/dbt/olist/`

### `dbt_project.yml`

```yaml
name: olist
version: "1.0.0"
config-version: 2
profile: olist

model-paths: ["models"]
macro-paths: ["macros"]
test-paths: ["tests"]
snapshot-paths: ["snapshots"]
target-path: "target"
clean-targets: ["target", "dbt_packages"]

models:
  olist:
    staging:
      +schema: staging
      +materialized: view
    intermediate:
      +schema: staging
      +materialized: view
    marts:
      +schema: marts
      +materialized: table
```

- `name` / `profile` : le nom du projet, et le nom du profil à chercher dans `profiles.yml`.
- `model-paths` etc. : où sont les dossiers. Ce sont les conventions par défaut, écrites
  explicitement.
- `models: olist: staging: +schema: staging` : cette hiérarchie **suit les dossiers**. Le
  bloc `staging` s'applique à tout ce qui est dans `models/staging/`.
- `+schema` : le préfixe `+` signifie « configuration à appliquer aux modèles enfants ».
  Sans elle, dbt nommerait le schéma `staging_staging` (il préfixe par le schéma du profil).
  La macro `generate_schema_name` corrige cela, mais on déclare quand même l'intention.
- `+materialized: view` / `table` : vue pour staging (toujours frais, pas de stockage), table
  pour marts (lues souvent, on veut la vitesse). C'est exactement le tableau du TP3 partie 1.

### `profiles.yml`

```yaml
olist:
  target: dev
  outputs:
    dev:
      type: sqlserver
      driver: "ODBC Driver 18 for SQL Server"
      server: "{{ env_var('MSSQL_SERVER', 'localhost') }}"
      port: "{{ env_var('MSSQL_PORT', '1433') | as_number }}"
      database: OlistDW
      schema: staging
      user: "{{ env_var('DBT_USER', 'olist_dbt_login') }}"
      password: "{{ env_var('DBT_PASSWORD') }}"
      encrypt: true
      trust_cert: true
      threads: 4
    docker:
      ...
      server: host.docker.internal
```

- Deux **cibles** (*targets*) : `dev` pour dbt lancé sur Windows, `docker` pour dbt lancé
  dans le conteneur. On choisit avec `--target docker`.
- `env_var('DBT_PASSWORD')` : lit une **variable d'environnement**. Si elle n'existe pas, dbt
  s'arrête — c'est voulu : **aucun mot de passe n'est écrit dans le fichier**. `env_var`
  accepte un deuxième argument comme valeur par défaut (`'localhost'` pour le serveur).
- `| as_number` : un filtre Jinja qui convertit le texte `"1433"` en nombre `1433`.
- `threads: 4` : dbt exécute jusqu'à 4 modèles en parallèle.
- `trust_cert: true` : accepter le certificat auto-signé, comme `TrustServerCertificate` en
  ODBC (même raison).

**Différence avec `dbt_project.yml`**, qui est la question 1 du TP3 : `dbt_project.yml` décrit
**ce qu'est** le projet (structure, matérialisations) et se versionne. `profiles.yml` décrit
**où se connecter** — il contient des identifiants, donc il est rangé à part.

### `packages.yml`

```yaml
packages:
  - package: dbt-labs/dbt_utils
    version: [">=1.1.0", "<2.0.0"]
```

Une **dépendance externe** : `dbt_utils` est un paquet de macros écrit par dbt Labs. On
l'installe avec `dbt deps`. On l'utilise ici pour deux tests génériques très utiles :
`unique_combination_of_columns` (une combinaison de colonnes est unique) et `accepted_range`
(une valeur est dans un intervalle). La contrainte de version évite une mise à jour surprise.

### `macros/casting.sql` — les fonctions de nettoyage

**Rôle :** six petites fonctions réutilisées par tous les modèles de staging.

```jinja
{% macro to_int(col) -%}
TRY_CAST(TRY_CAST(NULLIF(TRIM({{ col }}), '') AS FLOAT) AS INT)
{%- endmacro %}
```

Ce n'est pas du Python : c'est du **Jinja**, le langage de gabarit de dbt. `{% macro ... %}`
déclare une fonction. `{{ col }}` insère son argument. `-%}` supprime le retour à la ligne
qui suit (pour que le SQL généré reste lisible).

Décomposons le SQL produit, du plus interne au plus externe :
- `TRIM(col)` : enlève les espaces au début et à la fin ;
- `NULLIF(..., '')` : si le résultat vaut la chaîne vide, renvoie `NULL` (on transforme
  « vide » en « rien ») ;
- `TRY_CAST(... AS FLOAT)` : convertit en nombre à virgule. `TRY_` signifie « si ça échoue,
  renvoie `NULL` au lieu de provoquer une erreur » — c'est la réponse à la question 6 du TP3 ;
- `TRY_CAST(... AS INT)` : on arrondit vers un entier. **Passer par FLOAT d'abord** est
  nécessaire parce que JSON et Parquet donnent parfois `40.0`, `'40.0'` ou `'1.2e-05'` : un
  `CAST` direct en `INT` échouerait, `FLOAT` les accepte tous.

```jinja
{% macro to_money(col) -%}
CAST(ROUND(TRY_CAST(NULLIF(TRIM({{ col }}), '') AS FLOAT), 2) AS DECIMAL(12, 2))
{%- endmacro %}
```

Même principe, mais pour l'argent : on convertit en `FLOAT`, on **arrondit à 2 décimales**
(`ROUND(..., 2)`), puis on convertit en `DECIMAL(12, 2)`.

Pourquoi `DECIMAL` et pas rester en `FLOAT` ? Parce que `FLOAT` est un nombre binaire : `0,1`
n'y est pas représentable exactement, et sur des millions de lignes la somme **dérive**
(`13 591 643,70` peut devenir `13 591 643,699999`). `DECIMAL(12,2)` est un nombre **exact** à
12 chiffres dont 2 après la virgule. C'est la réponse à la question 7.

```jinja
{% macro to_ts(col) -%}
TRY_CAST(NULLIF(TRIM({{ col }}), '') AS DATETIME2(0))
{%- endmacro %}
```

Pour les dates : en `DATETIME2(0)`, c'est-à-dire une date-heure avec **0 décimale de
seconde**. Pourquoi zéro ? Parce que les sources ne descendent pas sous la seconde, et que
garder des microsecondes ne sert à rien tout en alourdissant les index.

```jinja
{% macro zip5(col) -%}
RIGHT('00000' + CAST(TRY_CAST(TRY_CAST(NULLIF(TRIM({{ col }}), '') AS FLOAT) AS INT) AS VARCHAR(10)), 5)
{%- endmacro %}
```

But : `1037` doit redevenir `01037`. La technique est astucieuse :
1. on obtient l'entier (`1037`), comme dans `to_int` ;
2. on le convertit en texte : `'1037'` ;
3. on **colle `'00000'` devant** : `'000001037'` ;
4. on garde les **5 caractères de droite** (`RIGHT(..., 5)`) : `'01037'`.

C'est plus robuste qu'une comparaison de longueur : ça marche pour `1037` comme pour `37`.

```jinja
{% macro date_key(col) -%}
COALESCE(CAST(CONVERT(CHAR(8), {{ col }}, 112) AS INT), -1)
{%- endmacro %}
```

But : transformer une date en une **clé de date** entière, au format `AAAAMMJJ`.
`CONVERT(CHAR(8), date, 112)` : le style `112` est le format ISO sans tirets, donc le
2026-03-15 devient `'20260315'`. On le convertit en entier, on obtient `20260315`.
`COALESCE(..., -1)` : si la date est `NULL`, on met **`-1`** — c'est le membre *unknown*
dont on a parlé. C'est ainsi qu'aucune ligne ne se perd.

```jinja
{% macro clean_text(col) -%}
NULLIF(TRIM({{ col }}), '')
{%- endmacro %}
```

La plus simple, et la plus utilisée : enlever les espaces, et transformer le vide en `NULL`.

### `macros/surrogate_key.sql` — la clé de substitution

```jinja
{% macro surrogate_key(columns) -%}
CONVERT(CHAR(32), HASHBYTES('MD5', CONCAT_WS('|',
    {%- for col in columns %}
    COALESCE(CAST({{ col }} AS NVARCHAR(4000)), N'_null_'),
    {%- endfor %}
    N'')), 2)
{%- endmacro %}
```

- `HASHBYTES('MD5', ...)` : calcule une **empreinte** MD5 d'un texte. Une empreinte est une
  suite de 32 caractères qui dépend entièrement du texte d'entrée : le même texte donne
  toujours la même empreinte, et un texte différent donne une empreinte différente.
- `CONCAT_WS('|', ...)` : concatène les valeurs avec `|` comme séparateur. Le séparateur
  évite la collision entre `("ab", "c")` et `("a", "bc")`.
- `COALESCE(..., N'_null_')` : remplace `NULL` par un texte, parce que `NULL` rendrait
  l'empreinte `NULL`.
- `CONVERT(CHAR(32), ..., 2)` : transforme les octets de l'empreinte en 32 caractères
  hexadécimaux.

**Pourquoi une empreinte plutôt qu'un compteur (`IDENTITY`) ?** Trois raisons :
1. un compteur dépend de l'ordre d'insertion : reconstruire la table change les numéros, et
   toutes les clés étrangères des faits deviennent fausses ;
2. l'empreinte est **stable** : le même produit a la même clé dans dix ans ;
3. elle est calculable sans interroger la base.

Et **pourquoi pas la clé naturelle directement** ? Parce qu'elle peut changer de forme
(longueur, casse, format) et parce qu'elle est souvent longue. La question 8 du TP3 demande
exactement cette justification.

### `macros/generate_schema_name.sql`

```jinja
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
```

dbt a une macro **du même nom** par défaut, et il utilise la nôtre à la place : c'est un
*mécanisme de surcharge*.

Le comportement par défaut de dbt est de **préfixer** : un modèle dans le schéma `marts`
devient `staging_marts` (schéma du profil + schéma du modèle). Ce n'est pas ce qu'on veut :
le sujet demande `marts`, tout court. La macro dit donc : « si un schéma est demandé,
utilise-le tel quel ». C'est la réponse à la question 3.

### `models/staging/_sources.yml`

**Rôle :** déclarer les neuf tables `raw` pour pouvoir les référencer par
`{{ source('olist', 'orders') }}`.

```yaml
version: 2

sources:
  - name: olist
    database: OlistDW
    schema: raw
    tables:
      - name: orders
        description: >
          From JSONL. 99,441 rows, one per order. Columns: record ...
        columns:
          - name: record
            data_tests: [not_null]
```

- `database` + `schema` : la localisation réelle. `raw` = le schéma, `OlistDW` = la base.
- `tables:` : la liste. Un `{{ source('olist', 'orders') }}` se lit « la table `orders` de
  la source `olist` », et dbt génère `OlistDW.raw.orders`.
- `description` : la **documentation**, affichée par `dbt docs`. Le `>` en YAML permet
  d'écrire un texte sur plusieurs lignes.
- `data_tests: [not_null]` : on peut tester une source aussi. Ici, `record` ne doit jamais
  être vide.

**Pourquoi déclarer les sources au lieu d'écrire `raw.orders` en dur ?** Parce que dbt peut
alors dessiner le lignage complet (source → staging → marts), et parce qu'un changement de
nom se fait à un seul endroit.

### `models/staging/stg_orders.sql` — le modèle de référence

C'est le fichier que le cours fournit. On le lit en trois temps, comme son commentaire
l'annonce : **aplatir, nettoyer, typer**.

```sql
with source as (

    select record
    from {{ source('olist', 'orders') }}

),
```

`with ... as (...)` définit un **bloc intermédiaire** nommé. C'est une **CTE** (*common table
expression*) : une sous-requête nommée, qu'on peut réutiliser plus bas. C'est la façon de
rendre du SQL lisible : chaque bloc fait une chose.

```sql
flattened as (

    select j.*
    from source
    cross apply openjson(source.record) with (
        order_id                        nvarchar(50)  '$.order_id',
        customer_id                     nvarchar(50)  '$.customer_id',
        order_status                    nvarchar(50)  '$.order_status',
        ...
    ) as j

)
```

C'est le cœur du traitement des JSON :
- `OPENJSON(texte)` : transforme un document JSON en **lignes de paires (clé, valeur)**.
  C'est une fonction de SQL Server, pas de dbt.
- `WITH (...)` : au lieu de recevoir ces paires, on **déclare les colonnes** qu'on veut, avec
  leur type et le **chemin** JSON. `'$.order_id'` veut dire « le champ `order_id` à la racine
  du document ». Le `$` représente la racine.
- `CROSS APPLY` : applique `OPENJSON` **à chaque ligne** de `source`. C'est ce qui garantit
  qu'un document donne exactement **une** ligne de résultat (question 4 du TP3). Un
  `APPLY` ressemble à une jointure, mais il peut appeler une fonction qui dépend de la ligne
  — ce qu'un `JOIN` ne peut pas faire.
- `as j` : l'alias de la table virtuelle produite.

```sql
select
    {{ clean_text('order_id') }}                    as order_id,
    {{ clean_text('customer_id') }}                 as customer_id,
    lower({{ clean_text('order_status') }})         as order_status,
    {{ to_ts('order_purchase_timestamp') }}         as purchased_at,
    ...
from flattened
```

Le nettoyage et le typage proprement dits. Deux détails :
- `lower(...)` sur `order_status` : on normalise la casse. `"Delivered"` et `"delivered"`
  doivent être la même valeur, sinon un `GROUP BY` les sépare.
- les noms changent : `order_purchase_timestamp` devient `purchased_at`, plus court et plus
  clair pour la suite. **Renommer fait partie du nettoyage** (le TP3 dit : « rename, type,
  clean »).

### `models/staging/stg_products.sql`

Même structure, sur un CSV. Deux choses à remarquer :

```sql
    {{ to_int('product_name_lenght') }}                 as name_length,
    {{ to_int('product_description_lenght') }}          as description_length,
```

On lit la colonne mal orthographiée (`lenght`) et on écrit un nom correct (`name_length`).
La faute de la source est **contenue** dans ce fichier : tout le reste du projet utilise le
bon nom.

```sql
from source
where {{ clean_text('product_id') }} is not null
```

Le `where` élimine les lignes sans clé : une ligne sans identifiant ne peut pas être reliée à
quoi que ce soit. On le retrouve dans presque tous les modèles de staging.

### `models/staging/stg_customers.sql`

```sql
    {{ zip5('customer_zip_code_prefix') }}              as zip_code_prefix,
    lower({{ clean_text('customer_city') }})            as city,
    upper({{ clean_text('customer_state') }})           as state,
```

- `zip5` : le code postal tronqué est réparé.
- `lower` sur la ville, `upper` sur l'état : ce sont des conventions. L'état brésilien
  s'écrit `SP`, en majuscules ; les villes se comparent mieux en minuscules.

### `models/staging/stg_geolocation.sql` — la seule table du staging

```sql
{{ config(materialized='table') }}

...

select
    zip_code_prefix,
    cast(round(avg(lat), 6) as decimal(10, 6))  as lat,
    cast(round(avg(lng), 6) as decimal(10, 6))  as lng,
    max(city)                                   as city,
    max(state)                                  as state
from typed
group by zip_code_prefix
```

- `{{ config(materialized='table') }}` : **l'exception** de la couche staging. Une ligne de
  configuration locale, qui surcharge `dbt_project.yml` pour ce seul modèle.
- `group by zip_code_prefix` : on passe de **1 000 163 lignes à 19 015**, une par préfixe
  postal. Les 261 831 doublons exacts disparaissent d'eux-mêmes (même préfixe = même groupe).
- `avg(lat)`, `avg(lng)` : on **moyenne** les coordonnées de tous les points du préfixe. On
  perd le détail (question 11), mais on gagne une dimension utilisable.
- `max(city)` / `max(state)` : quand plusieurs villes partagent un préfixe, on en garde une.
  `max` sur du texte = la dernière dans l'ordre alphabétique. Ce n'est pas « la bonne » : on
  choisit une règle **déterministe** pour que le résultat soit reproductible.

**Pourquoi une table ici ?** Parce que ce `GROUP BY` porte sur un million de lignes. En vue,
il serait **rejoué à chaque lecture**, et `dim_customers`, `dim_sellers`, `dim_geography`
l'appellent tous les trois. En table, il est calculé **une fois par `dbt build`**.

### `models/intermediate/int_order_reviews.sql`

**Rôle :** passer de 99 224 avis à **un seul avis par commande**.

```sql
ranked as (

    select
        *,
        row_number() over (
            partition by order_id
            order by review_created_at desc, review_id desc
        ) as rn
    from reviews

)

select ... from ranked where rn = 1
```

- `row_number() over (...)` : une **fonction de fenêtre**. Elle numérote les lignes, mais au
  lieu d'une seule série de 1 à N, elle recommence à 1 pour chaque groupe défini par
  `partition by`.
- `partition by order_id` : un compteur **par commande**.
- `order by review_created_at desc, review_id desc` : dans chaque commande, on numérote en
  partant du plus récent. Le `review_id` sert d'**arbitre** en cas d'égalité de date, pour que
  le résultat soit toujours le même (« tie-break déterministe »).
- `where rn = 1` : on ne garde que le numéro 1, c'est-à-dire l'avis le plus récent de chaque
  commande.

C'est la technique « une ligne par clé métier », à distinguer de la suppression des doublons
**exacts** (question 5) : ici on **choisit** une ligne parmi plusieurs, qui ne sont pas
identiques.

### `models/intermediate/int_order_payments.sql`

**Rôle :** passer de « une ligne par paiement » à « une ligne par commande ».

```sql
select
    order_id,
    cast(sum(payment_value) as decimal(12, 2))  as payment_total,
    count(*)                                    as payment_count,
    max(payment_installments)                   as payment_installments_max
from payments
group by order_id
```

- `group by order_id` : une ligne de sortie par commande, quel que soit le nombre de
  paiements.
- `sum` : le total payé (une commande peut être payée en trois fois).
- `count(*)` : combien de paiements.
- `max(payment_installments)` : le plus grand nombre de mensualités.

C'est un **changement de grain** assumé, et c'est le bon endroit pour le faire : on agrège
**avant** d'entrer dans une table de faits, jamais dedans. Agréger après une jointure, c'est
le fan-out.

### `models/intermediate/int_orders_enriched.sql`

**Rôle :** réunir, pour une commande, tout ce qu'il faut aux dimensions et à `fact_orders`.

```sql
lines as (

    select
        order_id,
        sum(price)          as sales_amount,
        sum(total_value)    as sales_amount_with_freight,
        count(*)            as item_count,
        sum(freight_value)  as freight_amount
    from {{ ref('stg_order_items') }}
    where order_id is not null
    group by order_id

),
```

C'est le bloc le plus important du fichier : il résume les lignes de commande **par
commande**. Une ligne en entrée, une ligne en sortie : **pas de fan-out**. C'est ce qui permet
à `fact_orders` de porter `sales_amount` et `item_count` sans se démultiplier.

```sql
    coalesce(l.sales_amount, 0)                     as sales_amount,
    coalesce(l.item_count, 0)                       as item_count,
```

`coalesce(x, 0)` : renvoie `x`, ou `0` si `x` est `NULL`. Nécessaire ici parce que 775
commandes n'ont **aucune** ligne d'article : sans `coalesce`, ces commandes auraient `NULL`
comme montant et échoueraient au test `not_null`.

```sql
    datediff(day, cast(o.purchased_at as date), cast(o.delivered_customer_at as date))
                                                    as delivery_days,
    datediff(day, cast(o.estimated_delivery_at as date), cast(o.delivered_customer_at as date))
                                                    as delay_days,
    case
        when o.order_status = 'delivered'
         and o.delivered_customer_at is not null
         and o.estimated_delivery_at is not null
         and cast(o.delivered_customer_at as date) > cast(o.estimated_delivery_at as date)
        then 1 else 0
    end                                             as is_late
```

- `datediff(day, a, b)` : le nombre de jours de `a` à `b`.
- `cast(... as date)` : on compare des **jours**, pas des heures. Détail capital : sur les
  horodatages, on compterait 7 826 commandes en retard (8,11 %) au lieu de 6 534 (6,77 %).
  Le cours attend 6,77 %.
- `delay_days` est **signé** : positif = en retard, négatif = en avance.
- `case when ... then 1 else 0 end` : un **drapeau** (*flag*). `is_late` vaut 1 si la
  condition est vraie, 0 sinon. On obtient une colonne sommable : `SUM(is_late)` = nombre de
  commandes en retard.

### `models/intermediate/int_sales_enriched.sql`

**Rôle :** une ligne par ligne de commande, avec les attributs de la commande et du client.
C'est le grain exact de `fact_sales`.

```sql
from items i
inner join orders o on o.order_id = i.order_id
```

`inner join` : on ne garde que les lignes de commande dont la commande existe. Ici c'est
correct : une ligne sans commande n'a pas de sens.

---

## 3.6 Les dimensions de `models/marts/dimensions/`

Toutes suivent le même patron : construire les attributs, calculer la clé de substitution,
puis `union all` d'un membre *unknown*.

### `dim_date.sql` — la dimension générée

```sql
digits as (

    select n from (values (0), (1), (2), (3), (4), (5), (6), (7), (8), (9)) as d(n)

),

numbers as (

    select
        d1.n + 10 * d2.n + 100 * d3.n + 1000 * d4.n as i
    from digits d1
    cross join digits d2
    cross join digits d3
    cross join digits d4

),

dates as (

    select dateadd(day, i, cast('2016-01-01' as date)) as full_date
    from numbers
    where i <= 1460

),
```

C'est une **table de pointage** (*tally table*), une astuce SQL classique pour fabriquer des
nombres :
- `digits` : dix lignes, contenant les chiffres 0 à 9 ;
- `d1.n + 10 * d2.n + 100 * d3.n + 1000 * d4.n` : on assemble quatre chiffres pour former un
  nombre à quatre positions. `d4` donne les milliers, `d3` les centaines, `d2` les dizaines,
  `d1` les unités. Exemple : `d4=0, d3=1, d2=4, d1=6` donne `0 + 60 + 400 + 1000 = 1460` ;
- les quatre `cross join` combinent **toutes** les possibilités, soit `10 × 10 × 10 × 10 =
  10 000` lignes, donc tous les nombres de 0 à 9 999 ;
- `dateadd(day, i, '2016-01-01')` fabrique la i-ème date à partir du 1ᵉʳ janvier 2016 ;
- `where i <= 1460` s'arrête au 31 décembre 2019 (2016-01-01 + 1 460 jours).

Pourquoi ne pas lire les dates de `stg_orders` ? C'est la question 10 : parce qu'il faut
**tous** les jours, y compris ceux sans aucune vente — sinon un graphique par jour aurait des
trous. Et parce qu'une dimension doit être autonome.

Le commentaire du fichier précise aussi pourquoi **pas** `sys.all_objects` (l'astuce que l'on
trouve partout) : `olist_dbt` ne voit que ses propres objets dans cette vue système, donc le
nombre de lignes serait imprévisible.

```sql
        datepart(quarter, full_date)                    as quarter,
        month(full_date)                                as month,
        datename(month, full_date)                      as month_name,
        datediff(day, cast('1900-01-01' as date), full_date) % 7 + 1  as day_of_week,
        case when datename(weekday, full_date) in ('Saturday', 'Sunday')
             then 1 else 0 end                          as is_weekend
```

- `year`, `quarter`, `month`, `datename(month)` : les attributs classiques.
- `day_of_week` : `datediff` depuis une date de référence, `% 7` (modulo, le reste de la
  division) pour se ramener de 0 à 6, `+ 1` pour obtenir 1 à 7.
- `is_weekend` : un drapeau, comme `is_late`.

```sql
        year(full_date) * 100 + month(full_date)        as month_key,
        year(full_date) * 10 + datepart(quarter, full_date) as quarter_key,
```

`month_key` = `202603` (lisible, trié dans l'ordre). `quarter_key` = `20261`.
**Attention** : ces clés ne sont **pas** uniques, puisque le grain de la table est le jour —
un mois apparaît une fois par jour de ce mois. Déclarer `unique` dessus était une erreur,
corrigée et expliquée dans le fichier ; le test `not_null` est la bonne vérification.

### `dim_customers.sql` et `dim_customer.sql` — deux grains différents

C'est le point subtil du projet, et il faut le comprendre séparément des autres dimensions.

`dim_customers` : une ligne par `customer_id` (**99 441**). C'est la dimension que les faits
utilisent, parce qu'une commande porte un `customer_id`.

`dim_customer` : une ligne par **personne** (`customer_unique_id`, **96 096**). Pourquoi une
deuxième ? Parce que le TP3 demande explicitement « one row per customer = one row per
person » et donne le chiffre `96 096 + 1 unknown`. Olist réutilise le même acheteur avec des
`customer_id` différents : 99 441 commandes, mais 96 096 personnes.

Le commentaire du fichier explique le pont entre les deux grains, et **l'erreur à éviter** :

```sql
    select
        o.customer_key,
        case when d.date_key = -1 then null else d.full_date end as purchase_date
    from {{ ref('fact_orders') }} o
    left join {{ ref('dim_date') }} d on d.date_key = o.purchase_date_key
```

- `case when d.date_key = -1 then null else d.full_date end` : le membre *unknown* de
  `dim_date` porte la date `1900-01-01`. Sans ce filtre, la « première commande » d'une
  personne non livrée serait le 1ᵉʳ janvier 1900, ce qui fausserait `min(purchase_date)`.
- l'erreur à éviter, citée dans le fichier : `fact_orders` ne contient **pas** `customer_id`,
  seulement `customer_key`. Une jointure sur `customer_id` échoue avec
  `Invalid column name 'customer_id'`. `dim_customers` est le pont, parce qu'elle porte
  **les deux** colonnes.

Le fichier contient aussi une note de performance : il lit des **tables** (`dim_customers`,
`fact_orders`, `dim_date`) plutôt que `int_orders_enriched`, qui est une chaîne de vues
au-dessus des documents JSON. Grouper 99 000 lignes à travers cette chaîne prendrait des
minutes, au lieu d'une seconde.

### `dim_products.sql`

```sql
    coalesce(p.category_name, 'unknown')                        as category_name,
    coalesce(t.category_name_english, 'unknown')                as category_name_english,
```

- `left join translation t on t.category_name = p.category_name` : jointure **à gauche**,
  pour ne pas perdre les produits dont la catégorie n'a pas de traduction (2 cas réels).
- `coalesce(..., 'unknown')` : et pour ces cas, on écrit le mot `unknown` plutôt que `NULL`,
  afin que l'analyse ait toujours une valeur à afficher.

### `dim_sellers.sql`, `dim_payment_type.sql`, `dim_order_status.sql`

Même patron. Deux détails :
- `dim_sellers` joint la géolocalisation du préfixe postal quand elle existe (`left join`).
- `dim_order_status` calcule `is_valid_sale` (1 pour `delivered`), le « valid-sale flag »
  demandé par le sujet.
- `dim_payment_type` garde `not_defined`, qui représente 3 paiements réels : le supprimer
  changerait le total des paiements.

### `dim_geography.sql`

```sql
select
    {{ surrogate_key(['zip_code_prefix']) }}    as geography_key,
    zip_code_prefix,
    city,
    state,
    lat                                         as avg_latitude,
    lng                                         as avg_longitude
from geo

union all

select
    '-1'        as geography_key,
    'unknown'   as zip_code_prefix,
    ...
```

C'est la **dimension conforme** : elle existe une seule fois et sert à tous les faits, plutôt
que de répéter ville et état dans chaque table. Le `union all` ajoute le membre *unknown*.

`union all` et non `union` : `union` supprimerait les doublons, ce qui coûterait un tri inutile
et pourrait fusionner deux lignes légitimes.

---

## 3.7 Les faits de `models/marts/facts/`

### `fact_sales.sql`

```sql
select
    s.order_id,
    s.order_item_id,

    {{ date_key('s.purchased_at') }}    as date_key,
    c.customer_key,
    p.product_key,
    s2.seller_key,
    st.order_status_key,

    s.price,
    s.freight_value,
    s.total_value,
    1                                   as item_count
from sales s
left join products  p  on p.product_id      = s.product_id
left join sellers   s2 on s2.seller_id      = s.seller_id
left join customers c  on c.customer_id     = s.customer_id
left join statuses  st on st.order_status   = s.order_status
```

- `order_id` et `order_item_id` sont des **dimensions dégénérées** : des attributs qui n'ont
  pas de table de dimension propre, et qui restent sur le fait. `order_id` sert par exemple à
  compter les commandes distinctes.
- les quatre `left join` récupèrent les **clés de substitution** des dimensions. On joint sur
  la **clé naturelle** (`product_id`) puisqu'à ce stade c'est ce qu'on a, et on rapporte la
  clé de substitution.
- `left join` et non `inner join` : une ligne de fait ne doit **jamais** disparaître à cause
  d'une dimension manquante. Le membre *unknown* des dimensions garantit qu'il y a toujours
  une correspondance.
- `1 as item_count` : chaque ligne vaut 1 article. En sommant, on obtient le nombre d'articles.

Le commentaire du fichier explique pourquoi la géographie n'est pas une clé directe ici :
`int_sales_enriched` n'expose pas le préfixe postal du client, et une jointure de plus dans un
fait est exactement le risque de fan-out. La géographie est atteignable par `dim_customers`
(`geo_city`, `geo_state`).

### `fact_payments.sql`

**Grain : un paiement** (103 886 lignes). Attention à ne pas confondre avec
`int_order_payments`, qui est au grain **commande** : `fact_payments` part de `stg_payments`
(une ligne par paiement) et joint `int_orders_enriched` uniquement pour **récupérer des
attributs** (la date d'achat et le client), pas pour agréger. Ce `left join` est sûr parce que
`int_orders_enriched` a exactement une ligne par commande : une ligne de paiement rencontre au
plus une ligne, donc aucun fan-out possible.

### `fact_orders.sql` — l'accumulating snapshot

```sql
    {{ date_key('o.purchased_at') }}            as purchase_date_key,
    {{ date_key('o.approved_at') }}             as approved_date_key,
    {{ date_key('o.delivered_carrier_at') }}    as delivered_carrier_date_key,
    {{ date_key('o.delivered_customer_at') }}   as delivered_customer_date_key,
```

Quatre clés vers la **même** dimension `dim_date`. C'est une **dimension à rôles multiples**
(question 14) : la date joue quatre rôles (achat, approbation, remise au transporteur,
livraison). Dans le cube, `dim_date` sera reliée quatre fois à ce fait.

```sql
    o.item_count,
    o.sales_amount,
    coalesce(o.payment_total, 0)                as payment_value,
    o.delivery_days,
    o.delay_days,
    o.is_late,
    o.review_score,
    1                                           as orders_count
```

Les mesures, avec leur **additivité** (question 13) :

| Mesure | Additivité | Pourquoi |
|---|---|---|
| `sales_amount`, `payment_value`, `item_count`, `orders_count` | additive | on peut sommer sur n'importe quelle dimension |
| `is_late` | additive | c'est un drapeau 0/1 : sa somme est un compte |
| `delivery_days` | semi-additive | sommable dans le temps, mais pas sur des produits |
| `delay_days`, `review_score` | non additive | une note ou un écart signé ne s'additionne pas ; on en fait une **moyenne** |

`coalesce(o.payment_total, 0)` : une commande sans paiement doit valoir `0` et non `NULL`,
sinon le test `not_null` échoue — et surtout, un `NULL` disparaît silencieusement de toute
moyenne.

**Pourquoi « accumulating snapshot » ?** Parce que le sujet propose trois types de faits :
transaction (un événement), snapshot périodique (une photo à intervalle régulier), et
accumulating snapshot (un **processus qui avance par jalons**). Une commande est exactement
cela : achetée → approuvée → remise au transporteur → livrée. La ligne est mise à jour à
chaque étape, et c'est pour cela que les quatre dates sont sur la même ligne.

---

## 3.8 `models/marts/_marts.yml` — les tests

**Rôle :** déclarer les tests de tous les modèles des marts. C'est le fichier le plus long du
projet, et c'est normal : un projet dbt sérieux a autant de YAML que de SQL.

```yaml
      - name: date_key
        data_tests:
          - not_null
          - relationships:
              arguments:
                to: ref('dim_date')
                field: date_key
```

- `not_null` : la colonne ne doit jamais être vide.
- `relationships` : chaque valeur doit **exister dans la dimension cible**. C'est un test de
  **clé étrangère**. `to: ref('dim_date')` désigne la table cible, `field: date_key` la
  colonne cible. C'est le test explicitement demandé par le TP3, et il détecte la panne la
  plus grave d'un entrepôt : une ligne de fait qui pointe vers une dimension inexistante.

```yaml
      - dbt_utils.accepted_range:
          arguments:
            min_value: 1
            max_value: 5
```

- `accepted_range` : la valeur est dans un intervalle. Utilisé sur `review_score` (1 à 5), sur
  les montants (`min_value: 0`), sur `delay_days` (−200 à +200).
- `accepted_values` : la valeur appartient à une liste. Utilisé sur `order_status`,
  `is_late` (0 ou 1), `payment_type`.

```yaml
    data_tests:
      - dbt_utils.unique_combination_of_columns:
          arguments:
            combination_of_columns: ['order_id', 'order_item_id']
```

`unique_combination_of_columns` : la **combinaison** de deux colonnes est unique, même si
chacune prise seule ne l'est pas. C'est le bon test de grain pour `fact_sales`. Et c'est un
test qui attrape le fan-out : si une jointure duplique une ligne, la combinaison cesse d'être
unique.

Le commentaire en tête du fichier explique la syntaxe `arguments:` : depuis dbt 1.10, les
paramètres d'un test générique doivent être **imbriqués** sous `arguments:`. Écrits à la
racine, ils fonctionnent encore mais produisent un avertissement
`MissingArgumentsPropertyInGenericTestDeprecation` à chaque parsing.

### `models/staging/_staging.yml`

Même principe pour les modèles de staging. C'est là que sont les tests sur les données
brutes nettoyées : `not_null` sur `review_id`, `accepted_values` 1–5 sur `review_score`,
`unique_combination_of_columns` sur `(review_id, order_id)`.

---

## 3.9 Les tests singuliers de `dags/dbt/olist/tests/`

### `assert_fact_sales_matches_staging.sql`

**Rôle :** prouver qu'aucun euro n'est créé ni perdu entre le staging et le schéma en étoile.

```sql
with from_staging as (

    select
        cast(round(sum(price), 2)         as decimal(14, 2)) as sales_amount,
        count(*)                                            as item_count
    from {{ ref('stg_order_items') }}

),

from_fact as (

    select
        cast(round(sum(price), 2)         as decimal(14, 2)) as sales_amount,
        count(*)                                            as item_count
    from {{ ref('fact_sales') }}

)

select 'sales_amount' as measure, s.sales_amount as staging_value, f.sales_amount as fact_value,
       f.sales_amount - s.sales_amount as difference
from from_staging s cross join from_fact f
where s.sales_amount <> f.sales_amount
```

- On calcule le même total des deux côtés.
- `cross join` : jointure sans condition, qui produit une seule ligne (chaque côté n'en a
  qu'une). C'est la façon de mettre deux agrégats côte à côte.
- `where ... <> ...` : la ligne n'est renvoyée **que si** les totaux diffèrent. Or un test
  dbt échoue **quand il renvoie des lignes**. Donc : pas de ligne = tout va bien.
- l'`union all` répète le contrôle pour `freight_amount` et `item_count`, et affiche la
  différence pour que le message d'échec soit parlant.

C'est le test qui **attrape le fan-out** : une jointure qui duplique des lignes fait grossir
`fact_sales`, donc les totaux diffèrent, donc le test échoue.

### `assert_fact_orders_matches_staging.sql`

Même idée pour le grain de `fact_orders` : exactement une ligne par commande, ni perdue par
une jointure, ni dupliquée.

```sql
where f.orders_in_fact        <> s.orders_in_staging
   or f.distinct_orders_in_fact <> s.orders_in_staging
```

Les deux conditions ensemble : le **nombre** de lignes doit égaler le nombre de commandes, et
le nombre de commandes **distinctes** aussi. Si une commande était dupliquée, le premier
test passerait mais pas le second.

### `assert_dim_date_calendar_is_correct.sql`

Le plus original, et le plus instructif.

```sql
-- This test returns exactly ONE row when everything is correct; it returns NOTHING
-- (and therefore fails) as soon as one of them breaks.
```

C'est l'**inverse** d'un test normal. Un test dbt échoue s'il renvoie des lignes ; celui-ci
est donc écrit à l'envers : il renvoie **une** ligne quand tout va bien, et **aucune** quand
ça casse. L'astuce est dans le `where` final :

```sql
select * from checks
where days <> distinct_days
   or gaps_in_calendar <> 0
   or wrong_day_of_month <> 0
   ...
```

`checks` contient toujours **une** ligne. Le `where` ne la garde que si aucun contrôle n'a
échoué. Donc : un échec = aucune ligne = test en échec.

Ce que le test vérifie : le nombre de jours, l'absence de doublon, l'absence de **trou** dans
le calendrier (via `datediff` et `row_number()`), et la cohérence de chaque attribut dérivé
(`month`, `month_key`, `quarter_key`, `is_weekend`).

Le commentaire en tête explique pourquoi ce test existe : les deux tests génériques
précédents testaient la **mauvaise propriété** (`unique(month_key)` sur une table au grain
jour ne peut qu'échouer). Un test doit vérifier un invariant vrai, sinon il ne sert qu'à
gêner.

---

## 3.10 Les scripts SSMS de `include/sql/`

Ce ne sont pas des fichiers exécutés par Airflow (sauf `raw/`). Ce sont des **outils de
maintenance**, que tu ouvres dans SSMS et que tu lances quand tu en as besoin.

| Fichier | Quand l'utiliser | Ce qu'il fait |
|---|---|---|
| `01_admin_setup_reference.sql` | référence | la base, les schémas, les logins, les droits — commenté. Déjà fait par le prof |
| `02_verify_environment.sql` | après l'installation | édition, port, mode d'authentification, schémas, users, droits |
| `03_raw_counts_and_audit.sql` | après le TP2 | nombre de lignes par table `raw`, fichier et heure de chargement |
| `04_checkpoint.sql` | après chaque `dbt build` | 9 tables raw, objets par schéma, lignes des marts. **Idempotent** : ne casse jamais sur un objet manquant |
| `05_validate_totals.sql` | contrôle détaillé | les KPI du cours, avec la valeur attendue en regard |
| `06_fanout_demo.sql` | TP3 partie 4 | les deux totaux `payment_value`, avec et sans jointure |
| `07_raw_exploration.sql` | TP2 partie 5 | les six investigations |
| `90_recreate_warehouse.sql` | base supprimée par erreur | la recrée entièrement |
| `91a_fix_logins.sql` | `Login failed (18456)` | recrée les logins et restaure les droits |
| `91b_identify_instance.sql` | doute sur l'instance | dit quelle instance écoute |
| `91c_enable_mixed_mode.sql` | tous les logins échouent | active le mode mixte |

**Ce qu'il faut comprendre de `04_checkpoint.sql`**, parce que c'est un modèle de bonne
pratique :

```sql
IF OBJECT_ID(N'marts.fact_sales', N'U') IS NOT NULL
    SELECT COUNT(*) AS fact_sales FROM marts.fact_sales;
ELSE
    PRINT 'marts.fact_sales does not exist';
```

Chaque bloc **teste l'existence** avant de compter. On peut donc le lancer à n'importe quel
moment, même sur une base à moitié construite, sans qu'il s'arrête sur une erreur. C'est ce
qu'on appelle un script **idempotent** : on peut le relancer autant de fois qu'on veut.

---

# Partie 4 — Les relations entre les fichiers

## 4.1 La carte

```
                       ┌───────────────┐
                       │ include/data/ │  9 fichiers
                       └───────┬───────┘
                               │ lu par
                       ┌───────▼───────────────────────────┐
                       │ dags/load_raw_*.py  (9 DAGs)      │
                       │   appellent include/olist_raw/    │
                       │   loader.py                       │
                       │   exécutent include/sql/raw/*.sql │
                       └───────┬───────────────────────────┘
                               │ insèrent dans
                       ┌───────▼────────┐
                       │ raw.* (9 tables)│
                       └───────┬────────┘
                               │ déclarées dans
                       ┌───────▼──────────────┐
                       │ staging/_sources.yml │
                       └───────┬──────────────┘
                               │ lues par
                       ┌───────▼─────────────────────────┐
                       │ staging/stg_*.sql  (9)          │
                       │   utilisent macros/casting.sql  │
                       └───────┬─────────────────────────┘
                               │ ref()
                       ┌───────▼──────────────────┐
                       │ intermediate/int_*.sql(4)│
                       └───────┬──────────────────┘
                               │ ref()
                       ┌───────▼──────────────────┐
                       │ marts/dim_*.sql  (8)     │
                       │ marts/fact_*.sql (3)     │
                       │   surrogates via macros  │
                       └───────┬──────────────────┘
                               │ testés par
                       ┌───────▼──────────────────┐
                       │ _marts.yml, tests/*.sql  │
                       └──────────────────────────┘

        Et au-dessus de tout : dags/dbt_olist.py (Cosmos) orchestre le projet dbt,
        déclenché par les Assets publiés par les 9 DAGs.
```

## 4.2 Qui appelle qui, en une table

| Fichier | Appelle / dépend de | Par quel mécanisme |
|---|---|---|
| `load_raw_orders.py` | `include/olist_raw/loader.py` | `import` Python |
| `load_raw_orders.py` | `include/sql/raw/orders.sql` | `template_searchpath` + `sql="sql/raw/orders.sql"` |
| `load_raw_*.py` | SQL Server | connexion `mssql_raw` via `MsSqlHook` |
| `load_raw_*.py` → `dbt_olist.py` | les 9 tables `raw` | **Assets** `olistdw://raw/<table>` |
| `run_all_raw_loads.py` | les 9 DAGs | `TriggerDagRunOperator` |
| `dbt_olist.py` | `dags/dbt/olist/` | Cosmos (`ProjectConfig`) |
| `dbt_olist.py` | connexion `mssql_dbt` | Cosmos (`StandardSQLServerAuth`) |
| `stg_orders.sql` | `raw.orders` | `{{ source('olist','orders') }}` |
| `stg_*.sql` | `macros/casting.sql` | `{{ to_money(...) }}` etc. |
| `int_*.sql` | `stg_*.sql` | `{{ ref('stg_...') }}` |
| `dim_*.sql` | `stg_*` ou `int_*` | `{{ ref(...) }}` |
| `dim_*.sql` | `macros/surrogate_key.sql` | `{{ surrogate_key([...]) }}` |
| `fact_sales.sql` | `int_sales_enriched` + 4 dimensions | `{{ ref(...) }}` + `LEFT JOIN` |
| `fact_orders.sql` | `int_orders_enriched` + 3 dimensions | idem |
| `fact_payments.sql` | `stg_payments` + `int_orders_enriched` + 3 dimensions | idem |
| `dim_customer.sql` | `dim_customers`, `fact_orders`, `dim_date`, `stg_customers` | `{{ ref(...) }}` — attention, aucun cycle |
| `_marts.yml` | les modèles des marts | `name:` + `relationships: to: ref(...)` |
| `tests/*.sql` | les modèles | `{{ ref(...) }}` |
| `05_validate_totals.sql` | `marts.*` | requêtes directes (ce n'est pas dbt) |

## 4.3 L'ordre d'exécution, tel que dbt le calcule

dbt ne connaît **pas** d'ordre écrit nulle part. Il le **déduit** des `ref()` :

```
1. sources (raw.*)          — déjà là, chargées par Airflow
2. stg_orders, stg_products, … , stg_geolocation, stg_category_translation
3. int_order_reviews, int_order_payments
4. int_orders_enriched      — a besoin de stg_orders, stg_customers, int_order_reviews, int_order_payments
5. int_sales_enriched       — a besoin de stg_order_items et int_orders_enriched
6. dim_*                    — a besoin des stg_/int_
7. fact_sales, fact_payments, fact_orders — a besoin des int_ et des dim_
8. dim_customer             — a besoin de fact_orders et dim_date (donc en dernier)
```

C'est exactement le graphe que tu vois dans Airflow (Graph view) et dans `dbt docs`, parce que
Cosmos lit le même manifeste.

## 4.4 Le pont entre les deux mondes : les deux connexions

Un point qu'il faut absolument saisir, parce qu'il explique beaucoup de choses :

| Qui | Connexion Airflow | Login SQL | Droits |
|---|---|---|---|
| les 9 DAGs de chargement | `mssql_raw` | `olist_ingest_login` | écrire dans `raw` |
| `dbt_olist` (et dbt) | `mssql_dbt` | `olist_dbt_login` | lire `raw`, écrire `staging` et `marts` |

**Pourquoi deux ?** C'est le principe du **moindre privilège** (question 20). Si le code de
chargement avait un bug et tentait d'écrire dans `marts`, SQL Server refuserait. Chaque login
ne peut faire que son métier. C'est aussi une barrière de sécurité : le login d'ingestion ne
peut pas modifier l'entrepôt.

---

# Partie 5 — Les erreurs à éviter et ce qu'elles t'apprennent

Ces erreurs sont réelles : elles ont toutes été rencontrées pendant la construction de ce
projet. Chacune est une leçon.

## 5.1 Les erreurs de connexion

| Message | Ce qui se passe vraiment | Ce qu'il faut faire |
|---|---|---|
| `Login failed for user '...' (18456)` | le login existe mais n'est pas accepté : mode Windows seul, mot de passe faux, ou login désactivé | `91c_enable_mixed_mode.sql` puis `91a_fix_logins.sql` |
| `Cannot open database "OlistDW" (4060)` | le login est bon, mais n'a **pas d'utilisateur** dans la base | `91a_fix_logins.sql` |
| `tcp_port` rouge dans `test_sql_connection` alors que Windows fonctionne | le pare-feu bloque Docker, ou la connexion met `localhost` | `Host = host.docker.internal` |
| `connect() got an unexpected keyword argument 'driver'` | une option ODBC a été mise dans le champ **Extra** de la connexion | **vider Extra** |
| `HYT00 Login timeout expired` | `host.docker.internal` pointe vers une mauvaise adresse, souvent à cause d'un `extra_hosts` ajouté à la main | retirer cette ligne de `docker-compose.override.yml` |
| `Create View failed ... no column name was specified for column 1` (4511) | un test dbt se compile en `select 1 from ...`, et SQL Server refuse une vue sans nom de colonne | utiliser `accepted_range` au lieu de `expression_is_true` |

## 5.2 Les erreurs d'entrepôt

| Message | La leçon |
|---|---|
| `Invalid column name 'customer_id'` dans un test | un fait ne contient que des **clés de substitution**, pas les clés naturelles. Passer par `dim_customers` |
| `Invalid object name 'marts.fact_sales'` | le modèle n'a jamais été construit : c'est un `SKIP` dans le build, pas un succès |
| `unique` échoue sur `month_key` | le grain de `dim_date` est le **jour** ; une clé de mois n'est pas unique |
| Les totaux ne correspondent pas aux chiffres du cours | vérifier d'abord le **grain**, puis les jointures : c'est presque toujours un fan-out |

## 5.3 Les erreurs d'orchestration

| Message | La leçon |
|---|---|
| `DagBag import timeout` | un dossier `target/` ou `dbt_packages/` s'est retrouvé dans `dags/`. Travailler dans `/tmp/dbtsnap` |
| Le DAG n'apparaît pas dans l'interface | une erreur Python à l'import : lire `astro dev logs --scheduler` |
| Les connexions ont disparu | `astro dev kill` supprime la base Airflow. Utiliser `stop` / `start` |

## 5.4 La leçon transversale

Toutes ces erreurs ont un point commun : **le message d'erreur désigne rarement la vraie
cause**. `Cannot open database` n'est pas un problème de nom de base, c'est un problème de
droits. `tcp_port` rouge n'est pas un problème de port, c'est un problème de nom d'hôte. Un
total faux n'est pas un problème de calcul, c'est un problème de grain.

La méthode qui marche, dans l'ordre :
1. **localiser** l'étape : est-ce que `raw` est bon ? Est-ce que `staging` est bon ?
2. **isoler** le maillon : les sept tâches de `test_sql_connection` font exactement ça pour la
   connexion ;
3. **vérifier le grain** avant de vérifier les calculs ;
4. **comparer** à une valeur attendue connue (les chiffres du cours sont là pour ça).

---

# Récapitulatif : ce que tu dois pouvoir expliquer

Si tu peux répondre à ces dix questions sans regarder le document, tu maîtrises le projet.

1. Pourquoi la couche `raw` ne nettoie-t-elle rien ? *(rejouable, traçable, ELT)*
2. Pourquoi `host.docker.internal` et jamais `localhost` dans Airflow ? *(le conteneur est une
   autre machine)*
3. Pourquoi `truncate_table` est-elle indispensable ? *(idempotence)*
4. Pourquoi une couche `staging` séparée ? *(les règles viennent de l'observation ; une règle
   change à un seul endroit)*
5. Qu'est-ce qu'une clé de substitution, et pourquoi pas un `IDENTITY` ? *(stable, indépendante
   de l'ordre d'insertion)*
6. À quoi sert le membre *unknown* `-1` ? *(aucune ligne de fait ne se perd dans une jointure)*
7. Qu'est-ce que le fan-out, avec les deux chiffres ? *(16 008 872,12 contre 11 905 760,79)*
8. Pourquoi `DECIMAL` et pas `FLOAT` pour l'argent ? *(exactitude)*
9. Comment Airflow sait-il que dbt doit démarrer ? *(les 9 Assets)*
10. Pourquoi deux connexions et deux logins ? *(moindre privilège)*

---

*Tous les chemins cités sont relatifs à la racine du dépôt `C:\dev\olist-dw-student`. Les
fichiers sont regroupés dans `docs/` : `01_installation.md`, `02_airflow.md`, `03_dbt.md`,
`04_sql.md`, `05_depannage.md`, et ce guide.*
