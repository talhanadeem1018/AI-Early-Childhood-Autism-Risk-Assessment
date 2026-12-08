"""Consent router — records and reads versioned parent consent.

The consent record is stored in ``parent_consents``. The endpoint never
fabricates a successful response: if the write fails, a 500 is returned so the
Flutter frontend can honour the "do not treat a missing endpoint as consent
granted" rule.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field, StrictBool, model_validator

from app.modules.auth.dependencies import get_current_parent, security
from fastapi.security import HTTPAuthorizationCredentials
from app.modules.children.service import get_parent_supabase_client
from app.modules.consent.gemini import (
    GEMINI_CONSENT_NOTICE,
    GEMINI_CONSENT_NOTICE_UR,
    GEMINI_CONSENT_VERSION,
    gemini_consent_active,
    general_consent_active,
    read_gemini_consent,
)

router = APIRouter(prefix="/consent", tags=["Consent"])


class ConsentAcceptRequest(BaseModel):
    consent_version: str = Field(default="1.0", max_length=20)
    general_consent: bool = False
    privacy_acknowledged: bool = False
    screening_acknowledged: bool = False
    camera_acknowledged: bool = False

    @model_validator(mode="after")
    def require_all_acknowledgements(self) -> "ConsentAcceptRequest":
        missing = [
            name
            for name in (
                "general_consent",
                "privacy_acknowledged",
                "screening_acknowledged",
                "camera_acknowledged",
            )
            if not getattr(self, name)
        ]
        if missing:
            raise ValueError(
                "All consent acknowledgements must be accepted before consent "
                f"can be recorded (missing: {', '.join(missing)})."
            )
        return self


class GeminiConsentRequest(BaseModel):
    enabled: StrictBool
    consent_version: str = Field(max_length=20)


def _gemini_terms(row):
    return {
        "success": True,
        "data": {
            "enabled": gemini_consent_active(row),
            "consent_version": GEMINI_CONSENT_VERSION,
            "notice": GEMINI_CONSENT_NOTICE,
            "notice_ur": GEMINI_CONSENT_NOTICE_UR,
        },
    }


@router.get("/chatbot-gemini", summary="Read optional Gemini consent and its terms")
def get_gemini_consent(
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        client = get_parent_supabase_client(credentials.credentials)
        return _gemini_terms(read_gemini_consent(client, str(parent.id)))
    except Exception:
        raise HTTPException(503, "Gemini consent is temporarily unavailable.") from None


@router.post("/chatbot-gemini", summary="Opt in to Gemini processing or revoke consent")
def set_gemini_consent(
    request: GeminiConsentRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    if request.enabled and request.consent_version != GEMINI_CONSENT_VERSION:
        raise HTTPException(409, "Review the current Gemini consent notice before opting in.")
    try:
        client = get_parent_supabase_client(credentials.credentials)
        parent_id = str(parent.id)
        values = {
            "gemini_consent_at": _utc_now() if request.enabled else None,
            "gemini_consent_version": GEMINI_CONSENT_VERSION if request.enabled else None,
        }
        query = client.table("parent_consents").update(values).eq("parent_id", parent_id)
        if request.enabled:
            row = read_gemini_consent(client, parent_id)
            if not general_consent_active(row):
                raise HTTPException(409, "Accept the app's parental consent before opting in to Gemini.")
            query = query.eq("accepted_at", row["accepted_at"]).eq("general_consent", True).is_("withdrawn_at", "null")
        result = query.execute()
        if request.enabled and not result.data:
            raise HTTPException(409, "Parental consent changed. Review consent and try again.")
        return _gemini_terms(result.data[0] if result.data else {})
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(503, "Gemini consent could not be saved.") from None


def _utc_now() -> str:
    return datetime.now(tz=timezone.utc).isoformat()


def _record_consent(
    client,
    parent_id: str,
    payload: dict[str, Any],
) -> dict[str, Any]:
    row = {
        "parent_id": parent_id,
        "accepted_at": _utc_now(),
        "withdrawn_at": None,
        **payload,
    }

    resp = (
        client.table("parent_consents")
        .upsert(row, on_conflict="parent_id")
        .execute()
    )
    if not resp.data:
        raise RuntimeError("Consent record could not be persisted.")
    return resp.data[0]


@router.get(
    "",
    summary="Read the current parental consent record",
    description=(
        "Returns the persisted consent record for the signed-in parent, or "
        "null when no consent has been recorded."
    ),
)
async def read_consent(
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        client = get_parent_supabase_client(credentials.credentials)
        resp = (
            client.table("parent_consents")
            .select("*")
            .eq("parent_id", str(parent.id))
            .limit(1)
            .execute()
        )
        row = resp.data[0] if resp.data else None
        return {
            "success": True,
            "message": "Consent record retrieved successfully.",
            "data": row,
        }

    except HTTPException:
        raise

    except Exception as err:
        # A missing table/endpoint must not be reported as "no consent needed".
        raise HTTPException(
            status_code=500,
            detail=f"Consent record could not be read: {err}",
        )


@router.post(
    "/accept",
    summary="Record parental consent",
    description=(
        "Persists a versioned parental consent record. Required before "
        "assessment data can be collected. Idempotent — re-accepting the "
        "same version updates the timestamp."
    ),
)
async def accept_consent(
    request: ConsentAcceptRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        client = get_parent_supabase_client(credentials.credentials)
        data = _record_consent(
            client,
            parent_id=str(parent.id),
            payload={
                "consent_version": request.consent_version,
                "general_consent": True,
                "privacy_acknowledged": True,
                "screening_acknowledged": True,
                "camera_acknowledged": True,
            },
        )

        return {
            "success": True,
            "message": "Parental consent recorded successfully.",
            "data": {
                "parent_id": str(parent.id),
                "consent_version": request.consent_version,
                "accepted_at": data.get("accepted_at"),
            },
        }

    except HTTPException:
        raise

    except Exception as err:
        raise HTTPException(
            status_code=500,
            detail=f"Consent could not be recorded: {err}",
        )


@router.post(
    "/withdraw",
    summary="Withdraw parental consent",
    description="Marks the consent record as withdrawn. Does not delete any data.",
)
async def withdraw_consent(
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        client = get_parent_supabase_client(credentials.credentials)
        now = _utc_now()

        resp = (
            client.table("parent_consents")
            .upsert(
                {
                    "parent_id": str(parent.id),
                    "withdrawn_at": now,
                    "general_consent": False,
                },
                on_conflict="parent_id",
            )
            .execute()
        )

        if not resp.data:
            raise RuntimeError("Withdrawal could not be persisted.")

        return {
            "success": True,
            "message": "Parental consent withdrawn.",
            "data": {"withdrawn_at": now},
        }

    except HTTPException:
        raise

    except Exception as err:
        raise HTTPException(
            status_code=500,
            detail=f"Consent withdrawal could not be recorded: {err}",
        )
