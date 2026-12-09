"""
Render the dbt models to T-SQL, without dbt
===========================================
Why this script exists
    When dbt fails, the real error message is buried in the Airflow task log of ONE
    model, and dbt stops at the first failure. This script compiles all 24 models
    ahead of dbt (Jinja + ref()/source()) and writes them into a single T-SQL script
    (include/sql/09_check_dbt_models.sql) that checks every model at once, with the
    exact SQL Server message.

What it does
    1. loads the macros of macros/*.sql (to_int, to_money, zip5, surrogate_key...)
    2. renders each models/**/*.sql with its ref() and source() calls replaced by
       the real object names (views -> staging, marts -> marts, sources -> raw)
    3. writes the rendered SQL into a T-SQL script that binds each model with
       SELECT TOP 0 ... INTO #chk: no row is read, but SQL Server compiles the
       query and raises the same error dbt would show
       ("Invalid object name", "Invalid column name", ...)

Usage (from the project root, any Python 3 with jinja2):
    python scripts/render_dbt_to_sql.py
"""
from __future__ import annotations

import re
from pathlib import Path

try:
    import jinja2
except ImportError:                                        # pragma: no cover
    raise SystemExit(
        "jinja2 is missing. It ships with Airflow, so run this either inside the "
        "container (astro dev bash) or in a Python where it is installed "
        "(pip install jinja2). The generated file include/sql/09_check_dbt_models.sql "
        "is already in the repository: this script is only needed after editing a "
        "dbt model.")


ROOT = Path(__file__).resolve().parents[1]
DBT = ROOT / "dags" / "dbt" / "olist"
MODELS = DBT / "models"
OUT = ROOT / "include" / "sql" / "09_check_dbt_models.sql"

STAGING_SCHEMA = "staging"      # dbt_project.yml: staging + intermediate
MARTS_SCHEMA = "marts"          # dbt_project.yml: marts

# Feeds the T-SQL script: the order in which the models are checked (dependency order,
# a model is always checked after the models it reads).
ORDER = [
    "stg_orders", "stg_order_items", "stg_payments", "stg_reviews", "stg_customers",
    "stg_products", "stg_sellers", "stg_geolocation", "stg_category_translation",
    "int_order_payments", "int_order_reviews", "int_orders_enriched", "int_sales_enriched",
    "dim_date", "dim_customers", "dim_products", "dim_sellers", "dim_payment_type",
    "dim_order_status", "dim_customer", "dim_geography",
    "fact_orders", "fact_payments", "fact_sales",
]

REF_RE = re.compile(r"ref\(\s*['\"]([A-Za-z0-9_]+)['\"]\s*\)")
SOURCE_RE = re.compile(r"source\(\s*['\"]([A-Za-z0-9_]+)['\"]\s*,\s*['\"]([A-Za-z0-9_]+)['\"]\s*\)")


def schema_of(name: str) -> str:
    """Which schema a model lives in, from its name (dbt_project.yml)."""
    return STAGING_SCHEMA if name.startswith(("stg_", "int_")) else MARTS_SCHEMA


def load_macros() -> dict:
    """Every {% macro %} of macros/*.sql, as callables usable from the models."""
    source = "\n\n".join(p.read_text() for p in sorted((DBT / "macros").glob("*.sql")))
    env = jinja2.Environment(trim_blocks=True, lstrip_blocks=True)
    module = env.from_string(source).make_module()
    return {name: getattr(module, name) for name in dir(module) if not name.startswith("_")}


def render(path: Path, macros: dict) -> str:
    """The model's SQL, with Jinja evaluated and ref()/source() resolved."""
    env = jinja2.Environment(trim_blocks=True, lstrip_blocks=True, undefined=jinja2.StrictUndefined)
    env.globals.update(macros)
    env.globals.update(
        ref=lambda name: f"{schema_of(name)}.[{name}]",
        source=lambda src, table: f"raw.[{table}]",
        config=lambda **kw: "",
        env_var=lambda name, default=None: default or "",
        var=lambda name, default=None: default or "",
        is_incremental=lambda: False,
        this="",
        target={"schema": STAGING_SCHEMA, "name": "airflow", "type": "sqlserver"},
    )
    return env.from_string(path.read_text()).render().strip()


def sql_literal(text: str) -> str:
    """A single-quoted T-SQL string literal holding the whole model."""
    return "N'" + text.replace("'", "''") + "'"


def main() -> None:
    macros = load_macros()
    rendered: dict[str, str] = {}
    for path in MODELS.rglob("*.sql"):
        name = path.stem
        try:
            rendered[name] = render(path, macros)
        except Exception as exc:                                  # noqa: BLE001
            raise SystemExit(f"Rendering failed on {path.name}: {exc}") from exc

    missing = [m for m in ORDER if m not in rendered]
    if missing:
        raise SystemExit(f"These models are declared in ORDER but not found: {missing}")
    extra = [m for m in rendered if m not in ORDER]
    if extra:
        raise SystemExit(f"New models, add them to ORDER: {extra}")

    values = ",\n".join(
        f"  ({i:2d}, N'{m}', {sql_literal(rendered[m])})" for i, m in enumerate(ORDER, start=1)
    )
    header = ROOT / "scripts" / "templates" / "09_check_dbt_models.header.sql"
    if not header.exists():
        raise SystemExit(f"Missing template: {header}")
    body = header.read_text().replace("@@MODELS@@", values)
    OUT.write_text(body)
    print(f"{OUT.relative_to(ROOT)} wrote: {len(ORDER)} models, {len(body.splitlines())} lines")


if __name__ == "__main__":
    main()
