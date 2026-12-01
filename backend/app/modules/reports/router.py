"""Authenticated PDF report endpoints.

Route structure:
* ``POST /assessment/reports/{assessment_id}/generate``
* ``GET  /assessment/reports/{assessment_id}``
* ``GET  /assessment/reports/{report_id}/download``

The literal ``generate`` and ``download`` suffixes keep the assessment and
report identifiers unambiguous. Every route verifies the parent JWT and relies
on RLS plus explicit child/assessment checks.
"""

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.security import HTTPAuthorizationCredentials

from app.modules.auth.dependencies import get_current_parent, security
from app.modules.reports.exceptions import (
    ReportConflictError,
    ReportFileMissingError,
    ReportGenerationError,
    ReportNotFoundError,
    ReportNotReadyError,
    ReportStorageError,
    ReportStorageNotConfiguredError,
)
from app.modules.reports.service import (
    generate_assessment_report,
    get_assessment_report,
    get_report_download,
)


router = APIRouter(
    prefix="/assessment/reports",
    tags=["Assessment Reports"],
)


@router.post(
    "/{assessment_id}/generate",
    summary="Generate or reuse a PDF report for a completed assessment",
    description=(
        "Generates a parent-friendly PDF from the stored assessment result. "
        "Scores are never recalculated and drafts cannot be reported. The "
        "PDF is stored in the private assessment-reports bucket under a "
        "server-generated parent/child/assessment/report path. Repeating the "
        "request for the same assessment, language and format version reuses "
        "the existing ready report."
    ),
)
async def generate_report(
    assessment_id: str,
    language: str = Query(
        default="en",
        description="Report language. Only en is available in Batch 4.",
    ),
    format_version: str = Query(
        default="1.0",
        description="Report format version. Only 1.0 is supported.",
    ),
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        result = generate_assessment_report(
            access_token=credentials.credentials,
            parent_id=str(parent.id),
            assessment_id=assessment_id,
            language=language,
            format_version=format_version,
        )

        return {
            "success": True,
            "message": (
                "Existing assessment report returned."
                if result["reused"]
                else "Assessment report generated successfully."
            ),
            "data": result,
        }

    except ReportNotFoundError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except (ReportConflictError, ReportNotReadyError) as error:
        raise HTTPException(status_code=409, detail=str(error))

    except ReportFileMissingError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except ReportStorageNotConfiguredError as error:
        raise HTTPException(status_code=503, detail=str(error))

    except ReportStorageError as error:
        raise HTTPException(status_code=502, detail=str(error))

    except ReportGenerationError as error:
        raise HTTPException(status_code=500, detail=str(error))

    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to generate the assessment report.",
        )


@router.get(
    "/{assessment_id}",
    summary="Get stored report metadata for an assessment",
    description=(
        "Returns the latest report metadata for the assessment, or "
        "status=not_generated with report=null when no report exists. "
        "Only the authenticated parent who owns the child can read it."
    ),
)
async def assessment_report_metadata(
    assessment_id: str,
    language: str = Query(default="en"),
    format_version: str = Query(default="1.0"),
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        result = get_assessment_report(
            access_token=credentials.credentials,
            parent_id=str(parent.id),
            assessment_id=assessment_id,
            language=language,
            format_version=format_version,
        )

        return {
            "success": True,
            "message": "Assessment report metadata retrieved successfully.",
            "data": result,
        }

    except ReportNotFoundError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to retrieve assessment report metadata.",
        )


@router.get(
    "/{report_id}/download",
    summary="Get a short-lived secure report download URL",
    description=(
        "Verifies report, assessment and child ownership, then creates a "
        "short-lived signed Storage URL. No public or permanent URL is "
        "returned. The URL is a bearer credential until it expires and cannot "
        "be individually revoked; treat it as confidential."
    ),
)
async def download_report(
    report_id: str,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        result = get_report_download(
            access_token=credentials.credentials,
            parent_id=str(parent.id),
            report_id=report_id,
        )

        return {
            "success": True,
            "message": "Secure report download link created.",
            "data": result,
        }

    except ReportNotFoundError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except ReportFileMissingError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except ReportNotReadyError as error:
        raise HTTPException(status_code=409, detail=str(error))

    except ReportStorageNotConfiguredError as error:
        raise HTTPException(status_code=503, detail=str(error))

    except ReportStorageError as error:
        raise HTTPException(status_code=502, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to create a secure report download link.",
        )
