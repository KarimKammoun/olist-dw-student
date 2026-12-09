"""Build PROJECT_CODE.txt: one text file with the whole project and its hierarchy.

Run from the repo root:
    python scripts/export_code.py

What it does
------------
1. Walks the repository (tracked by git, or the working tree when git is absent).
2. Skips the binary data files (Parquet / JSON / JSONL / CSV of Olist) and the build
   outputs (target/, dbt_packages/, .venv/, __pycache__).
3. Writes a tree, then the list of binary files with their size and shape, then a big
   index of markers, then every text file preceded by its full path.

Why it is useful
----------------
An AI that reads this single file sees the hierarchy (the paths) AND the code, in one
paste, without having to ask for the project again.
"""
from __future__ import annotations

import datetime
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# ---------------------------------------------------------------- what to include
TEXT_SUFFIXES = {
    ".py", ".sql", ".yml", ".yaml", ".md", ".txt", ".cfg", ".ini", ".toml",
    ".sh", ".ps1", ".json", ".jsonl", ".csv", ".example", ".gitignore", ".gitkeep",
}
TEXT_NAMES = {"Dockerfile", ".gitignore", ".dockerignore", ".env.example"}

# the 9 Olist source files: too big to paste, but worth describing
DATA_DIR = "include/data/olist/"
DATA_NOTES = {
    "olist_orders_dataset.jsonl": ("JSONL", "99,441 lignes (1 commande / ligne)"),
    "olist_order_items_dataset.parquet": ("Parquet", "112,650 lignes (1 ligne de commande / ligne)"),
    "olist_order_payments_dataset.json": ("JSON (tableau)", "103,886 paiements"),
    "olist_order_reviews_dataset.json": ("JSON (tableau)", "99,224 avis, 814 review_id repetes"),
    "olist_customers_dataset.parquet": ("Parquet", "99,441 clients (zip tronque : int64)"),
    "olist_products_dataset.csv": ("CSV", "32,951 produits, 610 categories vides"),
    "olist_sellers_dataset.csv": ("CSV", "3,095 vendeurs"),
    "olist_geolocation_dataset.parquet": ("Parquet", "1,000,163 lignes, 261,831 doublons exacts"),
    "product_category_name_translation.csv": ("CSV", "71 traductions PT -> EN"),
}

EXCLUDE_DIRS = {".git", "target", "dbt_packages", "logs", ".venv", "venv",
                "__pycache__", ".pytest_cache", ".mypy_cache", ".astro", ".idea", ".vscode"}

# The long guides explain the code in prose: useful to a human, heavy for an AI that
# only needs the code. They are listed but not pasted, unless --with-docs is given.
DOC_PREFIXES = ("docs/GUIDE_COMPLET.md", "docs/0", "docs/06_")


def tracked_files() -> list[str]:
    """Files tracked by git; falls back to a walk when git is not available."""
    try:
        out = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True,
                             text=True, check=True).stdout
        files = [f for f in out.splitlines() if f.strip()]
        if files:
            return sorted(files)
    except Exception:  # noqa: BLE001
        pass
    files = []
    for path in sorted(ROOT.rglob("*")):
        if path.is_file() and not EXCLUDE_DIRS & set(path.relative_to(ROOT).parts):
            files.append(path.relative_to(ROOT).as_posix())
    return sorted(files)


def is_text(rel: str) -> bool:
    if rel.startswith(DATA_DIR):
        return False
    name = Path(rel).name
    if name in TEXT_NAMES or name == ".gitkeep":
        return True
    if name.startswith(".env"):
        return True
    return Path(rel).suffix.lower() in TEXT_SUFFIXES


def tree_of(files: list[str]) -> str:
    """ASCII tree built from the paths, directories first, alphabetical."""
    root: dict = {}
    for rel in files:
        node = root
        for part in rel.split("/"):
            node = node.setdefault(part, {})

    lines: list[str] = ["olist-dw-student/"]

    def walk(node: dict, prefix: str) -> None:
        dirs = sorted(k for k, v in node.items() if v)
        leaves = sorted(k for k, v in node.items() if not v)
        entries = [(d, True) for d in dirs] + [(f, False) for f in leaves]
        for i, (name, is_dir) in enumerate(entries):
            last = i == len(entries) - 1
            lines.append(f"{prefix}{'`-- ' if last else '|-- '}{name}{'/' if is_dir else ''}")
            if is_dir:
                walk(node[name], prefix + ("    " if last else "|   "))

    walk(root, "")
    return "\n".join(lines)


