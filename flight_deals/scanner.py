from __future__ import annotations

import json
import logging
from datetime import datetime, timezone
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from psycopg.types.json import Jsonb

from flight_deals.db import connect
from flight_deals.feed_parser import parse_feed

logger = logging.getLogger(__name__)

MAX_FEED_BYTES = 2 * 1024 * 1024
HTTP_TIMEOUT_SECONDS = 20
USER_AGENT = "flight-deals-muc/0.1 (public RSS reader; contact: repository issues)"


def _download_feed(url: str) -> bytes:
    request = Request(
        url,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/rss+xml, application/atom+xml, application/xml, text/xml",
        },
    )
    try:
        with urlopen(request, timeout=HTTP_TIMEOUT_SECONDS) as response:
            payload = response.read(MAX_FEED_BYTES + 1)
    except HTTPError as exc:
        raise RuntimeError(f"Feed server returned HTTP {exc.code}") from exc
    except URLError as exc:
        raise RuntimeError(f"Could not reach feed server: {exc.reason}") from exc

    if len(payload) > MAX_FEED_BYTES:
        raise RuntimeError("Feed exceeds the 2 MiB safety limit.")
    return payload


def run_scan() -> dict[str, int]:
    """Fetch only sources explicitly marked allowed and enabled in Postgres."""
    summary = {"sources_checked": 0, "items_seen": 0, "sources_failed": 0}

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT id, name, base_url, min_interval_seconds
                FROM public.sources
                WHERE is_enabled = TRUE
                  AND access_status = 'allowed'
                  AND source_type = 'rss'
                ORDER BY id
                """
            )
            sources = cur.fetchall()

        if not sources:
            logger.info(
                "No approved RSS sources are enabled. No external requests made."
            )
            return summary

        for source in sources:
            source_id = source["id"]
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT MAX(completed_at) AS last_success
                    FROM public.source_fetches
                    WHERE source_id = %s AND status IN ('success', 'partial')
                    """,
                    (source_id,),
                )
                latest = cur.fetchone()["last_success"]

            if latest is not None:
                age_seconds = (
                    datetime.now(timezone.utc) - latest
                ).total_seconds()
                if age_seconds < source["min_interval_seconds"]:
                    logger.info("Skipping %s: minimum interval has not elapsed.", source["name"])
                    continue

            with conn.transaction():
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        INSERT INTO public.source_fetches (source_id, status)
                        VALUES (%s, 'running')
                        RETURNING id
                        """,
                        (source_id,),
                    )
                    fetch_id = cur.fetchone()["id"]

            summary["sources_checked"] += 1
            try:
                payload = _download_feed(source["base_url"])
                items = parse_feed(payload, source["base_url"])

                with conn.transaction():
                    with conn.cursor() as cur:
                        for item in items:
                            cur.execute(
                                """
                                INSERT INTO public.source_items
                                    (source_id, external_id, title, url, summary,
                                     published_at, raw_data)
                                VALUES (%s, %s, %s, %s, %s, %s, %s)
                                ON CONFLICT (source_id, external_id)
                                DO UPDATE SET
                                    title = EXCLUDED.title,
                                    url = EXCLUDED.url,
                                    summary = EXCLUDED.summary,
                                    published_at = EXCLUDED.published_at,
                                    raw_data = EXCLUDED.raw_data,
                                    last_seen_at = NOW()
                                """,
                                (
                                    source_id,
                                    item["external_id"],
                                    item["title"],
                                    item["url"],
                                    item["summary"],
                                    item["published_at"],
                                    Jsonb(item["raw_data"]),
                                ),
                            )

                        cur.execute(
                            """
                            UPDATE public.source_fetches
                            SET status = 'success',
                                completed_at = NOW(),
                                records_seen = %s
                            WHERE id = %s
                            """,
                            (len(items), fetch_id),
                        )

                summary["items_seen"] += len(items)
                logger.info("Fetched %s: %d items.", source["name"], len(items))

            except Exception as exc:  # noqa: BLE001 - record source failure and continue
                summary["sources_failed"] += 1
                safe_error = str(exc)[:1000]
                with conn.transaction():
                    with conn.cursor() as cur:
                        cur.execute(
                            """
                            UPDATE public.source_fetches
                            SET status = 'failed',
                                completed_at = NOW(),
                                error_message = %s
                            WHERE id = %s
                            """,
                            (safe_error, fetch_id),
                        )
                logger.exception("Source %s failed.", source["name"])

    return summary
