# Food Delivery PostgreSQL Mastery Lab — Design Document

**Date:** 2026-12-21  
**Status:** Approved  
**Domain:** Food Delivery  
**Approach:** Approach 1 — Dockerized Progressive Labs  

---

## 1. Intent and the Why

The goal of this repository is to build a hands-on, end-to-end learning workspace for mastering PostgreSQL—from foundational and advanced SQL commands, through PostgreSQL-specific features and concurrency internals, to Python integration, high-throughput ingestion methods, query optimization, and operational scaling.

The user selected **Food delivery** as the domain because its entities and workflows (customers, restaurants, menus, orders, payments, riders, live GPS pings, delivery zones, and reviews) are immediately intuitive. That makes every database concept concrete rather than abstract: race conditions feel like two riders accepting the same order, time-series ingestion feels like live rider GPS pings, geospatial queries feel like finding the nearest rider, and partitioning feels like archiving months of order telemetry.

The previously existing starter `db.sql` was removed at the user's request so the project starts cleanly from scratch.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- Provide a progressive, runnable 8-module lab curriculum (Stage 0 schema evolution + 7 mastery modules) covering:
  0. Database design evolution (from a 1-sentence problem statement through Conceptual → Logical → Physical iterations until the full core schema earns every table and column)
  1. Core SQL & relational schema design
  2. Advanced SQL (CTEs, recursion, window functions, views, PL/pgSQL, triggers)
  3. PostgreSQL-specific features (`JSONB`, arrays, enums/domains, ranges & exclusion constraints, full-text search, PostGIS, `pg_trgm`)
  4. Transactions, MVCC, isolation levels, locking, deadlocks, `SKIP LOCKED`, and idempotency
  5. Python integration and comparative ingestion benchmarks (`psycopg3`, `asyncpg`, SQLAlchemy 2.0, `COPY`, `MERGE`, upserts, streaming micro-batches)
  6. Indexing and query optimization (`EXPLAIN (ANALYZE, BUFFERS)`, B-tree/GIN/GiST/BRIN/partial/covering indexes, `pg_stat_statements`, planner stats)
  7. Scaling and operations (declarative partitioning, `VACUUM`/bloat/HOT updates, PgBouncer pooling, physical read replica, logical replication, `pg_dump`/`pg_restore`)
- Include a deterministic, scalable synthetic data generator with presets from quick dev runs (`tiny`) to realistic volume (`large`, millions of rows/events) so optimization and ingestion differences are unmistakably visible.
- Keep Docker Compose profiles modular so day-to-day learning runs only a single lightweight Postgres container, while scaling labs opt in to PgBouncer and replica containers on demand.
- Ensure every command and helper works smoothly on **Windows PowerShell** with `uv` and Docker Compose.

### Non-Goals
- Building a production food-delivery web app, REST/GraphQL API, or frontend UI.
- Cloud infrastructure, Terraform, Kubernetes, or managed-service deployment guides.
- Multi-primary HA clustering (Patroni, etcd, Citus sharding) in v1.

### Anti-Goals
- Toy 10-row datasets that cause Postgres to always choose sequential scans and hide real performance trade-offs.
- Heavy application frameworks or ORMs hiding raw SQL and database internals.
- Modifying, colliding with, or binding the same port (`5432`) as the user's existing local PostgreSQL 19 installation.
- Unrunnable note-only markdown without working SQL/Python scripts.

---

## 3. Environment & Constraints

