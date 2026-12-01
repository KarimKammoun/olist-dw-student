# Olist DW - student starter

Project layout, what is provided, what was completed, and how to run everything.

```
olist-dw-student/                     <- the Astro project (Dockerfile, dags/, include/)
  include/data/olist/                 <- the nine source files (112 MB, git-ignored normally)
  include/sql/raw/*.sql               <- CREATE TABLE for the nine raw tables
  include/sql/0*.sql                  <- scripts you run by hand in SSMS
  include/olist_raw/loader.py         <- helpers used by the DAGs (do not modify)
  dags/load_raw_*.py                  <- one DAG per raw table (9)
  dags/dbt_olist.py                   <- Cosmos DAG that runs the dbt project
  dags/dbt/olist/                     <- the dbt project (staging -> intermediate -> marts)
  cube/                               <- SSAS cube (TP8): MDX calculations and queries
  tests/dags/                         <- astro dev pytest
```

---

## 1. Setup (once)

1. `cp .env.example .env` (it enables the **Test** button and raises the DAG import
   timeout). Keep `AIRFLOW_CONN_MSSQL_RAW` commented.
2. `astro dev start` -> open the URL printed by the command (not always 8080).
3. **Admin > Connections > Add Connection**:

   | Field | `mssql_raw` | `mssql_dbt` |
   |---|---|---|
   | Connection Id | `mssql_raw` | `mssql_dbt` |
   | Connection Type | Microsoft SQL Server | Microsoft SQL Server |
   | Host | `host.docker.internal` | `host.docker.internal` |
   | Schema | `OlistDW` | `OlistDW` |
   | Login | `olist_ingest_login` | `olist_dbt_login` |
   | Password | (given by the teacher) | (given by the teacher) |
   | Port | `1433` | `1433` |
   | Extra | **empty** | **empty** |

   **Test** (green) then **Save**. `astro dev kill` deletes the connections; `stop`/`start`
   keep them. An `Extra` field that is not empty breaks `create_table`
   (`connect() got an unexpected keyword argument`).
4. Trigger **`test_sql_connection`**: its seven tasks must be green.
5. The nine files must sit in `include/data/olist/` **of the Astro project**
   (`ls include/data/olist | wc -l` -> 9).

---

## 2. What is provided / what was written

| Layer | Provided | Written |
|---|---|---|
| raw tables (`include/sql/raw`) | `orders.sql` | the 8 others |
| loading DAGs (`dags/`) | `load_raw_orders.py`, `test_sql_connection.py`, `dbt_olist.py` | the 8 others |
| staging models | `stg_orders.sql`, `_sources.yml` | the 8 others + tests |
| intermediate | - | `int_order_reviews`, `int_order_payments`, `int_orders_enriched`, `int_sales_enriched` |
| dimensions (marts) | - | `dim_date`, `dim_customers`, `dim_products`, `dim_sellers`, `dim_payment_type`, `dim_order_status` |
| facts (marts) | - | `fact_sales`, `fact_payments`, `fact_orders` |
| SCD2 | - | `snapshots/snap_customers.sql` |
| cube | `cube/README.md` | `cube/README.md` (rewritten step by step), `cube/mdx/calculated_members.mdx`, `cube/mdx/business_questions.mdx`, `include/sql/05_ssas_service_access.sql` |
| validation | - | `include/sql/06_validate_warehouse_totals.sql` |
| tests / infra | - | `tests/dags/test_dag_integrity.py` (all 9 tables), `.dockerignore`, `.env.example`, `dbt-sqlserver[pyodbc]` in the Dockerfile |

### The loading pattern (identical for the nine tables)

```
find -> create_table -> truncate_table -> load_to_raw -> check_rows
```

* `find` finds the file in `include/data/olist` (the pattern tolerates a file-name prefix);
* `create_table` runs `include/sql/raw/<table>.sql` with `SQLExecuteQueryOperator`;
* `truncate_table` empties the table, so a rerun never duplicates rows;
* `load_to_raw` reads the file with the reader that matches its format and inserts through
  `MsSqlHook` (batches of 1,000);
* `check_rows` compares written vs stored rows and publishes the Asset
  `olistdw://raw/<table>`; `dbt_olist` starts when the nine Assets are fresh.

