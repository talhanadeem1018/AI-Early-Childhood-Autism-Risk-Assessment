"""Supabase Storage and service-role helpers for assessment reports.

Security model:
* The private bucket has no authenticated INSERT, UPDATE or DELETE policy.
  Parents can only read objects under their own parent/child/assessment path
  through Storage RLS, which is what signed-URL creation uses.
* PDF uploads and compensating deletes use a server-only service-role client.
  Its key never leaves the backend and is never included in an API response.
* Report metadata writes go through a SECURITY INVOKER RPC executed with the
  server-only service-role client. The RPC is not executable by anon or
  authenticated, and re-validates ownership inside the database.
"""

from __future__ import annotations

import re
from datetime import datetime, timedelta, timezone
from typing import Any

from storage3 import SyncStorageClient
from storage3.exceptions import StorageApiError
from supabase import create_client

# Only server-generated report objects may ever be deleted by the orphan
# sweep. Anything else in the bucket is reported and left untouched.
REPORT_OBJECT_PATH = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
    r"/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
    r"/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
    r"/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.pdf$",
    re.IGNORECASE,
)

from app.config import settings
from app.modules.reports.exceptions import (
    ReportFileMissingError,
    ReportStorageError,
    ReportStorageNotConfiguredError,
)


def _storage_url() -> str:
    return f"{settings.SUPABASE_URL.rstrip('/')}/storage/v1/"


def get_parent_storage_client(access_token: str) -> SyncStorageClient:
    """Storage client scoped to the parent's JWT so Storage RLS applies."""

    return SyncStorageClient(
        url=_storage_url(),
        headers={
            "apikey": settings.SUPABASE_KEY,
            "Authorization": f"Bearer {access_token}",
        },
        timeout=30,
    )


def get_service_client():
    """Server-only Supabase client using the service-role key.

    The service role is required for private-bucket writes because authenticated
    clients deliberately have no Storage INSERT/UPDATE/DELETE policy, and for
    cleanup metadata that is not exposed to clients.
    """

    if not settings.SUPABASE_SERVICE_ROLE_KEY:
        raise ReportStorageNotConfiguredError(
            "Report storage is not configured on the server. "
            "SUPABASE_SERVICE_ROLE_KEY is required."
        )

    return create_client(
        settings.SUPABASE_URL,
        settings.SUPABASE_SERVICE_ROLE_KEY,
    )


def _service_bucket():
    return get_service_client().storage.from_(settings.REPORT_STORAGE_BUCKET)


def _parent_bucket(access_token: str):
    return get_parent_storage_client(access_token).from_(
        settings.REPORT_STORAGE_BUCKET
    )


def _is_not_found(error: StorageApiError) -> bool:
    return str(getattr(error, "status", "")) == "404"


def upload_pdf(object_path: str, content: bytes) -> None:
    """Upload one generated PDF without allowing replacement of an object."""

    if not content:
        raise ReportStorageError("The generated report file is empty.")

    try:
        _service_bucket().upload(
            object_path,
            content,
            {
                "content-type": "application/pdf",
                "cache-control": "private, max-age=0, no-store",
                "upsert": "false",
            },
        )
    except Exception as error:
        raise ReportStorageError(
            "The generated report could not be stored securely."
        ) from error


def delete_pdf(object_path: str) -> None:
    """Delete an uploaded object. A missing object is treated as success."""

    try:
        _service_bucket().remove([object_path])
    except StorageApiError as error:
        if not _is_not_found(error):
            raise ReportStorageError(
                "The stored report file could not be removed."
            ) from error
    except Exception as error:
        raise ReportStorageError(
            "The stored report file could not be removed."
        ) from error


def object_exists(object_path: str) -> bool:
    """Return whether the object exists, using the trusted server client."""

    try:
        return _service_bucket().exists(object_path)
    except Exception as error:
        raise ReportStorageError(
            "The stored report file could not be checked."
        ) from error