Observed local environment:
- **OS:** Windows (PowerShell)
- **Local PostgreSQL:** PostgreSQL 19 (`psql`, `postgres`) installed at `C:\Program Files\PostgreSQL\19\bin\`
- **Docker:** Docker 29.8.0, Docker Compose v5.5.1
- **Python:** Python 3.11 + `uv` (no `poetry`)

Operational constraints:
- **Port hygiene:** Default Docker Compose Postgres host port is **`5433`** (configurable via `.env`) so it never collides with a local PostgreSQL service on `5432`.
- **Flexible target DB:** All Python scripts and connection helpers read `DATABASE_URL` from `.env` (falling back to the Docker default), allowing the user to point scripts at local PostgreSQL 19 when exploring PG 19-specific behavior.
- **No Unix-only tooling dependency:** Prefer `uv run ...` Python CLI commands and direct `docker compose` / `psql` commands documented for PowerShell instead of assuming `make` or Bash scripts.

---

## 4. Approaches Considered

| Approach | Summary | Trade-offs | Outcome |
|---|---|---|---|
| **1. Dockerized Progressive Labs** | Docker Compose Postgres (with PostGIS + `pg_stat_statements`, plus optional profiles for PgBouncer & replicas) + `uv` Python project + 8 numbered lab modules (`00_design_evolution` + `01`–`07`). | Uses Docker RAM/disk, but leaves local PG 19 untouched, makes extensions/replicas/pooling effortless, and supports clean resets. | **Chosen by user** |
| **2. Local PostgreSQL 19 Only** | Same lab folders pointed directly at the installed Windows PG 19 instance. | Zero Docker overhead and native PG 19 features, but PostGIS, PgBouncer, read replicas, and cluster resets require manual Windows setup. | Rejected |
| **3. Mini Food-Delivery API + Load Lab** | Working FastAPI + Postgres backend with concurrent load tests to expose and tune bottlenecks. | Closest to production backend work, but adds API boilerplate that distracts from mastering PostgreSQL itself. | Rejected |

---

## 5. Architecture & Repository Structure

```text
advanced_pg/
├── docker-compose.yml            # Default: pg (PostGIS + pg_stat_statements)
│                                 # Profiles: pooling (PgBouncer), replica (streaming), logical (pub/sub)
├── .env.example                  # PGPORT=5433, creds, DATABASE_URL, scale preset
├── pyproject.toml                # uv-managed Python 3.11+ project
├── README.md                     # Quick start, learning roadmap, PowerShell commands, progress checklist
├── db/
│   ├── init/                     # Mounted into /docker-entrypoint-initdb.d/
│   │   └── 01_extensions.sql     # pg_stat_statements, postgis, pg_trgm, citext, btree_gist
│   └── schema/
│       ├── 01_core_schema.sql    # Clean base OLTP schema (pure Postgres types, PK/UNIQUE only)
│       ├── 02_advanced_schema.sql# Idempotent addon: rider_shifts, restaurant_blackouts, delivery_zones, FTS/JSONB/PostGIS columns
│       └── reset.sql             # Clean drop/recreate helper for lab resets
├── src/
│   └── pg_lab/
│       ├── __init__.py
│       ├── config.py             # Settings loaded from .env / env vars (pydantic-settings)
│       ├── db.py                 # Sync (psycopg3), pool, async (asyncpg), SQLAlchemy engine helpers
│       ├── generator.py          # Deterministic synthetic food-delivery data generator (scale presets)
│       ├── bench.py              # Timing, throughput (rows/s, MB/s), EXPLAIN helpers, rich tables
│       └── cli.py                # Entry point: `uv run pg-lab` (status, reset, seed, exec-sql, verify)
├── labs/
│   ├── 00_design_evolution/      # v1_naive -> break it -> v2_history -> v3_business -> v4_physical (matches core schema)
│   ├── 01_sql_core/              # DDL, DML, DQL, joins, aggregates, subqueries, views
│   ├── 02_sql_advanced/          # CTEs, recursive CTEs, window functions, set ops, matviews, PL/pgSQL, triggers
│   ├── 03_pg_features/           # JSONB, arrays, enums/domains, tstzrange + EXCLUDE, FTS, pg_trgm, PostGIS
│   ├── 04_transactions_mvcc/     # Isolation levels, row/advisory locks, deadlocks, SKIP LOCKED, idempotency
│   ├── 05_python_ingestion/      # Comparative ingestion benchmarks + streaming micro-batch simulation
│   ├── 06_indexing_explain/      # EXPLAIN ANALYZE, B-tree/GIN/GiST/BRIN/partial/covering, pg_stat_statements
│   └── 07_scaling_ops/           # Partitioning, VACUUM/bloat/HOT, PgBouncer, physical & logical replication, backup
├── tests/
│   └── test_smoke.py             # End-to-end smoke checks against a running Docker Postgres (tiny preset)
└── docs/
    └── superpowers/
        └── specs/                # Design docs
