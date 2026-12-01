# Mini-défi final (TP3) — table de faits « performance vendeur »

> Demande du sujet : *« Le directeur commercial veut suivre chaque vendeur mois par mois :
> chiffre d'affaires, articles vendus, nombre de commandes, note moyenne et taux de retard
> de livraison. Concevez une nouvelle table de faits : son nom, son grain et son type
> (transaction, snapshot périodique, accumulating snapshot), ses dimensions, ses mesures
> avec leur additivité, les modèles dbt dont elle dépend, et au moins trois tests. »*

---

## 1. Décision de conception

| Élément | Choix | Pourquoi |
|---|---|---|
| **Nom** | `fct_seller_monthly` | `fct_` = table de faits, `_monthly` annonce le grain. |
| **Grain** | **un vendeur × un mois** | Exactement la question du directeur : « chaque vendeur, mois par mois ». Une ligne = (seller, mois). |
| **Type** | **Snapshot périodique** | On photographie l'activité à intervalles réguliers (le mois) ; les mesures sont des **cumuls sur la période**, pas des événements individuels. Un *accumulating snapshot* conviendrait à un **processus** qui avance (commande : achat → approbation → livraison) ; ici il n'y a aucun jalon à faire progresser. |
| **Roll-up** | mois → trimestre → année → total | Assuré par `dim_date` (hiérarchie Calendar Year > Quarter > Month). |

Pourquoi pas une table de faits au grain « ligne de commande » ? Parce qu'elle existe déjà
(`fact_sales`) : le besoin est **agrégé par vendeur et par mois**. Le snapshot périodique
répond à la question sans obliger l'analyste à écrire un `GROUP BY` à chaque fois, et il est
**idempotent** : relancé sur le même mois, il réécrit les mêmes valeurs.

---

## 2. Dimensions et clés

| Dimension | Clé étrangère | Rôle |
|---|---|---|
| `dim_sellers` | `seller_key` | le vendeur (ville, état) |
| `dim_date` | `month_key` | le mois (clé `AAAAMM`, déjà présente) |
| `dim_products` (optionnel) | `product_key` | si on veut la répartition par catégorie : le grain devient **vendeur × mois × catégorie** |

Les deux premières suffisent au besoin exprimé. La troisième est une variante à mentionner
(elle augmente le nombre de lignes mais répond à « quelle catégorie porte le CA du vendeur ? »).

---

## 3. Mesures et additivité

| Mesure | Calcul | Additivité |
|---|---|---|
| `revenue` | `SUM(price)` des lignes du vendeur sur le mois | **additive** (somme sur toutes les dimensions) |
| `freight_amount` | `SUM(freight_value)` | additive |
| `items_sold` | `COUNT(*)` des lignes | additive |
| `orders_count` | `COUNT(DISTINCT order_id)` | additive |
| `avg_review_score` | moyenne des notes des commandes du vendeur | **non additive** : une moyenne de moyennes est fausse ; il faut `SUM(score) / COUNT(*)` au niveau demandé |
| `late_order_rate` | commandes en retard / commandes livrées | **non additive** : c'est un ratio ; on stocke `late_orders` et `delivered_orders` (additifs) et on calcule le taux à l'affichage |
| `delivery_days_avg` | moyenne des délais | **non additive** (semi-additive sur le temps uniquement) |

> Règle pratique : **on stocke les composantes additives** (`late_orders`,
> `delivered_orders`), et on dérive le ratio dans la couche de présentation (cube, Power BI,
> requête MDX). Un ratio stocké se comporte mal dès qu'on change de niveau d'agrégation.

---

## 4. Modèles dbt dont dépend la table

```
staging.stg_order_items ──┐
staging.stg_orders ───────┼─► intermediate.int_sales_enriched ─┐
staging.stg_customers ────┘                                    ├─► marts.fact_sales ──┐
                                                               │                      │
staging.int_orders_enriched ─► marts.fact_orders ──────────────┼──────────────────────┼─► marts.fct_seller_monthly
                                                               │                      │
marts.dim_sellers ─────────────────────────────────────────────┘                      │
marts.dim_date ─────────────────────────────────────────────────────────────────────────┘
```

Dépendances directes : `fact_sales` (CA, articles), `fact_orders` (retards, notes),
`dim_sellers`, `dim_date`. En dbt : trois `ref()` suffisent, **le lignage se fait tout seul**.

## 5. Code du modèle (prêt à ajouter)

