"""Report Storage cleanup worker.

Deleting a PostgreSQL row does not delete its Storage object. The migration
adds a trigger that queues every deleted report path; run this worker (with the
server-only service-role key) to remove the queued objects through the Storage
API.

Usage:
    cd backend

    # Process queued cleanup jobs (safe to run from cron).
    python -m app.modules.reports.cleanup

    # Review orphaned PDFs without deleting anything.
    python -m app.modules.reports.cleanup --orphans

    # Delete reviewed orphans through the Storage API.
    python -m app.modules.reports.cleanup --orphans --delete

Scheduling: run the queued-job mode every 5-15 minutes. It is idempotent and
safe to overlap because each job deletes an immutable per-report path and a
successful delete is treated as success on retry. Failed jobs keep
``last_error``, increment ``attempt_count`` and are retried on later runs up to
``--max-attempts`` (default 20). A job whose path is still referenced by report
metadata is closed without deleting the object.

Orphan mode is intentionally destructive only with ``--delete`` and only for
paths matching the exact four-UUID ``.pdf`` layout, older than
``--min-age-minutes`` (default 60) and with no ``assessment_reports`` row.
Unknown bucket contents are reported and never deleted.
"""

from __future__ import annotations

import argparse
import json

from app.modules.reports.storage import (
    process_cleanup_jobs,
    sweep_orphan_objects,
)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(
        description="Delete queued or orphaned assessment report objects."
    )
    parser.add_argument(
        "--orphans",
        action="store_true",
        help=(
            "Audit the bucket for PDFs with no report metadata instead of "
            "processing queued jobs. Dry run unless --delete is also given."
        ),
    )
    parser.add_argument(
        "--delete",
        action="store_true",
        help="With --orphans, actually delete the reviewed orphan objects.",
    )
    parser.add_argument(
        "--min-age-minutes",
        type=int,
        default=60,
        help="Orphan mode: leave files younger than this many minutes alone.",
    )
    parser.add_argument(
        "--limit",
        type=int,
        default=100,
        help="Maximum queued cleanup jobs to examine in one run.",
    )
    parser.add_argument(
        "--max-attempts",
        type=int,
        default=20,
        help="Stop retrying a queued job after this many failed attempts.",
    )

    args = parser.parse_args(argv)

    if args.delete and not args.orphans:
        parser.error("--delete is only valid together with --orphans")

    if args.orphans:
        result = sweep_orphan_objects(
            dry_run=not args.delete,
            min_age_minutes=args.min_age_minutes,
        )
        print(json.dumps(result, indent=2))
        if result["failed"]:
            raise SystemExit(1)
        return

    result = process_cleanup_jobs(
        limit=args.limit,
        max_attempts=args.max_attempts,
    )
    print(
        "Report cleanup examined {examined} job(s): "
        "{processed} processed, {skipped} skipped (still referenced), "
        "{failed} failed.".format(**result)
    )
    if result["failed"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