```

### Design Calls *(Author's Calls — User May Adjust)*
- **Lab pedagogy format:** Every module combines **guided, runnable walkthrough scripts** with a short **`challenges.sql` / `challenges.py`** and a separate **`solutions.sql` / `solutions.py`**, so the user gets both clear demonstrations and deliberate practice without getting stuck.
- **Design-first progression (`00_design_evolution`):** Rather than handing the user a finished 14-table schema with no rationale, `labs/00_design_evolution/` walks through Conceptual → Logical → Physical design step by step (`v1_naive.sql` → breaking queries → `v2_snapshots_and_addresses.sql` → `v3_payments_events_features.sql` → `v4_physical_postgres.sql`, which lands directly on `01_core_schema.sql`). Each iteration runs inside its own isolated schema (e.g., `evo_v1`, `evo_v2`, `evo_v3`, `evo_v4`) so the user can actually execute the failing cases and see *why* each table, snapshot, constraint, and log exists before moving to Modules 01–07.
- **Module isolation & independent runnability:** Each module is runnable in any order against a seeded database rather than requiring strict sequential mutation of `public`. Scripts that mutate data/roles/objects use either transaction `ROLLBACK` wrappers, dedicated lab schemas (e.g., `evo_v1`–`evo_v4`, `lab02`, `lab04`), or explicit idempotent setup/teardown blocks. Modules 03 and 06 both invoke the idempotent `db/schema/02_advanced_schema.sql` (and its data loader) if not yet applied, and Module 07 creates dedicated partitioned comparison tables (`order_status_events_part`, `rider_location_pings_part`) alongside core tables so earlier labs never break.
- **Core schema portability (Docker primary, local PG 19 compatible):** `01_core_schema.sql` uses only built-in PostgreSQL types (e.g., `lat`/`lon` `double precision` and a `lower(email)` unique index instead of requiring `geography` or `citext` on base tables). Extension-dependent types/features (`citext`, `geography(point, 4326)`, `btree_gist` exclusions, `pg_trgm`, generated `tsvector`) live in `02_advanced_schema.sql` and Module 03. `pg-lab` and `tests/test_smoke.py` treat missing optional extensions as clear warnings/skips when pointed at a non-Docker `DATABASE_URL` such as local PG 19.
- **Minimal baseline indexes on core schema:** `01_core_schema.sql` defines **only primary keys, `UNIQUE` constraints, and `CHECK`/`FK` constraints** (no secondary indexes on FK columns, timestamps, statuses, or JSONB). This keeps bulk seeding fast and makes Module 06's before/after `EXPLAIN (ANALYZE, BUFFERS)` demos dramatic without having to drop pre-existing indexes first. Module 05 explicitly benchmarks **unindexed vs. indexed** write/upsert amplification where relevant.
- **Resource-safe scaling defaults:** `generator.py` streams `medium`/`large` datasets via `COPY` in chunks to keep Python memory flat. The `large` preset (~32M+ core/telemetry rows, ~40M+ total rows including line items/payments/reviews) is opt-in; Module 07's replica, logical replication, and bloat/vacuum labs default to `small` or `medium` so Docker Desktop disk/RAM usage stays comfortable on a typical workstation (while documenting `large` for dedicated stress runs).
- **Docker execution helper:** `uv run pg-lab` provides a thin, cross-platform CLI wrapping schema reset, extension check, seeding, running `.sql` files, and verifying connectivity—removing reliance on `psql` being configured identically in every shell while still documenting raw `psql` commands for muscle memory.

---

## 6. Food Delivery Domain Schema

### Core Entities (`db/schema/01_core_schema.sql`)
Uses standard built-in PostgreSQL types only, with PK/`UNIQUE`/`CHECK`/`FK` constraints and no secondary indexes:
- **`customers`**: `customer_id`, `full_name`, `email` (unique on `lower(email)`), `phone`, `referred_by_customer_id` (nullable self-FK for Module 02 recursive CTEs), `created_at`
- **`customer_addresses`**: `address_id`, `customer_id`, `label`, `street`, `city`, `postal_code`, `lat`, `lon`, `is_default`, `created_at`
- **`restaurants`**: `restaurant_id`, `name`, `slug` (unique), `cuisine`, `city`, `lat`, `lon`, `is_active`, `avg_prep_minutes`, `created_at`
- **`menu_categories`**: `category_id`, `restaurant_id`, `parent_category_id` (nullable self-FK for Module 02 recursive CTEs), `name`, `sort_order`
- **`menu_items`**: `item_id`, `restaurant_id`, `category_id`, `name`, `description`, `price` (`numeric(10,2)` `>= 0`), `is_available`, `modifiers` (`jsonb` for sizes, toppings, spice options), `created_at`
- **`riders`**: `rider_id`, `full_name`, `phone`, `vehicle_type`, `status`, `current_lat`, `current_lon`, `created_at`
- **`promo_codes`**: `promo_id`, `code` (unique), `discount_type`, `discount_value`, `min_order_amount`, `max_redemptions`, `valid_window` (`tstzrange`), `is_active`
- **`orders`**: `order_id`, `customer_id`, `restaurant_id`, `rider_id` (nullable), `status`, `subtotal`, `delivery_fee`, `discount_amount`, `tip_amount`, `total_amount`, `delivery_address` (`jsonb` snapshot), `idempotency_key` (unique nullable), `placed_at`, `accepted_at`, `picked_up_at`, `delivered_at`, `cancelled_at`
- **`order_items`**: `order_item_id`, `order_id`, `item_id`, `quantity` (`> 0`), `unit_price` (price snapshot), `selected_modifiers` (`jsonb`)
- **`payments`**: `payment_id`, `order_id`, `method`, `status`, `amount`, `external_ref` (unique nullable), `idempotency_key` (unique nullable), `created_at`, `settled_at`
- **`promo_redemptions`**: `redemption_id`, `promo_id`, `order_id` (unique), `customer_id`, `redeemed_at`
- **`reviews`**: `review_id`, `order_id` (unique), `customer_id`, `restaurant_id`, `rider_id` (nullable), `restaurant_rating` (1–5), `rider_rating` (1–5 nullable), `comment`, `created_at`
- **`order_status_events`** *(high-volume append-only)*: `event_id`, `order_id`, `from_status`, `to_status`, `actor_type`, `actor_id`, `metadata` (`jsonb`), `occurred_at`
- **`rider_location_pings`** *(highest-volume telemetry)*: `ping_id`, `rider_id`, `order_id` (nullable), `lat`, `lon`, `speed_kph`, `recorded_at`

### Advanced Add-On Schema (`db/schema/02_advanced_schema.sql` — idempotent, used by Modules 03 & 06)
- **`rider_shifts`**: `shift_id`, `rider_id`, `shift_window` (`tstzrange`), `EXCLUDE USING gist (rider_id WITH =, shift_window WITH &&)` (requires `btree_gist`)
- **`restaurant_blackouts`**: `blackout_id`, `restaurant_id`, `window` (`tstzrange`), `reason`, `EXCLUDE USING gist (restaurant_id WITH =, "window" WITH &&)`
- **`delivery_zones`**: `zone_id`, `city`, `name`, `boundary` (`geography(polygon, 4326)` — requires PostGIS)
- Added nullable/generated columns: `location` (`geography(point, 4326)`) on `customer_addresses`, `restaurants`, `riders`, and `rider_location_pings` (populated from `lat`/`lon`); generated `search_tsv` (`tsvector`) on `restaurants` and `menu_items`.
- `generator.py` includes a matching `seed-advanced` step (also invoked automatically by Modules 03 & 06 if empty) to generate realistic shifts, blackout windows, and city zone polygons scaled to the active preset.

### Synthetic Data Scale Presets (`src/pg_lab/generator.py`)
Deterministic seeded generation (so query plans and benchmarks are reproducible across runs):

| Preset | Customers | Restaurants | Menu Items | Riders | Orders | Status Events | GPS Pings | Purpose |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `tiny` | 500 | 30 | 600 | 50 | 2,000 | ~10k | ~20k | Smoke tests, Modules 01–04 |
| `small` | 10k | 200 | 4k | 500 | 50k | ~250k | ~500k | Fast local exploration |
| `medium` | 50k | 500 | 12k | 2k | 500k | ~2.5M | ~5M | Real `EXPLAIN ANALYZE` & index demos |
| `large` | 200k | 1,500 | 35k | 5k | 2M | ~10M | ~20M | Partitioning, BRIN, bloat, scaling benchmarks |

*(Skewed distributions—e.g., power-law restaurant popularity, peak meal-hour bursts, realistic city clusters—are encouraged so optimizer cardinality estimates and index choices behave like production.)*

---

## 7. Module Scope Summary

0. **`00_design_evolution`**: Think like an engineer designing the database from a blank page using the **Conceptual → Logical → Physical** iterative workflow. Each stage runs in its own isolated schema (`evo_v1`–`evo_v4`) with short runnable demos proving what breaks before evolving to the next version:
   - `README.md` — interview-style walkthrough: Stage 0 problem statement & nouns, requirements checklist, and decision log explaining *why* every single table and column exists.
   - `v1_naive.sql` — 5 bare tables (`customers`, `restaurants`, `menu_items`, `riders`, `orders` with `item_id` inline) + queries proving it breaks on multi-item orders and unassigned riders.
   - `v2_normalization_history.sql` — introduces `order_items`, `unit_price` snapshot, `customer_addresses` + `delivery_address` snapshot, and `menu_categories` + queries proving why price/address mutations no longer corrupt history.
   - `v3_business_workflows.sql` — adds `payments` (retries/refunds/idempotency), `order_status_events` (append-only lifecycle audit), `modifiers`/`selected_modifiers` (`JSONB`), `promo_codes`/`promo_redemptions`, `reviews`, and `rider_location_pings` separation.
   - `v4_physical_postgres.sql` — translates to exact PostgreSQL physical types & invariants (`NUMERIC`, `TIMESTAMPTZ`, `CHECK`, `UNIQUE` on `lower(email)`, `idempotency_key`, nullable FKs), matching `db/schema/01_core_schema.sql` 1:1.
   - `challenges.sql` / `solutions.sql` — short "what breaks if the product adds X?" exercises (e.g., tips, multi-restaurant carts, scheduled delivery windows).
1. **`01_sql_core`**: All DDL/DML/DQL essentials—`CREATE`/`ALTER`/`DROP`, constraints (`PK`, `FK` cascade strategies, `CHECK`, `UNIQUE NULLS NOT DISTINCT`), CRUD + `RETURNING`, filtering/sorting/pagination (offset vs keyset preview), joins (inner/left/right/full/cross/self/lateral intro), `GROUP BY` / `HAVING` / `ROLLUP` / `CUBE` / `GROUPING SETS`, views, `DCL` (roles/privileges basics).
2. **`02_sql_advanced`**: Subqueries vs CTEs (`MATERIALIZED` / `NOT MATERIALIZED`), recursive CTEs (order status chain & category/referral hierarchies), window functions (ranking, running totals, delivery ETA percentiles, lag/lead, frames), `UNION`/`INTERSECT`/`EXCEPT`, materialized views + `REFRESH CONCURRENTLY`, PL/pgSQL functions/procedures, triggers & audit logs.
3. **`03_pg_features`**: `JSONB` operators/containment/`jsonb_path_query`, arrays (`ANY`, `@>`, `unnest`), custom enums vs lookup tables vs domains, `tstzrange` + `EXCLUDE USING gist` (preventing overlapping rider shifts or restaurant blackout windows), full-text search (`tsvector`, `tsquery`, ranking, generated columns), `pg_trgm` fuzzy restaurant/dish search, PostGIS (`ST_DWithin`, KNN `<->`, delivery zone polygons).
4. **`04_transactions_mvcc`**: MVCC tuple visibility (`xmin`/`xmax`/`ctid` peek), `READ COMMITTED` vs `REPEATABLE READ` vs `SERIALIZABLE` anomalies with multi-connection Python scripts, row locks (`FOR UPDATE`, `FOR NO KEY UPDATE`, `SKIP LOCKED` for rider dispatch queue, `NOWAIT`), deadlock reproduction & fix, advisory locks, idempotent checkout & promo redemption under concurrency.
5. **`05_python_ingestion`**: Side-by-side benchmark harness against `rider_location_pings` and `orders` comparing:
   - Row-by-row `INSERT` (autocommit vs batched transaction)
   - `psycopg3` `executemany` & pipeline mode
   - `psycopg3` `COPY ... FROM STDIN` (text/CSV & binary)
   - `asyncpg` (`executemany`, `copy_records_to_table`, concurrent task pool)
   - SQLAlchemy 2.0 (ORM `add_all` vs Core bulk `insert`)
   - Upsert (`ON CONFLICT`) & staging-table `MERGE`
   - Micro-batch streaming producer-consumer simulator with throughput/latency reporting
   - Results printed cleanly with `rich` and optionally saved to JSON/Markdown for comparison.
6. **`06_indexing_explain`**: Reading `EXPLAIN (ANALYZE, BUFFERS)`, scan types (Seq, Index, Index-Only, Bitmap), join algorithms (Nested Loop, Hash, Merge), B-tree (composite column order, covering `INCLUDE`, partial indexes), GIN (JSONB, FTS, `pg_trgm`), GiST (ranges, PostGIS), BRIN (timestamped telemetry), extended statistics (`CREATE STATISTICS`), query rewrites (keyset pagination, N+1, SARGability), `pg_stat_statements` top-query workflow.
7. **`07_scaling_ops`**:
   - Declarative partitioning (`RANGE` by month/day, `LIST`/`HASH` overview), partition pruning verification, detach/archive flow
   - `VACUUM`, `ANALYZE`, autovacuum settings, dead tuples & bloat queries, `HOT` updates
   - **PgBouncer** profile (`pooling`): transaction vs session pooling, connection storm simulation
   - **Physical streaming replica** profile (`replica`): primary/standby setup, lag monitoring, read-query offloading
   - **Logical replication** profile (`logical`): publication/subscription table replication demo (e.g., replicating `orders` + `restaurants` to an analytics database)
   - Backup & restore (`pg_dump` custom format, `pg_restore`, WAL/PITR conceptual & config notes).

---

## 8. Verification Plan

- **Infrastructure check:** `docker compose up -d` starts cleanly on port `5433`, healthcheck passes, and all init extensions (`pg_stat_statements`, `postgis`, `pg_trgm`, `citext`, `btree_gist`) load without errors.
- **Data & CLI check:** `uv run pg-lab reset` and `uv run pg-lab seed --preset tiny` populate all tables reproducibly with passing FK/CHECK constraints.
- **Automated smoke tests (`tests/test_smoke.py`):** Verifies connectivity, schema presence, extension availability, seed row counts, `00_design_evolution` (`v1`–`v4`) isolated schemas, representative SQL scripts from Modules 01–04/06, and a fast ingestion benchmark smoke run across all Module 05 methods (small batch count).
- **Scaling profiles check:** `pooling`, `replica`, and `logical` Docker Compose profiles each start cleanly and pass their respective connectivity/replication verification scripts.

---

## 9. Left to the Builder

The following details are intentionally left to the implementation plan/builder:
- Exact stable Docker Hub image tags for Postgres + PostGIS (must support `pg_stat_statements`, PostGIS, `pg_trgm`, `citext`, `btree_gist`) and PgBouncer.
- Exact PostgreSQL dev config values in `docker-compose.yml` (`shared_preload_libraries`, `wal_level=logical` so replication profiles work smoothly, sensible `work_mem` / `max_connections`).
- Exact decomposition of `src/pg_lab/` modules and CLI command flags (`typer` vs `argparse`).
- Exact synthetic data generator distributions (city coordinates, cuisine lists, modifier JSON shapes, power-law skew parameters) and exact exercise counts per `challenges` file.
