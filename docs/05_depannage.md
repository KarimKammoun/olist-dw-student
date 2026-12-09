# 05 — Dépannage

Chaque ligne suit le même schéma : **symptôme exact → cause → correction**.

> **Les chemins cités sont des exemples.** Le projet fonctionne dans **n'importe quel
> dossier**, y compris `C:\Users\<toi>\dev\olist-dw-student-main`. Ce qui compte :
> être **à la racine** (le dossier qui contient `Dockerfile`) et **hors d'un dossier
> synchronisé** (OneDrive). Remplace les chemins par les tiens.

---

## 0. Docker et la construction de l'image

> **Avant tout : adapte les chemins.** Les guides citent `C:\dev\olist-dw-student`. **Le
> chemin exact n'a aucune importance** : ce qui compte est d'être **à la racine du projet**
> (le dossier qui contient `Dockerfile`) et **hors d'un dossier synchronisé**. Un dossier
> comme `C:\Users\<toi>\dev\olist-dw-student-main` convient parfaitement.

| Symptôme | Cause | Correction |
|---|---|---|
| `failed to authorize: … TLS handshake timeout` sur `astrocrpublic.azurecr.io` | l'image de base Astro vient d'un registre **distant** : Docker doit le joindre. Réseau lent, VPN, proxy d'entreprise ou antivirus qui inspecte le TLS | relancer `astro dev restart` (§0.1) ; si ça se répète, suivre §0.2 |
| `failed to solve: … i/o timeout` ou `connection reset` sur un `apt-get` ou un `pip install` | même cause, sur un autre serveur (Debian, PyPI, Microsoft) | relancer ; au 3ᵉ échec, changer de réseau (partage de connexion) |
| `port is already allocated` | un conteneur tourne déjà sur 8080 | `astro dev stop`, ou fermer ce qui occupe le port |
| Le build repart de zéro à chaque `restart` | `--no-cache`, ou fichier modifié tôt dans le `Dockerfile` | ne pas mettre `--no-cache` ; l'ordre des couches est déjà optimisé |
| `Access is denied` sur `requirements.txt` (attribut lecture seule) | attribut hérité d'un ZIP ou d'une copie depuis une clé USB | §0.4 |
| `mkdir ...\tests: Access is denied` **alors que les fichiers s'écrivent** | `attrib` inutile : c'est le **partage de dossiers Docker Desktop** qui refuse la création du dossier | §0.5 |

### 0.1 Le premier réflexe (suffit dans la majorité des cas)

```powershell
cd C:\dev\olist-dw-student
astro dev restart
```

Le téléchargement de l'image de base est un **`docker pull`** : Docker garde ce qu'il a déjà
téléchargé, donc une relance reprend où elle s'était arrêtée. Deux ou trois tentatives
viennent à bout d'un `TLS handshake timeout`.

Si tu veux le faire à la main, hors d'Astro :

```powershell
docker pull astrocrpublic.azurecr.io/runtime:3.1-24-base
```

Attendu : `Status: Downloaded newer image` (ou `Image is up to date`). Une fois cette ligne
obtenue, `astro dev restart` n'a plus besoin du réseau.

### 0.2 Si le blocage persiste

