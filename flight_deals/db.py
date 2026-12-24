from __future__ import annotations

import os

import psycopg
from psycopg.rows import dict_row


def connect() -> psycopg.Connection:
    """Open a PostgreSQL connection without ever logging its credentials."""
    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        raise RuntimeError(
            "DATABASE_URL is missing. Add the pooled Neon connection string "
            "as a GitHub Actions secret or local environment variable."
        )

    return psycopg.connect(
        database_url,
        connect_timeout=10,
        sslmode="require",
        row_factory=dict_row,
    )
