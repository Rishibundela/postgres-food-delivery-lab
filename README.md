# Food Delivery PostgreSQL Mastery Lab

An end-to-end, hands-on **PostgreSQL 17+** engineering repository built around a realistic **Food Delivery** domain—covering iterative schema design, strict database-level invariants, streaming Python data generation, core & advanced SQL, PostgreSQL-specific features, concurrency/MVCC, high-throughput ingestion benchmarks, query tuning, and production scaling.

> **Philosophy:** Every table, constraint, index, and query earns its place from a real requirement or failure mode—starting from a 1-sentence problem statement and evolving iteratively (**Conceptual → Logical → Physical → Scale**).

---

## Why This Repo Is Structured This Way

- **Database-enforced correctness:** 14 normalized OLTP + telemetry tables using composite foreign keys, partial unique indexes, functional unique indexes, `CHECK` invariants, `JSONB` shape guards, and `TSTZRANGE` windows—so invalid state is rejected by PostgreSQL itself, not just application code.
- **Portable core, opt-in extensions:** `db/schema/01_core_schema.sql` uses built-in PostgreSQL types only (portable to any standard Postgres install), while extensions (`postgis`, `pg_trgm`, `citext`, `btree_gist`, `pg_stat_statements`) are initialized separately in `db/init/01_extension.sql`.
- **Clean indexing experiments:** Performance/secondary indexes are intentionally kept out of `01_core_schema.sql` so later `EXPLAIN (ANALYZE, BUFFERS)` benchmarks show authentic before/after query-plan improvements.
- **Realistic synthetic volume:** A deterministic Python generator (`src/pg_lab/generator.py`) streams data with `psycopg3` `COPY ... FROM STDIN`, featuring power-law restaurant popularity, peak meal-hour bursts, and full composite-FK consistency—scaling from `tiny` (2K orders) to `large` (2M orders / 20M GPS pings).
- **Port hygiene:** Docker PostgreSQL binds to host port **`5433`** so it never collides with a local PostgreSQL installation on `5432`.

---

## Core Schema Diagram (14 Tables)

```mermaid
erDiagram
    customers ||--o{ customers : "refers"
    customers ||--o{ customer_addresses : "saves"
    customers ||--o{ orders : "places"
    customers ||--o{ promo_redemptions : "uses"
    customers ||--o{ reviews : "writes"

    restaurants ||--o{ menu_categories : "organizes"
    menu_categories ||--o{ menu_categories : "parent of"
    restaurants ||--o{ menu_items : "sells"
    menu_categories ||--o{ menu_items : "groups"
    restaurants ||--o{ orders : "receives"
    restaurants ||--o{ reviews : "rated in"

    riders |o--o{ orders : "delivers"
    riders |o--o{ reviews : "rated in"
    riders ||--o{ rider_location_pings : "emits"

    orders ||--|{ order_items : "contains"
    menu_items ||--o{ order_items : "ordered as"
    orders ||--o{ payments : "paid via"
    orders ||--o{ order_status_events : "logs"
    orders |o--o{ rider_location_pings : "tracked by"
    orders ||--o| promo_redemptions : "redeems"
    orders ||--o| reviews : "receives"

    promo_codes ||--o{ promo_redemptions : "applied in"
```

---

## Highlighted Database Design Decisions

