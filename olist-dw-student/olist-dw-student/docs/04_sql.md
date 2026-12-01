# 04 — Les scripts SQL (SSMS)

Tous les scripts sont dans `include/sql/`. On les exécute dans **SSMS**, connecté à
`localhost,1433`, sur la base `OlistDW`.

| Script | Quand l'utiliser | Ce qu'il fait |
|---|---|---|
| `00_admin_setup_reference.sql` | **référence** | la base, les schémas, les logins et les droits, commentés. Déjà fait par le professeur |
| `01_verify_environment.sql` | après l'installation | contrôle l'édition, le port, le mode d'authentification, les schémas, les users, les droits |
| `02_raw_counts_and_audit.sql` | après le TP2 | nombre de lignes par table `raw` + fichier et heure de chargement |
| `09_raw_exploration.sql` | **TP2 partie 5** | les 6 investigations demandées (JSON, catégories vides, zip courts, doublons, avis en double, commandes non livrées) |
| `08_fanout_demo.sql` | **TP3 partie 4** | les deux totaux `payment_value` (avec et sans jointure) qui prouvent le piège du grain |
| `07_checkpoint.sql` | après chaque `dbt build` | l'état complet : 9 tables raw, vues/table par schéma, lignes des marts. Idempotent, ne casse jamais sur un objet manquant |
| `03a_fix_logins.sql` | `Login failed (18456)` | recrée / réactive les deux logins et leurs droits |
| `03b_identify_instance_and_logins.sql` | doute sur l'instance | identifie l'instance qui écoute vraiment sur 1433 |
| `03c_enable_mixed_mode.sql` | tous les logins échouent | active le mode mixte et redémarre |
| `03_recreate_warehouse.sql` | base supprimée par erreur | recrée base, schémas, users, droits |
| `raw/<table>.sql` (9) | utilisé par Airflow | `CREATE TABLE raw.<table>` si elle n'existe pas |

---

## Ordre recommandé

```
01_verify_environment          (avant tout)
   ↓  TP2 : les 9 DAGs
02_raw_counts_and_audit        (les 9 tables sont chargées ?)
09_raw_exploration             (les 6 investigations du TP2)
   ↓  TP3 : dbt build
07_checkpoint                  (les compteurs attendus)
08_fanout_demo                 (la démonstration du grain)
```

---

## Les deux chiffres à retenir de `08_fanout_demo.sql`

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

## Fichiers rangés (hors TP1/TP2/TP3)

`04_scd2_demo.sql`, `05_ssas_service_access.sql` et `05a_check_ssas_instance.sql`
concernent le **snapshot SCD2** et le **cube SSAS**. Ils ne servent pas pour TP1-TP3 :
ils sont conservés dans le dépôt mais documentés dans `RANGER.md`.