| Source file | Format | Reader | Raw table shape | Rows |
|---|---|---|---|---|
| `olist_orders_dataset` | JSONL | `read_json_records` | `record` (JSON document) | 99,441 |
| `olist_order_items_dataset` | Parquet | `read_parquet_as_is` | one column per field | 112,650 |
| `olist_order_payments_dataset` | JSON | `read_json_records` | `record` (JSON document) | 103,886 |
| `olist_order_reviews_dataset` | JSON | `read_json_records` | `record` (JSON document) | 99,224 |
| `olist_customers_dataset` | Parquet | `read_parquet_as_is` | one column per field | 99,441 |
| `olist_products_dataset` | CSV | `read_csv_as_is` | one column per field | 32,951 |
| `olist_sellers_dataset` | CSV | `read_csv_as_is` | one column per field | 3,095 |
| `olist_geolocation_dataset` | Parquet | `read_parquet_as_is` | one column per field | 1,000,163 |
| `product_category_name_translation` | CSV (BOM) | `read_csv_as_is` | one column per field | 71 |

---

## 3. Order of work

1. **TP2 - raw layer**: trigger the nine `load_raw_*` DAGs. Check with
   `include/sql/02_raw_counts_and_audit.sql`.
2. **TP3a - staging**: `dbt build --select tag:staging`, or trigger `dbt_olist`.
3. **TP3b - marts**: dimensions then facts (dbt resolves the order through `ref`).
4. **Validation**: run `include/sql/06_validate_warehouse_totals.sql` in SSMS:

   | KPI | Expected |
   |---|---|
   | Sales Amount | 13,591,643.70 |
   | Freight Amount | 2,251,909.54 |
   | Payment Value | 16,008,872.12 |
   | Item Count | 112,650 |
   | Sales 2016 / 2017 / 2018 | 49,785.92 / 6,155,806.98 / 7,386,050.80 |
   | Late Rate (delivered orders) | 6.77% (6,534 of 96,478) |

5. **TP7 - SCD2**: `dbt snapshot` is **not** run by Cosmos, it is run by hand.
   The dbt packages must be installed first, and they must **not** land inside the project
   that Cosmos hashes (a `dbt_packages/` folder there brings back the
   `DagBag import timeout`), so the snapshot runs in a throw-away copy:

   ```powershell
   cd C:\dev\olist-dw-student\olist-dw-student\olist-dw-student
   astro dev bash
   ```
   ```bash
   # inside the container (DBT_USER / DBT_PASSWORD come from .env)
   rm -rf /tmp/dbtsnap && cp -r /usr/local/airflow/dags/dbt/olist /tmp/dbtsnap
   cd /tmp/dbtsnap
   /usr/local/airflow/dbt_venv/bin/dbt deps     --profiles-dir .
   /usr/local/airflow/dbt_venv/bin/dbt snapshot --profiles-dir . --target docker --select snap_customers
   cd / && rm -rf /tmp/dbtsnap
   exit
   ```

   Expected: `OK snapshotted staging.snap_customers` then `Done. PASS=1 ERROR=0`,
   and `SELECT COUNT(*) FROM staging.snap_customers` = 99,441 rows.
   To prove the SCD2 behaviour run, in this order:
   1. `include/sql/04_scd2_demo.sql`, **block A only** (as admin): it prints the row,
      updates the city of the first customer (the value toggles `sousse` / `recife`,
      so the script can be replayed), and prints `rows_updated = 1`;
   2. the `dbt snapshot` block above;
   3. `include/sql/04_scd2_demo.sql`, **block B**: the customer now has **two** rows,
      one closed (`dbt_valid_to` filled) and one open (`dbt_valid_to` NULL).
6. **TP8 - cube**: `cube/README.md` (install SSAS from the Developer media, service account
   grants in `include/sql/05_ssas_service_access.sql`), then paste
   `cube/mdx/calculated_members.mdx` in the Calculations tab and run
   `cube/mdx/business_questions.mdx`.

### dbt on Windows (development)

Keep the virtualenv **outside** the dbt project - a `.venv` inside `dags/dbt/olist` is
hashed by Cosmos on every DAG parse and causes `DagBag import timeout`:

```powershell
cd C:\dev
python -m venv dbt-venv
C:\dev\dbt-venv\Scripts\Activate.ps1
pip install "dbt-sqlserver[pyodbc]>=1.10,<2.0"

cd C:\dev\olist-dw-student\olist-dw-student\dags\dbt\olist
$env:DBT_USER="olist_dbt_login"; $env:DBT_PASSWORD="<password>"; $env:MSSQL_SERVER="localhost"
dbt deps  --profiles-dir .
dbt debug --profiles-dir .
dbt build --profiles-dir .
```

---

## 4. Design decisions worth knowing

* **raw keeps everything as text** (`NVARCHAR`): no conversion, no cleaning. That is why
  `price` arrives as `'58.9'` and a zip code `01037` arrives as `'1037'` (the Parquet file
  had it as an integer). Staging repairs it with `zip5()`.
* **JSON sources are not flattened in raw**: one column `record` holds the whole document;
  `OPENJSON` in staging turns it into columns.
* **`is_late` compares dates, not timestamps.** On the timestamp there are 7,826 late orders
  (8.11%); on the day there are 6,534 (6.77%), which is the reference value.
* **`stg_geolocation` is materialized as a table** (the only staging model that is not a
  view): reducing 1,000,163 rows to 19,015 zip prefixes with a `GROUP BY` would otherwise be
  re-executed by every model that joins it.
* **`dim_date` is built from a tally table**, not from `sys.all_objects`: a low-privilege
  login (`olist_dbt`) only sees its own objects there, which could truncate the calendar.
  Day-of-week and weekend are computed from the distance to 1900-01-01 (a Monday), so they
  do not depend on `DATEFIRST`.
* **`fact_orders` has four date keys**, because the cube relates it to `dim_date` four times.
* **`dim_date` also exposes `quarter_key` (YYYYQ) and `month_key` (YYYYMM)**: the raw `quarter`
  and `month` numbers repeat every year, so they cannot key a Date hierarchy in SSAS
  (all four Januaries would collapse into one member).
* **Two reference numbers of the course document do not match the source files**, and the
  warehouse follows the files: `COUNT(DISTINCT order_id)` on `fact_sales` is **98,666**
  (775 canceled / unavailable orders have no order line; 99,441 is the number of *orders*,
  i.e. `fact_orders`), and `SUM(payment_installments)` is **296,423** (103,886 payments,
  max 24 instalments), not 104,634. Section 8 of `06_validate_warehouse_totals.sql`
  demonstrates both.
* **Unknown members**: `date_key = -1` and `'unknown'` categories keep measures that would
  otherwise be lost by an inner join.
* **Two logins, two purposes**: `olist_ingest` writes `raw` only; `olist_dbt` reads `raw`
  and writes `staging` + `marts`. Least privilege.

---

## 5. Every-day commands

| Command | Effect |
|---|---|
| `astro dev start` | start Airflow (read the printed URL) |
| `astro dev stop` / `start` | keep containers and connections |
| `astro dev restart` | rebuild after a change in `Dockerfile`, `requirements.txt` or `.env` |
| `astro dev logs -f` | follow the scheduler logs |
| `astro dev bash` | shell inside the container (no `-c` option) |
| `astro dev pytest` | import all DAGs and run `tests/` |
| `astro dev run config get-value core dagbag_import_timeout` | check a setting |
| `astro dev kill` | **deletes** containers, the metadata DB and the connections |

`dags/` and `include/` are mounted: a change in a DAG, a `.sql` file or a dbt model is
picked up in about 30 seconds. No restart needed.

---

## 6. Where each part of TP3 is done

`docs/TP3_coverage.md` maps every requirement of the TP3 handout (Parts 1 to 6, the 20
questions, the checkpoints and the final mini-challenge) to the file that implements it,
with the proof to attach to the report. The two additions made for TP3 Part 3 are
`models/marts/dimensions/dim_customer.sql` (one row per person, 96,096 + 1 unknown) and
`dim_geography.sql` (one row per zip prefix); the singular test asked in Part 5 is
`tests/assert_fact_sales_matches_staging.sql`, and the fan-out demonstration of Part 4 is
`include/sql/08_fanout_demo.sql`.

---

## 7. Checkpoint

`include/sql/07_checkpoint.sql` answers "is my warehouse complete?" in one run: the nine raw
tables (with a `MISSING` state instead of an error), the staging/marts objects, the marts row
counts, the five reference numbers, the two numbers of the course document that do not match
the source files, the late rate, the TP7 snapshot and the two `dim_date` keys the SSAS cube
needs. It is safe to run on a half-built database.