1. **Redémarrer Docker Desktop** (icône de la baleine → *Restart*), puis réessayer.
2. **Changer de réseau** : partage de connexion du téléphone (`TLS handshake timeout` vient
   très souvent d'un Wi-Fi d'entreprise ou d'un proxy).
3. **Vérifier le proxy** : `docker info | findstr -i proxy`. S'il y a un proxy, Docker
   Desktop doit être configuré dans *Settings → Resources → Proxies*.
4. **Antivirus / pare-feu** : Avast, Kaspersky et certains filtres web d'entreprise cassent
   le TLS vers `*.azurecr.io`. Test : désactiver temporairement l'inspection HTTPS.

> **Ce n'est jamais un problème du projet.** Le dépôt ne fait que demander l'image
> `runtime:3.1-24-base` fournie par Astronomer. Aucun fichier du dépôt n'entre en jeu
> avant l'étape 4 du `Dockerfile`.

### 0.3 Ne pas « réparer » avec `kill`

`astro dev kill` ne résout pas un problème de téléchargement d'image, et il **supprime la
base Airflow**, donc les connexions `mssql_raw` et `mssql_dbt` (à recréer ensuite).

### 0.4 `Access is denied` sur `requirements.txt` ou sur `tests`

Symptôme exact :

```
PS C:\dev\olist-dw-student-main> astro dev start
Adding 'astro-run-dag' package to requirements.txt unsuccessful: open ./requirements.txt: Access is denied.
Removing line 'astro-run-dag' package from requirements.txt unsuccessful: open ./requirements.txt: Access is denied.
Error: error building, (re)creating or starting project containers:
       Error response from daemon: mkdir C:\dev\olist-dw-student-main\tests: Access is denied.
```

**Ce n'est pas un problème du projet.** `astro dev start` **écrit** dans le dossier du
projet, à chaque démarrage, avant même de construire l'image :

| Écriture d'Astro | Pourquoi |
|---|---|
| il ajoute `astro-run-dag` à `requirements.txt` | c'est un paquet maison qu'il fait installer dans l'image ; il l'ajoute puis le retire |
| il crée le dossier `tests\` | emplacement par défaut de ses tests de DAG (le projet n'en a pas, Astro le crée) |

Windows refuse ces deux écritures. Le dossier (ou le fichier) est donc **protégé en
écriture**. Quatre causes possibles, dans l'ordre de fréquence.

#### Le raccourci : le script

Il fait les quatre tests d'un coup, corrige ce qui est corrigeable et affiche un verdict.
Il ne modifie aucun fichier du projet :

```powershell
cd C:\dev\olist-dw-student-main
Get-ChildItem .\scripts
.\scripts\fix_windows_permissions.ps1
```

> **Vérifie d'abord que le script est là.** Si `Get-ChildItem .\scripts` n'affiche que
> `export_code.py`, ton dossier vient d'une **archive ZIP antérieure** au script
> (`The term ... is not recognized`). Deux solutions : re-télécharger l'archive, ou faire la
> correction du §0.5 qui ne demande aucun fichier. **La correction la plus simple est le
> §0.5, plus bas** : elle règle le problème sans script.

Si PowerShell refuse le script (`... n'est pas signé numériquement`) :

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\fix_windows_permissions.ps1
```

En dernier recours, en **administrateur** :

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\fix_windows_permissions.ps1 -TakeOwnership
```

#### À la main : test 1 — le dossier accepte-t-il une écriture ?

```powershell
cd C:\dev\olist-dw-student-main
Set-Content .\__test.txt "ok"
Remove-Item .\__test.txt
```

- **Ça passe** → le dossier accepte l'écriture des **fichiers** : le problème n'est donc ni
  l'attribut lecture seule, ni l'antivirus. C'est un autre cas, traité au **§0.5** (le plus
  fréquent en pratique : `mkdir tests` refusé alors que les fichiers s'écrivent).
- **`Access to the path ... is denied`** → le **dossier** est protégé. Continue au test 2.

### 0.5 `mkdir ...\tests: Access is denied` alors que les fichiers s'écrivent bien

Symptôme exact :

```
PS C:\dev\olist-dw-student-main> Set-Content .\__test.txt "ok"      -> OK
PS C:\dev\olist-dw-student-main> (Get-Item .\requirements.txt).IsReadOnly
False
PS C:\dev\olist-dw-student-main> astro dev start
Error response from daemon: mkdir C:\dev\olist-dw-student-main\tests: Access is denied.
```

Ici `attrib -r -s` ne change rien, et `__test.txt` se crée sans problème : **ce n'est pas un
attribut**. Analyse exacte du message :

- `Error response from daemon` = le message vient du **moteur Docker**, pas d'Astro ;
- `mkdir <dossier du projet>\tests` = Docker Desktop reçoit du moteur Linux l'ordre de créer
  le dossier `tests` **sur Windows**, dans le projet.

Docker Desktop rend les dossiers du PC visibles dans ses conteneurs par un partage de
dossiers. Si l'ordre de création d'un dossier est refusé alors que la création d'un fichier
passe, c'est **ce partage** qui est en cause, pas les permissions NTFS.

#### Correction 0 — supprimer les conteneurs fantomes de l'ANCIEN chemin

Si tu as **deplace** le projet (par exemple de `C:\dev\...` vers
`C:\Users\<toi>\dev\...`), il reste des conteneurs crees pour l'ancien chemin. Ils
n'apparaissent pas dans `astro dev ps` mais ils bloquent le nom des conteneurs et des
volumes, et le message d'erreur peut continuer a citer **l'ancien dossier**. A faire une fois,
apres le deplacement :

```powershell
cd <le NOUVEAU dossier du projet>
astro dev stop
docker ps -a --filter "name=olist-dw" --format "{{.Names}}`t{{.Status}}"
```

S'il en reste (statut `Exited` ou `Created`) :

```powershell
docker rm -f (docker ps -aq --filter "name=olist-dw")
```

Puis reprends a la correction 1. **Ne lance jamais `astro dev kill`** : il supprime la base
Airflow, donc les connexions `mssql_raw` et `mssql_dbt` (a recreer ensuite).

#### Correction 1 — accorder l'accès au partage (le plus probable)

1. Docker Desktop → icône **⚙ Settings** → **Resources** → **File sharing**.
2. La liste doit contenir **`C:\dev`** (ou `C:\`). S'il n'y est pas : **+** → ajoute `C:\dev`
   → **Apply & restart**.
3. Paramètres Windows → **Réseau et Internet** → *Paramètres de partage avancés* →
   **Partage de fichiers et d'imprimantes** : **activé** pour le réseau *Privé*
   (Docker en a besoin pour exposer `C:\dev` au moteur Linux).
4. Dans Docker Desktop → **Settings → General** → *Use the WSL 2 based engine* doit rester
   **coché** (c'est le mode normal ; ne pas le décocher pour « réparer »).

Puis :

```powershell
cd C:\dev\olist-dw-student-main
astro dev start
```

#### Correction 2 — tester directement si Docker peut créer ce dossier

Avant de relancer Astro (qui prend des minutes), ce test répond en 5 secondes :

```powershell
docker run --rm -v "C:\dev\olist-dw-student-main:/projet" alpine mkdir /projet/tests
```

- **Aucun message** → Docker peut créer le dossier, `astro dev start` va passer.
- **`permission denied`** ou **`Access is denied`** → le problème est bien le partage :
  reprends la correction 2, ou déplace le projet sur un disque **local** (`C:`, pas `D:`
  amovible, pas un dossier synchronisé).

```powershell
# nettoyage du dossier de test s'il a été créé
Remove-Item .\tests -Force -Recurse -ErrorAction SilentlyContinue
```

#### Correction 3 — vérifier que le dossier `tests` n'existe pas en double

```powershell
Test-Path .\tests
Get-ChildItem -Force -Directory | Select-Object Name, Attributes
```

- `Test-Path` → `True` et `astro dev start` échoue quand même : un fichier (pas un dossier)
  porte le nom `tests`, ou le dossier appartient à un autre compte Windows. Supprime-le :
  `Remove-Item .\tests -Force -Recurse`.

#### Correction 4 — repartir d'un dossier vraiment neuf

Si les corrections 2 et 3 échouent, c'est que ce dossier est
dans un état que Windows ne veut plus modifier (extraction interrompue, ACL héritées,
dossier verrouillé par un antivirus). Un dossier neuf, créé par Windows lui-même, règle
alors définitivement le cas :

```powershell
# 0. adapte $Projet a TON chemin (le dossier qui contient Dockerfile)
$Projet = "C:\Users\khale\dev\olist-dw-student-main"

# 1. garder .env (il n'est dans aucun ZIP)
Copy-Item "$Projet\.env" "$env:USERPROFILE\dev\.env.sauvegarde"

# 2. recreer un dossier neuf a partir du dernier ZIP
Remove-Item $Projet -Recurse -Force
Expand-Archive -Path "$env:USERPROFILE\Downloads\olist-dw-student-main.zip" -DestinationPath (Split-Path $Projet) -Force

# 3. remettre .env, verifier que Docker peut ecrire, demarrer
cd $Projet
Copy-Item "$env:USERPROFILE\dev\.env.sauvegarde" .env
docker run --rm -v "${Projet}:/projet" alpine mkdir /projet/tests
Remove-Item .\tests -Recurse -Force -ErrorAction SilentlyContinue
astro dev start
```

> **Si `Remove-Item -Recurse` échoue** (« accès refusé » sur un fichier), c'est le signe que
> quelque chose tient le dossier : ferme Docker Desktop, SSMS et l'Explorateur, puis
> réessaie. **Ne supprime jamais `C:\dev` en entier** sans avoir copié `.env` ailleurs.

---

#### Test 2 — où est le dossier ?

```powershell
cd C:\dev\olist-dw-student
Get-Location | Select-Object Path
Get-Item . | Select-Object FullName, Attributes
```

`Attributes` contient `ReadOnly` ? Et le chemin passe-t-il par `OneDrive`, `Bureau`,
`Documents`, `Téléchargements`, `C:\Program Files` ou `C:\Windows` ?

- **Dans OneDrive / un dossier synchronisé** : c'est la cause la plus fréquente. La
  synchronisation verrouille les fichiers, et Docker les lit pendant ce temps. Déplace le
  projet **hors de toute synchronisation** : `C:\dev\olist-dw-student`.
- **`Attributes` contient `ReadOnly`** : le dossier a été copié depuis un CD, une clé USB,
  un partage réseau, ou extrait d'un ZIP qui a conservé l'attribut. Corrige :

```powershell
attrib -r -s C:\dev\olist-dw-student-main /s /d
```

  (`/s` = tous les sous-dossiers, `/d` = les dossiers eux-mêmes.)

#### Test 3 — le fichier `requirements.txt` est-il en lecture seule ?

```powershell
Get-Item .\requirements.txt | Select-Object Name, Attributes, IsReadOnly
```

`IsReadOnly : True` → retire l'attribut :

```powershell
Set-ItemProperty .\requirements.txt -Name IsReadOnly -Value $false
```

Puis relance `astro dev start`.

#### Test 4 — un antivirus ou « Accès contrôlé aux dossiers » bloque l'écriture

Windows Defender a une fonction *Contrôle des dossiers* (Controlled folder access) qui
interdit à un programme non autorisé d'écrire dans certains dossiers. Symptôme : le test 1
échoue **même dans `C:\dev`**, et `attrib` ne change rien.

*Sécurité Windows → Protection contre les virus et menaces → Gérer les ransomware →
Accès contrôlé aux dossiers* : soit tu la désactives le temps du démarrage, soit tu ajoutes
`astro.exe` et `Docker Desktop.exe` à la liste des applications autorisées.

Même chose si un antivirus tiers (Avast, Kaspersky, ESET) « protège » le dossier : mets
`C:\dev` en exclusion.

#### Après la correction

```powershell
cd C:\dev\olist-dw-student
astro dev start
```

Tu dois voir `Adding 'astro-run-dag' package to requirements.txt` **sans** `unsuccessful`,
puis la construction de l'image.

> **Deux mauvaises « solutions » à ne pas appliquer.** 1) Mettre `requirements.txt` en
> lecture seule pour faire taire le message : Astro échouera quand même, et l'image n'aura
> pas les paquets. 2) Refaire le projet ailleurs sans rien changer : le dossier neuf hérite
> du même emplacement protégé.

> **Si le dossier s'appelle `...-main`**, c'est une archive ZIP téléchargée depuis GitHub
> (`Download ZIP` → `olist-dw-student-main.zip`), pas un `git clone`. Voir §0.6 juste en
> dessous : l'archive elle-même est saine, c'est l'**extraction** qui pose problème.

### 0.6 Travailler depuis le ZIP de GitHub (`...-main`)

On peut tout à fait utiliser le projet sans Git : l'archive contient **les 121 entrées** du
dépôt, y compris les 9 fichiers de données (110 Mo). Une seule chose manque, comme avec un
`git clone` : **`.env`** (il n'est pas versionné, `docs/06_ce_que_git_ignore.md`).

#### Étape 0 — le bon dossier (à vérifier en premier)

Le dossier **doit** être hors de toute synchronisation. `C:\Users\<toi>\dev\...` convient
**à condition** que `dev` ne soit pas lui-même synchronisé (OneDrive peut synchroniser tout le
profil utilisateur, y compris `Bureau`, `Documents` et parfois le profil entier).

```powershell
cd <ton dossier de projet>
$env:OneDrive
(Get-Location).Path
```

- Si la 2ᵉ ligne commence par la valeur de la 1ʳᵉ → **le projet est synchronisé**, déplace-le
  vers `C:\dev\olist-dw-student-main` (hors profil).
- Sinon, c'est bon : Windows ne verrouille pas les fichiers.

Vérifie aussi que l'accès est bien à toi :

```powershell
Get-Acl . | Select-Object Owner
whoami
```

Les deux doivent désigner **ton** compte. S'ils diffèrent, un dossier extrait en
administrateur peut appartenir à `Administrateurs` : c'est le cas où `mkdir` échoue alors que
les fichiers s'écrivent.

#### Étape 1 — extraire proprement

Un clic droit → **Extraire tout...** dans Windows, puis le dossier `Téléchargements` : c'est
précisément là que les problèmes de droits apparaissent (dossier synchronisé, contenu de
`Téléchargements` protégé, attributs hérités de l'archive).

Extrais plutôt vers un dossier simple, hors synchronisation :

```powershell
cd C:\dev
Expand-Archive -Path "$env:USERPROFILE\Downloads\olist-dw-student-main.zip" -DestinationPath C:\dev -Force
cd C:\dev\olist-dw-student-main
```

`Expand-Archive` n'est pas parfait sur les attributs ; c'est le script qui s'en occupe.

> **Dossier imbriqué ?** Si l'archive a été extraite avec l'option « Extraire tout » de
> Windows, tu obtiens parfois `C:\dev\olist-dw-student-main\olist-dw-student-main`. Vérifie
> d'être au niveau du `Dockerfile` :
>
> ```powershell
> Get-ChildItem C:\dev\olist-dw-student-main
> ```
>
> Tu dois voir `Dockerfile`, `.astro`, `dags`, `include`, `requirements.txt`. Sinon,
> descends d'un niveau (`cd .\olist-dw-student-main`) ou remonte.

#### Étape 2 — rendre le dossier écrivable, puis vérifier

```powershell
cd C:\dev\olist-dw-student-main
.\scripts\fix_windows_permissions.ps1
```

Attendu : `TOUT EST BON : le dossier accepte les ecritures.`

#### Étape 3 — créer `.env` et démarrer

```powershell
cd C:\dev\olist-dw-student-main
Copy-Item .env.example .env
Get-Content .env | Select-String "TEST_CONNECTION"
astro dev start
```

Attendu sur la première ligne d'Astro : `Adding 'astro-run-dag' package to requirements.txt`
**sans** le mot `unsuccessful`, puis la construction de l'image.

#### Ce qu'on perd sans Git (et comment le rattraper)

| Sans `git clone` | Conséquence | Solution |
|---|---|---|
| pas de `git pull` | pour récupérer une mise à jour, il faut re-télécharger le ZIP et comparer à la main | quand le projet est stable, un `git clone` reste plus simple |
| pas d'historique | impossible de voir ce qui a changé entre deux versions | `git clone` |
| pas de `git status` | on ne sait pas si un fichier a été modifié depuis l'extraction | `git clone` |
| attributs parfois hérités du ZIP | `Access is denied` | étape 2 ci-dessus |

Le code, les données et les scripts SQL, eux, sont **identiques** : les compteurs attendus
(`99 441` commandes, `PASS=147`) ne changent pas.

---

### 0.7 Un fichier semble manquer après un `git clone`

`.env` n'est **pas** dans le dépôt : c'est volontaire (fichier d'environnement, donc de
secrets). Le créer :

```powershell
cd C:\dev\olist-dw-student
Copy-Item .env.example .env
Get-Content .env | Select-String "TEST_CONNECTION"     # ...=Enabled
astro dev restart                                      # .env n'est lu qu'au demarrage
```

Les autres absences (`target/`, `dbt_packages/`, `logs/`, `tests/`) sont normales : ils sont
recréés automatiquement. La liste complète, avec ce que chaque fichier fait et ce que tu dois
faire : `docs/06_ce_que_git_ignore.md`.

---

## 1. Connexion à SQL Server

### 1.0 `20002 ... TDS server connection failed (host.docker.internal)`

Erreur complète (écran **Admin → Connections**, bouton **Test**) :

```
(18456, b'DB-Lib error message 20018, severity 14\nGeneral SQL Server error:
Check messages from the SQL Server\nDB-Lib error message 20002, severity 9\n
TDS server connection failed (host.docker.internal)\nDB-Lib error message
20002, severity 9\nTDS server connection failed (host.docker.internal)\n')
```

**Le `18456` est un leurre** : ici il vient du pilote **FreeTDS** (utilisé par `pymssql`),
et non de SQL Server. C'est un message générique pour « la conversation TDS n'a pas pu
s'établir ». `20002 TDS server connection failed` est la vraie information : **FreeTDS n'a
jamais joint le serveur**, la requête n'a donc pas atteint SQL Server. Aucun mot de passe
n'est en cause.

Preuve que la connexion est bien configurée (à vérifier avant tout) :

```powershell
cd C:\Users\khale\dev\olist-dw-student-main     # la RACINE, jamais dags\
astro dev bash
airflow connections list --output table | grep -i mssql
```

Les deux lignes doivent montrer `host.docker.internal`, `1433`, `OlistDW` et le bon login.
Si c'est le cas, le problème est **réseau**, pas authentification.

#### Étape 1 — le réseau, en une commande (aucun script à taper)

Depuis **PowerShell**, à la racine du projet (le dossier qui contient `Dockerfile`) :

```powershell
docker run --rm --add-host=host.docker.internal:host-gateway alpine sh -c "nc -z -w5 host.docker.internal 1433 && echo TCP_OK || echo TCP_FAIL"
```

| Sortie | Signification |
|---|---|
| `TCP_OK` | le conteneur joint SQL Server sur 1433 → le problème est l'**authentification** (§1.2) |
| `TCP_FAIL` | le conteneur **n'atteint pas** SQL Server → réseau : étapes 1 bis, 2 et 3 |
| `docker: Error ... pull access denied` / pas de réseau | Docker n'arrive pas à télécharger `alpine` : relance, ou utilise l'étape 1 ter |

> **Pourquoi pas un script Python ?** PowerShell n'a pas d'opérateur `<<` (le « here-doc » de
> bash) : `python - <<'EOF'` y produit `The '<' operator is reserved for future use`. Et le
> code Python tapé ligne par ligne dans PowerShell échoue aussi. D'où la commande unique
> ci-dessus, qui ne contient que du PowerShell.

#### Étape 1 bis — le test décisif : SQL Server OU Docker en cause ?

`Test-NetConnection localhost -Port 1433` **ne prouve rien** pour Docker : `localhost` passe
par l'interface de bouclage (`::1`, `127.0.0.1`) et peut réussir alors que SQL Server
n'accepte **que** le local.

```powershell
Get-NetIPAddress -AddressFamily IPv4 |
  Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
  Select-Object InterfaceAlias, IPAddress
```

> **Piege : quelle adresse choisir ?** Prends celle de ta carte **physique** :
> `Wi-Fi` ou `Ethernet`. **Pas** `VMware Network Adapter VMnet*`, ni
> `vEthernet (WSL)`, ni `vEthernet (Default Switch)` : ce sont des cartes virtuelles
> qui ne correspondent pas a l'adresse que Docker utilise pour joindre ton PC.
>
> C'est exactement pour ca que tester une adresse VMware ne prouve rien : `192.168.x.1`
> sur une carte `VMnet*` est le bout de la carte virtuelle, pas la machine vue par Docker.

```powershell
Test-NetConnection 10.27.14.143 -Port 1433      # remplace par l'adresse Wi-Fi/Ethernet
Test-NetConnection host.docker.internal -Port 1433   # ce que Docker resolut reellement
```

La 2e commande est la plus parlante : `host.docker.internal` est resolu par Windows
(données par Docker Desktop) vers l'adresse que les conteneurs utilisent.

| Résultat | Verdict | Suite |
|---|---|---|
| `TcpTestSucceeded : True` **et** l'étape 1 (conteneur) dit `tcp ok` | tout va bien côté réseau | le problème est l'authentification → §1.2 |
| `True` ici mais `refused`/`timed out` depuis le conteneur | SQL Server écoute, c'est **Docker** qui n'atteint pas la machine | redémarrer Docker Desktop, puis revoir `host.docker.internal` |
| **`False`** sur l'adresse Wi-Fi/Ethernet | SQL Server **n'écoute pas** sur le réseau : il est limité au bouclage | étapes 2 et 3 |
| `True` sur une adresse `VMware`/`vEthernet` mais `False` sur Wi-Fi/Ethernet | sans valeur : tu as testé une carte virtuelle | refais le test sur Wi-Fi/Ethernet |

Si `Test-NetConnection` sur l'adresse LAN affiche `False` **alors que** `Test-NetConnection
localhost` affiche `True`, tu as la preuve que SQL Server n'écoute qu'en local : c'est
exactement le cas que corrige l'étape 3.

#### Étape 1 ter — dans le conteneur, avec le code du projet

Il existe déjà un diagnostic complet dans le dépôt, qui teste le pilote ODBC, le DNS, le
port, le login et les droits d'écriture. Depuis **la racine du projet** :

```powershell
cd C:\Users\khale\dev\olist-dw-student-main     # la racine, PAS dags\
astro dev bash
python include/olist_raw/diagnose.py
exit
```

Il affiche `OK ...` à chaque étape réussie, et s'arrête sur la première qui échoue **en
disant quoi faire**. C'est l'outil à utiliser en priorité : il est écrit pour ce projet.

> **`this is not an Astro project directory`** : `astro dev bash` doit être lancé depuis la
> **racine** (le dossier qui contient `Dockerfile` et `.astro`), jamais depuis `dags\`.
> Vérifie avec `Get-ChildItem Dockerfile`.

**Vérifier la résolution du nom et le port depuis le conteneur** (une seule ligne, sans
script) :

```powershell
docker exec -it $(docker ps -qf name=scheduler) sh -c "getent hosts host.docker.internal; nc -z -w5 host.docker.internal 1433 && echo TCP_OK || echo TCP_FAIL"
```

#### Étape 2 — SQL Server écoute-t-il vraiment sur 1433, et pas seulement en local ?

C'est la cause la plus fréquente sur SQL Server **Express**. Depuis Windows :

```powershell
Get-NetTCPConnection -LocalPort 1433 -State Listen -ErrorAction SilentlyContinue |
  Select-Object LocalAddress, LocalPort, OwningProcess
```

| `LocalAddress` | Verdict |
|---|---|
| `0.0.0.0` ou `::` | écoute sur **toutes** les interfaces : Docker peut le joindre |
| `127.0.0.1` ou `::1` seulement | écoute **uniquement en local** : Docker **ne peut pas** le joindre → étape 3 |

#### Étape 3 — activer l'écoute réseau (TCP/IP + port fixe)

1. `SQLServerManager17.msc` (2025) — ou `16` (2022), `15` (2019).
2. **SQL Server Network Configuration → Protocols for `<ton_instance>` → TCP/IP → Enable**.
3. Double-clic **TCP/IP** → onglet **IP Addresses** :
   - **IPAll** : *TCP Dynamic Ports* **vide**, *TCP Port* = `1433` ;
   - **IP1**…**IP10** : *TCP Dynamic Ports* **vide**, *TCP Port* `1433` sur celui qui porte
     l'adresse `0.0.0.0` (souvent vide dans une installation par défaut) ;
   - **IP Addresses → IPAll → `Enabled` = Yes**.
4. **SQL Server Services** → **SQL Server (`<ton_instance>`)** → **Restart**.
5. Refaire l'étape 2 : `LocalAddress` doit maintenant être `0.0.0.0` ou `::`.

#### Étape 4 — le pare-feu

```powershell
Get-NetFirewallRule -DisplayName "SQL Server 1433*" -ErrorAction SilentlyContinue
```

Vide → créer la règle (`docs/01_installation.md` §2.3), en incluant les réseaux Docker :

```powershell
New-NetFirewallRule -DisplayName "SQL Server 1433 (local + Docker)" `
  -Direction Inbound -Protocol TCP -LocalPort 1433 -Action Allow `
  -RemoteAddress LocalSubnet,127.0.0.1,172.16.0.0/12,192.168.65.0/24
```

#### Étape 5 — SQL Server ne répond toujours pas : le mode d'authentification

Si le nom se résout, le port répond, mais le login est refusé (`18456` **cette fois avec**
`Login failed for user`), c'est le mode mixte : (`docs/01_installation.md` §2.2, ou
`include/sql/91c_enable_mixed_mode.sql`).

> **Ne perds pas de temps sur les mots de passe.** Tant que l'étape 1 ne dit pas `tcp ok`,
> aucun mot de passe ne peut fonctionner : la requête n'arrive pas au serveur.

### 1.1 Le tableau des erreurs de connexion

| Symptôme | Cause | Correction |
|---|---|---|
| `20002 ... TDS server connection failed (host.docker.internal)` | **FreeTDS ne joint pas le serveur** : TCP/IP désactivé, port dynamique, ou SQL Server qui n'écoute qu'en `127.0.0.1` | §1.0 (le `18456` qui l'accompagne est un leurre) |
| `Test-NetConnection` → `TcpTestSucceeded : False` | TCP/IP désactivé, port dynamique, ou service non redémarré | `docs/01_installation.md` §2.1 |
| Fonctionne sur Windows, mais `tcp_port` **rouge** dans Docker | pare-feu, ou `localhost` dans la connexion | règle pare-feu §2.3 ; `host.docker.internal` dans l'UI |
| `Login failed for user '…' (18456)` | mode Windows seul, mot de passe faux, login *Disabled* | `include/sql/91c_enable_mixed_mode.sql`, puis `91a_fix_logins.sql` |
| `Cannot open database "OlistDW" (4060)` | le login n'a pas d'utilisateur dans la base | `include/sql/91a_fix_logins.sql` |
| Tâche `permissions` rouge | le login ne peut pas écrire dans `raw` | les `GRANT` de `01_admin_setup_reference.sql` |
| `connect() got an unexpected keyword argument` | une option ODBC dans le champ **Extra** | vider **Extra** |
| La connexion a disparu de l'UI | `astro dev kill` supprime la base Airflow | recréer `mssql_raw` et `mssql_dbt` |

---

### 1.2 Prouver le mode d'authentification (SQL Server refuse les logins SQL)

Si l'étape 1 dit `tcp ok` mais que le *Test* échoue, la cause est presque toujours le **mode
d'authentification** : SQL Server n'accepte que les comptes Windows, et un login SQL comme
`olist_ingest_login` est refusé (`18456`).

**Ce n'est pas le mot de passe.** Et ce n'est **pas** `.env` : voir §1.3.

Dans SSMS, en **Windows Authentication**, exécute :

```sql
SELECT SERVERPROPERTY('IsIntegratedSecurityOnly') AS windows_only;
-- 1 = SEULEMENT Windows  -> les logins SQL sont refuses, c'est la cause
-- 0 = mode mixte OK
```

Si c'est `1`, deux façons de corriger :

**A. par l'interface** (recommandé) : SSMS → clic droit sur l'instance → **Properties** →
**Security** → **SQL Server and Windows Authentication mode** → OK, puis redémarrer le
service :

```powershell
Restart-Service 'MSSQL$SQLEXPRESS' -Force      # remplace par TON nom d'instance
```

**B. par le registre** (sans interface) : `include/sql/91c_enable_mixed_mode.sql`, qui
contient la procédure et la vérification.

Après le redémarrage, vérifie que le login est **activé** (et non *Disabled*) :

```sql
SELECT name, is_disabled FROM sys.server_principals
WHERE name IN ('olist_ingest_login','olist_dbt_login');   -- is_disabled = 0
```

Puis, dans Airflow, **Test** sur `mssql_raw`. S'il passe, c'était bien le mode
d'authentification.

### 1.2.1 `diagnose.py` : le réseau est vert, `login refused (18456)`

C'est **le** cas typique, et il est enfin sans ambiguïté :

```
OK  connection mssql_raw: host=host.docker.internal port=1433 database=OlistDW login=olist_ingest_login
OK  ODBC Driver 18 for SQL Server installed          <- le pilote est la
OK  host.docker.internal -> 192.168.65.254           <- le DNS est la
OK  TCP port 1433 reachable                          <- LE RESEAU EST BON
FAILED: login refused: ('28000', "[28000] [Microsoft][ODBC Driver 18 for SQL Server]
        [SQL Server]Login failed for user 'olist_ingest_login'. (18456)")
```

Le raisonnement est direct : **la requête est arrivée jusqu'à SQL Server** (sinon on aurait
`20002 TDS` ou `timed out`), et SQL Server a répondu « je ne connais pas cet utilisateur ».
La cause est donc **dans SQL Server**, et il n'y en a que trois.

| # | Cause | Test dans SSMS (en **Windows Authentication**, `USE master`) | Correction |
|---|---|---|---|
| 1 | **mode Windows seul** : seul un compte Windows est accepté | `SELECT SERVERPROPERTY('IsIntegratedSecurityOnly')` → `1` | §1.2 : passer en mode mixte + redémarrer le service |
| 2 | **mot de passe différent** de celui de la connexion | `SELECT PWDCOMPARE('OlistIngest2026!', password_hash) FROM sys.sql_logins WHERE name='olist_ingest_login';` → `1` = identique | `include/sql/91a_fix_logins.sql` (ou corriger la connexion Airflow) |
| 3 | **login désactivé ou verrouillé** | `SELECT name, is_disabled, LOGINPROPERTY(name,'IsLocked') FROM sys.server_principals WHERE name IN ('olist_ingest_login','olist_dbt_login');` | `91a` (débloque) ou `ALTER LOGIN ... ENABLE` |

**La correction la plus rapide** : exécuter `include/sql/91a_fix_logins.sql` en entier dans
SSMS. Il traite les trois causes d'un coup : il recrée le login s'il manque, **force** le mot
de passe à `OlistIngest2026!` / `OlistDbt2026!`, débloque et réactive les deux logins, puis
restaure l'utilisateur et les droits dans `OlistDW`.

Puis, dans Airflow : **Admin → Connections → `mssql_raw` → Test**. Il passe si les mots de
passe des connexions sont bien ceux posés par le script. Relance ensuite :

```powershell
cd C:\Users\khale\dev\olist-dw-student-main
astro dev bash
python include/olist_raw/diagnose.py
exit
```

Attendu : `OK MsSqlHook connected as olist_ingest_login on OlistDW` puis
`OK can create, fill and drop a table in raw`, et enfin `ALL CHECKS PASSED`.

> **Ne cherche pas ailleurs.** Si `TCP port 1433 reachable` est vert, ni le pare-feu, ni
> `host.docker.internal`, ni le port ne sont en cause. Toute modification de ces réglages est
> du temps perdu.

### 1.2.2 `No module named 'airflow'` en lançant `diagnose.py`

```
PS> python include/olist_raw/diagnose.py
FAILED: connection 'mssql_raw' not found (No module named 'airflow')
```

Ce message est **trompeur** : la connexion existe. Ce qui manque est **Airflow** — le script a
été lancé dans **PowerShell, sur Windows**, alors qu'Airflow n'est installé que **dans le
conteneur**. Le script ne peut pas lire la connexion et affiche « connexion introuvable ».

La règle : `diagnose.py` se lance **toujours** à l'intérieur du conteneur :

```powershell
cd C:\Users\khale\dev\olist-dw-student-main     # la racine du projet
astro dev bash                                    # on entre dans le conteneur
python include/olist_raw/diagnose.py              # ici Airflow existe
exit                                              # on ressort
```

Le prompt change : `PS C:\...>` (Windows) devient `astro@<id>:/usr/local/airflow$`
(conteneur). C'est le repère à surveiller. Tant que tu vois `PS`, tu es sur Windows.

### 1.2.3 « toutes mes requêtes SQL renvoient 0 »

Symptôme : après avoir exécuté les requêtes de contrôle (§1.2, §1.2.1), **toutes** renvoient
`0` — y compris `SERVERPROPERTY('IsIntegratedSecurityOnly')` (censé valoir `1` ou `0`) et
`PWDCOMPARE`.

**Une propriété du serveur ne peut pas valoir 0 par hasard.** Deux explications seulement.

#### A. La requête n'a pas été exécutée (le cas le plus fréquent)

`0` est la valeur affichée par l'onglet **Messages** de SSMS quand aucune instruction n'a
tourné : script vide, sélection partielle, ou `F5` sur une zone sans requête.

Vérifie que tu obtiens bien une **grille de résultats** (onglet *Results*, pas *Messages*) :

```sql
SELECT @@SERVERNAME AS instance, SERVERPROPERTY('IsIntegratedSecurityOnly') AS windows_only;
```

- Une grille avec deux colonnes → tu es bon endroit, continue en B.
- `Command(s) completed successfully` ou un onglet vide → la requête n'a pas été exécutée.

#### B. Tu regardes le résultat d'une AUTRE requête

Le `0` peut venir d'un `SELECT COUNT(*)` ou d'un `@@ROWCOUNT` resté à l'écran. Recharge
l'onglet avec `Ctrl+Shift+R` (nouvelle requête) avant de relancer.

#### Le test qui lève le doute : écrire dans une table de contrôle

```sql
USE master;
DROP TABLE IF EXISTS dbo._diag;
CREATE TABLE dbo._diag (k VARCHAR(50), v VARCHAR(200));
INSERT INTO dbo._diag VALUES
  ('instance',      CAST(@@SERVERNAME AS VARCHAR(200))),
  ('port_1433',     CAST((SELECT local_tcp_port FROM sys.dm_exec_connections
                          WHERE session_id = @@SPID) AS VARCHAR(50))),
  ('windows_only',  CAST(SERVERPROPERTY('IsIntegratedSecurityOnly') AS VARCHAR(50))),
  ('logins',        CAST((SELECT COUNT(*) FROM sys.server_principals
                          WHERE name IN ('olist_ingest_login','olist_dbt_login')) AS VARCHAR(50)));
SELECT * FROM dbo._diag;
```

Attendu typiquement :

| k | v |
|---|---|
| `instance` | `KHALE\SQLEXPRESS` (ton instance) |
| `port_1433` | `1433` |
| `windows_only` | `1` si le mode mixte est désactivé, `0` sinon |
| `logins` | `2` si les deux logins existent sur **cette** instance, `0` sinon |

> **Le cas `logins = 0` est révélateur.** Si les deux logins sont absents de l'instance à
> laquelle tu es connecté, alors **ce n'est pas l'instance qui répond sur 1433** : tu as créé
> (ou réparé) les logins sur une autre instance. C'est le scénario de la section suivante.

### 1.2.4 Deux instances SQL Server : la cause cachée

Un PC peut avoir **plusieurs instances** : `SQLEXPRESS` (installée par `winget` ou le
programme d'installation) et une instance par défaut, souvent installée avec les outils
**SSAS / Power BI / Visual Studio**. Une seule peut tenir le port **1433** : celle qui le
tient est celle que Docker joint — et ce n'est pas forcément celle où tu tapes tes requêtes.

Symptôme typique : `91a_fix_logins.sql` s'exécute sans erreur, les `EXECUTE AS` prouvent que
les droits sont bons, **et Airflow reçoit toujours `18456`**.

#### Diagnostic en deux requêtes

1. Dans SSMS, **sur la connexion que tu utilises** :

```sql
SELECT @@SERVERNAME AS instance_connectee,
       (SELECT local_tcp_port FROM sys.dm_exec_connections WHERE session_id = @@SPID) AS port;
```

2. **La même connexion** en forçant TCP 1433 : dans SSMS, *Connect → Database Engine*,
   **Server name** = `localhost,1433` (la virgule force TCP), Windows Authentication.

```sql
SELECT @@SERVERNAME AS instance_sur_1433,
       SERVERPROPERTY('InstanceName') AS nom_instance;
```

| Résultat | Verdict |
|---|---|
| `instance_connectee` = `instance_sur_1433` | une seule instance : le problème est ailleurs (§1.2, §1.2.1) |
| **noms différents** | **deux instances** : les logins ont été créés sur la mauvaise |

Depuis PowerShell, pour la liste brute des instances et des ports :

```powershell
Get-Service | Where-Object Name -like 'MSSQL*' | Select-Object Name, Status
Get-NetTCPConnection -LocalPort 1433 -State Listen | Select-Object LocalAddress, LocalPort, OwningProcess
Get-Process -Id (Get-NetTCPConnection -LocalPort 1433 -State Listen).OwningProcess | Select-Object Id, Path
```

Le `Path` du processus dit tout : `...MSSQL15.SQLEXPRESS...` = instance `SQLEXPRESS` ;
`...MSSQL17.MSSQLSERVER...` = instance **par défaut**, probablement celle du cours SSAS.

#### Correction

Le plus simple : **exécuter `include/sql/91a_fix_logins.sql` sur l'instance qui tient 1433**,
c'est-à-dire en se connectant avec **Server name = `localhost,1433`**. Les logins et les
droits seront alors créés là où Airflow regarde.

Si tu préfères garder les logins sur l'autre instance : rends le port 1433 à celle que tu
veux utiliser (SQL Server Configuration Manager → *Protocols* → *TCP/IP* → *IPAll* →
`TcpPort`), et laisse l'autre sur un port différent (`14330`) ou désactive son TCP.

Après la correction, `diagnose.py` doit passer de `FAILED ... 18456` à
`OK MsSqlHook connected`.

### 1.2.5 `windows_only = 0`, les deux logins présents, et pourtant `18456`

C'est l'état exact que montre la table de contrôle de §1.2.3 :

```
k               v
instance        KhaledKammoun\SQLEXPRESS
port_session    NULL          <- session locale, pas de port TCP : normal
windows_only    0             <- mode mixte ACTIF : les logins SQL sont autorisés
nb_logins_ici   2             <- les DEUX logins existent sur cette instance
```

**Le mode d'authentification est donc hors de cause, et les logins existent.** Il ne reste
qu'une chose : **le mot de passe stocké n'est pas celui de la connexion Airflow**, ou le
login n'est pas utilisable pour une autre raison (verrouillé, expiré, changement obligatoire).

> `port_session = NULL` : ce n'est pas une erreur. La requête tourne dans SSMS par mémoire
> partagée (session locale), pas par TCP. Ça n'indique rien sur le port 1433.

#### Vérifier les 3 causes restantes, en une requête

```sql
SELECT name,
       PWDCOMPARE('OlistIngest2026!', password_hash) AS ingest_ok,   -- 1 attendu
       PWDCOMPARE('OlistDbt2026!',    password_hash) AS dbt_ok,      -- 1 attendu
       LOGINPROPERTY(name, 'IsLocked')         AS is_locked,         -- 0 attendu
       LOGINPROPERTY(name, 'IsExpired')        AS is_expired,        -- 0 attendu
       LOGINPROPERTY(name, 'IsMustChange')     AS must_change,       -- 0 attendu
       LOGINPROPERTY(name, 'BadPasswordCount') AS bad_password_count -- 0 attendu
FROM sys.sql_logins
WHERE name IN ('olist_ingest_login', 'olist_dbt_login');
```

| Résultat | Cause | Correction |
|---|---|---|
| `ingest_ok = 0` | le mot de passe stocké **n'est pas** `OlistIngest2026!` | relancer `91a_fix_logins.sql` (il le force), puis revérifier |
| `is_locked = 1` | trop d'échecs : le login est verrouillé | `ALTER LOGIN olist_ingest_login WITH PASSWORD='OlistIngest2026!' UNLOCK;` |
| `is_expired = 1` ou `must_change = 1` | mot de passe expiré ou à changer | relancer `91a` (`CHECK_POLICY = OFF` supprime ces drapeaux) |
| **tout est bon** (`1`, `1`, `0`, `0`, `0`) | le login fonctionne **vraiment** | le problème est **côté Airflow** : mot de passe saisi différemment dans la connexion (espace, majuscule, copier-coller). Éditer `mssql_raw` et **retenir** le mot de passe |

#### Le test indépendant d'Airflow

Il ne dépend d'aucune connexion Airflow, uniquement de SQL Server :

```
SSMS > Connect > Database Engine
   Server name    : localhost,1433
   Authentication : SQL Server Authentication
   Login          : olist_ingest_login
   Password       : OlistIngest2026!
```

| Résultat | Conclusion |
|---|---|
| ✅ ça entre | SQL Server et le mot de passe sont bons → **c'est la connexion Airflow** qui contient un autre mot de passe (souvent un espace ou une majuscule) |
| ❌ `18456` **ici aussi** | le mot de passe stocké n'est réellement pas celui-là → `PWDCOMPARE` ci-dessus le confirme, relancer `91a` |

> **Sans interface** : `sqlcmd -S localhost,1433 -U olist_ingest_login -P "OlistIngest2026!" -d OlistDW -C -Q "SELECT SUSER_NAME()"`

#### Piège fréquent : un espace dans le champ Password d'Airflow

Le formulaire Airflow n'affiche pas les caractères : un espace ajouté en fin de champ, ou un
`!` devenu `1`, produit exactement `18456` avec une configuration par ailleurs correcte.
Ouvre la connexion, **efface** le champ mot de passe, retape-le à la main, **Save**, puis
**Test**.

### 1.2.6 `PWDCOMPARE` = 0 : le mot de passe stocké n'est pas le bon (fin du diagnostic)

Résultat observé :

```
name                  ingest_ok  dbt_ok  is_locked  is_expired  must_change  bad_password_count
olist_ingest_login        0         0        0          0           0              4
olist_dbt_login           0         0        0          0           0              2
```

**C'est la réponse finale.** `PWDCOMPARE` renvoie `1` seulement si le hachage stocké
correspond exactement au mot de passe testé. Ici : `0` pour les deux, avec aucun
verrouillage, aucune expiration, aucun changement obligatoire.

Ce que cela signifie, sans ambiguïté :

| Fait | Preuve |
|---|---|
| les logins existent | `nb_logins_ici = 2` (§1.2.3) |
| le mode mixte est actif | `windows_only = 0` (§1.2.3) |
| la bonne instance est utilisée | `instance = KhaledKammoun\SQLEXPRESS` (§1.2.3) |
| ils ne sont ni verrouillés, ni expirés, ni à changer | cette requête |
| **le mot de passe stocké est autre chose** | `ingest_ok = 0`, `dbt_ok = 0` |

`bad_password_count` = 4 et 2 confirme les tentatives refusées : SQL Server compte les échecs
depuis que ces logins existent.

#### Correction : 6 lignes de SQL

Le script **`include/sql/92_set_passwords.sql`** ne fait que cela — il ne touche ni aux
droits, ni aux bases, ni aux utilisateurs :

```sql
USE master;
GO
ALTER LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!', CHECK_POLICY = OFF;
GO
ALTER LOGIN olist_dbt_login WITH PASSWORD = 'OlistDbt2026!', CHECK_POLICY = OFF;
GO
ALTER LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!' UNLOCK;
ALTER LOGIN olist_dbt_login    WITH PASSWORD = 'OlistDbt2026!' UNLOCK;
GO
```

Chaque instruction est dans **son propre lot** (`GO`) : si l'une échoue, les suivantes
s'exécutent quand même — c'est ce qui manquait dans `91a`, dont les erreurs pouvaient passer
inaperçues en bas de l'onglet *Messages*.

#### Vérification immédiate

Relance la requête `PWDCOMPARE` : elle doit maintenant afficher **`1` et `1`**.

Puis le test qui compte vraiment (une **nouvelle** connexion, en TCP) :

```
SSMS > Connect > Database Engine
   Server name    : localhost,1433
   Authentication : SQL Server Authentication
   Login          : olist_ingest_login
   Password       : OlistIngest2026!
```

Si cette connexion réussit et qu'Airflow échoue encore, alors seulement il s'agit du champ
**Password** de la connexion Airflow (espace invisible, `!` saisi `1`) : §1.2.5.

#### Si `PWDCOMPARE` reste à `0` après le script

Deux possibilités, à tester dans cet ordre :

1. **le script n'a pas tourné sur cette instance** — vérifie qu'il n'y a pas d'erreur rouge
   dans l'onglet *Messages*, et que `USE master` est bien la première ligne exécutée ;
2. **la politique de domaine réécrit le mot de passe** — sur un PC géré par une entreprise,
   une stratégie de groupe peut imposer `CHECK_POLICY = ON`. Dans ce cas :

```sql
ALTER LOGIN olist_ingest_login WITH CHECK_POLICY = OFF;
GO
ALTER LOGIN olist_ingest_login WITH PASSWORD = 'OlistIngest2026!';
GO
SELECT PWDCOMPARE('OlistIngest2026!', password_hash) FROM sys.sql_logins WHERE name = 'olist_ingest_login';
GO
```

Une fois `1` obtenu, la connexion Airflow fonctionne avec ce mot de passe.

### 1.3 `.env` ne contient aucun mot de passe (et ce n'est pas un problème)

Question fréquente : « le `.env` ne contient pas le mot de passe ». **C'est normal et
volontaire.**

| Où vit quoi | Contenu |
|---|---|
| `.env` | réglages Airflow uniquement : `TEST_CONNECTION=Enabled`, délais d'import des DAGs |
| **connexions Airflow** (`mssql_raw`, `mssql_dbt`) | **host, port, base, login, mot de passe** |
| `.env` **optionnel** (méthode C) | `AIRFLOW_CONN_MSSQL_RAW=...` si tu veux définir la connexion par variable |

Preuve que le mot de passe est bien là où il faut :

```powershell
astro dev bash
airflow connections list --output table | grep -i mssql
exit
```

La colonne du mot de passe doit afficher la valeur (tronquée). Si elle est vide, c'est le
formulaire de la connexion qui est incomplet — pas `.env`.

`.env` ne doit **jamais** contenir les mots de passe SQL : il est lu par Airflow au démarrage,
mais les connexions, elles, vivent dans la base Airflow (recréées par
`docs/07_connexions_airflow.md`).

## 2. Airflow et les DAGs

### 2.0 Un chargement qui « prend beaucoup de temps » — est-ce bloqué ?

**Non, c'est le comportement normal.** Le total à charger est de **1 550 922 lignes**, dont
**1 000 163** pour `geolocation` seule : le chargement complet prend **5 à 20 minutes** selon
la machine, jamais quelques secondes. Détail, avec le temps par table :
`docs/02_airflow.md` §1 bis.

Comment distinguer « lent » de « bloqué » : ouvrir la tâche `load_to_raw` et lire l'onglet
**Logs**.

```
Found olist_geolocation_dataset.parquet (17.4 MB)
raw.geolocation: 1,000 / 1,000,163 rows sent       <- compteur toutes les 100 000 lignes
```

| Ce que tu vois | Verdict | Action |
|---|---|---|
| les compteurs augmentent | ça travaille | **attendre**, ne pas relancer |
| compteur figé 10+ minutes | réellement bloqué | §2.1 ci-dessous |
| aucune ligne `rows sent` | blocage à la lecture du fichier ou à la connexion | `SELECT COUNT(*) FROM raw.geolocation` dans SSMS |

Les trois causes de lenteur, dans l'ordre : `geolocation` (deux tiers du volume), la
**lecture** des gros JSON (15 à 37 Mo, plusieurs secondes avant la première insertion), et un
**dossier synchronisé ou un antivirus** qui ralentit chaque accès aux 110 Mo de fichiers.

**Ce qu'il ne faut pas faire** : lancer `run_all_raw_loads` *et* les 9 DAGs en même temps
(double chargement), cliquer plusieurs fois sur *Trigger*, ou relancer après 5 minutes
« parce que c'est long » (le `commit` est à la fin, on perd tout).

| Symptôme | Cause | Correction |
|---|---|---|
| `DagBag import timeout for …/dbt_olist.py` | `target/` ou `dbt_packages/` dans `dags/` : Cosmos lit tout le projet | supprimer `dags/dbt/olist/target` et `dbt_packages`, ou travailler dans `/tmp/dbtsnap` |
| Le DAG n'apparaît pas dans l'UI | erreur d'import Python | `astro dev logs --scheduler`, et lire la trace |
| `load_to_raw` échoue : « These columns … are missing in raw.<table> » | le fichier a des colonnes que la table n'a pas | corriger `include/sql/raw/<table>.sql`, puis `DROP TABLE raw.<table>;`, puis relancer |
| Une colonne corrigée n'apparaît pas | `CREATE TABLE` ne modifie pas une table existante | `DROP TABLE raw.<table>;` + relancer le DAG |
| `check_rows` échoue : `Row counts differ` | deux exécutions en parallèle, ou chargement interrompu | §2.1 : un seul run, `TRUNCATE`, relancer |
| Le DAG `run_all_raw_loads` échoue | au moins un des neuf a échoué | ouvrir la branche rouge dans la Graph view |

---

### 2.1 `ValueError: Row counts differ` dans `check_rows`

Erreur complète :

```
[2026-12-09 10:29:00] ERROR - Task failed with exception
ValueError: Row counts differ
  File "/usr/local/airflow/dags/load_raw_payments.py", line 71 in check_rows
```

La tâche `check_rows` a compté les lignes **réellement présentes** dans `raw.<table>` et les a
comparées à ce que `load_to_raw` a envoyé. Les deux nombres diffèrent : le chargement a donc
été perturbé.

**Cause n°1 (de loin la plus fréquente) : deux exécutions du même DAG en parallèle.**

Typiquement : `run_all_raw_loads` a déclenché `load_raw_payments`, et le DAG
`load_raw_payments` a **aussi** été déclenché à la main. Les deux exécutions font
`TRUNCATE TABLE` puis insèrent : l'une tronque pendant que l'autre insère, et le total ne
tombe jamais juste.

**Cause n°2 : exécution interrompue.** Un redémarrage de Docker, un `astro dev restart`, ou un
clic sur *Mark as failed* au milieu du `load_to_raw` laisse une table partiellement remplie.

#### Vérifier la cause n°1 (30 secondes)

Dans l'interface : **DAGs → `load_raw_payments` → onglet *Runs***.

| Ce que tu vois | Diagnostic |
|---|---|
| **deux lignes** avec la même heure de début, ou des heures très proches | deux exécutions en parallèle : c'est la cause |
| une seule ligne, dont la tâche `load_to_raw` a duré moins que les autres tables | exécution interrompue |

En ligne de commande :

```powershell
cd C:\Users\khale\dev\olist-dw-student-main
astro dev bash
airflow dags list-runs -d load_raw_payments --state running | head
exit
```

#### Correction

1. **Arrêter** toute exécution en cours : dans l'onglet *Runs*, clic sur ▶︎ des autres runs
   → *Mark as failed* (ou attendre la fin).
2. **Vider la table** : la tâche `truncate_table` le fait déjà au début du prochain run, mais
   on peut le faire à la main pour être sûr :

```sql
TRUNCATE TABLE raw.payments;
```

3. **Relancer un seul run** : `load_raw_payments` → ▶︎ *Trigger*. Un seul clic.

Le DAG repart de zéro : `TRUNCATE` → `INSERT` par lots de 1 000 → `check_rows` doit cette
fois afficher deux nombres identiques :

```
written: 103,886 | in raw.payments: 103,886
```

#### Pourquoi cela ne doit plus arriver

Depuis cette version, **les 10 DAGs portent `max_active_runs=1`** : Airflow refuse de créer
une deuxième exécution tant que la première tourne. Le message d'erreur lui-même a été
amélioré : il nomme la table, les deux nombres, et les deux causes possibles.

> **Ne lance jamais `run_all_raw_loads` *et* les DAGs individuels en même temps.** Choisis
> l'un ou l'autre : `run_all_raw_loads` déclenche les neuf à ta place.

## 3. dbt

### 3.0 Beaucoup de modèles rouges : par où commencer ?

Dans la grille du DAG `dbt_olist`, une colonne = un **modèle** (une vue ou une table), les
lignes = les exécutions dans le temps. Un modèle rouge **rend rouges tous ceux qui en
dépendent** : ils ne peuvent pas être construits sans lui.

> **Piège de lecture :** dans la vue **Grid**, Airflow trie les colonnes par ordre
> **alphabétique** — `dim_…` avant `fact_…` avant `int_…` avant `stg_…`. Ce n'est **pas**
> l'ordre des dépendances. Un modèle rouge tout à droite (`stg_orders`) peut donc être la
> **cause** d'un modèle rouge tout à gauche. Pour voir les dépendances, passer en vue
> **Graph** (les flèches vont de l'amont vers l'aval).

**Règle unique : la cause, c'est le modèle rouge dont AUCUN parent n'est rouge.** Tout ce qui
est rouge *sous* lui n'est que la cascade. Le script `09_check_dbt_models.sql` (plus bas) le
nomme directement : il compile les modèles **dans l'ordre des dépendances** et affiche
`RESULTAT : premier modele casse = <nom>`.

#### Le script de triage

`include/sql/08_dbt_triage.sql` répond en une exécution aux trois questions qui comptent :

| Question | Ce que le script affiche |
|---|---|
| les objets existent-ils ? | liste des vues `staging.*` et des tables `marts.*` réellement présentes |
| les tables `raw` sont-elles remplies ? | le nombre de lignes de chaque table `raw` |
| la cause est-elle la **donnée** ou le **code** ? | il exécute le même `OPENJSON` que `stg_orders` : s'il échoue, la donnée est en cause ; s'il réussit, c'est le modèle |

#### Vérifier les 24 modèles d'un coup, sans dbt

`include/sql/09_check_dbt_models.sql` fait en une exécution ce que dbt fait modèle par
modèle. Pour chacun des 24 modèles, il :

1. crée une vue de travail `staging.__dbt_check__` avec **le SQL exact du modèle** ;
2. la **compile** avec `SELECT TOP 0` : aucune ligne n'est lue, mais SQL Server vérifie
   tous les noms d'objets et de colonnes ;
3. la supprime.

Le message affiché est donc **celui de dbt**, et **les 24 modèles sont testés même si le
premier échoue** (dbt, lui, s'arrête au premier). Rien n'est modifié dans l'entrepôt.

| Ce qu'affiche le script | Signification |
|---|---|
| `OK    07  stg_sellers` | le modèle compile : son SQL est bon |
| `ECHEC 12  int_orders_enriched -> Invalid object name 'staging.stg_customers'` | un modèle amont n'existe pas ; les autres échecs sont la même cascade |
| `RESULTAT : les 24 modeles compilent` | le SQL est bon → le rouge vient d'un **test** ou d'un **droit** |
| section **0 bis** en `ECHEC` | c'est un **droit** : `CREATE VIEW`, `CREATE TABLE` ou `SELECT` manquant |

La section **0 bis** est la première à lire. Elle teste les trois droits dont dbt a besoin :
`CREATE VIEW` dans `staging`, `CREATE TABLE` dans `marts`, `SELECT` sur `raw`. Un seul
manquant rend **tous** les modèles rouges d'un coup, et le message de dbt est alors
`The SELECT permission was denied on the object 'orders'` ou `CREATE VIEW permission denied`
— jamais un problème de SQL.

> Le script est **généré** (il contient le SQL des 24 modèles) : il ne s'édite pas à la main.
> Voir `scripts/render_dbt_to_sql.py`, section 4 de `docs/03_dbt.md`.

#### Comment lire le résultat

| Constat | Cause | Correction |
|---|---|---|
| une table `raw` est à **0 ligne** | le DAG de chargement de cette table a échoué | relancer ce DAG (§2.1), puis `dbt_olist` |
| `raw` est remplie, mais l'objet `staging.stg_x` **n'existe pas** | le modèle n'a jamais été construit : il a échoué au `CREATE` | lire l'erreur du modèle dans Airflow (voir plus bas) |
| le test du §3 ter du script **échoue** | la donnée de `raw.orders` est illisible | recharger `raw.orders` |
| le test du §3 ter **réussit** | la donnée est bonne → c'est le **SQL du modèle** | lire le message d'erreur exact |
| un modèle est **`SKIPPED`** | un test en amont a échoué | ce n'est pas un succès : corriger le premier `ERROR` |

#### Où lire le message d'erreur exact

Dans Airflow : clic sur le DAG `dbt_olist` → clic sur le modèle rouge dans la grille → onglet
**Logs**. La ligne utile commence par `Database Error` ou `Compilation Error` :

| Message | Cause | Correction |
|---|---|---|
| `Invalid object name 'OlistDW.staging.stg_orders'` | un modèle amont n'a pas été construit | construire d'abord l'amont (§3.1) |
| `Invalid column name 'x'` | le modèle lit une colonne qui n'existe pas | vérifier la colonne dans `raw` (script §4) |
| `Divide by zero` | un `NULLIF` manque dans un calcul | corriger le modèle |
| `String or binary data would be truncated` | une colonne `raw` est trop étroite | élargir dans `include/sql/raw/<table>.sql`, `DROP TABLE`, recharger |
| `The SELECT permission was denied on the object 'orders'` | `olist_dbt_login` ne lit pas `raw` | `GRANT SELECT ON SCHEMA::raw TO olist_dbt_login;` |
| `CREATE VIEW permission denied in database 'OlistDW'` | le login n'écrit pas dans `staging` | `GRANT CREATE VIEW, ALTER ON SCHEMA::staging TO olist_dbt_login;` |
| `env_var: DBT_PASSWORD not found` | lancé à la main dans le conteneur sans exporter le mot de passe | `export DBT_PASSWORD="OlistDbt2026!"` avant `dbt` (§3.0) |

#### Le diagnostic dbt le plus rapide

```powershell
cd C:\Users\khale\dev\olist-dw-student-main
astro dev bash
rm -rf /tmp/dbtsnap && cp -r /usr/local/airflow/dags/dbt/olist /tmp/dbtsnap && cd /tmp/dbtsnap
export DBT_USER="olist_dbt_login"
export DBT_PASSWORD="OlistDbt2026!"
/usr/local/airflow/dbt_venv/bin/dbt deps --profiles-dir . >/dev/null
/usr/local/airflow/dbt_venv/bin/dbt build --profiles-dir . --target docker --select stg_orders
exit
```

`--select stg_orders` construit **un seul** modèle, avec le message d'erreur complet dans le
terminal.

> Les deux lignes `export` ne sont pas décoratives : `profiles.yml` lit le mot de passe dans
> la variable d'environnement `DBT_PASSWORD`. Airflow, lui, garde les mots de passe dans ses
> **Connexions** chiffrées et ne les met jamais dans l'environnement du shell. Sans elles,
> dbt s'arrête sur `env_var: DBT_PASSWORD not found` — un échec de configuration, pas un
> échec de modèle. On répète pour les modèles rouges un par un, du haut vers le bas.

> **Pourquoi copier dans `/tmp` ?** dbt écrit `target/` et `dbt_packages/` à côté du projet.
> Laissés dans `dags/`, Airflow les lit à chaque parsing et finit par expirer
> (`DagBag import timeout`).

### 3.1 Le premier modèle rouge, pas à pas

1. **Identifier le premier rouge** dans la grille (le plus haut).
2. **Lancer `09_check_dbt_models.sql`** : il donne le message exact des 24 modèles, et sa
   section **0 bis** dit tout de suite si c'est un **droit** (cas où tout est rouge).
3. **Lancer `08_dbt_triage.sql`** pour savoir si la donnée de ce modèle est là.
4. **Construire ce seul modèle** avec `--select <modele>` (voir ci-dessus).
5. Lire le message, corriger **une** chose, reconstruire ce seul modèle.
6. Quand il passe, relancer `dbt_olist` en entier.

> **Ne corrige jamais plusieurs modèles à la fois.** On ne sait plus lequel a débloqué quoi.


| Symptôme | Cause | Correction |
|---|---|---|
| `Invalid column name 'x'` dans un test | fichier local plus ancien que le dépôt | `git diff --stat origin/main -- dags/dbt/olist` puis `git checkout origin/main -- …` |
| `Invalid object name 'OlistDW.marts.x'` | le modèle n'a jamais été construit | c'est un `SKIP` dans le build : relancer `dbt build` |
| Des modèles en **`SKIP`** | un test en amont a échoué | corriger le premier `ERROR`, un `SKIP` n'est pas un succès |
| `Create View failed … no column name was specified for column 1` (4511) | `dbt_utils.expression_is_true` sur SQL Server | utiliser `dbt_utils.accepted_range` |
| `MissingArgumentsPropertyInGenericTestDeprecation` | arguments d'un test générique à la racine | imbriquer sous `arguments:` |
| `unique` échoue sur `month_key` | le grain de `dim_date` est le jour | c'est normal : ne pas déclarer `unique` sur une clé de période |
| `dbt deps` échoue | pas d'accès réseau dans le conteneur | relancer ; `dbt_utils` est déjà en cache après un premier succès |
| Un modèle est très lent | il lit une chaîne de **vues** au-dessus des JSON | lire des **tables** (`dim_customers`, les faits) plutôt que `int_orders_enriched` |
| `Ctrl+C` ne sort pas de `dbt` | le process tourne dans le conteneur | deuxième terminal : `astro dev stop` puis `astro dev start` |

---

### 3.1 bis `Invalid object name 'staging.stg_geolocation'` après un `--select marts`

Symptôme, juste après avoir réglé l'erreur 229 :

```
4 marts OK   (dim_date, dim_order_status, dim_payment_type, dim_products)
3 marts ERROR « Invalid object name 'OlistDW.staging.stg_geolocation'. (208) »
4 marts SKIP (fact_* et dim_customer, qui dépendent des 3 précédents)
```

Ce n'est **pas** un nouveau bug : `--select marts` ne construit **que** les 11 modèles de
`marts`. Si un modèle amont n'existe pas, il reste absent — dbt ne le devine pas.

#### Pourquoi `stg_geolocation` précisément

C'est le **seul** modèle de `staging` matérialisé en **table** (exception documentée dans
`stg_geolocation.sql` : réduire 1 000 163 lignes à 19 015 est un `GROUP BY` coûteux, on le
calcule une fois par run au lieu de le refaire à chaque jointure). Les 8 autres vues ont été
créées **avant** que le droit manque ; `stg_geolocation` est la seule qui a échoué, et elle est
la seule que 3 dimensions lisent :

| Dimension | Lit |
|---|---|
| `dim_customers` | `stg_geolocation` |
| `dim_geography` | `stg_geolocation` |
| `dim_sellers` | `stg_geolocation` |

#### Correction : construire l'amont, puis les marts

```bash
cd /tmp/dbtsnap
# les 3 dependances manquantes d'abord (stg_geolocation est la seule en table : ~5-15 s)
/usr/local/airflow/dbt_venv/bin/dbt run --profiles-dir . --target docker --select staging
# puis la suite
/usr/local/airflow/dbt_venv/bin/dbt run --profiles-dir . --target docker --select intermediate
/usr/local/airflow/dbt_venv/bin/dbt run --profiles-dir . --target docker --select marts
```

Attendu : `PASS=9`, `PASS=4`, `PASS=11`.

#### La règle à retenir

`--select <dossier>` ne construit **que** ce dossier. Pour construire un modèle **et tout ce dont
il dépend** :

```bash
/usr/local/airflow/dbt_venv/bin/dbt run --profiles-dir . --target docker --select marts+ --indirect-selection=cautious
```

Plus simple encore, et c'est ce que fait Airflow : `dbt build`, qui respecte l'ordre des
dépendances et n'oublie rien.

### 3.2 Tous les modèles **table** échouent, les vues passent (erreur 229)

C'est le cas le plus déroutant : `dbt run --select staging` construit **8 vues sur 9**,
puis `dbt run --select marts` échoue sur **les 11 modèles** avec exactement le même message :

```
The SELECT permission was denied on the object 'sql_expression_dependencies',
database 'mssqlsystemresource', schema 'sys'. (229)
```

#### Ce que dit vraiment ce message

| Élément | Sens |
|---|---|
| `mssqlsystemresource` | **pas** `OlistDW` : c'est la base **cachée** de SQL Server, celle qui contient le catalogue `sys.*` |
| `sql_expression_dependencies` | la vue système qui dit **quelle vue dépend de quelle table** |
| `(229)` | *permission denied* : un **droit**, rien à voir avec le SQL |

Le SQL des modèles est donc **bon**. Ce qui manque est un droit sur les objets système.

#### Pourquoi seulement les modèles `table`

`dbt-sqlserver` utilise cette vue système dans **deux** situations différentes :

| Type de modèle | Ce que fait dbt | Lecture de `sys.sql_expression_dependencies` |
|---|---|---|
| **vue** (`staging`, `intermediate`) | `CREATE OR ALTER VIEW` | **non** → les vues se construisent |
| **table** (`marts`) | il crée une vue temporaire `<modele>__dbt_tmp_vw`, la **supprime** d'abord, charge la table, renomme | **oui** : avant de supprimer une vue, dbt cherche celles qui en dépendent |

Comme `dbt_project.yml` déclare `marts: +materialized: table`, **les 11 modèles marts**
déclenchent la recherche, donc l'erreur 229. Ce n'est pas 11 bugs : c'est **1 droit manquant**.

#### Correction : il faut **DEUX** droits, pas un

C'est le piège de cette erreur. Microsoft documente les droits de cette vue système ainsi :

> Requires **VIEW DEFINITION** permission on the database **and SELECT** permission on
> `sys.sql_expression_dependencies`.

| Droit | Ce qu'il apporte | Ce qui se passe sans lui |
|---|---|---|
| `VIEW DEFINITION` sur la **base** | le droit de **voir les définitions** | la vue système existe, mais renvoie **0 ligne** |
| `SELECT` sur `sys.sql_expression_dependencies` | le droit de **lire les lignes** | erreur **229** |

Autrement dit : accorder **seulement** `VIEW DEFINITION` (même sur toute la base) ne change
**rien** à l'erreur. C'est ce qui est arrivé.

```sql
USE OlistDW;
GO
-- les deux lignes qui comptent, dans cet ordre
GRANT SELECT ON sys.sql_expression_dependencies TO olist_dbt;
GRANT VIEW DEFINITION TO olist_dbt;
GO
```

`include/sql/93_fix_sql_expression_dependencies.sql` fait ces deux `GRANT`, ajoute
`VIEW DEFINITION` sur les schémas `staging` / `marts` (utile pour SSMS et `sp_help`), puis
**vérifie en se mettant à la place du login** avec `EXECUTE AS LOGIN = 'olist_dbt_login'`.

#### Si l'erreur 229 persiste après les deux `GRANT`

| Cause possible | Vérification | Correction |
|---|---|---|
| la base n'est pas `OlistDW` | `SELECT DB_NAME();` doit répondre `OlistDW` | `USE OlistDW;` puis refaire les `GRANT` |
| les droits ne sont pas **en vigueur** | bloc **0** du script : `SELECT` et `VIEW DEFINITION` doivent apparaître tous les deux avec `portee = (base)` | refaire le bloc 1 |
| l'utilisateur de la base n'est pas relié au login (utilisateur **orphelin**) | `SELECT SUSER_ID('olist_dbt_login'), USER_ID('olist_dbt');` — si `SUSER_ID` est `NULL`, le login n'existe pas ; si `USER_ID` est `NULL`, l'utilisateur manque (base restaurée / recréée) | recréer l'utilisateur : `CREATE USER olist_dbt FOR LOGIN olist_dbt_login;` (ou relancer `91a`) |
| un `DENY` traîne dans un rôle | bloc **3** du script : la requête des `DENY` doit ne renvoyer **aucune** ligne | retirer le `DENY` (`REVOKE ... FROM <role>`) |
| dbt ne se connecte pas avec ce login | `dbt debug --profiles-dir . --target docker` : lire la ligne `user:` | corriger la connexion `mssql_dbt` dans Airflow |

Le bloc **4** du script tranche définitivement : il lit la vue système **avec les droits du
login** (`EXECUTE AS LOGIN`). S'il affiche un nombre de lignes, dbt passera ; s'il affiche
encore 229, le problème est dans les droits et non dans dbt.

#### Vérifier et relancer

```sql
SELECT dp.permission_name, dp.state_desc,
       CASE dp.class WHEN 3 THEN SCHEMA_NAME(dp.major_id) WHEN 0 THEN '(base)' END AS portee
FROM sys.database_permissions dp
JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id
WHERE pr.name = 'olist_dbt' AND dp.permission_name LIKE '%DEFINITION%';
```

Attendu : `VIEW DEFINITION` sur `staging`, `marts` et `(base)`. Puis :

```bash
cd /tmp/dbtsnap
/usr/local/airflow/dbt_venv/bin/dbt run  --profiles-dir . --target docker --select marts
/usr/local/airflow/dbt_venv/bin/dbt test --profiles-dir . --target docker
```

Attendu : `PASS=11` pour les marts, puis `PASS=147 ERROR=0 SKIP=0 TOTAL=147` pour
`dbt build` (24 modèles + 123 tests).

> **Si 229 revient alors que `VIEW DEFINITION` est accordé** : le `DENY` vient du login, pas
> de l'utilisateur. Relancer `include/sql/91a_fix_logins.sql` (il recrée les GRANT) et
> vérifier qu'aucun rôle ne porte de `DENY` sur ces objets.

> **Ne pas « corriger » le symptôme** en passant les marts en `view` : on perd les tables du
> TP3 (le cube lit des tables), et le TP noté attend `marts.*` en tables.

## 4. Le réflexe qui règle la moitié des cas

Quand un test échoue sur une colonne qui *devrait* exister :

```powershell
cd C:\dev\olist-dw-student
git fetch origin
git diff --stat origin/main -- dags/dbt/olist
```

Si des fichiers apparaissent, resynchroniser **tout** le projet dbt :

```powershell
git checkout origin/main -- dags/dbt/olist
```

`.env` n'est pas suivi par Git : les secrets ne sont jamais écrasés.

---

## 5. Repartir de zéro (dans l'ordre, du moins cher au plus cher)

```powershell
# 1. relancer les conteneurs
astro dev restart

# 2. tout reconstruire dans dbt
astro dev bash
rm -rf /tmp/dbtsnap && cp -r /usr/local/airflow/dags/dbt/olist /tmp/dbtsnap && cd /tmp/dbtsnap
export DBT_USER="olist_dbt_login"
export DBT_PASSWORD="OlistDbt2026!"
/usr/local/airflow/dbt_venv/bin/dbt deps  --profiles-dir .
/usr/local/airflow/dbt_venv/bin/dbt build --profiles-dir . --target docker
cd / && rm -rf /tmp/dbtsnap && exit

# 3. recharger les données (SSMS puis UI Airflow)
#    DROP TABLE raw.<table>;  pour les tables dont le .sql a changé, puis rejouer les 9 DAGs

# 4. tout recréer côté base (base supprimée par erreur)
#    include/sql/90_recreate_warehouse.sql
```
