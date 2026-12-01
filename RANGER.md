# Fichiers rangés (hors TP1 / TP2 / TP3)

Le dépôt ne contient que le travail demandé par **TP1** (installation), **TP2**
(ingestion Airflow) et **TP3** (modélisation dbt). Les fichiers produits pour d'autres
séances ne sont pas supprimés, mais ils sont **rangés**, **non utilisés**, et documentés
ici pour que le projet reste lisible.

---

## 1. `archive/` — le seul endroit hors TP1-3

| Fichier | Contenu | Séance |
|---|---|---|
| `archive/dbt/snap_customers.sql` | snapshot dbt `check` sur `stg_customers` (historisation SCD2) | TP7 |
| `archive/04_scd2_demo.sql` | démonstration : changer la ville d'un client, relancer, voir la 2ᵉ version | TP7 |
| `archive/05_ssas_service_access.sql` | droits à donner au compte du service SSAS | TP8 |
| `archive/05a_check_ssas_instance.sql` | diagnostic d'une instance SSAS | TP8 |
| `cube/README.md` | prérequis et installation du cube SSAS | TP8 |
| `cube/ssas_install_config.ini` | installation silencieuse de SSAS | TP8 |
| `cube/mdx/*.mdx` | membres calculés et requêtes MDX du cube | TP8 |

**Pourquoi `archive/dbt/` et pas `dags/dbt/olist/snapshots/`** : dbt lit le dossier
déclaré dans `snapshot-paths` de `dbt_project.yml`. Le snapshot étant sorti du projet,
`dbt build` ne construit **que** les 24 modèles du TP3 et ses tests. Pour le réactiver
plus tard, il suffit de remettre le fichier dans `dags/dbt/olist/snapshots/` (ou de
changer `snapshot-paths`).

**Le cube n'est pas perdu de vue** : il lit les tables de `marts`, c'est-à-dire exactement
ce que produit le TP3. Le modèle dimensionnel est donc prêt ; seul le cube (couche de
restitution) manque.

---

## 2. Scripts d'administration (dans `include/sql/`, ils servent)

| Fichier | Quand |
|---|---|
| `90_recreate_warehouse.sql` | la base a été supprimée par erreur |
| `91a_fix_logins.sql` | `Login failed (18456)` |
| `91b_identify_instance.sql` | doute sur l'instance qui écoute sur 1433 |
| `91c_enable_mixed_mode.sql` | tous les logins échouent |

Ils ont un numéro à **deux chiffres** (90/91) pour dire « dépannage, à ne pas lancer par
habitude », et `docs/05_depannage.md` y renvoie.
