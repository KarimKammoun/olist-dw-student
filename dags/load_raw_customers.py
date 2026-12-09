"""
load_raw_customers
======================
Copies the customers file (Parquet) into raw.customers, AS IT IS.

    find -> create_table -> truncate_table -> load_to_raw -> check_rows

* find            : finds the file in include/data/olist and returns its path
* create_table    : runs include/sql/raw/customers.sql (CREATE TABLE ... only if it does not exist)
* truncate_table  : empties raw.customers, so a rerun never duplicates rows
* load_to_raw     : reads the file with read_parquet_as_is and inserts the rows
* check_rows      : counts the rows now in raw.customers and fails if the numbers differ;
                    on success it updates the Asset "raw.customers", which dbt_olist waits for

Same structure as the reference DAG load_raw_orders: change TABLE, FILE_PATTERN and the reader.
"""
from datetime import datetime

from airflow.providers.common.sql.operators.sql import SQLExecuteQueryOperator

try:  # Airflow 3
    from airflow.sdk import dag, task
except ImportError:  # Airflow 2
    from airflow.decorators import dag, task

from include.olist_raw.loader import CONN_ID, SQL_DIR, count_rows, find_file, read_parquet_as_is, raw_asset, write_raw

TABLE = "customers"
FILE_PATTERN = "*olist_customers_dataset.*"   # the file may have a prefix (e.g. 1793..._olist_customers_dataset)
EXPECTED_ROWS = 99441      # reference count (documented in _sources.yml), printed by find


@dag(
    dag_id="load_raw_customers",
    start_date=datetime(2025, 1, 1),
    schedule=None,          # no automatic run: trigger it from the Airflow UI
    catchup=False,
    max_active_runs=1,        # one run at a time: two runs would fight over TRUNCATE/
                              # INSERT (raw.<table> must be loaded by a single run)
    template_searchpath=[str(SQL_DIR)],   # where the .sql files are searched (the include folder)
    tags=["olist", "raw", "parquet"],
)
def load_raw_customers():

    @task
    def find() -> str:
        path = find_file(FILE_PATTERN)
        print(f"raw.customers: reference row count = {EXPECTED_ROWS:,}")
        return path

    create_table = SQLExecuteQueryOperator(
        task_id="create_table",
        conn_id=CONN_ID,
        sql="sql/raw/customers.sql",   # a path ending in .sql = the operator reads the file
    )

    truncate_table = SQLExecuteQueryOperator(
        task_id="truncate_table",
        conn_id=CONN_ID,
        sql="TRUNCATE TABLE raw.customers;",
    )

    @task
    def load_to_raw(path: str) -> int:
        df = read_parquet_as_is(path)
        return write_raw(df, TABLE, path)

    @task(outlets=[raw_asset(TABLE)])
    def check_rows(rows_written: int) -> None:
        rows_in_db = count_rows(TABLE)
        print(f"written: {rows_written:,} | in raw.{TABLE}: {rows_in_db:,}")
        if rows_in_db != rows_written:
            raise ValueError(
                f"Row counts differ on raw.{TABLE}: written {rows_written:,}, "
                f"found {rows_in_db:,} in the table. Two causes:\n"
                f"  1. two runs of this DAG at the same time (double load): wait for the\n"
                f"     other run, or clear this one; max_active_runs=1 prevents new ones;\n"
                f"  2. the load was interrupted: TRUNCATE then run the DAG again.")

    # dependencies: find -> create_table -> truncate_table -> load_to_raw -> check_rows
    path = find()
    rows = load_to_raw(path)
    path >> create_table >> truncate_table >> rows
    check_rows(rows)


load_raw_customers()
