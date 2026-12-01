# 04 — Les scripts SQL (SSMS)

Tous les scripts sont dans `include/sql/`. On les exécute dans **SSMS**, connecté à
`localhost,1433`, sur la base `OlistDW`.

### Scripts du quotidien (01 → 07)

| Script | Quand | Ce qu'il fait |
|---|---|---|
| `01_admin_setup_reference.sql` | **référence** | la base, les schémas, les logins, les droits — commentés. Déjà fait par le professeur |
| `02_verify_environment.sql` | après l'installation | édition, port, mode d'authentification, schémas, users, droits |
| `03_raw_counts_and_audit.sql` | après le TP2 | nombre de lignes par table `raw`, fichier et heure de chargement |
| `04_checkpoint.sql` | après chaque `dbt build` | 9 tables raw, objets par schéma, lignes des marts. Idempotent |
| `05_validate_totals.sql` | contrôle détaillé | les KPI attendus du cours, avec la valeur attendue en regard |
| `06_fanout_demo.sql` | **TP3 partie 4** | les deux totaux `payment_value` (avec et sans jointure) |
| `07_raw_exploration.sql` | **TP2 partie 5** | les 6 investigations demandées |

### Scripts de dépannage (90 → 91)

| Script | Symptôme |
|---|---|
| `90_recreate_warehouse.sql` | base supprimée par erreur |
| `91a_fix_logins.sql` | `Login failed (18456)` |
| `91b_identify_instance.sql` | doute sur l'instance qui écoute sur 1433 |
| `91c_enable_mixed_mode.sql` | tous les logins échouent |

### Utilisé par Airflow

| Script | Rôle |
|---|---|
| `raw/<table>.sql` (9) | `CREATE TABLE raw.<table>` si elle n'existe pas, exécuté par la tâche `create_table` |

### Hors TP1-3 : `include/sql/archive/`

`04_scd2_demo.sql`, `05_ssas_service_access.sql` et `05a_check_ssas_instance.sql`
concernent le snapshot SCD2 et le cube SSAS : conservés, non utilisés (voir `RANGER.md`).

---

## Ordre recommandé

```
02_verify_environment          (avant tout)
   ↓  TP2 : les 9 DAGs
03_raw_counts_and_audit        (les 9 tables sont chargées ?)
07_raw_exploration             (les 6 investigations du TP2)
   ↓  TP3 : dbt build
04_checkpoint                  (les compteurs attendus)
06_fanout_demo                 (la démonstration du grain)
```

---

## Les deux chiffres à retenir de `06_fanout_demo.sql`

| Calcul | Lignes | Total |
|---|---|---|
| paiements seuls | 103 886 | **16 008 872,12** ← le vrai total |
| après jointure avec les lignes de commande | 111 612 | **11 905 760,79** ← faux |

Même logique dans les tests singuliers : `assert_fact_sales_matches_staging` compare la
somme des faits et celle du staging pour prouver qu'aucun euro n'est créé ni perdu.

---

## Version courte du checkpoint

```sql
USE OlistDW;
SELECT 'dim_date'      AS objet, COUNT(*) AS lignes, '1 462'   AS attendu FROM marts.dim_date
UNION ALL SELECT 'dim_customer',  COUNT(*), '96 097'  FROM marts.dim_customer
UNION ALL SELECT 'dim_customers', COUNT(*), '99 441'  FROM marts.dim_customers
UNION ALL SELECT 'dim_geography', COUNT(*), '19 016'  FROM marts.dim_geography
UNION ALL SELECT 'dim_products',  COUNT(*), '32 951'  FROM marts.dim_products
UNION ALL SELECT 'dim_sellers',   COUNT(*), '3 095'   FROM marts.dim_sellers
UNION ALL SELECT 'dim_payment_type', COUNT(*), '6'    FROM marts.dim_payment_type
UNION ALL SELECT 'dim_order_status', COUNT(*), '9'    FROM marts.dim_order_status
UNION ALL SELECT 'fact_sales',    COUNT(*), '112 650' FROM marts.fact_sales
UNION ALL SELECT 'fact_payments', COUNT(*), '103 886' FROM marts.fact_payments
UNION ALL SELECT 'fact_orders',   COUNT(*), '99 441'  FROM marts.fact_orders;
```

Si une ligne diffère, le problème est dans le modèle correspondant, pas dans la base :
relancer `dbt build --select <modèle>` et lire le premier test en échec.

---