def create_signed_download_url(
    access_token: str,
    object_path: str,
    expires_in: int,
) -> str:
    """Create a short-lived URL after Storage RLS authorisation.

    The parent JWT is used, so Storage applies the SELECT policy. A missing
    object becomes a dedicated error rather than an opaque storage failure.
    """

    try:
        response = _parent_bucket(access_token).create_signed_url(
            object_path,
            expires_in,
        )
    except StorageApiError as error:
        if _is_not_found(error):
            raise ReportFileMissingError(
                "The stored report file is no longer available."
            ) from error
        raise ReportStorageError(
            "A secure download link could not be created."
        ) from error
    except Exception as error:
        raise ReportStorageError(
            "A secure download link could not be created."
        ) from error

    url = response.get("signedURL") or response.get("signedUrl")
    if not url:
        raise ReportStorageError(
            "A secure download link could not be created."
        )

    return url


def queue_cleanup(
    object_path: str,
    reason: str,
    client: Any | None = None,
) -> None:
    """Record an object path for the cleanup worker.

    Deleting a database row does not delete the Storage object, so this queue
    is the durable hand-off between PostgreSQL cascades and Storage cleanup.
    """

    client = client or get_service_client()

    try:
        client.table("assessment_report_cleanup_jobs").insert(
            {
                "bucket": settings.REPORT_STORAGE_BUCKET,
                "object_path": object_path,
                "reason": reason,
            }
        ).execute()
    except Exception as error:
        raise ReportStorageError(
            "Report cleanup could not be queued."
        ) from error


def invalidate_report_record(
    report_id: str,
    object_path: str,
    reason: str,
) -> None:
    """Mark a stale ready report as failed and queue its object for cleanup."""

    client = get_service_client()

    try:
        client.table("assessment_reports").update(
            {
                "status": "failed",
                "failure_reason": reason,
            }
        ).eq("id", report_id).eq("status", "ready").execute()
    except Exception as error:
        raise ReportStorageError(
            "Stale report metadata could not be invalidated."
        ) from error

    try:
        queue_cleanup(object_path, reason, client=client)
    except ReportStorageError:
        # Invalidation is still useful even if the cleanup hand-off fails; the
        # orphan sweep documented in the README covers this case.
        pass


def delete_or_queue(object_path: str, reason: str) -> None:
    """Compensating delete that never masks the original failure."""

    try:
        delete_pdf(object_path)
    except ReportStorageError:
        try:
            queue_cleanup(object_path, reason)
        except ReportStorageError:
            pass


def _chunks(values: list[Any], size: int = 100):
    for start in range(0, len(values), size):
        yield values[start : start + size]


def _metadata_paths(client, paths: list[str]) -> set[str]:
    """Return the object paths that still have a report metadata row."""

    found: set[str] = set()

    for chunk in _chunks(paths):
        response = (
            client.table("assessment_reports")
            .select("object_path")
            .in_("object_path", chunk)
            .execute()
        )
        for row in response.data or []:
            found.add(row["object_path"])

    return found


def process_cleanup_jobs(
    limit: int = 100,
    max_attempts: int = 20,
) -> dict[str, int]:
    """Delete Storage objects referenced by unprocessed cleanup jobs.

    A job is retried on later runs until it succeeds or reaches
    ``max_attempts``. Before deleting, the worker checks that no report
    metadata row still references the path, so a stale or malformed job can
    never remove a valid report. Jobs for a still-referenced path are closed
    with an explanatory ``last_error`` instead of being deleted.
    """

    client = get_service_client()

    response = (
        client.table("assessment_report_cleanup_jobs")
        .select("*")
        .is_("processed_at", None)
        .lt("attempt_count", max_attempts)
        .order("created_at")
        .limit(limit)
        .execute()
    )

    rows = response.data or []
    processed = 0
    skipped = 0
    failed = 0

    referenced = _metadata_paths(
        client,
        sorted({row["object_path"] for row in rows}),
    )

    for row in rows:
        object_path = row["object_path"]
        now = datetime.now(timezone.utc).isoformat()
        attempts = int(row.get("attempt_count") or 0) + 1

        if object_path in referenced:
            client.table("assessment_report_cleanup_jobs").update(
                {
                    "processed_at": now,
                    "attempt_count": attempts,
                    "last_attempt_at": now,
                    "last_error": (
                        "skipped: report metadata still references this path"
                    ),
                }
            ).eq("id", row["id"]).execute()
            skipped += 1
            continue

        try:
            delete_pdf(object_path)
        except ReportStorageError as error:
            failed += 1
            client.table("assessment_report_cleanup_jobs").update(
                {
                    "attempt_count": attempts,
                    "last_attempt_at": now,
                    "last_error": str(error),
                }
            ).eq("id", row["id"]).execute()
            continue

        client.table("assessment_report_cleanup_jobs").update(
            {
                "processed_at": now,
                "attempt_count": attempts,
                "last_attempt_at": now,
                "last_error": None,
            }
        ).eq("id", row["id"]).execute()
        processed += 1

    return {
        "processed": processed,
        "skipped": skipped,
        "failed": failed,
        "examined": len(rows),
    }


