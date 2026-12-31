# Food Delivery PostgreSQL Mastery Lab — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a Dockerized, Windows-friendly PostgreSQL mastery repository centered on the Food Delivery domain, starting from iterative database design (`00_design_evolution`) and progressing through SQL core, advanced SQL, Postgres-specific features, MVCC/concurrency, Python ingestion benchmarks, indexing/`EXPLAIN`, and operational scaling (partitioning, vacuum/bloat, PgBouncer, physical & logical replication).

**Architecture:** A single default Docker Compose `pg` service (`postgis/postgis:17-3.6` on host port `5433` with `pg_stat_statements` and `wal_level=logical`) pairs with opt-in Compose profiles (`pooling`, `replica`, `logical`) and a `uv`-managed Python 3.11+ package (`src/pg_lab/`) providing config, multi-driver DB connections, streaming `COPY` synthetic data generation, benchmark helpers, and the `pg-lab` CLI. The core schema (`db/schema/01_core_schema.sql`) uses only built-in PostgreSQL types and PK/`UNIQUE`/`CHECK`/`FK` constraints (no secondary indexes) so it stays portable to local PG 19 and preserves dramatic before/after Module 06 `EXPLAIN` demos; extension-dependent entities live in `db/schema/02_advanced_schema.sql`.

**Tech Stack:** Docker Compose v5, `postgis/postgis:17-3.6`, `edoburu/pgbouncer:v1.26.2-p0`, Python 3.11+, `uv`, `psycopg[binary]`, `psycopg-pool`, `asyncpg`, `SQLAlchemy 2.0`, `pydantic-settings`, `faker`, `rich`, `typer`, `pytest`, `pytest-asyncio`.