---

## 8. Disaster recovery

Dropped the database by mistake (`DROP DATABASE OlistDW`)? Nothing is really lost: the nine
source files, the DAGs and the dbt models are in the repository, so the warehouse is just
rebuilt by the pipeline.

1. `include/sql/03_recreate_warehouse.sql` in SSMS as admin: it recreates the database, the
   three schemas, the two users and **all the grants** (including the two permissions the
   SQL Server adapter needs: `SELECT` on `sys.sql_expression_dependencies` and
   `VIEW DEFINITION`), then prints the next steps.
2. If a connection fails afterwards (`mssql_dbt` in particular), run
   `include/sql/03a_fix_logins.sql`: it recreates both logins with a known password,
   enables/unlocks them, recreates the users in `OlistDW` and restores the grants.
   Then keep `.env` and the two Airflow connections in sync with those passwords.
3. Trigger the 9 `load_raw_*` DAGs in Airflow -> the 9 `raw` tables are reloaded.
4. `dbt_olist` starts by itself once the 9 assets are refreshed -> 22 models, 69 tests.
5. Rebuild the snapshot with the TP7 recipe (`dbt snapshot --select snap_customers`).
6. `include/sql/06_validate_warehouse_totals.sql` -> the five reference numbers.

The Airflow connections are **not** in SQL Server: `mssql_raw` and `mssql_dbt` are untouched
by a database drop. They only need to be recreated if the Airflow volume was reset
(`astro dev kill`).

---