def size_label(path: Path) -> str:
    n = path.stat().st_size
    if n < 1024:
        return f"{n} o"
    if n < 1024 * 1024:
        return f"{n / 1024:.0f} Ko"
    return f"{n / 1024 / 1024:.1f} Mo"


def main(out_name: str, with_docs: bool) -> int:
    files = tracked_files()
    texts = [f for f in files if is_text(f)]
    skipped_docs = []
    if not with_docs:
        skipped_docs = [f for f in texts if f.startswith(DOC_PREFIXES)]
        texts = [f for f in texts if f not in skipped_docs]
    binaries = [f for f in files if not is_text(f)
                and not f.startswith(("dags/", "include/sql", "docs/"))]

    out_path = ROOT / out_name
    commit = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT,
                            capture_output=True, text=True).stdout.strip() or "?"
    branch = subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=ROOT,
                            capture_output=True, text=True).stdout.strip() or "?"

    out: list[str] = []
    add = out.append

    # ------------------------------------------------------------------ header
    add("=" * 100)
    add("PROJET OLIST DW  -  TOUT LE CODE DANS UN SEUL FICHIER TEXTE")
    add("=" * 100)
    add("")
    add("A L'ATTENTION D'UNE IA (ou d'un lecteur presse) :")
    add("")
    add("  Ce fichier contient l'INTEGRALITE du projet Olist DW. Il est fait pour etre lu")
    add("  d'un seul coup, sans acces au depot. Il contient, dans cet ordre :")
    add("")
    add("    1. Ce mode d'emploi.")
    add("    2. L'ARBORESCENCE du projet, pour comprendre la hierarchie avant de lire le code.")
    add("    3. La liste des fichiers BINAIRES (les 9 fichiers de donnees Olist), qui ne")
    add("       peuvent pas etre colles ici : leur nom, leur format et leur nombre de lignes.")
    add("    4. Un INDEX des fichiers de code, avec un marqueur unique par fichier.")
    add("    5. Le CONTENU de chaque fichier, precede de son marqueur et de son chemin EXACT.")
    add("")
    add("  Pour retrouver un fichier : cherche son marqueur, par exemple")
    add("        ###FICHIER: dags/load_raw_orders.py")
    add("  et lis jusqu'au marqueur suivant (###FICHIER: ...).")
    add("")
    add("  Regles de lecture importantes :")
    add("    - Le depot est un projet Astro CLI (Airflow) dont la RACINE est le projet lui-meme.")
    add("    - Le projet dbt se trouve dans dags/dbt/olist/ (un seul projet dbt).")
    add("    - Les 9 fichiers de donnees sont dans include/data/olist/ (non colles : binaires).")
    add("    - Les scripts SQL joues par Airflow sont dans include/sql/raw/.")
    add("    - Les autres scripts SQL (SSMS, maintenance) sont dans include/sql/.")
    add("")
    add(f"  Genere le {datetime.date.today().isoformat()} depuis la branche {branch}"
        f" (commit {commit}).")
    add(f"  {len(texts)} fichiers texte colles, {len(binaries)} fichiers binaires decrits.")
    if skipped_docs:
        add("")
        add("  Guides longs VOLONTAIREMENT non colles (ils expliquent le code en prose, ils ne")
        add("  le remplacent pas) : " + ", ".join(skipped_docs))
        add("  Relancer avec --with-docs les inclut.")
    add("")
    add("  Outil de regeneration : python scripts/export_code.py")
    add("")

    # ------------------------------------------------------------- architecture
    add("=" * 100)
    add("0. EN DEUX MOTS : CE QUE FAIT CE PROJET")
    add("=" * 100)
    add("")
    add("  Olist (marketplace bresilien) veut un entrepot de donnees pour piloter ses ventes.")
    add("  Le projet fait passer 9 fichiers bruts par trois couches :")
    add("")
    add("    9 fichiers  --Airflow (TP2)-->  raw.*       copie fidele, tout en texte")
    add("                --dbt (TP3)----->  staging.*   nettoye et type (vues)")
    add("                --dbt (TP3)----->  marts.*     8 dimensions + 3 faits (tables)")
    add("")
    add("  Airflow (dans Docker) charge les fichiers dans SQL Server (sur Windows, porte 1433).")
    add("  dbt transforme ces tables brutes en schema en etoile, et le teste.")
    add("  Quand les 9 tables raw sont rechargees, les 9 Assets publies declenchent dbt_olist.")
    add("")
    add("  Chemins cles :")
    add("    Dockerfile, requirements.txt, .env.example ...... l'environnement (TP1)")
    add("    dags/load_raw_*.py (9) ......................... chargement par fichier (TP2)")
    add("    include/sql/raw/*.sql (9) ...................... CREATE TABLE des tables raw")
    add("    include/olist_raw/loader.py .................... helpers du cours (ne pas modifier)")
    add("    dags/dbt/olist/models/staging/ (13) ............ nettoyage (TP3 parties 1-2)")
    add("    dags/dbt/olist/models/marts/ (11) .............. schema en etoile (TP3 parties 3-4)")
    add("    dags/dbt/olist/models/marts/_marts.yml ......... les tests (TP3 partie 5)")
    add("    dags/dbt/olist/tests/ (3) ...................... tests singuliers")
    add("    dags/dbt_olist.py .............................. Cosmos : dbt dans Airflow (TP3 partie 6)")
    add("    include/sql/0X,9X_*.sql ........................ scripts SSMS de controle/depannage")
    add("    docs/ .......................................... les guides")
    add("")

    # ------------------------------------------------------------------- tree
    add("=" * 100)
    add("1. ARBORESCENCE DU DEPOT")
    add("=" * 100)
    add("")
    add(tree_of(files))
    add("")

    # --------------------------------------------------------------- binaries
    add("=" * 100)
    add("2. FICHIERS BINAIRES / VOLUMINEUX (non colles : decrits seulement)")
    add("=" * 100)
    add("")
    add("  Ce sont les 9 fichiers sources du TP2. Ils sont versionnes dans le depot, donc")
    add("  rien a telecharger. Formes et volumes :")
    add("")
    for rel in binaries:
        path = ROOT / rel
        fmt, note = DATA_NOTES.get(Path(rel).name, ("binaire", ""))
        add(f"    {rel}")
        add(f"        format   : {fmt}")
        add(f"        taille   : {size_label(path) if path.exists() else '?'}")
        add(f"        contenu  : {note}")
    add("")
    add("  IMPORTANT pour la lecture du code :")
    add("    - CSV et Parquet -> raw recoit UNE COLONNE PAR CHAMP, en NVARCHAR (tout texte).")
    add("    - JSON et JSONL -> raw recoit UNE SEULE COLONNE 'record' avec le document entier.")
    add("    - Chaque table raw a en plus _source_file et _loaded_at.")
    add("")

    # ------------------------------------------------------------------ index
    add("=" * 100)
    add("3. INDEX DES FICHIERS DE CODE (avec leur marqueur)")
    add("=" * 100)
    add("")
    for i, rel in enumerate(texts, 1):
        add(f"  [{i:02d}] ###FICHIER: {rel}")
    add("")

    # ---------------------------------------------------------------- content
    add("=" * 100)
    add("4. CONTENU DES FICHIERS")
    add("=" * 100)
    add("")
    add("  Chaque fichier commence par '###FICHIER: <chemin exact depuis la racine du depot>'")
    add("  et se termine au marqueur suivant. Le contenu est COLLE TEL QUEL, sans modification.")
    add("")

    for rel in texts:
        path = ROOT / rel
        add("")
        add("=" * 100)
        add(f"###FICHIER: {rel}")
        add("=" * 100)
        try:
            content = path.read_text(encoding="utf-8", errors="replace")
        except Exception as exc:  # noqa: BLE001
            add(f"<<impossible de lire {rel}: {exc}>>")
            continue
        if not content.strip():
            add("<<fichier vide>>")
        else:
            add(content.rstrip("\n"))
        add("")
        add(f"###FIN: {rel}")

    add("")
    add("=" * 100)
    add("FIN DU FICHIER - tout le projet a ete colle ci-dessus.")
    add("=" * 100)

    out_path.write_text("\n".join(out) + "\n", encoding="utf-8")
    lines = sum(1 for _ in out_path.open(encoding="utf-8"))
    print(f"{out_path.name} ecrit : {lines:,} lignes, {out_path.stat().st_size / 1024:.0f} Ko, "
          f"{len(texts)} fichiers texte, {len(binaries)} binaires decrits, "
          f"{len(skipped_docs)} guides non colles.")
    return 0


def _args() -> tuple[str, bool]:
    name, with_docs = "PROJECT_CODE.txt", False
    argv = sys.argv[1:]
    if "--with-docs" in argv:
        with_docs = True
        argv.remove("--with-docs")
    if argv:
        name = argv[0]
    return name, with_docs


if __name__ == "__main__":
    out_name, with_docs = _args()
    sys.exit(main(out_name, with_docs))
