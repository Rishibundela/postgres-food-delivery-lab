from pathlib import Path

import psycopg

from pg_lab.config import get_settings


def connect_sync(
    dsn: str | None = None,
    autocommit: bool = False,
) -> psycopg.Connection:
    """Connect to PostgreSQL using Psycopg."""
    if dsn is None:
        dsn = get_settings().database_url

    return psycopg.connect(dsn, autocommit=autocommit)


def installed_extensions(conn: psycopg.Connection) -> set[str]:
    """Return the names of installed PostgreSQL extensions."""
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT extname
            FROM pg_extension
            ORDER BY extname;
            """
        )
        return {row[0] for row in cur.fetchall()}

def run_sql_file(
    path: Path,
    dsn: str | None = None,
) -> None:
    """Execute a SQL file against PostgreSQL."""
    sql_text = path.read_text(encoding="utf-8")

    with connect_sync(dsn, autocommit=True) as conn:
        conn.execute(sql_text)