| Decision | Implementation | Why It Matters |
|---|---|---|
| **Cross-restaurant protection** | Composite `UNIQUE` + `FOREIGN KEY` constraints across `menu_categories`, `menu_items`, and `order_items` | Mathematically prevents an order from containing another restaurant's dish or category |
| **Ownership consistency** | Composite FKs on `promo_redemptions` & `reviews` (including `ON UPDATE CASCADE` on `(order_id, rider_id)`) | Guarantees reviews and promo redemptions match the actual customer, restaurant, and rider on the order |
| **PG 15+ column-specific `SET NULL`** | `ON DELETE SET NULL (parent_category_id)` and `ON DELETE SET NULL (category_id)` | Clears only the optional category FK while keeping `restaurant_id NOT NULL` intact |
| **Immutable order history** | Frozen `unit_price` & `selected_modifiers` on `order_items`, `delivery_address` `JSONB` snapshot on `orders` | Editing a menu price or deleting a saved address never rewrites historical receipts |
| **Financial & time safety** | `NUMERIC(10, 2)` + `total_amount` & tip-protection `CHECK`s; `TIMESTAMPTZ` everywhere | Eliminates floating-point rounding bugs, tip erosion from discounts, and timezone drift |
| **Case-insensitive emails (portable)** | `CREATE UNIQUE INDEX ... ON customers (lower(email))` | Blocks `Alice@x.com` / `alice@x.com` duplicates without requiring `citext` on base tables |
| **One default address per customer** | Partial unique index `ON customer_addresses (customer_id) WHERE is_default` | Allows unlimited non-default addresses while enforcing at most one default |
| **Idempotent checkout & payments** | Nullable `UNIQUE` `idempotency_key` on `orders` & `payments` | Prevents duplicate orders or double charges on network retries while allowing `NULL`s |
| **Append-only telemetry & audit** | `order_status_events` (with bidirectional `actor_type`/`actor_id` check) & `rider_location_pings` | Separates hot mutable state from unbounded history for future `BRIN` indexing & partitioning |
| **Safe resets with PostGIS** | `db/schema/reset.sql` drops app tables explicitly | Avoids `DROP SCHEMA public CASCADE`, keeping PostGIS's `spatial_ref_sys` intact |

---

## Tech Stack

- **Database:** PostgreSQL 17.x (`postgis/postgis:17-3.6`) with `pg_stat_statements`, `postgis`, `pg_trgm`, `citext`, and `btree_gist` pre-configured (`wal_level=logical` enabled for upcoming replication labs)
- **Containerization:** Docker & Docker Compose
- **Python Tooling:** Python 3.13+, `uv`, `psycopg[binary]` (v3), `psycopg-pool`, `asyncpg`, `SQLAlchemy 2.0`, `pydantic-settings`, `faker`, `rich`, `typer`, `pytest`

---

## Project Structure

```text
advanced_pg/
├── docker-compose.yml            # Postgres 17 + PostGIS on host port 5433 (wal_level=logical)
├── .env.example                  # Local environment template (PGHOST/PGPORT/PGDATABASE/PGUSER/PGPASSWORD)
├── pyproject.toml                # uv-managed Python project & dependencies
├── uv.lock
├── db/
│   ├── init/
│   │   └── 01_extension.sql      # Enables pg_stat_statements, postgis, pg_trgm, citext, btree_gist
│   └── schema/
│       ├── 01_core_schema.sql    # 14-table portable OLTP + telemetry schema
│       ├── reset.sql             # Drops app tables cleanly without removing PostGIS
│       └── test_runner.sql       # Schema integrity checks
├── src/
│   └── pg_lab/
│       ├── __init__.py
│       ├── config.py             # Typed .env loading + safe URL encoding (psycopg & SQLAlchemy URLs)
│       ├── db.py                 # Sync psycopg3 connection, extension check, SQL file runner
│       └── generator.py          # Deterministic streaming COPY synthetic data generator
├── labs/
│   ├── 00_design_evolution/
│   │   └── PROBLEM.md            # Spoiler-free interview workbook (Round 0 -> Round 5)
│   └── 01_sql_core/
│       ├── 01_warmup.sql         # Filtering, tie-breakers, multi-table joins, HAVING
│       ├── 02_joins_and_grouping.sql # Anti-join trap, LATERAL top-N, FILTER, ROLLUP/GROUPING SETS
│       └── 03_dml_views_and_dcl.sql  # RETURNING, ON CONFLICT (lower(email)), keyset pagination, views, DCL
└── docs/
    └── superpowers/
        ├── specs/                # Full design specification
        └── plans/                # Implementation roadmap
```

---

## Quick Start (Windows PowerShell)

