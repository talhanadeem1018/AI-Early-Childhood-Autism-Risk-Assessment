"""Assessment report generation, metadata and secure download service.

Design decisions:
* Reports are generated only from a completed ``assessment_history`` row. A
  draft never reaches this module because drafts are not assessment rows.
* The PDF is rendered in memory. No permanent local file is written.
* Report metadata is inserted through a SECURITY INVOKER RPC called with the
  server-only service-role client. The RPC is executable by service_role only
  and re-checks ownership in PostgreSQL; the client cannot supply a storage
  path.
* The unique partial index on ``(assessment_id, language, format_version)``
  where ``status = 'ready'`` is the concurrency backstop. The losing request
  deletes its own uploaded object and returns the winning report.
"""

from __future__ import annotations

import time
from datetime import datetime, timedelta, timezone
from typing import Any
from uuid import uuid4

from app.config import settings
from app.modules.reports import storage
from app.modules.reports.exceptions import (
    ReportConflictError,
    ReportError,
    ReportGenerationError,
    ReportNotFoundError,
    ReportNotReadyError,
)
from app.modules.reports.pdf import build_report_pdf, validate_report_pdf_size
from app.modules.children.service import get_parent_supabase_client


SUPPORTED_LANGUAGES = ("en",)
SUPPORTED_STATUSES = ("ready", "failed")


def _validate_request(language: str, format_version: str) -> None:
    if language not in SUPPORTED_LANGUAGES:
        raise ValueError(
            "Only English report generation is available in Batch 4."
        )

    if format_version != settings.REPORT_FORMAT_VERSION:
        raise ValueError(
            "Unsupported report format version. "
            f"Use {settings.REPORT_FORMAT_VERSION}."
        )


def _safe_path_segment(value: Any) -> str:
    segment = str(value or "")
    if (
        not segment
        or segment in {".", ".."}
        or "/" in segment
        or "\\" in segment
        or "\x00" in segment
    ):
        raise ReportGenerationError("Invalid report identifier.")
    return segment


def build_object_path(
    parent_id: str,
    child_id: str,
    assessment_id: str,
    report_id: str,
) -> str:
    """Build the only permitted object path shape for a report."""

    return "/".join(
        _safe_path_segment(value)
        for value in (parent_id, child_id, assessment_id, report_id)
    ) + ".pdf"


def build_file_name(report_id: str) -> str:
    safe_report_id = _safe_path_segment(report_id)
    return f"GrowSteps_Assessment_Report_{safe_report_id[:8]}.pdf"


def _normalise_row(value: Any) -> dict[str, Any] | None:
    if isinstance(value, dict):
        return value
    if isinstance(value, list) and value and isinstance(value[0], dict):
        return value[0]
    return None


def _fetch_child(client, child_id: str) -> dict[str, Any]:
    response = (
        client.table("children")
        .select("id, parent_id, child_name, date_of_birth, gender")
        .eq("id", child_id)
        .limit(1)
        .execute()
    )

    if not response.data:
        raise ReportNotFoundError(
            "Child not found or you do not have permission to access this child."
        )

    return response.data[0]


def _fetch_assessment(
    client,
    assessment_id: str,
    parent_id: str,
) -> dict[str, Any]:
    response = (
        client.table("assessment_history")
        .select("*")
        .eq("id", assessment_id)
        .limit(1)
        .execute()
    )

    if not response.data:
        raise ReportNotFoundError(
            "Assessment not found or you do not have permission to access it."
        )

    row = response.data[0]

    if row.get("parent_id") != parent_id:
        raise ReportNotFoundError(
            "Assessment not found or you do not have permission to access it."
        )

    return row


def _fetch_report_by_assessment(
    client,
    assessment_id: str,
    language: str,
    format_version: str,
    statuses: tuple[str, ...] | None = None,
) -> dict[str, Any] | None:
    query = (
        client.table("assessment_reports")
        .select("*")
        .eq("assessment_id", assessment_id)
        .eq("language", language)
        .eq("format_version", format_version)
    )

    if statuses:
        query = query.in_("status", list(statuses))

    response = (
        query.order("generated_at", desc=True).limit(1).execute()
    )

    return response.data[0] if response.data else None


