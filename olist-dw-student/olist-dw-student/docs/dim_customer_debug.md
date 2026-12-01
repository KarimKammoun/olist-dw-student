# `dim_customer` — le bug et sa correction (à mentionner dans le rapport)

## Ce qui a échoué

```text
Invalid column name 'customer_id'. (207)
in model dim_customer (models/marts/dimensions/dim_customer.sql)
```

Puis, en cascade, `Invalid object name 'OlistDW.marts.dim_customer'. (208)` sur les
4 tests de cette dimension : **la table n'avait pas été créée**, dbt ne peut pas la tester.

## La cause

`fact_orders` **ne contient pas** `customer_id`. C'est voulu, et c'est du bon
modélisation en étoile : une table de faits ne garde que des **clés étrangères**
(`customer_key`), jamais les clés naturelles des dimensions. `dim_customer` tentait de
joindre `fact_orders` sur `o.customer_id` → colonne inexistante.

Le pont entre les deux grains est `dim_customers`, qui contient **à la fois** :

| Colonne de `dim_customers` | Sert à |
|---|---|
| `customer_key` | jointe `fact_orders` (clé de substitution) |
| `customer_id` | jointe `stg_customers` → `customer_unique_id` (la personne) |

## Le chemin corrigé

```
stg_customers ──(customer_id)──┐
                               ├──► dim_customers ──(customer_key)──► fact_orders
                               │
                     dim_customer  (1 ligne par customer_unique_id)
```

`dim_customer` lit donc trois **tables** (`dim_customers`, `fact_orders`, `dim_date`) et
une vue légère (`stg_customers` sur `raw.customers`) — plus jamais la chaîne de vues JSON,
ce qui explique aussi le passage de « plusieurs minutes » à environ une seconde.

## Nouvelle structure de `dim_customer`

| Colonne | Signification |
|---|---|
| `customer_person_key` | clé de substitution de la dimension (MD5 de `customer_unique_id`) |
| `customer_unique_id` | clé naturelle : **la personne** |
| `sample_customer_id` | un `customer_id` de cette personne (traçabilité) |
| `sample_customer_key` | la clé de substitution correspondante, pour joindre `fact_orders` si besoin |
| `city`, `state` | géolocalisation déclarée de la personne |
| `customer_id_count` | combien de `customer_id` cette personne possède |
| `order_count` | nombre de commandes réellement passées |
| `first_order_date`, `last_order_date` | première et dernière commande |

La ligne « inconnue » (`customer_person_key = '-1'`) est ajoutée par un `UNION ALL`.

## Ce que le correctif change pour le rendu

| Checkpoint | Attendu | Origine du chiffre |
|---|---|---|
| `dim_customer` | **96 096 + 1 = 96 097** | 96 096 `customer_unique_id` distincts + la ligne inconnue |
| `dim_geography` | 19 015 + 1 = 19 016 | préfixes postaux distincts + la ligne inconnue |

Le second point est déjà vérifié chez toi : `PASS not_null_dim_geography_geography_key`,
`PASS unique_dim_geography_geography_key`, `PASS unique_dim_geography_zip_code_prefix`.

## Note sur les 9 dépréciations

```text
MissingArgumentsPropertyInGenericTestDeprecation: 9 occurrences
Found top-level arguments to test `dbt_utils.accepted_range`
```

dbt 1.10+ exige que les arguments d'un test générique soient **imbriqués** sous
`arguments:`. Corrigé dans `_marts.yml` et `_staging.yml` :

```yaml
# avant (déprécié)
- dbt_utils.accepted_range:
    min_value: 0

# après
- dbt_utils.accepted_range:
    arguments:
      min_value: 0
```

Après correction, `dbt run` / `dbt test` ne doivent plus afficher cette section
`[WARNING][DeprecationsSummary]`. Si elle revient, c'est qu'un nouveau test a été ajouté
avec l'ancienne syntaxe.