### 1. Prerequisites
- Docker Desktop
- Python 3.13+ & [`uv`](https://docs.astral.sh/uv/)
- `psql` client *(optional—can also run via `docker compose exec`)*

### 2. Configure environment & start PostgreSQL
```powershell
Copy-Item .env.example .env
docker compose up -d --wait pg
docker compose ps
```

### 3. Install Python dependencies
```powershell
uv sync --dev
```

### 4. Create the 14-table core schema
```powershell
psql -h localhost -p 5433 -U postgres -d food_delivery -v ON_ERROR_STOP=1 -f db/schema/reset.sql
psql -h localhost -p 5433 -U postgres -d food_delivery -v ON_ERROR_STOP=1 -f db/schema/01_core_schema.sql
```

### 5. Seed realistic data via streaming `COPY`
```powershell
uv run python -m pg_lab.generator --preset tiny
```
*(Pass `--force` to truncate and reload with a different preset or seed.)*

### 6. Verify connectivity & extensions from Python
```powershell
uv run python -c "from pg_lab.db import connect_sync, installed_extensions; c = connect_sync(); print(sorted(installed_extensions(c))); c.close()"
```

---

## Synthetic Data Presets (`src/pg_lab/generator.py`)

Deterministic (`--seed 42` default), streamed via `psycopg3` `COPY ... FROM STDIN` with automatic identity sequence resets (`setval`):

| Preset | Customers | Restaurants | Menu Items | Riders | Orders | GPS Pings | Recommended Use |
|---|---:|---:|---:|---:|---:|---:|---|
| `tiny` | 500 | 30 | 600 | 50 | 2,000 | ~20,000 | Fast SQL & constraint development |
| `small` | 10,000 | 200 | 4,000 | 500 | 50,000 | ~500,000 | Realistic local exploration |
| `medium` | 50,000 | 500 | 12,000 | 2,000 | 500,000 | ~5,000,000 | `EXPLAIN ANALYZE` & index benchmarks |
| `large` | 200,000 | 1,500 | 35,000 | 5,000 | 2,000,000 | ~20,000,000 | Partitioning, BRIN, & scaling stress runs |

---

## Learning Roadmap & Progress

| Phase | Module | Focus | Status |
|---|---|---|---|
| **0** | [`labs/00_design_evolution/`](labs/00_design_evolution/PROBLEM.md) | Conceptual → Logical → Physical iterative design workbook (spoiler-free) | ✅ Done |
| **1** | [`db/schema/`](db/schema/01_core_schema.sql) | 14-table core schema, composite FKs, `CHECK`/`UNIQUE` invariants, safe reset | ✅ Done |
| **2** | [`src/pg_lab/`](src/pg_lab/generator.py) | Typed `.env` config, multi-driver URLs, `psycopg3` `COPY` data seeder | ✅ Done |
| **3** | [`labs/01_sql_core/`](labs/01_sql_core/) | Joins, anti-joins, `LATERAL`, `FILTER`, `ROLLUP`/`GROUPING SETS`, `ON CONFLICT`, keyset pagination, views, DCL | ✅ Done |
| **4** | `labs/02_sql_advanced/` | Recursive CTEs (`CYCLE`), window frames, `percentile_cont`, matviews (`REFRESH CONCURRENTLY`), PL/pgSQL, audit triggers | 🚧 In Progress |
| **5** | `labs/03_pg_features/` | `JSONB` path queries, arrays, `TSTZRANGE` + `EXCLUDE USING gist`, FTS (`tsvector`), `pg_trgm`, PostGIS (`ST_DWithin`, KNN) | ⏳ Planned |
| **6** | `labs/04_transactions_mvcc/` | MVCC tuples, isolation anomalies, `FOR UPDATE SKIP LOCKED`, deadlocks, advisory locks, idempotency races | ⏳ Planned |
| **7** | `labs/05_python_ingestion/` | 10-method benchmark (`INSERT`, `executemany`, pipeline, `COPY` text/binary, `asyncpg`, SQLAlchemy, `MERGE`, streaming) | ⏳ Planned |
| **8** | `labs/06_indexing_explain/` & `07_scaling_ops/` | `EXPLAIN (ANALYZE, BUFFERS)`, B-tree/GIN/GiST/BRIN, `pg_stat_statements`, partitioning, `VACUUM`/HOT, PgBouncer, physical & logical replication, backup/restore | ⏳ Planned |

---

## Documentation

- **Spoiler-free design workbook:** [labs/00_design_evolution/PROBLEM.md](labs/00_design_evolution/PROBLEM.md)
- **Full design spec:** [docs/superpowers/specs/2026-12-21-food-delivery-pg-mastery-design.md](docs/superpowers/specs/2026-12-21-food-delivery-pg-mastery-design.md)
- **Implementation plan:** [docs/superpowers/plans/2026-12-21-food-delivery-pg-mastery.md](docs/superpowers/plans/2026-12-21-food-delivery-pg-mastery.md)

---

## License

Built as a personal engineering & database mastery repository. Feel free to fork, run the labs, and adapt the domain schema for your own learning.