def _fetch_report_by_id(client, report_id: str) -> dict[str, Any]:
    response = (
        client.table("assessment_reports")
        .select("*")
        .eq("id", report_id)
        .limit(1)
        .execute()
    )

    if not response.data:
        raise ReportNotFoundError(
            "Report not found or you do not have permission to access it."
        )

    return response.data[0]


def _is_duplicate_report_error(error: Exception) -> bool:
    if getattr(error, "code", None) == "23505":
        return True

    parts = [str(error)]
    for attribute in ("message", "details", "hint"):
        value = getattr(error, attribute, None)
        if value:
            parts.append(str(value))

    text = " ".join(parts).lower()

    return (
        "duplicate key" in text or "unique constraint" in text
    ) and (
        "assessment_reports" in text
        or "one_ready_report" in text
        or "report_id" in text
    )


def _create_report_record(
    service_client,
    parent_id: str,
    report_id: str,
    assessment_id: str,
    file_name: str,
    file_size: int,
    language: str,
    format_version: str,
) -> dict[str, Any]:
    """Insert trusted metadata through the server-only ownership RPC.

    The function is executable by service_role only, so an authenticated client
    cannot fabricate a ready report row or a trusted storage path. Ownership is
    still checked by the RPC itself and was already checked through the
    parent-JWT read above.
    """

    try:
        response = service_client.rpc(
            "create_assessment_report",
            {
                "p_parent_id": parent_id,
                "p_report_id": report_id,
                "p_assessment_id": assessment_id,
                "p_file_name": file_name,
                "p_file_size": file_size,
                "p_language": language,
                "p_format_version": format_version,
            },
        ).execute()
    except Exception as error:
        if _is_duplicate_report_error(error):
            raise ReportConflictError(
                "Another report generation completed for this assessment."
            ) from error
        raise ReportGenerationError(
            "The report metadata could not be saved."
        ) from error

    row = _normalise_row(response.data)

    if row is None:
        raise ReportGenerationError(
            "The report metadata could not be saved."
        )

    return row


def _wait_for_winning_report(
    client,
    assessment_id: str,
    language: str,
    format_version: str,
    attempts: int = 6,
) -> dict[str, Any] | None:
    """Give the concurrent winner a brief moment to commit its metadata."""

    for attempt in range(attempts):
        existing = _fetch_report_by_assessment(
            client,
            assessment_id,
            language,
            format_version,
            statuses=("ready",),
        )

        if existing is not None:
            return existing

        if attempt < attempts - 1:
            time.sleep(0.2)

    return None


def generate_assessment_report(
    access_token: str,
    parent_id: str,
    assessment_id: str,
    language: str = "en",
    format_version: str | None = None,
) -> dict[str, Any]:
    """Generate or reuse a stored PDF report for a completed assessment."""

    format_version = format_version or settings.REPORT_FORMAT_VERSION
    _validate_request(language, format_version)

    client = get_parent_supabase_client(access_token)
    assessment = _fetch_assessment(client, assessment_id, parent_id)

    child_id = assessment.get("child_id")
    if not child_id:
        raise ReportGenerationError("Assessment is missing its child reference.")

    child = _fetch_child(client, child_id)

    if child.get("parent_id") != parent_id:
        raise ReportNotFoundError(
            "Child not found or you do not have permission to access this child."
        )

    existing = _fetch_report_by_assessment(
        client,
        assessment_id,
        language,
        format_version,
        statuses=("ready",),
    )

    if existing is not None:
        if storage.object_exists(existing["object_path"]):
            return {"report": existing, "reused": True}

        # Metadata claims a file that no longer exists. Mark it failed so a new
        # ready row can be created, and queue any remaining object for cleanup.
        storage.invalidate_report_record(
            existing["id"],
            existing["object_path"],
            "storage_object_missing",
        )

    report_id = str(uuid4())
    object_path = build_object_path(
        parent_id,
        child_id,
        assessment_id,
        report_id,
    )
    file_name = build_file_name(report_id)
    generated_at = datetime.now(timezone.utc)

    try:
        pdf_content = build_report_pdf(
            assessment=assessment,
            child=child,
            report_id=report_id,
            generated_at=generated_at,
            language=language,
            format_version=format_version,
        )
        validate_report_pdf_size(pdf_content)
    except ValueError:
        raise
    except Exception as error:
        raise ReportGenerationError(
            "The report PDF could not be generated."
        ) from error

    storage.upload_pdf(object_path, pdf_content)

    try:
        record = _create_report_record(
            storage.get_service_client(),
            parent_id=parent_id,
            report_id=report_id,
            assessment_id=assessment_id,
            file_name=file_name,
            file_size=len(pdf_content),
            language=language,
            format_version=format_version,
        )
    except ReportConflictError:
        storage.delete_or_queue(
            object_path,
            "concurrent_report_lost_race",
        )
        winner = _wait_for_winning_report(
            client,
            assessment_id,
            language,
            format_version,
        )
        if winner is None:
            raise ReportConflictError(
                "A concurrent report generation won, but its metadata is not "
                "yet available. Retry the request."
            )
        return {"report": winner, "reused": True}
    except ReportError:
        storage.delete_or_queue(
            object_path,
            "report_metadata_insert_failed",
        )
        raise
    except Exception as error:
        storage.delete_or_queue(
            object_path,
            "report_metadata_insert_failed",
        )
        raise ReportGenerationError(
            "The report file was stored but its metadata could not be saved."
        ) from error

    return {"report": record, "reused": False}