**Spec:** [2026-12-21-food-delivery-pg-mastery-design.md](file:///d:/Workshop/projects/advanced_pg/docs/superpowers/specs/2026-12-21-food-delivery-pg-mastery-design.md)

## Global Constraints

- **OS & Shell:** All documented commands must work on Windows PowerShell using `uv run ...`, `docker compose`, and `psql` (no `make` or Bash-only workflows required).
- **Port hygiene:** Default Docker Postgres host port is `5433` (configurable via `PGPORT` in `.env`), never `5432` (avoids colliding with local PostgreSQL 19).
- **Flexible target DB:** All Python helpers and scripts read `DATABASE_URL` from `.env`/environment, defaulting to the local Docker Postgres URL on port `5433`.
- **Core schema portability:** `db/schema/01_core_schema.sql` uses built-in PostgreSQL types only (`double precision` `lat`/`lon`, `lower(email)` unique index; no `citext` or `geography` columns) and defines **only** PK, `UNIQUE`, `CHECK`, and `FK` constraints (no secondary indexes).
- **Extension isolation:** `pg_stat_statements`, `postgis`, `pg_trgm`, `citext`, and `btree_gist` are enabled in `db/init/01_extensions.sql`; extension-dependent schema objects live in `db/schema/02_advanced_schema.sql`. Missing extensions on non-Docker targets produce warnings/skips, not crashes.
- **Module isolation:** Every lab module (`00_design_evolution` and `01`–`07`) is runnable independently against a freshly seeded DB using isolated schemas (`evo_v1`–`evo_v4`, `lab02`, `lab04`, `lab05`, `lab07`), `ROLLBACK` wrappers, or idempotent setup/teardown.
- **Resource safety:** `medium`/`large` seeding streams via `COPY` in chunks; `large` (~32M+ core/telemetry rows, ~40M+ total) is opt-in; Module 07 replica/logical/bloat labs default to `small` or `medium`.
- **Lab pedagogy format:** Every module has `README.md`, runnable walkthrough scripts, separate `challenges.sql`/`.py`, and verified `solutions.sql`/`.py`.

## Review Focus

1. **Non-Docker / missing-extension target (e.g., local PG 19 without PostGIS or preloaded `pg_stat_statements`):** `pg-lab status`, `pg-lab verify`, and `tests/test_smoke.py` must detect available extensions gracefully, warn clearly, and skip extension-dependent tests instead of crashing — pinned in Tasks 2 and 13.
2. **Repeated lab / seed execution (idempotency):** Running `pg-lab seed --preset tiny` twice (or running `00_design_evolution` / `02_sql_advanced` / `04_transactions_mvcc` twice) must not fail with duplicate-key errors or pollute `public` with stale scratch tables — pinned in Tasks 4, 5, and 7.
3. **Core schema drift (accidental secondary index or extension type):** `01_core_schema.sql` must stay free of non-constraint indexes and `citext`/`geography`/`tsvector` types so PG 19 portability and Module 06 before/after demos hold — pinned in Task 3.
4. **Replication profile bootstrap on existing volume:** `pg` container must boot with `wal_level=logical`, `max_replication_slots=10`, `max_wal_senders=10`, `shared_preload_libraries=pg_stat_statements`, and `replicator` role + `pg_hba.conf` entry from initial init so enabling `--profile replica` or `--profile logical` works without rebuilding the primary volume — pinned in Tasks 1 and 12.
5. **Ingestion benchmark pollution:** Module 05 benchmarks must write to dedicated `lab05` scratch tables (truncated between runs) or roll back cleanly so core `public` row counts stay untouched for Modules 01–04 and 06 — pinned in Task 10.

---

## File Structure Overview

- Infrastructure: `docker-compose.yml`, `.env.example`, `.gitignore`, `db/init/01_extensions.sql`, `db/init/02_replication.sh`
- Schemas: `db/schema/01_core_schema.sql`, `db/schema/02_advanced_schema.sql`, `db/schema/reset.sql`
- Python package: `pyproject.toml`, `src/pg_lab/{__init__.py,config.py,db.py,generator.py,bench.py,cli.py}`
- Labs:
  - `labs/00_design_evolution/` (`PROBLEM.md`, `README.md`, `v1_naive.sql`, `v2_normalization_history.sql`, `v3_business_workflows.sql`, `v4_physical_postgres.sql`, `challenges.sql`, `solutions.sql`)
  - `labs/01_sql_core/` (`README.md`, `01_ddl_and_constraints.sql`, `02_crud_and_returning.sql`, `03_filtering_sorting_pagination.sql`, `04_joins.sql`, `05_aggregations_grouping_sets.sql`, `06_views_and_dcl.sql`, `challenges.sql`, `solutions.sql`)
  - `labs/02_sql_advanced/` (`README.md`, `01_ctes_and_recursive.sql`, `02_window_functions.sql`, `03_set_ops_and_matviews.sql`, `04_plpgsql_and_triggers.sql`, `challenges.sql`, `solutions.sql`)
  - `labs/03_pg_features/` (`README.md`, `01_jsonb_and_arrays.sql`, `02_enums_domains_ranges.sql`, `03_fts_and_trgm.sql`, `04_postgis_geo.sql`, `challenges.sql`, `solutions.sql`)
  - `labs/04_transactions_mvcc/` (`README.md`, `01_mvcc_internals.sql`, `02_isolation_anomalies.py`, `03_locks_skip_locked_deadlocks.py`, `04_advisory_locks_and_idempotency.py`, `challenges.py`, `solutions.py`)
  - `labs/05_python_ingestion/` (`README.md`, `01_benchmark_ingestion.py`, `02_upsert_and_merge.py`, `03_streaming_microbatch.py`, `challenges.py`, `solutions.py`)
  - `labs/06_indexing_explain/` (`README.md`, `01_explain_basics.sql`, `02_btree_partial_covering.sql`, `03_gin_gist_brin.sql`, `04_stats_and_rewrites.sql`, `05_pg_stat_statements.sql`, `challenges.sql`, `solutions.sql`)
  - `labs/07_scaling_ops/` (`README.md`, `01_partitioning.sql`, `02_vacuum_bloat_hot.sql`, `03_pgbouncer_pool_test.py`, `04_physical_replica_check.py`, `05_logical_replication.sql`, `06_backup_restore.md`, `challenges.sql`, `solutions.sql`)
- Tests & Docs: `README.md`, `tests/test_config_and_db.py`, `tests/test_schema.py`, `tests/test_generator.py`, `tests/test_smoke.py`

---

### Task 1: Docker Infrastructure, Environment Config & Extension Init

**Files:**
- Create: `.gitignore`
- Create: `.env.example`
- Create: `docker-compose.yml`
- Create: `db/init/01_extensions.sql`
- Create: `db/init/02_replication.sh`

**Interfaces:**
- Produces:
  - Docker Compose default service `pg` on `localhost:${PGPORT:-5433}` using `postgis/postgis:17-3.6` with `shared_preload_libraries=pg_stat_statements`, `wal_level=logical`, `max_wal_senders=10`, `max_replication_slots=10`, `work_mem=16MB`, `max_connections=200`.
  - Docker Compose profile `pooling`: service `pgbouncer` (`edoburu/pgbouncer:v1.26.2-p0`) on host port `${PGBOUNCER_PORT:-6432}` pooling `pg:5432` in `transaction` mode.
  - Docker Compose profile `replica`: service `pg-replica` (`postgis/postgis:17-3.6`) on host port `${PGREPLICA_PORT:-5434}` bootstrapped via `pg_basebackup` from `pg` using `replicator` role.
  - Docker Compose profile `logical`: service `pg-analytics` (`postgis/postgis:17-3.6`) on host port `${PGLOGICAL_PORT:-5435}` as logical replication subscriber DB.
  - `.env.example` defining `PGHOST=localhost`, `PGPORT=5433`, `PGDATABASE=food_delivery`, `PGUSER=postgres`, `PGPASSWORD=postgres`, `DATABASE_URL=postgresql://postgres:postgres@localhost:5433/food_delivery`, `PGBOUNCER_PORT=6432`, `PGBOUNCER_URL`, `PGREPLICA_PORT=5434`, `REPLICA_DATABASE_URL`, `PGLOGICAL_PORT=5435`, `LOGICAL_DATABASE_URL`, `REPLICATOR_PASSWORD=replicator`, `DEFAULT_SEED_PRESET=small`.

- [ ] **Step 1: Create `.gitignore` and `.env.example`**
  - `.gitignore` excludes `.env`, `.venv/`, `__pycache__/`, `.pytest_cache/`, `*.pyc`, `benchmarks_out/`, `backups/`, and `*.dump`.
  - `.env.example` contains all exact keys/values listed in Interfaces above.

- [ ] **Step 2: Create `db/init/01_extensions.sql` and `db/init/02_replication.sh`**
  - `01_extensions.sql`: `CREATE EXTENSION IF NOT EXISTS` for `pg_stat_statements`, `postgis`, `pg_trgm`, `citext`, and `btree_gist`.
  - `02_replication.sh`: creates `replicator` role with `REPLICATION LOGIN PASSWORD '${REPLICATOR_PASSWORD:-replicator}'` (idempotent check via `pg_roles`) and appends `host replication replicator all scram-sha-256` to `"$PGDATA/pg_hba.conf"`.

- [ ] **Step 3: Create `docker-compose.yml`**
  - Wire `pg` with named volume `pg_data`, healthcheck `pg_isready -U ${PGUSER:-postgres} -d ${PGDATABASE:-food_delivery}`, mounts `./db/init:/docker-entrypoint-initdb.d:ro`, and exposes `${PGPORT:-5433}:5432`.
  - Wire `pgbouncer` (`profiles: ["pooling"]`), `pg-replica` (`profiles: ["replica"]`, running `pg_basebackup` if `PGDATA/PG_VERSION` is absent, with `hot_standby=on`), and `pg-analytics` (`profiles: ["logical"]`, named volume `pg_analytics_data`).
  - Note: Do not mount `02_replication.sh` with CRLF line endings; verify LF line endings or ensure `sh` compatibility (add `.gitattributes` forcing `*.sh text eol=lf` if helpful).

- [ ] **Step 4: Validate Compose config and bring up `pg`**
  - Run: `docker compose config --quiet` -> Expected: exit 0.
  - Run: `docker compose up -d --wait pg` -> Expected: `pg` container healthy on port `5433`.
  - Run: `docker compose exec pg psql -U postgres -d food_delivery -c "SELECT extname FROM pg_extension WHERE extname IN ('pg_stat_statements','postgis','pg_trgm','citext','btree_gist') ORDER BY extname;"` -> Expected: all 5 extensions returned.
  - Run: `docker compose exec pg psql -U postgres -d food_delivery -c "SHOW wal_level;"` -> Expected: `logical`.

- [ ] **Step 5: Commit**
  - `git add .gitignore .env.example docker-compose.yml db/init/ .gitattributes`
  - `git commit -m "chore: add Docker Compose Postgres stack and init scripts"`

---

### Task 2: Python Package, Config, Connection Helpers & CLI Skeleton

**Files:**
- Create: `pyproject.toml`
- Create: `src/pg_lab/__init__.py`
- Create: `src/pg_lab/config.py`
- Create: `src/pg_lab/db.py`
- Create: `src/pg_lab/bench.py`
- Create: `src/pg_lab/cli.py`
- Test: `tests/test_config_and_db.py`

**Interfaces:**
- Produces:
  - `Settings` (in `config.py`, `pydantic_settings.BaseSettings`): loads `.env` with `database_url`, `pgbouncer_url`, `replica_database_url`, `logical_database_url`, `default_seed_preset`, `pg_host`, `pg_port`, `pg_database`, `pg_user`, `pg_password`. `get_settings() -> Settings`.
  - `db.py`:
    - `connect_sync(dsn: str | None = None, autocommit: bool = False) -> psycopg.Connection`
    - `make_pool(dsn: str | None = None, min_size: int = 1, max_size: int = 10) -> psycopg_pool.ConnectionPool`
    - `connect_async(dsn: str | None = None) -> Awaitable[asyncpg.Connection]` (converts URL cleanly for `asyncpg`)
    - `make_engine(dsn: str | None = None) -> sqlalchemy.Engine` (using `psycopg` dialect `postgresql+psycopg://`)
    - `run_sql_file(path: Path, dsn: str | None = None) -> None`
    - `installed_extensions(conn: psycopg.Connection) -> set[str]`
    - `REQUIRED_OPTIONAL_EXTENSIONS = ("pg_stat_statements", "postgis", "pg_trgm", "citext", "btree_gist")`
    - `check_extensions(conn: psycopg.Connection) -> tuple[list[str], list[str]]` (returns `(present, missing)`)
  - `bench.py`:
    - `BenchResult` dataclass (`name`, `rows`, `elapsed_sec`, `bytes_written: int | None = None`) with properties `rows_per_sec`, `mb_per_sec`.
    - `measure(name: str, rows: int, fn: Callable[[], int | None]) -> BenchResult`
    - `print_results(results: list[BenchResult], title: str = "Benchmark Results") -> None` (via `rich.table.Table`)
    - `save_results(results: list[BenchResult], out_path: Path) -> None` (writes JSON or Markdown based on suffix)
  - `cli.py`: `typer` app exposed as console script `pg-lab` with commands: `status`, `reset`, `exec-sql <path>`, `verify`. (`seed` added in Task 4.)

- [ ] **Step 1: Create `pyproject.toml` with dependencies and `[project.scripts]` (`pg-lab = "pg_lab.cli:app"`)**
  - Python `>=3.11`, hatchling build backend (`src/` layout).
  - Deps: `psycopg[binary]>=3.2`, `psycopg-pool>=3.2`, `asyncpg>=0.29`, `sqlalchemy>=2.0`, `pydantic-settings>=2.2`, `faker>=24.0`, `rich>=13.7`, `typer>=0.12`.
  - Dev deps: `pytest>=8.0`, `pytest-asyncio>=0.23`.

- [ ] **Step 2: Write failing tests in `tests/test_config_and_db.py`**
  - `test_settings_default_port_is_5433()`: verifies default `database_url` points to `localhost:5433/food_delivery` and not `5432`.
  - `test_check_extensions_reports_missing_gracefully(monkeypatch)`: mocks `installed_extensions` returning `{"plpgsql"}` and asserts `check_extensions` returns `([], [...all 5...])` without raising (**Review Focus #1**).
  - `test_bench_result_rates()`: verifies `rows_per_sec` and `mb_per_sec` calculations including zero-elapsed guard.
  - `test_save_results_json_and_md(tmp_path)`: verifies both `.json` and `.md` export formats.
  - `test_cli_status_runs()`: invokes `pg-lab status` via `typer.testing.CliRunner` against Docker Postgres (skip cleanly if unreachable) and checks exit code `0`.

- [ ] **Step 3: Run `uv sync` and verify tests fail**
  - Run: `uv sync --dev`
  - Run: `uv run pytest tests/test_config_and_db.py -v` -> Expected: FAIL (modules not created yet).

- [ ] **Step 4: Implement `src/pg_lab/{__init__.py,config.py,db.py,bench.py,cli.py}`**
  - Keep `cli.py` `status` printing PG version, host/port/db, table count, and present/missing extensions as `rich` warnings (exit 0 even when optional extensions are missing).
  - `reset` runs `db/schema/reset.sql` then `db/schema/01_core_schema.sql` (implemented in Task 3).
  - `verify` checks connectivity, warns on missing extensions, and verifies core table existence.

- [ ] **Step 5: Run tests and CLI check**
  - Run: `uv run pytest tests/test_config_and_db.py -v` -> Expected: PASS.
  - Run: `uv run pg-lab status` -> Expected: prints PG 17 version on port 5433 and all 5 extensions present.

- [ ] **Step 6: Commit**
  - `git add pyproject.toml uv.lock src/ tests/test_config_and_db.py`
  - `git commit -m "feat: add pg_lab Python package, DB helpers, bench utils, and CLI"`

---

### Task 3: Core & Advanced Food Delivery Schema

**Files:**
- Create: `db/schema/01_core_schema.sql`
- Create: `db/schema/02_advanced_schema.sql`
- Create: `db/schema/reset.sql`
- Test: `tests/test_schema.py`

**Interfaces:**
- Consumes: `pg_lab.db.connect_sync`, `pg_lab.db.run_sql_file`, `pg_lab.db.installed_extensions`
- Produces:
  - `01_core_schema.sql`: all 14 core tables in `public` using built-in Postgres types only, with PK, `UNIQUE`, `CHECK`, `FK` constraints, and **zero secondary indexes** (only `UNIQUE` index on `lower(email)` for `customers`, plus PK/UNIQUE constraint indexes):
    - `customers` (incl. `referred_by_customer_id` self-FK)
    - `customer_addresses`
    - `restaurants`
    - `menu_categories` (incl. `parent_category_id` self-FK)
    - `menu_items` (`price numeric(10,2) CHECK (price >= 0)`, `modifiers jsonb NOT NULL DEFAULT '{}'::jsonb`)
    - `riders`
    - `promo_codes` (`valid_window tstzrange NOT NULL`)
    - `orders` (`delivery_address jsonb`, `idempotency_key unique`, money columns `numeric(10,2)`, lifecycle timestamps)
    - `order_items` (`quantity > 0`, `unit_price numeric(10,2) >= 0`, `selected_modifiers jsonb`)
    - `payments` (`external_ref unique`, `idempotency_key unique`)
    - `promo_redemptions` (`order_id unique`)
    - `reviews` (`order_id unique`, ratings 1–5 checks)
    - `order_status_events` (append-only)
    - `rider_location_pings` (high-volume telemetry)
  - `02_advanced_schema.sql` (idempotent): adds `rider_shifts` (`EXCLUDE USING gist`), `restaurant_blackouts` (`EXCLUDE USING gist`), `delivery_zones` (`geography(polygon, 4326)`), nullable `location geography(point, 4326)` columns on `customer_addresses`, `restaurants`, `riders`, and `rider_location_pings`, and generated `search_tsv tsvector` columns on `restaurants` and `menu_items` (guarded cleanly when extensions are present).
  - `reset.sql`: drops lab schemas (`evo_v1`–`evo_v4`, `lab02`, `lab04`, `lab05`, `lab07`) and core/advanced tables cleanly (`DROP ... CASCADE`), leaving extensions intact.

- [ ] **Step 1: Write failing tests in `tests/test_schema.py`**
  - `test_core_schema_has_all_14_tables()`
  - `test_core_schema_uses_no_extension_column_types()` — inspects `information_schema.columns` for all 14 core tables and fails if any column uses `citext`, `geography`, or `geometry` (**Review Focus #3**).
  - `test_core_schema_has_only_constraint_indexes()` — queries `pg_indexes` / `pg_constraint` on `public` and verifies the only indexes beyond PK/UNIQUE constraints is the unique functional index on `lower(email)` (**Review Focus #3**).
  - `test_core_schema_constraints_enforce_invariants()` — checks negative `price`, `quantity = 0`, duplicate `lower(email)` (`Alice@x.com` vs `alice@x.com`), rating outside `1..5`, duplicate `reviews.order_id` all raise `IntegrityError` inside a rolled-back txn.
  - `test_advanced_schema_is_idempotent_and_enforces_exclusion()` — runs `02_advanced_schema.sql` twice (skip if `btree_gist`/`postgis` missing), verifies overlapping `rider_shifts` for the same rider raises `ExclusionViolation`.

- [ ] **Step 2: Run tests to verify failure**
  - Run: `uv run pytest tests/test_schema.py -v` -> Expected: FAIL.

- [ ] **Step 3: Write `db/schema/01_core_schema.sql`, `db/schema/02_advanced_schema.sql`, and `db/schema/reset.sql`**
  - Follow exact table and column names from Spec Section 6.
  - Keep `01_core_schema.sql` clean, well-commented, and free of extension syntax.
  - Ensure `02_advanced_schema.sql` uses `IF NOT EXISTS` and `DO $$ ... $$` guards for `EXCLUDE` constraints and generated `search_tsv` columns so re-running never errors.

- [ ] **Step 4: Run reset + tests**
  - Run: `uv run pg-lab reset`
  - Run: `uv run pytest tests/test_schema.py -v` -> Expected: PASS.

- [ ] **Step 5: Commit**
  - `git add db/schema/ tests/test_schema.py`
  - `git commit -m "feat: add portable core schema, advanced addon schema, and reset script"`

---

### Task 4: Deterministic Streaming Synthetic Data Generator & `pg-lab seed`

**Files:**
- Create: `src/pg_lab/generator.py`
- Modify: `src/pg_lab/cli.py`
- Test: `tests/test_generator.py`

**Interfaces:**
- Consumes: `pg_lab.db.connect_sync`, `pg_lab.db.run_sql_file`, `pg_lab.bench.measure`
- Produces:
  - `PRESETS: dict[str, SeedPreset]` matching exact Spec Section 6 counts:
    - `tiny`: 500 customers, 30 restaurants, 600 menu_items, 50 riders, 2,000 orders (~10k status events, ~20k GPS pings)
    - `small`: 10k customers, 200 restaurants, 4k menu_items, 500 riders, 50k orders (~250k events, ~500k pings)
    - `medium`: 50k customers, 500 restaurants, 12k menu_items, 2k riders, 500k orders (~2.5M events, ~5M pings)
    - `large`: 200k customers, 1,500 restaurants, 35k menu_items, 5k riders, 2M orders (~10M events, ~20M pings)
  - `seed_core(conn: psycopg.Connection, preset_name: str, seed: int = 42, force: bool = False) -> dict[str, int]` (streams via `COPY ... FROM STDIN` in chunks, power-law restaurant popularity, peak meal-hour timestamps, deterministic RNG; **no-op warning returning current counts if `customers` already populated and `force=False`** — or truncates & reloads when `force=True`).
  - `seed_advanced(conn: psycopg.Connection, preset_name: str, seed: int = 42) -> dict[str, int]` (applies `02_advanced_schema.sql`, populates `location` geography points from `lat`/`lon`, idempotently seeds non-overlapping `rider_shifts`, `restaurant_blackouts`, and PostGIS `delivery_zones` polygons when tables are empty).
  - CLI commands: `pg-lab seed --preset tiny|small|medium|large --seed 42 --force --with-advanced` and `pg-lab seed-advanced --preset ...`.

- [ ] **Step 1: Write failing tests in `tests/test_generator.py`**
  - `test_seed_tiny_populates_expected_counts()`: resets DB, runs `seed_core(conn, "tiny", seed=42)`, asserts exact counts for `customers` (500), `restaurants` (30), `menu_items` (600), `riders` (50), `orders` (2,000), and positive counts for `order_status_events` (~10k) and `rider_location_pings` (~20k).
  - `test_seed_is_deterministic()`: runs `reset` + `seed_core("tiny", seed=42)` twice and checks identical sum of `orders.total_amount` and first 5 customer emails.
  - `test_seed_repeated_call_is_idempotent()`: calls `seed_core(conn, "tiny")` a second time without `force=True` and verifies row counts do NOT double and no exception is raised (**Review Focus #2**).
  - `test_seed_advanced_populates_and_is_idempotent()`: runs `seed_advanced` twice (skip if PostGIS/`btree_gist` missing), asserts non-zero `rider_shifts`, `restaurant_blackouts`, `delivery_zones`, and non-null `restaurants.location` and `menu_items.search_tsv`.

- [ ] **Step 2: Run tests to verify failure**
  - Run: `uv run pytest tests/test_generator.py -v` -> Expected: FAIL.

- [ ] **Step 3: Implement `src/pg_lab/generator.py` and wire `seed` / `seed-advanced` into `src/pg_lab/cli.py`**
  - Stream all large tables (`orders`, `order_items`, `payments`, `order_status_events`, `rider_location_pings`) via `cur.copy("COPY ... FROM STDIN")` in batches of 10k–50k rows so memory stays flat even for `large`.
  - Generate realistic distributions: 3 city bounding boxes, power-law restaurant weights (`random` Pareto/Zipf weights), nested `menu_categories` (`parent_category_id`), customer referrals (`referred_by_customer_id`), valid `orders` state timestamps (`placed_at <= accepted_at <= picked_up_at <= delivered_at`), and `modifiers` / `selected_modifiers` JSONB shapes.
  - Reset sequences (`setval`) after explicit ID `COPY` so subsequent normal `INSERT`s in labs never collide with seeded PKs!

- [ ] **Step 4: Run tests and CLI seed**
  - Run: `uv run pytest tests/test_generator.py -v` -> Expected: PASS.
  - Run: `uv run pg-lab seed --preset tiny` -> Expected: completes in seconds, prints summary table.

- [ ] **Step 5: Commit**
  - `git add src/pg_lab/generator.py src/pg_lab/cli.py tests/test_generator.py`
  - `git commit -m "feat: add deterministic streaming COPY data generator and seed CLI"`

---

### Task 5: Lab `00_design_evolution` (Conceptual → Logical → Physical)

**Files:**
- Create: `labs/00_design_evolution/PROBLEM.md` *(created first as spoiler-free workbook)*
- Create: `labs/00_design_evolution/README.md`
- Create: `labs/00_design_evolution/v1_naive.sql`
- Create: `labs/00_design_evolution/v2_normalization_history.sql`
- Create: `labs/00_design_evolution/v3_business_workflows.sql`
- Create: `labs/00_design_evolution/v4_physical_postgres.sql`
- Create: `labs/00_design_evolution/challenges.sql`
- Create: `labs/00_design_evolution/solutions.sql`

**Interfaces:**
- Consumes: `pg-lab exec-sql` / `psql`
- Produces: Isolated schemas `evo_v1`, `evo_v2`, `evo_v3`, `evo_v4` (each file starts with `DROP SCHEMA IF EXISTS evo_vX CASCADE; CREATE SCHEMA evo_vX; SET search_path TO evo_vX;` so every script is infinitely re-runnable without touching `public`).

- [ ] **Step 1: Write `labs/00_design_evolution/README.md`**
  - Interview-style walkthrough: Stage 0 problem statement ("Customers order food from restaurants, and riders deliver it"), conceptual nouns/verbs, Mermaid ER evolution, decision log explaining *why* every table in `01_core_schema.sql` exists, and exact PowerShell run commands.

- [ ] **Step 2: Write `v1_naive.sql` through `v4_physical_postgres.sql`**
  - `v1_naive.sql`: 5 bare tables (`customers`, `restaurants`, `menu_items`, `riders`, `orders` with `item_id` inline) + concrete demo queries proving it cannot represent multi-item orders or unassigned riders cleanly.
  - `v2_normalization_history.sql`: introduces `order_items`, `unit_price` snapshot, `customer_addresses` + `delivery_address` snapshot, and `menu_categories`; demonstrates mutating menu price & customer address while historical receipt stays accurate.
  - `v3_business_workflows.sql`: adds `payments` (failed retry + refund), `order_status_events` (append-only SLA audit), `JSONB` modifiers, `promo_codes`/`promo_redemptions`, `reviews`, and separates `rider_location_pings`.
  - `v4_physical_postgres.sql`: upgrades to exact PostgreSQL physical types & invariants (`NUMERIC(10,2)`, `TIMESTAMPTZ`, `CHECK`, `UNIQUE` on `lower(email)`, `idempotency_key`, nullable FKs), matching `01_core_schema.sql` 1:1.

- [ ] **Step 3: Write `challenges.sql` and `solutions.sql`**
  - 4 interview follow-up exercises: adding tips & fee breakdown, supporting multi-restaurant group orders, scheduled delivery windows, and item stock limits.

- [ ] **Step 4: Execute every script twice to verify idempotency**
  - Run `uv run pg-lab exec-sql labs/00_design_evolution/<file>.sql` twice for `v1`–`v4` and `solutions.sql` -> Expected: exit 0 both times (**Review Focus #2**).

- [ ] **Step 5: Commit**
  - `git add labs/00_design_evolution/`
  - `git commit -m "feat: add 00_design_evolution progressive schema design lab"`

---

### Task 6: Lab `01_sql_core`

**Files:**
- Create: `labs/01_sql_core/README.md`
- Create: `labs/01_sql_core/01_ddl_and_constraints.sql`
- Create: `labs/01_sql_core/02_crud_and_returning.sql`
- Create: `labs/01_sql_core/03_filtering_sorting_pagination.sql`
- Create: `labs/01_sql_core/04_joins.sql`
- Create: `labs/01_sql_core/05_aggregations_grouping_sets.sql`
- Create: `labs/01_sql_core/06_views_and_dcl.sql`
- Create: `labs/01_sql_core/challenges.sql`
- Create: `labs/01_sql_core/solutions.sql`

**Interfaces:**
- Consumes: seeded `public` core schema (`01_core_schema.sql`).
- Produces: runnable SQL scripts using `BEGIN; ... ROLLBACK;` or `lab01` schema for DDL/DML/role mutations so `public` stays untouched.

- [ ] **Step 1: Author README + 6 focused walkthrough scripts + challenges/solutions**
  - `01_ddl_and_constraints.sql`: `CREATE`/`ALTER`/`DROP`, `PK`, `FK` cascade strategies (`CASCADE`/`SET NULL`/`RESTRICT`), `CHECK`, `UNIQUE NULLS NOT DISTINCT` (demo in `lab01`).
  - `02_crud_and_returning.sql`: `INSERT`, `UPDATE`, `DELETE`, `ON CONFLICT`, `RETURNING`, bulk `INSERT ... SELECT` (inside `ROLLBACK`).
  - `03_filtering_sorting_pagination.sql`: `WHERE`, `ILIKE`, `BETWEEN`, `CASE`, `COALESCE`/`NULLIF`, `OFFSET`/`LIMIT` vs keyset pagination preview.
  - `04_joins.sql`: `INNER`, `LEFT`, `RIGHT`, `FULL`, `CROSS`, self-join (`referred_by_customer_id`), and `LATERAL` top-N-per-restaurant intro.
  - `05_aggregations_grouping_sets.sql`: `GROUP BY`, `HAVING`, `FILTER (WHERE ...)`, `ROLLUP`, `CUBE`, `GROUPING SETS`.
  - `06_views_and_dcl.sql`: views (`WITH CHECK OPTION`), roles/privileges basics (`GRANT`/`REVOKE` in `lab01` with cleanup).
  - `challenges.sql` & `solutions.sql`: 6 realistic food-delivery reporting/query challenges.

- [ ] **Step 2: Run all walkthroughs and `solutions.sql` via `pg-lab exec-sql`**
  - Expected: exit 0 on every script, `public` row counts unchanged afterwards.

- [ ] **Step 3: Commit**
  - `git add labs/01_sql_core/`
  - `git commit -m "feat: add 01_sql_core module with runnable SQL labs and solutions"`

---

### Task 7: Lab `02_sql_advanced`

**Files:**
- Create: `labs/02_sql_advanced/README.md`
- Create: `labs/02_sql_advanced/01_ctes_and_recursive.sql`
- Create: `labs/02_sql_advanced/02_window_functions.sql`
- Create: `labs/02_sql_advanced/03_set_ops_and_matviews.sql`
- Create: `labs/02_sql_advanced/04_plpgsql_and_triggers.sql`
- Create: `labs/02_sql_advanced/challenges.sql`
- Create: `labs/02_sql_advanced/solutions.sql`

**Interfaces:**
- Consumes: seeded `public` core schema (including `menu_categories.parent_category_id` and `customers.referred_by_customer_id`).
- Produces: creates objects inside isolated schema `lab02` (`DROP SCHEMA IF EXISTS lab02 CASCADE; CREATE SCHEMA lab02;`).

- [ ] **Step 1: Author README + 4 walkthrough scripts + challenges/solutions**
  - `01_ctes_and_recursive.sql`: subqueries vs CTEs (`MATERIALIZED` / `NOT MATERIALIZED`), recursive CTE for menu category trees, customer referral chains, and order status transition chains.
  - `02_window_functions.sql`: `ROW_NUMBER`/`RANK`/`DENSE_RANK`, running revenue totals, `LAG`/`LEAD` inter-order intervals, `PERCENT_RANK` / `percentile_cont` delivery ETA percentiles, moving window frames.
  - `03_set_ops_and_matviews.sql`: `UNION`/`INTERSECT`/`EXCEPT`, `lab02.mv_restaurant_daily_stats` with unique index + `REFRESH MATERIALIZED VIEW CONCURRENTLY`.
  - `04_plpgsql_and_triggers.sql`: PL/pgSQL functions & procedures, order audit trigger writing into `lab02.order_audit_log`, row-level validation trigger (tested & rolled back or inside `lab02`).
  - `challenges.sql` & `solutions.sql`: 5 advanced SQL challenges.

- [ ] **Step 2: Run every script twice via `pg-lab exec-sql`**
  - Expected: exit 0 both times (**Review Focus #2**).

- [ ] **Step 3: Commit**
  - `git add labs/02_sql_advanced/`
  - `git commit -m "feat: add 02_sql_advanced module"`

---

### Task 8: Lab `03_pg_features`

**Files:**
- Create: `labs/03_pg_features/README.md`
- Create: `labs/03_pg_features/01_jsonb_and_arrays.sql`
- Create: `labs/03_pg_features/02_enums_domains_ranges.sql`
- Create: `labs/03_pg_features/03_fts_and_trgm.sql`
- Create: `labs/03_pg_features/04_postgis_geo.sql`
- Create: `labs/03_pg_features/challenges.sql`
- Create: `labs/03_pg_features/solutions.sql`

**Interfaces:**
- Consumes: seeded `public` core schema + `db/schema/02_advanced_schema.sql` (seeded via `pg-lab seed-advanced`).
- Produces: isolated `lab03` helper types/tables where demos create custom enums/domains; cleanly uses `rider_shifts`, `restaurant_blackouts`, `delivery_zones`, `location`, and `search_tsv`.

- [ ] **Step 1: Author README + 4 walkthrough scripts + challenges/solutions**
  - `README.md`: prerequisite note to run `uv run pg-lab seed-advanced`.
  - `01_jsonb_and_arrays.sql`: `->`, `->>`, `#>`, `@>`, `?`, `jsonb_path_query`, `jsonb_agg`, arrays (`ANY`, `@>`, `unnest`, `array_agg`).
  - `02_enums_domains_ranges.sql`: `ENUM` vs lookup table vs `DOMAIN` (in `lab03`), `tstzrange` overlap queries & `EXCLUDE USING gist` proof against `rider_shifts` and `restaurant_blackouts`.
  - `03_fts_and_trgm.sql`: `to_tsvector`, `websearch_to_tsquery`, `ts_rank`, `search_tsv` generated column queries, `pg_trgm` `similarity()` / `%` fuzzy restaurant & dish search.
  - `04_postgis_geo.sql`: `ST_DWithin` radius search, `<->` KNN nearest available riders, `ST_Covers`/`ST_Contains` against `delivery_zones`.
  - `challenges.sql` & `solutions.sql`: 5 Postgres-feature challenges.

- [ ] **Step 2: Run `pg-lab seed-advanced` and execute all scripts**
  - Expected: exit 0 on every script and `solutions.sql`.

- [ ] **Step 3: Commit**
  - `git add labs/03_pg_features/`
  - `git commit -m "feat: add 03_pg_features module (JSONB, ranges, FTS, trgm, PostGIS)"`

---

### Task 9: Lab `04_transactions_mvcc`

**Files:**
- Create: `labs/04_transactions_mvcc/README.md`
- Create: `labs/04_transactions_mvcc/01_mvcc_internals.sql`
- Create: `labs/04_transactions_mvcc/02_isolation_anomalies.py`
- Create: `labs/04_transactions_mvcc/03_locks_skip_locked_deadlocks.py`
- Create: `labs/04_transactions_mvcc/04_advisory_locks_and_idempotency.py`
- Create: `labs/04_transactions_mvcc/challenges.py`
- Create: `labs/04_transactions_mvcc/solutions.py`

**Interfaces:**
- Consumes: `pg_lab.db.connect_sync`
- Produces: multi-connection Python demos operating inside isolated schema `lab04` (setup & teardown per run) illustrating real Postgres MVCC and concurrency semantics.

- [ ] **Step 1: Author README + SQL/Python concurrency demos + challenges/solutions**
  - `01_mvcc_internals.sql`: inspect `xmin`, `xmax`, `ctid` before/after `UPDATE` and `DELETE` inside `lab04.mvcc_demo`.
  - `02_isolation_anomalies.py`: non-repeatable read (`READ COMMITTED` vs `REPEATABLE READ`), write skew (`REPEATABLE READ` fails to catch vs `SERIALIZABLE` catches with `SerializationFailure` + retry helper).
  - `03_locks_skip_locked_deadlocks.py`: two concurrent workers claiming unassigned orders from `lab04.dispatch_queue` with `FOR UPDATE SKIP LOCKED` (zero double-assign), `NOWAIT` timeout demo, deterministic deadlock reproduction (`40P01`) + consistent lock-ordering fix.
  - `04_advisory_locks_and_idempotency.py`: `pg_try_advisory_xact_lock`, concurrent idempotent checkout (`ON CONFLICT (idempotency_key)`), and promo redemption cap race (unsafe vs `FOR UPDATE` / atomic conditional `UPDATE`).
  - `challenges.py` & `solutions.py`: 3 executable concurrency challenges with assertion checks.

- [ ] **Step 2: Run all scripts and `solutions.py`**
  - Run: `uv run python labs/04_transactions_mvcc/02_isolation_anomalies.py`, `03_...`, `04_...`, `solutions.py`, and `pg-lab exec-sql labs/04_transactions_mvcc/01_mvcc_internals.sql` -> Expected: all exit 0 and print clear demo outcomes.

- [ ] **Step 3: Commit**
  - `git add labs/04_transactions_mvcc/`
  - `git commit -m "feat: add 04_transactions_mvcc multi-connection concurrency labs"`

---

### Task 10: Lab `05_python_ingestion` (Comparative Benchmarks & Streaming)

**Files:**
- Create: `labs/05_python_ingestion/README.md`
- Create: `labs/05_python_ingestion/01_benchmark_ingestion.py`
- Create: `labs/05_python_ingestion/02_upsert_and_merge.py`
- Create: `labs/05_python_ingestion/03_streaming_microbatch.py`
- Create: `labs/05_python_ingestion/challenges.py`
- Create: `labs/05_python_ingestion/solutions.py`

**Interfaces:**
- Consumes: `pg_lab.db.{connect_sync,connect_async,make_engine}`, `pg_lab.bench.{BenchResult,measure,print_results,save_results}`.
- Produces:
  - `run_benchmarks(rows: int = 10_000, indexed: bool = False, save_path: Path | None = None) -> list[BenchResult]` in `01_benchmark_ingestion.py` writing exclusively to `lab05.pings_bench` (**Review Focus #5** — truncated before/after, leaving `public` untouched).
  - CLI args via `argparse`: `--rows`, `--indexed` (adds secondary indexes to show write amplification), `--save`.
  - Methods compared:
    1. `psycopg3` single-row `INSERT` (autocommit — capped for large `--rows` so it finishes quickly)
    2. `psycopg3` single-row `INSERT` (single txn)
    3. `psycopg3` `executemany`
    4. `psycopg3` pipeline mode
    5. `psycopg3` `COPY` (text)
    6. `psycopg3` `COPY` (binary)
    7. `asyncpg` `executemany`
    8. `asyncpg` `copy_records_to_table` (and chunked concurrent tasks)
    9. SQLAlchemy 2.0 ORM `session.add_all`
    10. SQLAlchemy 2.0 Core bulk `insert`

- [ ] **Step 1: Author `01_benchmark_ingestion.py`, `02_upsert_and_merge.py`, `03_streaming_microbatch.py`, README, challenges/solutions**
  - `02_upsert_and_merge.py`: compares `INSERT ... ON CONFLICT DO UPDATE/NOTHING` vs staging-table `COPY` + `MERGE` (PG 15+) in `lab05.menu_sync_target`.
  - `03_streaming_microbatch.py`: `asyncio` producer-consumer simulating rider GPS pings flushed in micro-batches (`max_batch_size` / `max_flush_sec`) via `asyncpg` `copy_records_to_table` with backpressure and throughput stats into `lab05.pings_stream`.
  - `challenges.py` & `solutions.py`: implement a fast idempotent CSV/JSONL batch loader + dead-letter handling.

- [ ] **Step 2: Smoke-run all Module 05 scripts**
  - Run: `uv run python labs/05_python_ingestion/01_benchmark_ingestion.py --rows 2000` -> Expected: prints `rich` table comparing all 10 methods, exit 0.
  - Run: `uv run python labs/05_python_ingestion/01_benchmark_ingestion.py --rows 2000 --indexed` -> Expected: shows measurable slowdown from secondary indexes.
  - Run: `uv run python labs/05_python_ingestion/02_upsert_and_merge.py`, `03_streaming_microbatch.py --duration-sec 3`, `solutions.py` -> Expected: exit 0.

- [ ] **Step 3: Commit**
  - `git add labs/05_python_ingestion/`
  - `git commit -m "feat: add 05_python_ingestion benchmarks, upsert/MERGE, and streaming lab"`

---

### Task 11: Lab `06_indexing_explain`

**Files:**
- Create: `labs/06_indexing_explain/README.md`
- Create: `labs/06_indexing_explain/01_explain_basics.sql`
- Create: `labs/06_indexing_explain/02_btree_partial_covering.sql`
- Create: `labs/06_indexing_explain/03_gin_gist_brin.sql`
- Create: `labs/06_indexing_explain/04_stats_and_rewrites.sql`
- Create: `labs/06_indexing_explain/05_pg_stat_statements.sql`
- Create: `labs/06_indexing_explain/challenges.sql`
- Create: `labs/06_indexing_explain/solutions.sql`

**Interfaces:**
- Consumes: seeded `public` core schema (ideally `medium` preset for dramatic plans, works on `tiny`/`small`) + `02_advanced_schema.sql` (`seed-advanced`).
- Produces: scripts create/drop demo indexes cleanly (named `idx_lab06_*`) so `public` can be returned to its minimal-index baseline.

- [ ] **Step 1: Author README + 5 walkthrough scripts + challenges/solutions**
  - `01_explain_basics.sql`: `EXPLAIN (ANALYZE, BUFFERS)`, reading Seq/Index/Index-Only/Bitmap scans and Nested Loop/Hash/Merge joins.
  - `02_btree_partial_covering.sql`: before/after B-tree composite column order, partial index (`WHERE status = 'ready_for_pickup' AND rider_id IS NULL`), covering `INCLUDE` index enabling Index-Only Scan.
  - `03_gin_gist_brin.sql`: GIN on `modifiers` (`JSONB`), `search_tsv` (FTS), `pg_trgm`; GiST on `rider_shifts` & PostGIS `location`; BRIN on time-ordered `rider_location_pings.recorded_at` (with `pg_size_pretty` comparison vs B-tree!).
  - `04_stats_and_rewrites.sql`: `CREATE STATISTICS` for correlated columns (`city`, `cuisine`), non-SARGable vs SARGable date filter rewrite, `OFFSET` vs keyset pagination timing.
  - `05_pg_stat_statements.sql`: reset/query `pg_stat_statements` top queries by `total_exec_time`, `mean_exec_time`, and `shared_blks_read`.
  - `challenges.sql` & `solutions.sql`: 5 query-tuning challenges with before/after plans.

- [ ] **Step 2: Run all scripts via `pg-lab exec-sql`**
  - Expected: exit 0 on every script, leaving no dangling `idx_lab06_*` indexes after teardown blocks.

- [ ] **Step 3: Commit**
  - `git add labs/06_indexing_explain/`
  - `git commit -m "feat: add 06_indexing_explain query tuning and index labs"`

---

### Task 12: Lab `07_scaling_ops` (Partitioning, Vacuum/Bloat, PgBouncer, Replication, Backup)

**Files:**
- Create: `labs/07_scaling_ops/README.md`
- Create: `labs/07_scaling_ops/01_partitioning.sql`
- Create: `labs/07_scaling_ops/02_vacuum_bloat_hot.sql`
- Create: `labs/07_scaling_ops/03_pgbouncer_pool_test.py`
- Create: `labs/07_scaling_ops/04_physical_replica_check.py`
- Create: `labs/07_scaling_ops/05_logical_replication.sql`
- Create: `labs/07_scaling_ops/06_backup_restore.md`
- Create: `labs/07_scaling_ops/challenges.sql`
- Create: `labs/07_scaling_ops/solutions.sql`

**Interfaces:**
- Consumes: `pg` default service + optional Compose profiles `pooling`, `replica`, `logical` (**Review Focus #4**), `pg_lab.config.get_settings`.
- Produces: isolated `lab07` partitioned tables (`lab07.order_status_events_part`, `lab07.rider_location_pings_part`) and bloat demo table (`lab07.hot_update_demo`) so `public` stays untouched; runnable verification scripts for each optional profile.

- [ ] **Step 1: Author README + SQL/Python scaling labs + backup guide + challenges/solutions**
  - `README.md`: notes `small`/`medium` recommended for replica/logical/bloat demos (with `large` optional), exact PowerShell commands to start/stop each Compose profile.
  - `01_partitioning.sql`: declarative `RANGE` partitioning by month/day + `LIST`/`HASH` examples, partition pruning check via `EXPLAIN`, `DETACH PARTITION ... CONCURRENTLY` archive workflow.
  - `02_vacuum_bloat_hot.sql`: `pg_stat_user_tables` dead tuples inspection, `VACUUM (VERBOSE, ANALYZE)`, `HOT` update demonstration with `fillfactor = 70` vs `100`, autovacuum table storage parameters.
  - `03_pgbouncer_pool_test.py`: opens burst concurrent clients against direct `DATABASE_URL` vs `PGBOUNCER_URL` (transaction pooling), compares connection counts & latency.
  - `04_physical_replica_check.py`: writes a marker row on primary (`lab07.repl_heartbeat`), polls standby (`REPLICA_DATABASE_URL`) until visible, reports `pg_stat_replication` lag and verifies standby is read-only (`pg_is_in_recovery() = true`).
  - `05_logical_replication.sql`: idempotent setup instructions/SQL for `PUBLICATION` on primary (`pg`) and `SUBSCRIPTION` on `pg-analytics` (`LOGICAL_DATABASE_URL`).
  - `06_backup_restore.md`: `pg_dump -Fc` / `pg_restore` PowerShell walkthrough + WAL/PITR conceptual overview.
  - `challenges.sql` & `solutions.sql`: partitioning + vacuum/ops challenges.

- [ ] **Step 2: Verify `01_partitioning.sql`, `02_vacuum_bloat_hot.sql`, and all 3 scaling Compose profiles**
  - Run `01_partitioning.sql`, `02_vacuum_bloat_hot.sql`, `solutions.sql` against `pg` -> Expected: exit 0.
  - Run `docker compose --profile pooling up -d --wait pgbouncer` + `uv run python labs/07_scaling_ops/03_pgbouncer_pool_test.py` -> Expected: exit 0.
  - Run `docker compose --profile replica up -d --wait pg-replica` + `uv run python labs/07_scaling_ops/04_physical_replica_check.py` -> Expected: exit 0 (**Review Focus #4**).
  - Run `docker compose --profile logical up -d --wait pg-analytics`, test publication/subscription creation & row sync, then tear down optional profiles (`docker compose --profile pooling --profile replica --profile logical stop`).

- [ ] **Step 3: Commit**
  - `git add labs/07_scaling_ops/`
  - `git commit -m "feat: add 07_scaling_ops partitioning, vacuum, pooling, and replication labs"`

---

### Task 13: Root `README.md`, End-to-End Smoke Suite & Final Verification

**Files:**
- Create: `README.md`
- Create: `tests/test_smoke.py`

**Interfaces:**
- Consumes: all prior tasks (`pg-lab`, `db/schema/*`, `labs/00`–`07`).
- Produces: complete user-facing README + automated pytest smoke suite covering the entire repo.

- [ ] **Step 1: Write `README.md`**
  - Quick start (5 PowerShell commands: copy `.env.example`, `docker compose up -d --wait pg`, `uv sync --dev`, `uv run pg-lab reset`, `uv run pg-lab seed --preset small`).
  - Port hygiene note (`5433` vs local PG 19 `5432`) and how to point `DATABASE_URL` at local PG 19.
  - 8-module learning roadmap table with progress checkboxes (`[ ]` for `00`–`07`).
  - Optional Docker Compose profile commands (`pooling`, `replica`, `logical`).
  - Scale preset guide (`tiny`/`small`/`medium`/`large`) with disk/RAM notes.

- [ ] **Step 2: Write `tests/test_smoke.py`**
  - Verifies DB connectivity and checks optional extensions (warns/skips PostGIS/`btree_gist`/`pg_stat_statements`-only checks if missing — **Review Focus #1**).
  - Resets and seeds `tiny` + `seed-advanced` (when extensions available), checks row counts.
  - Runs `labs/00_design_evolution/v1`–`v4` and `solutions.sql`.
  - Runs representative scripts from `01_sql_core`, `02_sql_advanced`, `03_pg_features` (skip if extensions missing), `04_transactions_mvcc`, `06_indexing_explain` (skip `05_pg_stat_statements.sql` if missing), and `07_scaling_ops` (`01_partitioning.sql`, `02_vacuum_bloat_hot.sql`).
  - Calls `run_benchmarks(rows=200)` from `05_python_ingestion/01_benchmark_ingestion.py` and asserts all methods return positive `rows_per_sec` and `public.rider_location_pings` count is unchanged (**Review Focus #5**).

- [ ] **Step 3: Run full test suite**
  - Run: `uv run pytest -v` -> Expected: all tests PASS (0 failures).
  - Run: `git status` -> Expected: clean working tree after commit (and confirm deleted `db.sql` is properly committed/accounted for).

- [ ] **Step 4: Commit**
  - `git add README.md tests/test_smoke.py`
  - `git commit -m "docs: add root README and end-to-end smoke test suite"`

---

## Self-Review Check

1. **Spec coverage:**
   - Section 1–3 (Docker on port `5433`, Windows PowerShell, `DATABASE_URL` flexibility, local PG 19 portability): Tasks 1, 2, 3, 13.
   - Section 5–6 (14 core tables + 3 advanced tables + columns + scale presets + `00_design_evolution` isolation): Tasks 3, 4, 5.
   - Section 7 (all 8 modules `00`–`07`, every listed SQL/PG/Python/ingestion/indexing/scaling topic + separate `challenges`/`solutions`): Tasks 5–12.
   - Section 8 (infra check, CLI check, smoke suite, scaling profile checks): Tasks 1, 2, 4, 12, 13.
2. **Step scan:** All tasks carry exact file paths, signatures, test names/assertions, verification commands, and commit messages; no vague TBDs or full-file transcripts.
3. **Type & name consistency:** `01_core_schema.sql`, `02_advanced_schema.sql`, `reset.sql`, `pg-lab` commands (`status`, `reset`, `seed`, `seed-advanced`, `exec-sql`, `verify`), schemas (`evo_v1`–`evo_v4`, `lab01`–`lab05`, `lab07`), and `db.py`/`bench.py` signatures match across tasks.
4. **Review Focus:** All 5 uncovered failure modes identified and pinned to owning tasks (Tasks 2, 3, 4, 5, 7, 10, 12, 13).
5. **Proportion:** Concise, decision-dense plan matching spec scope (~300 lines covering 13 tasks).
