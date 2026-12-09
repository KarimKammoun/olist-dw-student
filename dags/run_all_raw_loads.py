"""run_all_raw_loads  (TP2 - Final mini-challenge)
=================================================
Starts the nine loading DAGs and succeeds only when all nine have succeeded.

Which operator?
    TriggerDagRunOperator, once per loading DAG, with `wait_for_completion=True`:
    the operator does not return until the triggered DAG run has finished and it
    FAILS if that run failed. That is what "succeeds only when all of them have
    succeeded" means. Airflow 3 replaces it with `TriggerDagRunOperator` from
    `airflow.providers.standard.operators.trigger_dagrun` (same arguments).

One after the other, or in parallel?
    IN PARALLEL, because the nine loads are independent: each one reads its own file
    and writes its own raw table, none needs another's output. The TaskGroup below has
    no dependency between its nine children, so Airflow starts them together (up to
    the pool / worker capacity) and the whole step takes the duration of the slowest
    load instead of the sum of the nine. Serialising them would order the loads for no
    reason and multiply the wall-clock time by nine.
    The table can still be read during the load, because each load TRUNCATEs then
    INSERTs its own table inside one transaction.

How to run it
    Airflow UI -> DAGs -> run_all_raw_loads -> Trigger.  Progress is visible in the
    Graph view: a nine-branch fan-out, then the single "all_done" task.

Note
    This DAG is a convenience for TP2. The project's real orchestration is the Assets
    of the nine load_raw_* DAGs: each one declares `outlet=raw_asset(<table>)`, which
    is what starts dbt_olist (TP3). run_all_raw_loads therefore only chains the loads;
    it does not replace that event-driven trigger.
"""
from datetime import datetime

from airflow.providers.standard.operators.trigger_dagrun import TriggerDagRunOperator

try:  # Airflow 3
    from airflow.sdk import dag, task, TaskGroup
except ImportError:  # Airflow 2
    from airflow.decorators import dag, task, task_group
    from airflow.utils.task_group import TaskGroup

TABLES = [
    "orders",
    "order_items",
    "payments",
    "reviews",
    "customers",
    "products",
    "sellers",
    "geolocation",
    "category_translation",
]


@dag(
    dag_id="run_all_raw_loads",
    start_date=datetime(2025, 1, 1),
    schedule=None,        # triggered by hand, exactly like the nine loaders
    catchup=False,
    max_active_runs=1,        # one run at a time: two runs would fight over TRUNCATE/
                              # INSERT (raw.<table> must be loaded by a single run)
    tags=["olist", "raw", "orchestration"],
    doc_md=__doc__,
)
def run_all_raw_loads():

    with TaskGroup(group_id="load_all") as load_all:
        # no dependency between the nine tasks: they run in parallel on purpose
        for table in TABLES:
            TriggerDagRunOperator(
                task_id=f"load_raw_{table}",
                trigger_dag_id=f"load_raw_{table}",
                wait_for_completion=True,     # the task ends only when the run has ended
                poke_interval=10,
                failed_states=["failed"],
            )

    @task(trigger_rule="all_done")
    def all_done() -> None:
        """Runs after the nine branches, whatever their outcome (summary only)."""
        print("run_all_raw_loads finished: see the nine branches of the load_all group.")

    load_all >> all_done()


run_all_raw_loads()
