# Recréer les deux connexions Airflow — et les rendre permanentes

> **Le problème n'est pas de les créer, c'est qu'elles disparaissent.** Ce document donne
> d'abord les 2 minutes de recréation, puis **la cause** et le réglage qui les rend
> définitives. Si tu ne fais que la première partie, tu les recréeras encore demain.

---

## 0. Tu ne te souviens plus des mots de passe ?

**Ils ne peuvent pas être retrouvés.** SQL Server ne stocke pas le mot de passe : il stocke
un **hachage**, à sens unique. Aucune requête, aucun script, aucune interface ne peut te
redonner le mot de passe d'origine. Ce n'est pas une limite du projet, c'est le
fonctionnement normal d'un serveur de base de données.

**Ce n'est pas grave** : tu n'as pas besoin de l'ancien. Tu vas en **fixer un nouveau**, et
c'est le même effort.

### Les remettre à une valeur connue

Ouvre `include/sql/91a_fix_logins.sql` dans SSMS, puis :

1. connecte-toi en **Windows Authentication** (pas besoin de mot de passe pour ça) ;
2. exécute le script entier (`F5`).

Si tu veux **seulement** les mots de passe, sans toucher aux droits ni aux bases :
`include/sql/92_set_passwords.sql` (6 instructions, chacune dans son lot, avec vérification
avant/après par `PWDCOMPARE`). Et pour vérifier que le mot de passe est réellement celui-là :

```sql
SELECT name, PWDCOMPARE('OlistIngest2026!', password_hash) AS ingest_ok
FROM sys.sql_logins WHERE name IN ('olist_ingest_login','olist_dbt_login');
-- 1 = le mot de passe stocke est bien celui-la
```

Il fait dans l'ordre : il affiche l'état des deux logins, les recrée s'ils manquent, met leur
mot de passe à une valeur connue, les débloque, puis restaure les utilisateurs et les droits
dans `OlistDW`. Il est **rejouable** sans erreur.

Les valeurs que le script installe sont écrites dans le fichier lui-même :

| Login | Mot de passe posé par le script |
|---|---|
| `olist_ingest_login` | `OlistIngest2026!` |
| `olist_dbt_login` | `OlistDbt2026!` |

> ⚠️ **Ces deux valeurs sont publiques** : le dépôt GitHub est public, donc n'importe qui peut
> les lire. Elles ne sont acceptables que parce que ton SQL Server Express n'écoute qu'en
> local (pare-feu limité à `LocalSubnet` et aux réseaux Docker, voir
> `docs/01_installation.md` §2.3). Si tu veux plus de sécurité, ouvre le script et remplace
> les deux valeurs par les tiennes **avant** de l'exécuter — puis mets les mêmes dans les
> connexions Airflow.
>
> Ne mets **jamais** ces identifiants sur un serveur accessible depuis Internet.

### Vérifier que ça a marché

Dans SSMS, avec **SQL Server Authentication** :

```
Serveur : localhost,1433
Login   : olist_ingest_login
Mot de passe : OlistIngest2026!
```

```sql
SELECT SUSER_NAME(), DB_NAME();   -- olist_ingest_login | OlistDW
```

Si `DB_NAME()` renvoie `master` au lieu de `OlistDW`, l'utilisateur manque dans la base :
le script `91a` le recrée, relance-le.

Puis, dans Airflow, mets ce mot de passe dans la connexion `mssql_raw` (§1 ci-dessous), et
`OlistDbt2026!` dans `mssql_dbt`.

> **Un seul mot de passe à retenir par usage** : `olist_ingest_login` écrit dans `raw`,
> `olist_dbt_login` construit `staging` et `marts`. Ce sont deux comptes différents **exprès** :
> si l'un fuite, l'autre reste protégé.

---

## 1. Les recréer (2 minutes)

Dans **http://localhost:8080** → **Admin** → **Connections** → bouton **+** (Add Connection).

### Connexion 1

| Champ | Valeur |
|---|---|
| Connection Id | `mssql_raw` |
| Connection Type | `Microsoft SQL Server` |
| Host | `host.docker.internal` |
| Schema | `OlistDW` |
| Login | `olist_ingest_login` |
| Password | `OlistIngest2026!` — ou celui que tu as mis au §0 |
| Port | `1433` |
| Extra | **vide — ne rien écrire** |

**Test** (doit être vert) → **Save**.

### Connexion 2

| Champ | Valeur |
|---|---|
| Connection Id | `mssql_dbt` |
| Connection Type | `Microsoft SQL Server` |
| Host | `host.docker.internal` |
| Schema | `OlistDW` |
| Login | `olist_dbt_login` |
| Password | `OlistDbt2026!` — ou celui que tu as mis au §0 |
| Port | `1433` |
| Extra | **vide — ne rien écrire** |

**Test** → **Save**.

