# Fichiers rangés (hors TP1 / TP2 / TP3)

Ce dépôt ne contient que le travail demandé par **TP1** (installation), **TP2** (ingestion
Airflow) et **TP3** (modélisation dbt). Certains fichiers produits pendant le semestre
concernent d'autres séances : ils ne sont **pas supprimés** (ils peuvent resservir), mais
ils sont **rangés**, non utilisés, et documentés ici pour que le projet reste lisible.

---

## 1. Cube SSAS

| Fichier | Contenu |
|---|---|
| `cube/README.md` | guide d'installation de SSAS et de construction du cube `Olist Sales` |
| `cube/ssas_install_config.ini` | fichier de configuration pour une installation silencieuse de SSAS |
| `cube/mdx/calculated_members.mdx` | les membres calculés MDX (taux de retard, panier moyen…) |
| `cube/mdx/business_questions.mdx` | les requêtes MDX répondant aux questions métier |
| `include/sql/05_ssas_service_access.sql` | droits à donner au compte du service SSAS |
| `include/sql/05a_check_ssas_instance.sql` | diagnostic d'une instance SSAS |

**Pourquoi ils existent** : le cube lit les tables de `marts` (`fact_sales`, `fact_orders`,
`fact_payments` et les 8 dimensions). Ces tables sont exactement celles que produisent les
TP2 et TP3 : le modèle dimensionnel est donc prêt pour le cube, mais **le cube lui-même
n'est pas demandé** dans les trois TP.

**Pourquoi `fact_orders` a quatre clés de date** : c'est une dimension à rôles multiples
(achat, approbation, remise au transporteur, livraison). Ce choix ne coûte rien pour TP3 et
rend le cube possible plus tard.

---

## 2. Snapshot SCD2

| Fichier | Contenu |
|---|---|
| `dags/dbt/olist/snapshots/snap_customers.sql` | snapshot dbt `check` sur `stg_customers` (historisation des attributs client) |
| `include/sql/04_scd2_demo.sql` | démonstration : modifier la ville d'un client, relancer, observer la 2ᵉ version |

**Pourquoi il existe** : il montre comment une dimension peut conserver son historique.

**Attention** : `dbt build` exécute aussi les snapshots (on le voit dans la sortie :
`1 snapshot`). Ce n'est pas une erreur, et cela ne change rien aux compteurs des marts. Pour
l'exclure d'un build :

```bash
dbt build --exclude resource_type:snapshot --profiles-dir . --target docker
```

---

## 3. Scripts d'administration

| Fichier | Rôle |
|---|---|
| `include/sql/03_recreate_warehouse.sql` | recrée base, schémas, users et droits si la base a été supprimée |
| `include/sql/03a_fix_logins.sql` | répare les deux logins (mot de passe, activation) |
| `include/sql/03b_identify_instance_and_logins.sql` | identifie l'instance qui écoute sur 1433 |
| `include/sql/03c_enable_mixed_mode.sql` | active le mode d'authentification mixte |
| `scripts/fix_sql_port.ps1` | fixe le port 1433, redémarre le service, crée la règle de pare-feu |
| `scripts/convert_formats.py`, `scripts/download_data.sh`, `scripts/draw_schema.py` | outils fournis par le cours (conversion des données, téléchargement, schéma) |

Ces fichiers ne font pas partie d'un TP, mais ils sont la réponse aux pannes les plus
fréquentes : ils restent, et `docs/05_depannage.md` y renvoie.

---

## 4. Ce qui a été supprimé du dépôt

Pour que le projet reste compréhensible, les éléments suivants ont été retirés :

| Retiré | Pourquoi |
|---|---|
| `docs/TP2_TP3_verification.md` → réduction | trois documents se recouvraient ; remplacés par les quatre guides `docs/01…04` |
| copies de sauvegarde (`*.bak`), `docker-compose.override.yml.bak` | dupliqués |
| `tests/notes_fanout.md` | son contenu est déjà dans `08_fanout_demo.sql` et `docs/03_dbt.md` |
| commentaires de dépannage répétés dans les modèles | regroupés dans `docs/05_depannage.md` |

Les **données sources** (`include/data/olist/`) et le **PDF du cours** sont conservés à la
racine du dépôt : ce sont les entrées du projet.