```sql
-- fct_seller_monthly  (mart - FACT, snapshot périodique)
-- Grain: one row per SELLER per MONTH. Measures are the activity of that month.
with sales as (

    select
        s.seller_key,
        d.year * 100 + d.month           as month_key,
        sum(s.price)                     as revenue,
        sum(s.freight_value)             as freight_amount,
        count(*)                         as items_sold,
        count(distinct s.order_id)       as orders_count
    from {{ ref('fact_sales') }} s
    join {{ ref('dim_date') }}   d on d.date_key = s.date_key
    where s.seller_key is not null
    group by s.seller_key, d.year * 100 + d.month

),

reviews as (

    select
        s.seller_key,
        d.year * 100 + d.month                     as month_key,
        sum(o.review_score)                        as review_score_sum,
        count(o.review_score)                      as review_count,
        sum(case when o.is_late = 1 then 1 else 0 end) as late_orders,
        sum(case when o.delivery_days is not null then 1 else 0 end) as delivered_orders
    from {{ ref('fact_orders') }} o
    join {{ ref('dim_date') }}    d on d.date_key = o.purchase_date_key
    join {{ ref('fact_sales') }}  s on s.order_id  = o.order_id
    where s.seller_key is not null
    group by s.seller_key, d.year * 100 + d.month

)

select
    {{ surrogate_key(['sales.seller_key', 'sales.month_key']) }} as seller_month_key,
    sales.seller_key,
    sales.month_key,
    sales.revenue,
    sales.freight_amount,
    sales.items_sold,
    sales.orders_count,
    reviews.review_score_sum,
    reviews.review_count,
    reviews.late_orders,
    reviews.delivered_orders,
    -- ratios kept as NULL when the denominator is 0 (never a silent 0 %)
    case when reviews.review_count  = 0 then null
         else cast(reviews.review_score_sum as decimal(6, 3)) / reviews.review_count end as avg_review_score,
    case when reviews.delivered_orders = 0 then null
         else cast(100.0 * reviews.late_orders as decimal(6, 2)) / reviews.delivered_orders end as late_order_rate_pct
from sales
left join reviews
       on reviews.seller_key = sales.seller_key
      and reviews.month_key  = sales.month_key
```

## 6. Tests (au moins trois)

```yaml
models:
  - name: fct_seller_monthly
    description: >
      TP3 mini-challenge - periodic snapshot, one row per seller per month.
      Ratios are stored as components (late_orders / delivered_orders) because they
      are not additive.
    data_tests:
      # 1. la clé du grain est unique : un vendeur n'a qu'une ligne par mois
      - dbt_utils.unique_combination_of_columns:
          combination_of_columns: ['seller_key', 'month_key']
    columns:
      # 2. chaque vendeur existe dans la dimension
      - name: seller_key
        data_tests:
          - not_null
          - relationships:
              to: ref('dim_sellers')
              field: seller_key
      # 3. chaque mois existe dans le calendrier
      - name: month_key
        data_tests:
          - not_null
          - relationships:
              to: ref('dim_date')
              field: month_key        # month_key est unique dans dim_date
      # 4. pas de CA négatif
      - name: revenue
        data_tests:
          - dbt_utils.accepted_range:
              min_value: 0
      # 5. la note moyenne reste dans l'échelle 1-5
      - name: avg_review_score
        data_tests:
          - dbt_utils.accepted_range:
              min_value: 1
              max_value: 5
      # 6. un taux de retard est un pourcentage
      - name: late_order_rate_pct
        data_tests:
          - dbt_utils.accepted_range:
              min_value: 0
              max_value: 100
```

> `month_key` est déjà unique dans `dim_date` (test `unique` du projet) : la relation
> `relationships … field: month_key` est donc valide.

## 7. Vérification attendue

```sql
USE OlistDW;
-- 1. le grain est respecté : une ligne par (vendeur, mois)
SELECT COUNT(*) AS lignes, COUNT(DISTINCT CONCAT(seller_key, '-', month_key)) AS grains
FROM marts.fct_seller_monthly;

-- 2. aucune perte de CA : la somme de la table = la somme de fact_sales
SELECT (SELECT CAST(SUM(revenue) AS DECIMAL(14,2)) FROM marts.fct_seller_monthly) AS ca_snapshot,
       (SELECT CAST(SUM(price)   AS DECIMAL(14,2)) FROM marts.fact_sales)       AS ca_fact_sales;

-- 3. le top 5 des vendeurs sur un mois donné
SELECT TOP 5 month_key, seller_key, revenue, items_sold, orders_count, avg_review_score, late_order_rate_pct
FROM marts.fct_seller_monthly
WHERE month_key = 201711
ORDER BY revenue DESC;
```

Les deux valeurs du point 2 doivent être **identiques** : c'est le même contrôle que le test
singulier « le total des faits = le total du staging », appliqué au snapshot.