### Le cas `20002 ... TDS server connection failed (host.docker.internal)`

Ce message n'est **pas** un problème de mot de passe, même s'il contient `18456` : le pilote
`pymssql` s'appuie sur **FreeTDS**, et ce `18456` est son message générique à lui. La vraie
information est `20002 TDS server connection failed` : le serveur n'a pas été joint du tout.

Autrement dit : **tes deux connexions sont peut-être parfaitement remplies** (vérifiable avec
`airflow connections list`) et l'échec vient du réseau ou de SQL Server.

Diagnostic complet : `docs/05_depannage.md` **§1.0** (résolution du nom, écoute réelle sur
1433, `LocalAddress`, pare-feu, mode d'authentification).

### Les deux pièges qui font échouer « Test »

| Erreur au Test | Cause | Correction |
|---|---|---|
| bouton **Test** grisé | `AIRFLOW__CORE__TEST_CONNECTION=Enabled` absent de `.env`, ou `.env` créé après le démarrage | `Copy-Item .env.example .env` puis `astro dev restart` |
| `Login failed (18456)` | mauvais mot de passe, ou login désactivé | `include/sql/91a_fix_logins.sql` |
| `Cannot open database (4060)` | le login n'a pas d'utilisateur dans `OlistDW` | `include/sql/01_admin_setup_reference.sql` |
| `connect() got an unexpected keyword argument` | une option a été mise dans **Extra** | vider Extra complètement |
| `HYT00 Login timeout expired` | Host = `localhost` au lieu de `host.docker.internal` | corriger Host |

---

## 2. Vérifier que les deux sont bonnes (30 secondes)

Sans passer par l'interface, dans un terminal **à la racine du projet** :

```powershell
cd C:\Users\khale\dev\olist-dw-student-main
astro dev bash
```

```bash
airflow connections list --output table | grep -i mssql
exit
```

Attendu : deux lignes, `mssql_raw` et `mssql_dbt`.

> Si `grep` n'existe pas dans ton shell, fais simplement `airflow connections list` et lis.

Le test qui compte vraiment est le DAG `test_sql_connection` : **7/7 verts**. S'il est vert,
les deux connexions sont bonnes, inutile d'aller plus loin.

---

## 3. Pourquoi elles disparaissent (la cause)

La base qui contient les connexions n'est pas une base Airflow ordinaire : c'est un
**conteneur PostgreSQL jetable**, géré par Astro. Il ne survit pas à trois choses :

| Action | Effet sur les connexions | Effet sur les données `OlistDW` |
|---|---|---|
| `astro dev stop` puis `astro dev start` | **conservées** | conservées (SQL Server est hors Docker) |
| `astro dev restart` | **conservées** | conservées |
| `astro dev kill` | **supprimées** | conservées |
| Le projet est **déplacé** de dossier | **perdues** (voir §3.2) | conservées |
| `docker compose down -v`, `docker volume prune` | **supprimées** | conservées |

### 3.1 `astro dev kill` est la cause n°1

`kill` supprime la base de métadonnées d'Airflow — donc les connexions, les historiques de
DAG, les variables. Les 9 tables `raw` et les marts, eux, sont dans **SQL Server, sur
Windows** : ils ne bougent pas.

```powershell
# à retenir une fois pour toutes
astro dev stop      # arreter : les connexions restent
astro dev start     # demarrer : les connexions restent
astro dev restart   # reconstruire : les connexions restent
astro dev kill      # ✗ detruit la base Airflow = connexions perdues
```

### 3.2 Le déplacement du projet

Si tu as **déplacé le dossier** (c'est ton cas : `C:\dev\...` →
`C:\Users\khale\dev\...`), Astro considère que c'est un **nouveau projet** : nouveaux
conteneurs, nouveau volume, donc base Airflow **vide**. C'est la deuxième cause, et elle
explique exactement ce que tu as vécu.

C'est aussi pour ça que les connexions ne sont pas dans Git : elles ne sont pas dans des
fichiers, elles sont dans cette base.

---

## 4. Les rendre permanentes (3 méthodes, de la plus simple à la plus solide)

### Méthode A — ne plus jamais utiliser `kill` (suffisant dans 90 % des cas)

Retiens seulement : **`stop` / `start` / `restart` conservent, `kill` détruit.** Tant que tu ne
déplaces plus le dossier ni ne supprimes pas les volumes, les connexions restent
indéfiniment.

### Méthode B — un fichier `airflow_settings.yaml` (les recrée automatiquement)

Astro sait créer les connexions **au démarrage**, à partir d'un fichier. Tu les écris une
fois, et même après un `kill` ou un déplacement, elles reviennent seules.

> ⚠️ Ce fichier contient tes **mots de passe en clair**. Il ne doit **jamais** être poussé sur
> GitHub : c'est pour ça que `.gitignore` ignore déjà `airflow_settings.yaml.local`, et que ce
> document te fait créer la version `.yaml` en local, sans la committer.

Crée `airflow_settings.yaml` à la **racine du projet** (à côté de `Dockerfile`) :

```yaml
airflow:
  connections:
    - conn_id: mssql_raw
      conn_type: mssql
      conn_host: host.docker.internal
      conn_schema: OlistDW
      conn_login: olist_ingest_login
      conn_password: OlistIngest2026!
      conn_port: 1433
    - conn_id: mssql_dbt
      conn_type: mssql
      conn_host: host.docker.internal
      conn_schema: OlistDW
      conn_login: olist_dbt_login
      conn_password: OlistDbt2026!
      conn_port: 1433
```

Ces deux valeurs sont celles que `include/sql/91a_fix_logins.sql` installe (§0). Si tu en as
mis d'autres, remplace-les ici **et** dans SQL Server, sinon le *Test* échouera en
`Login failed (18456)`. Pas d'`extra` : surtout ne pas en ajouter (voir le piège du tableau
plus haut).

