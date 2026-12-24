from __future__ import annotations

import argparse
import logging
import sys

from flight_deals.db import connect
from flight_deals.scanner import run_scan


def check_database() -> None:
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT current_database() AS database_name,
                       NOW() AS server_time,
                       (SELECT COUNT(*) FROM public.destinations) AS destinations,
                       (SELECT COUNT(*) FROM public.routes) AS routes
                """
            )
            result = cur.fetchone()

    print(
        "Database connection OK: "
        f"{result['database_name']}; "
        f"{result['destinations']} destinations; "
        f"{result['routes']} routes."
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Munich flight-deal discovery")
    parser.add_argument("command", choices=("check", "scan"))
    args = parser.parse_args()

    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )

    try:
        if args.command == "check":
            check_database()
        else:
            summary = run_scan()
            print(
                "Scan complete: "
                f"{summary['sources_checked']} sources checked, "
                f"{summary['items_seen']} feed items seen, "
                f"{summary['sources_failed']} failures."
            )
    except Exception as exc:  # noqa: BLE001 - CLI boundary
        logging.error("%s", exc)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
