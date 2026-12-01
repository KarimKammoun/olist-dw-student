# Documentation du projet

Quatre guides, dans l'ordre où on en a besoin, et un index des scripts SQL.

| Doc | Question à laquelle elle répond | Durée de lecture |
|---|---|---|
| **`01_installation.md`** | Que faut-il installer, et comment vérifier que tout est prêt ? | 10 min |
| **`02_airflow.md`** | Comment les 9 fichiers arrivent dans `raw` ? Comment Airflow déclenche dbt ? | 15 min |
| **`03_dbt.md`** | Comment on passe de `raw` à un schéma en étoile, et pourquoi ces choix ? | 25 min |
| **`04_sql.md`** | Quel script SSMS lancer, et quand ? | 5 min |
| **`05_depannage.md`** | Ça ne marche pas — que faire ? | à consulter |

Le PDF du cours est dans **`docs/cours/`** (TP2 et TP3).

Docs annexes (référence, pas à lire d'affilée) :

| Fichier | Contenu |
|---|---|
| `TP3_coverage.md` | le détail du TP3, et les réponses aux 20 questions |
| `mini-challenge_seller_fact.md` | le mini-défi final du TP3 (conception d'une table de faits vendeur × mois) |

---

## Le projet en une page

```
9 fichiers sources
   ↓  Airflow, 9 DAGs load_raw_*        (TP2)
raw.*            9 tables, tout en texte, aucune transformation
   ↓  dbt, models/staging/               (TP3 parties 1-2)
staging.*        9 vues stg_* + 4 vues int_* + 1 table stg_geolocation
   ↓  dbt, models/marts/                 (TP3 parties 3-4)
marts.*          8 dimensions + 3 faits + 87 tests
```

Trois idées suffisent pour comprendre tout le projet :

1. **Le raw ne transforme rien.** C'est une copie fidèle : tout est texte, les documents
   JSON restent entiers. Si une règle de nettoyage change, on la rejoue sans recharger.
2. **Chaque couche a un seul travail.** Staging nettoie et type ; les marts modélisent en
   étoile (dimensions + faits). On ne joint jamais deux tables de faits entre elles.
3. **Le grain décide de tout.** Une ligne de `fact_sales` = une ligne de commande ; une
   ligne de `fact_orders` = une commande. Une erreur de grain fausse tous les totaux.