Puis :

```powershell
astro dev restart
```

Vérifie dans **Admin → Connections** : les deux sont là. Désormais, à chaque
`astro dev start`, Astro les crée si elles manquent.

> **Astuce sans risque** : garde une copie du fichier **hors du dépôt**, par exemple
> `C:\Users\khale\airflow_settings.yaml.bak`. Si tu ré-extrais un ZIP neuf, tu le
> recopies en une commande.

### Méthode C — la variable d'environnement (solution « propre », sans fichier à chérir)

Airflow lit une connexion depuis une variable d'environnement dont le nom suit une règle :
`AIRFLOW_CONN_<ID_EN_MAJUSCULES>`. La valeur est une URI.

Dans `.env` **en local** (jamais dans Git, `.env` est déjà ignoré) :

```
AIRFLOW_CONN_MSSQL_RAW=mssql://olist_ingest_login:MotDePasse1@host.docker.internal:1433/OlistDW
AIRFLOW_CONN_MSSQL_DBT=mssql://olist_dbt_login:MotDePasse2@host.docker.internal:1433/OlistDW
```

Puis `astro dev restart`.

**Deux précautions obligatoires** :

1. Le mot de passe doit être **encodé pour une URL** : `@` devient `%40`, `:` devient `%3A`,
   `/` devient `%2F`, `#` devient `%23`, `?` devient `%3F`, `%` devient `%25`.
2. **Ne fais pas les deux à la fois.** Une connexion définie par variable d'environnement
   **masque** celle créée dans l'interface (c'est le sens de l'avertissement déjà présent en
   commentaire dans `.env.example`). Choisis la méthode B **ou** la méthode C.

Encodage rapide en PowerShell si besoin :

```powershell
Add-Type -AssemblyName System.Web
[System.Web.HttpUtility]::UrlEncode('Mon@MotDePasse:1')
```

---

## 5. Que choisir dans ton cas

| Ta situation | Méthode |
|---|---|
| tu ne déplaces plus le dossier, tu n'utilises pas `kill` | **A** suffit |
| tu vas parfois tout casser, ou tu changes de PC | **B** (`airflow_settings.yaml`) |
| tu préfères ne pas avoir de fichier de mot de passe dans le dossier | **C** (`.env`) |

Dans **tous** les cas, les 9 tables `raw` et les 11 tables des marts ne sont **pas** concernées :
elles vivent dans SQL Server. Recréer les connexions ne t'oblige **jamais** à recharger les
données, ni à relancer `dbt build`.

---

## 6. Après avoir recréé les connexions : que relancer ?

Rien, en principe. Vérifie seulement :

```powershell
cd C:\Users\khale\dev\olist-dw-student-main
astro dev bash
```

```bash
airflow dags list | grep -i -E "test_sql|load_raw|dbt_olist"
exit
```

Puis, dans l'interface, déclenche `test_sql_connection` : **7/7 verts** = c'est réparé.

Si un DAG de chargement échoue alors que le test est vert, le problème n'est plus la
connexion : regarde `docs/05_depannage.md` §1.

---

## Récapitulatif en une image

```
   Windows                          Docker
   ────────────────────────────────────────────────────────
   SQL Server Express               Airflow (conteneurs)
     OlistDW                          base de metadonnees
     ├── raw.*  (9 tables)  ◄──────────  connexions
     ├── staging.*                       mssql_raw   ──┐
     └── marts.*  (11 tables)            mssql_dbt   ──┤
                                         │              │
   « survit a tout »                     │  « jetable » │
   rien a recharger                      │  a recréer   │
                                         └──────────────┘
                                        (kill, deplacement,
                                         down -v)
```

C'est la distinction à retenir : **ton travail (les données) est en sécurité, seuls les deux
identifiants de connexion sont volatiles.**