def get_assessment_report(
    access_token: str,
    parent_id: str,
    assessment_id: str,
    language: str = "en",
    format_version: str | None = None,
) -> dict[str, Any]:
    """Return the latest stored report metadata for an owned assessment."""

    format_version = format_version or settings.REPORT_FORMAT_VERSION
    _validate_request(language, format_version)

    client = get_parent_supabase_client(access_token)
    assessment = _fetch_assessment(client, assessment_id, parent_id)

    child_id = assessment.get("child_id")
    if child_id:
        child = _fetch_child(client, child_id)
        if child.get("parent_id") != parent_id:
            raise ReportNotFoundError(
                "Child not found or you do not have permission to access this child."
            )

    report = _fetch_report_by_assessment(
        client,
        assessment_id,
        language,
        format_version,
    )

    if report is None:
        return {
            "assessment_id": assessment_id,
            "status": "not_generated",
            "report": None,
        }

    return {
        "assessment_id": assessment_id,
        "status": report.get("status"),
        "report": report,
    }


def get_report_download(
    access_token: str,
    parent_id: str,
    report_id: str,
) -> dict[str, Any]:
    """Authorise a report and return a short-lived signed download URL."""

    client = get_parent_supabase_client(access_token)
    report = _fetch_report_by_id(client, report_id)

    if report.get("parent_id") != parent_id:
        raise ReportNotFoundError(
            "Report not found or you do not have permission to access it."
        )

    if report.get("status") != "ready":
        raise ReportNotReadyError(
            "This report is not available for download."
        )

    child = _fetch_child(client, report["child_id"])
    assessment = _fetch_assessment(
        client,
        report["assessment_id"],
        parent_id,
    )

    if (
        child.get("parent_id") != parent_id
        or assessment.get("child_id") != report.get("child_id")
        or report.get("assessment_id") != assessment.get("id")
    ):
        raise ReportNotFoundError(
            "Report not found or you do not have permission to access it."
        )

    expires_in = settings.REPORT_SIGNED_URL_EXPIRY_SECONDS

    download_url = storage.create_signed_download_url(
        access_token,
        report["object_path"],
        expires_in,
    )

    expires_at = (
        datetime.now(timezone.utc) + timedelta(seconds=expires_in)
    ).isoformat()

    return {
        "report_id": report["id"],
        "assessment_id": report["assessment_id"],
        "child_id": report["child_id"],
        "file_name": report["file_name"],
        "content_type": report["content_type"],
        "file_size": report["file_size"],
        "language": report["language"],
        "format_version": report["format_version"],
        "download_url": download_url,
        "expires_in": expires_in,
        "expires_at": expires_at,
    }