## 9. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `DagBag import timeout for .../dbt_olist.py` | Cosmos hashes every file of the dbt project: a `.venv`, `target/`, `logs/` or `dbt_packages/` inside it, or a project in OneDrive | clean those folders, keep the project **outside** OneDrive, `.dockerignore`, raise `AIRFLOW__CORE__DAGBAG_IMPORT_TIMEOUT` |
| `The legacy pyodbc backend was requested, but ... not installed` | dbt-sqlserver >= 1.12 does not install `pyodbc` by default | `dbt-sqlserver[pyodbc]` in the Dockerfile, then `astro dev restart` |
| `connect() got an unexpected keyword argument 'driver'` | something written in the `Extra` of `mssql_raw` | empty the `Extra` field, save, clear the task |
| `Login failed for user` (18456) / `Cannot open database` (4060) | Windows-only auth, wrong password, missing user, wrong Schema | see the setup guide, parts B1/B3; Schema = `OlistDW` |
| `These columns of the file are missing in raw.<table>` | the `.sql` does not match the file | fix the `.sql`, then `DROP TABLE raw.<table>` (`IF NOT EXISTS` never alters an existing table) |
| `Invalid object name 'staging.snap_customers'` | `dbt snapshot` was never run | run it (TP7, step 5) |
| `Invalid object name 'OlistDW.raw.<table>'` (208) | the database was recreated (or the schema is empty) and the raw tables were never reloaded | trigger the 9 `load_raw_*` DAGs, then `dbt_olist`. For the snapshot alone, `load_raw_customers` is enough |
| Airflow test or container `sqlcmd`: timeout / `Connection refused`, and `Get-NetTCPConnection -LocalPort 1433` finds nothing | a **named instance** (SQLEXPRESS01) took a **dynamic port** at the last service start, so nothing listens on 1433 | run `scripts/fix_sql_port.ps1` in an **elevated** PowerShell (`-Instance SQLEXPRESS01 -Port 1433`): it pins IPAll/TcpPort, restarts the service, opens the firewall rule and proves it with `Test-NetConnection`; then `astro dev stop` + `astro dev start` |
| Airflow test: `Connection refused (111)` / `TDS server unavailable` | the TCP connection reaches the machine but **nothing listens on 1433**: the SQL Server service is stopped, or the named instance fell back to a **dynamic port** after a restart, or TCP/IP is disabled | `Get-Service -Name 'MSSQL*'`; `Get-NetTCPConnection -State Listen \| Where-Object OwningProcess -in (Get-Process sqlservr).Id`; pin the port in SQL Server Configuration Manager (TCP/IP -> IPAll -> TCP Port 1433, Dynamic Ports empty), restart the service |
| `Login timeout expired (HYT00)` in dbt while `mssql_raw` worked earlier | SQL Server is not reachable any more: service stopped, machine restarted / asleep, or the Express instance changed its dynamic port | `Get-Service -Name 'MSSQL*'`, then from the container `sqlcmd -S host.docker.internal -U olist_dbt_login -P '...' -d OlistDW -C -l 5 -Q "select 1"`; if the named instance uses a dynamic port, pin it to 1433 in SQL Server Configuration Manager |
| `dbt expects 1 package(s) ... but found only 0` | `dbt_packages/` is not installed | `dbt deps --profiles-dir .` (inside the copy, see TP7) |
| `Deprecation: MissingArgumentsPropertyInGenericTestDeprecation` | dbt 1.12 prefers `arguments:` in generic tests | warning only, tests still pass |
| Every SQL login gets `18456` (even with the right password, even `sa`), `is_disabled = 0`, password just set | `SELECT SERVERPROPERTY('IsIntegratedSecurityOnly')` returns **1**: the instance is in **Windows-only** authentication mode, so SQL logins are refused before the password is even checked | `include/sql/03c_enable_mixed_mode.sql`: SSMS -> Properties -> Security -> *SQL Server and Windows Authentication mode*, then `Restart-Service 'MSSQL$SQLEXPRESS01' -Force`; verify the property returns 0 |
| `Login failed for user` (18456) **even from SSMS** with `localhost,1433` + SQL authentication | the instance answering on 1433 is not the one where the logins were created (`sqlservr` duplicated by a second SQL Server install), or that instance is in **Windows-only** authentication mode | connect with Windows authentication to `localhost,1433` and run `include/sql/03b_identify_instance_and_logins.sql`; it prints the instance, the version, `IsIntegratedSecurityOnly`, the logins and the real 18456 reason |
| `Login failed for user` (18456) and the reason is not in the Airflow message | 18456 is generic; the real reason (state 8 = wrong password, state 5 = unknown login, state 18 = must change) is only in the SQL Server log | in SSMS: `EXEC sp_readerrorlog 0, 1, N'Login failed';` or *Management > SQL Server Logs*; in PowerShell: `Get-Content 'C:\Program Files\Microsoft SQL Server\MSSQL17.SQLEXPRESS01\MSSQL\Log\ERRORLOG' -Tail 40 \| Select-String 'Login failed'` |
| `Login failed for user` (18456) **but the port answers** | the login is missing, disabled, locked, or its password differs from the one in `.env` / in the Airflow connection | run `include/sql/03a_fix_logins.sql` (it sets `OlistDbt2026!` / `OlistIngest2026!`), then align `.env` + the two connections + `astro dev restart` |
| `Login failed for user 'olist_dbt_login'` (18456) after `ALTER LOGIN` | the password in `.env` and in the `mssql_dbt` connection was not updated | update both, `astro dev restart`, `SELECT LOGINPROPERTY('olist_dbt_login','IsLocked')` |
| From the container: `bash: connect: Network is unreachable`, or `getent hosts host.docker.internal` returns an **IPv6** address (`fdc4:...::254`) or a wrong IPv4 | an `extra_hosts` entry overrides / duplicates the address Docker Desktop writes in `/etc/hosts` | remove `extra_hosts` from `docker-compose.override.yml` (Docker Desktop already provides `192.168.65.254 host.docker.internal`), then `astro dev stop` + `astro dev start` and check `getent hosts host.docker.internal` |
| `mssql_raw` OK but `mssql_dbt` fails | the two logins are independent: `olist_dbt_login` can be missing, disabled, locked or have another password | run `include/sql/03a_fix_logins.sql` (in `master`), then update the `mssql_dbt` password and `.env` to `OlistDbt2026!` |
| `Invalid column name 'is_expired'` | `sys.sql_logins` has no such column | use `LOGINPROPERTY(name, 'IsExpired')` |
| SSAS: `Login failed for user 'NT SERVICE\MSSQLSERVEROLAPService'` | the service account has no SQL login | `include/sql/05_ssas_service_access.sql` |
| SSAS: `The 'Date' dimension ... is used in multiple relationships` / ambiguous | `fact_orders` has 4 date keys | create 4 roles in the Dimension Usage tab (`cube/README.md` §6) |
| Red `tcp_port` task while Windows tests pass | firewall or `Host = localhost` | `Host = host.docker.internal` |
| Port already in use | another service | `astro config set postgres.port 5433` / `api-server.port 8090` |
