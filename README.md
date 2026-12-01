# Olist DW — TP1 / TP2 / TP3

Entrepôt de données du marketplace **Olist** : **Airflow** (ingestion) + **dbt Core**
(modélisation) + **SQL Server Express**, dans un projet **Astro CLI** (Docker).

Tout le projet se trouve dans **`olist-dw-student/`**. La documentation est dans
`olist-dw-student/docs/` — commencer par `docs/README.md`.

| Dossier | Contenu |
|---|---|
| `olist-dw-student/` | le projet complet (DAGs Airflow, projet dbt, scripts SQL, docs) |
| `include/data/olist/` | les 9 fichiers sources du TP2 |

## Démarrage rapide

```powershell
cd olist-dw-student
Copy-Item .env.example .env
astro dev start
```

Puis lire `olist-dw-student/docs/01_installation.md` (création des deux connexions
Airflow), `02_airflow.md` (TP2) et `03_dbt.md` (TP3).

## Les trois étapes

1. **TP1 — installation** : SQL Server sur `localhost,1433`, base `OlistDW`, logins
   `olist_ingest_login` / `olist_dbt_login`, Airflow qui démarre. → `docs/01_installation.md`
2. **TP2 — ingestion** : 9 DAGs `load_raw_*` écrivent les 9 fichiers dans `raw`, sans
   transformation. → `docs/02_airflow.md`
3. **TP3 — modélisation** : dbt nettoie (`staging`), modélise (`marts` : 8 dimensions +
   3 faits) et teste (89 tests dont 3 tests singuliers). → `docs/03_dbt.md`

```bash
dbt build --profiles-dir . --target docker     # attendu : PASS=114 ERROR=0 SKIP=0
```

Le cube SSAS et le snapshot SCD2 ne font pas partie de ces trois TP : ils sont rangés et
documentés dans `olist-dw-student/RANGER.md`.
