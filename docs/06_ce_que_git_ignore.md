# Ce que GitHub ne télécharge pas (et pourquoi ce n'est pas un problème)

> Réponse courte : **un seul fichier du projet est absent d'un `git clone`, et il se recrée
> en une commande : `.env`.** Tout le reste — les 96 fichiers, les 9 fichiers de données
> (110 Mo), les scripts SQL, les guides — est bien dans le dépôt. Ce document liste aussi,
> pour être complet, les fichiers **créés automatiquement** au démarrage : ils ne sont pas
> dans Git non plus, mais personne n'a à les fabriquer à la main.

---

## 1. Le tableau complet

| Fichier / dossier | Dans Git ? | Ce que c'est | Ce que tu fais |
|---|---|---|---|
| `.env` | ❌ **non** | réglages Airflow (bouton *Test*, délais d'import) | `Copy-Item .env.example .env` |
| `.env.example` | ✅ oui | le **modèle**, sans secret | rien, il sert à la ligne du dessus |
| `.venv/`, `__pycache__/`, `*.pyc`, `.pytest_cache/` | ❌ non | artefacts Python d'un venv local | rien |
| `logs/` | ❌ non | logs Airflow | rien |
| `airflow_settings.yaml.local` | ❌ non | réglages locaux facultatifs (aucun dans ce projet) | rien |
| `airflow_settings.yaml` | ❌ non | **si tu le crées** : il fait recréer les connexions automatiquement, et contient les mots de passe en clair | facultatif, voir `docs/07_connexions_airflow.md` §4 |
| `dags/dbt/olist/target/` | ❌ non | sortie d'un `dbt build` (compilation, `manifest.json`) | rien, recréé par dbt |
| `dags/dbt/olist/logs/` | ❌ non | logs dbt | rien, recréé par dbt |
| `dags/dbt/olist/dbt_packages/` | ❌ non | `dbt_utils`, téléchargé par `dbt deps` | rien : `dbt deps` le retélécharge |
| `dags/dbt/olist/package-lock.yml` | ❌ non | verrou des versions, écrit par `dbt deps` | rien |
| `dags/dbt/olist/.user.yml` | ❌ non | identifiant anonyme généré par dbt | rien |
| `include/rejects/*.csv` | ❌ non | lignes rejetées par le chargement | rien, apparaît si un chargement rejette |
| `PROJECT_CODE.txt` | ❌ non | l'export texte pour IA | `python scripts/export_code.py` |
| `.astro/` (sauf `config.yaml`) | ❌ non | état local d'Astro | rien |
| `tests/` | ❌ non | Astro le crée au démarrage pour ses tests | rien |
| `fix_windows_permissions.ps1` (lui) | ✅ **oui** | le script de réparation des droits | rien, il vient avec le dépôt |

Les deux seules lignes qui demandent une action : **`.env`** et, si tu veux l'export,
**`PROJECT_CODE.txt`**.

---

## 2. `.env` — le seul fichier vraiment nécessaire

### Le créer

```powershell
cd C:\dev\olist-dw-student
Copy-Item .env.example .env
Get-Content .env | Select-String "TEST_CONNECTION"
```

Attendu : `AIRFLOW__CORE__TEST_CONNECTION=Enabled`. Puis, si les conteneurs tournent déjà :

```powershell
astro dev restart
```

### Vérifier qu'on est au bon endroit

`.env` doit être **à la racine du projet**, c'est-à-dire dans le dossier qui contient
`Dockerfile` :

```powershell
cd C:\dev\olist-dw-student
Get-ChildItem -Force Dockerfile, .env
```

Les deux doivent s'afficher. Le piège classique : créer `.env` dans `C:\dev` (un niveau
au-dessus) ou dans `dags\`.

### Pourquoi il n'est pas dans Git

Parce qu'un fichier d'environnement est **fait** pour contenir des secrets. Un secret poussé
sur GitHub y reste **pour toujours** : le supprimer dans un commit suivant ne le retire pas
de l'historique, et les robots qui lisent les dépôts publics le trouvent en minutes. La règle
universelle : on versionne le **modèle** (`.env.example`), jamais le fichier réel.

Dans **ce** projet, `.env` ne contient d'ailleurs aucun mot de passe : uniquement des
réglages Airflow. Les mots de passe SQL vivent dans les **connexions Airflow** (interface
web), pas dans un fichier du dépôt.

> **« Mon `.env` ne contient pas le mot de passe » : c'est normal.** Vérifiable en une
> commande : `astro dev bash` puis `airflow connections list --output table | grep -i mssql`
> montre le login et le mot de passe de chaque connexion. Le détail :
> `docs/05_depannage.md` §1.3.

### Ce que tu perds sans `.env`

| Sans `.env` | Conséquence |
|---|---|
| `AIRFLOW__CORE__TEST_CONNECTION=Enabled` | le bouton **Test** de *Admin → Connections* est grisé (les connexions marchent quand même) |
| `AIRFLOW__CORE__DAGBAG_IMPORT_TIMEOUT=180` | `dbt_olist` peut ne pas apparaître : `DagBag import timeout` |

Rien d'autre. Ni les chargements, ni dbt, ni la base ne dépendent de `.env`.

---

## 3. Ce que Git **télécharge bien** (contrairement à ce qu'on croit souvent)

| Ce qu'on croit à tort « non téléchargé » | Réalité |
|---|---|
| les 9 fichiers de données Olist | ✅ **versionnés**, 110 Mo dans `include/data/olist/` — rien à télécharger séparément |
| `dbt_utils` | non versionné **volontairement** : `dbt deps` le télécharge (c'est une dépendance externe, pas du code du projet) |
| `requirements.txt` | ✅ versionné |
| `Dockerfile`, `docker-compose.override.yml`, `.astro/config.yaml` | ✅ versionnés |
| les scripts SQL `include/sql/*.sql` | ✅ versionnés |

### Attention à la taille : 110 Mo

Les données étant dans Git, le `git clone` télécharge **110 Mo**. C'est normal, pas un bug.
Certains réseaux (Wi-Fi d'entreprise, proxy) coupent avant la fin :

```powershell
git clone https://github.com/KarimKammoun/olist-dw-student.git C:\dev\olist-dw-student
```

Si le clone échoue en cours de route (`RPC failed`, `early EOF`), augmente la mémoire tampon
de Git et relance :

```powershell
git config --global http.postBuffer 524288000
git clone https://github.com/KarimKammoun/olist-dw-student.git C:\dev\olist-dw-student
```

### Vérifier que tout est bien arrivé

```powershell
cd C:\dev\olist-dw-student
git status
(Get-ChildItem include\data\olist).Count
```

- `git status` doit dire `nothing to commit, working tree clean` (ou lister seulement `.env`,
  qui est ignoré).
- Le compte doit être **9**. Si c'est moins, le clone est incomplet : supprime le dossier et
  recommence.

---

## 4. Les fichiers recréés tout seuls (à ne pas fabriquer)

| Fichier | Qui le recrée | Quand |
|---|---|---|
| `dags/dbt/olist/dbt_packages/` | `dbt deps` (lancé par Cosmos, et par ta commande du §12) | à chaque `dbt build` |
| `dags/dbt/olist/target/` | `dbt build` | à chaque build |
| `dags/dbt/olist/logs/` | dbt | à chaque build |
| `dags/dbt/olist/package-lock.yml`, `.user.yml` | dbt | au premier `dbt deps` |
| `logs/` | Airflow | au démarrage |
| `tests/` | `astro dev start` | au démarrage |
| `include/rejects/*.csv` | le chargement | seulement si une ligne est rejetée |

**Ne les crée pas à la main, ne les copie pas d'un PC à l'autre.** Le seul cas où il faut
s'en occuper : `astro dev start` qui échoue sur `mkdir ...\tests: Access is denied` — c'est
alors un problème de droits sur le dossier, voir `docs/05_depannage.md` §0.4.

---

## 4 bis. Mettre à jour une copie extraite d'un ZIP

Sans `git`, on ne peut pas faire `git pull` : une copie extraite d'un ZIP **vieillit** sans
prévenir. C'est la cause n°1 des messages du type « je ne trouve pas `include/sql/08_...` » ou
« le correctif annoncé n'est pas dans mon fichier ».

### Comment savoir que ta copie est ancienne

| Indice | Signification |
|---|---|
| un fichier annoncé dans un guide **n'existe pas** dans ton dossier | ta copie est antérieure à ce fichier |
| un réglage annoncé n'apparaît pas : `Select-String -Path .\dags\load_raw_orders.py -Pattern max_active_runs` ne renvoie rien | ta copie est antérieure à ce réglage |
| la date du dossier extrait | voir `Get-Item . | Select-Object LastWriteTime` |

### La mise à jour, en 6 commandes (garde `.env` et les 110 Mo de données)

```powershell
$zip = "$env:TEMP\olist-new.zip"
$tmp = "$env:TEMP\olist-new"
$new = "$tmp\olist-dw-student-main"
$old = "C:\Users\khale\dev\olist-dw-student-main"      # adapte

Invoke-WebRequest -Uri "https://codeload.github.com/KarimKammoun/olist-dw-student/zip/refs/heads/main" -OutFile $zip
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Expand-Archive -Path $zip -DestinationPath $tmp -Force
```

Puis on copie **le code et les docs**, sans toucher à `.env` ni aux données :

```powershell
Copy-Item "$new\dags\*"           "$old\dags"     -Recurse -Force
Copy-Item "$new\include\olist_raw" "$old\include"  -Recurse -Force
Copy-Item "$new\include\sql\*"    "$old\include\sql" -Recurse -Force
Copy-Item "$new\include\__init__.py" "$old\include" -Force
Copy-Item "$new\scripts\*"        "$old\scripts"  -Recurse -Force
Copy-Item "$new\docs\*"           "$old\docs"     -Recurse -Force
Copy-Item "$new\README.md"         $old            -Force
Copy-Item "$new\.env.example"      $old            -Force
```

### Vérifier que la mise à jour a pris

```powershell
Test-Path "$old\include\sql\08_dbt_triage.sql"                      # True attendu
Select-String -Path "$old\dags\load_raw_orders.py" -Pattern "max_active_runs"
```

La première commande doit afficher `True`, la seconde doit trouver la ligne
`max_active_runs=1`. Les fichiers de `dags/` sont montés dans le conteneur : Airflow les
recharge **en une trentaine de secondes**, sans redémarrage.

### Ce qui n'est jamais écrasé

`.env` (absent du ZIP), `include/data/olist/` (non copié ici, donc conservé), et tes éventuelles
modifications personnelles — **sauf** dans les fichiers que tu as édités toi-même : sauvegarde-
les avant si tu as changé un DAG ou un modèle dbt.

### Récupérer un seul fichier

```powershell
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/KarimKammoun/olist-dw-student/main/include/sql/08_dbt_triage.sql" -OutFile "C:\Users\khale\dev\olist-dw-student-main\include\sql\08_dbt_triage.sql"
```

Remplace le chemin par celui du fichier voulu, **des deux côtés** de la commande.

## 5. Ce qui est propre à chaque PC et ne viendra jamais de Git

| Élément | Où il vit | Comment le recréer |
|---|---|---|
| `.env` | fichier local, ignoré | `Copy-Item .env.example .env` |
| les 2 connexions Airflow | base de métadonnées Airflow (conteneur) | *Admin → Connections* (`docs/00_nouveau_PC.md` §10) |
| les mots de passe des logins SQL | SQL Server (hachés, jamais relisibles) | `include/sql/91a_fix_logins.sql` les remet à une valeur connue |
| le contenu de la base `OlistDW` | SQL Server | les 9 chargements puis `dbt build` |
| le nom de l'instance (`SQLEXPRESS01` / `SQLEXPRESS`) | installation Windows | `Get-Service MSSQL*` |

C'est la liste à retenir : **rien de tout cela ne peut venir d'un `git clone`**, et c'est
normal — ce sont des secrets ou de l'état local, pas du code.

---

## Récapitulatif en trois commandes

Sur un PC neuf, après le `git clone` :

```powershell
cd C:\dev\olist-dw-student
Copy-Item .env.example .env
astro dev start
```

La procédure complète, avec un test avant chaque étape : `docs/00_nouveau_PC.md`.