def _parse_timestamp(value: Any) -> datetime | None:
    if not isinstance(value, str) or not value:
        return None

    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None

    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)

    return parsed


def list_bucket_objects(prefix: str = "", depth: int = 0) -> list[dict[str, Any]]:
    """Recursively list bucket objects through the Storage API.

    The Storage API lists one prefix at a time and marks folders with no
    object id. Recursion is bounded so a malformed result cannot loop.
    """

    if depth > 4:
        return []

    bucket = _service_bucket()
    objects: list[dict[str, Any]] = []
    offset = 0

    while True:
        try:
            entries = bucket.list(
                prefix or None,
                {
                    "limit": 1000,
                    "offset": offset,
                    "sortBy": {"column": "name", "order": "asc"},
                },
            )
        except Exception as error:
            raise ReportStorageError(
                "The report bucket could not be listed."
            ) from error

        entries = entries or []

        for entry in entries:
            name = entry.get("name")
            if not name:
                continue

            path = f"{prefix}/{name}" if prefix else name

            if entry.get("id") is None and entry.get("metadata") is None:
                objects.extend(list_bucket_objects(path, depth + 1))
                continue

            objects.append(
                {
                    "name": path,
                    "created_at": entry.get("created_at")
                    or entry.get("updated_at"),
                }
            )

        if len(entries) < 1000:
            break

        offset += 1000

    return objects


def sweep_orphan_objects(
    dry_run: bool = True,
    min_age_minutes: int = 60,
    sample_limit: int = 20,
) -> dict[str, Any]:
    """Remove report files that have no report metadata row.

    Safety rules:
    * Only paths matching the exact server-generated
      ``<uuid>/<uuid>/<uuid>/<uuid>.pdf`` shape are considered.
    * Files younger than ``min_age_minutes`` are left alone so an in-flight
      upload that has not yet inserted metadata is never deleted.
    * Objects with unreadable timestamps are left alone.
    * Files referenced by any ``assessment_reports`` row are never deleted,
      whatever the row status.
    * All deletions go through the Storage API, never through SQL.
    """

    client = get_service_client()
    objects = list_bucket_objects()

    unknown = [
        item["name"] for item in objects
        if not REPORT_OBJECT_PATH.match(item["name"])
    ]

    candidates = [
        item for item in objects
        if REPORT_OBJECT_PATH.match(item["name"])
    ]

    cutoff = datetime.now(timezone.utc) - timedelta(minutes=min_age_minutes)

    aged: list[dict[str, Any]] = []
    too_new = 0
    unreadable = 0

    for item in candidates:
        created = _parse_timestamp(item.get("created_at"))
        if created is None:
            unreadable += 1
            continue
        if created > cutoff:
            too_new += 1
            continue
        aged.append(item)

    referenced = _metadata_paths(
        client,
        sorted({item["name"] for item in aged}),
    )

    orphans = [item for item in aged if item["name"] not in referenced]

    deleted = 0
    failed = 0

    if not dry_run:
        for chunk in _chunks(orphans, 100):
            paths = [item["name"] for item in chunk]
            try:
                _service_bucket().remove(paths)
                deleted += len(paths)
            except Exception:
                # Retry one at a time so a single failure does not hide the
                # successful deletions or the exact failing object.
                for path in paths:
                    try:
                        _service_bucket().remove([path])
                        deleted += 1
                    except Exception:
                        failed += 1

    return {
        "dry_run": dry_run,
        "examined": len(objects),
        "candidates": len(candidates),
        "referenced": len(
            [item for item in aged if item["name"] in referenced]
        ),
        "orphans": len(orphans),
        "deleted": deleted,
        "failed": failed,
        "too_new": too_new,
        "unreadable_timestamp": unreadable,
        "unknown_paths": len(unknown),
        "sample_orphans": [item["name"] for item in orphans[:sample_limit]],
    }
