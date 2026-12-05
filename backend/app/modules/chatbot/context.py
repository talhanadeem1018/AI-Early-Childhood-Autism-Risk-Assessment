"""Chatbot context manager.

Retrieves child and assessment context using the authenticated parent JWT and
the standard parent client (RLS-scoped), never a service-role client.

Ownership is enforced in two steps before any child data leaves the backend:

1. The authenticated parent JWT is used to read the child row, which proves the
   caller already owns the child through RLS.
2. A server-side read confirms that the stored ``children.parent_id`` equals the
   parent identity taken from the verified authentication context (never the
   raw bearer token).

``de_identify_context`` returns an explicit allowlist that may be sent to an
external provider. It removes the child name, identifiers, dates of birth,
photographs and report payloads. Only non-identifying age (in months) and
assessment result summaries are exposed.
"""

from __future__ import annotations

from datetime import date
from typing import Any

from httpx import HTTPError
from postgrest.exceptions import APIError

from app.config import settings
from app.modules.assessment import service as assessment_service
from app.modules.assessment.age_calculator import completed_months
from app.modules.assessment.age_groups import MAX_SUPPORTED_MONTHS
from app.modules.chatbot import activities as activities_module
from app.modules.children.service import get_parent_supabase_client

# Bounded number of previous assessments exposed for comparison. The full
# history is never sent to an external provider.
_HISTORY_LIMIT = 5


def _parse_date_of_birth(value: Any) -> date | None:
    """Convert a stored DOB (ISO string or date) into a date, safely.

    Missing or invalid values return ``None`` so the caller can degrade
    gracefully instead of raising a type error.
    """

    if value is None or value == "":
        return None
    if isinstance(value, date):
        return value
    try:
        return date.fromisoformat(str(value))
    except (ValueError, TypeError):
        return None


class ChatbotContextManager:
    """Context lookup for the chatbot provider."""

    def __init__(self) -> None:
        self._parent_client = get_parent_supabase_client

    def get_child_context(
        self,
        child_id: str,
        access_token: str,
        parent_id: str,
    ) -> dict[str, Any]:
        """Return the trusted child + assessment context dict."""

        # RLS read via the authenticated parent client proves ownership.
        assessment_service.get_child_for_assessment(access_token, child_id)

        client = self._parent_client(access_token)
        response = (
            client.table("children")
            .select("id, parent_id, child_name, date_of_birth")
            .eq("id", child_id)
            .limit(1)
            .execute()
        )
        if not response.data:
            raise PermissionError(
                "Child not found or you do not have permission to access this child."
            )

        row = response.data[0]
        stored_parent_id = str(row.get("parent_id"))
        if stored_parent_id != str(parent_id):
            raise PermissionError(
                "Child not found or you do not have permission to access this child."
            )

        dob = _parse_date_of_birth(row.get("date_of_birth"))
        total_months = None
        age_display = "Age unavailable"
        if dob is not None:
            try:
                total_months = completed_months(dob)
                years, months = divmod(total_months, 12)
                age_display = f"{years} years, {months} months"
            except ValueError:
                pass  # A future DOB cannot give a current age.

        history, history_count = assessment_service.get_assessment_history_page(
            access_token, child_id, limit=_HISTORY_LIMIT
        )

        latest_assessment = None
        if history:
            latest_assessment = assessment_service.get_assessment_details(
                access_token, history[0]["id"]
            )
            if str(latest_assessment.get("child_id")) != str(child_id):
                raise PermissionError("Assessment does not belong to this child.")
            if latest_assessment.get("confirmed_answers") is None:
                latest_assessment["confirmed_answers"] = history[0].get("answers")
            latest_assessment["question_labels"] = self._question_labels(
                client, latest_assessment
            )

        return {
            "child_id": row["id"],
            "child_name": row.get("child_name"),
            "current_age_months": total_months,
            "age_display": age_display,
            "latest_assessment": latest_assessment,
            "assessment_history_count": history_count,
            "assessment_history": history,
            "pdf_report_available": self._pdf_report_available(client, child_id, parent_id),
            "recommended_activities": self._recommended_activities(
                total_months
            ),
        }

    # ------------------------------------------------------------------
    def _question_labels(self, client: Any, assessment: dict) -> dict[str, str]:
        # Resolve historical answer IDs, including retired questions. The
        # child's current questionnaire can belong to a different age band.
        ids: set[str] = set()
        for field in ("original_answers", "confirmed_answers"):
            answers = assessment.get(field)
            if isinstance(answers, dict):
                ids.update(answers)
        for field in ("parent_concerns", "follow_up_responses"):
            for item in assessment.get(field) or []:
                if isinstance(item, dict) and item.get("question_id"):
                    ids.add(item["question_id"])
        if not ids:
            return {}
        try:
            rows = (
                client.table("assessment_questions")
                .select("*")
                .in_("id", sorted(ids))
                .execute().data
            )
        except (APIError, HTTPError):
            # Stored answers can still be identified by ID when wording is unavailable.
            return {}
        return {
            row["id"]: row.get("question_text") or row["text"]
            for row in rows if row.get("question_text") or row.get("text")
        }

    def _pdf_report_available(self, client: Any, child_id: str, parent_id: str) -> bool | None:
        """True when at least one generated PDF report exists for the child."""

        try:
            response = (
                client.table("assessment_reports")
                .select("id")
                .eq("child_id", child_id)
                .eq("parent_id", parent_id)
                .eq("status", "ready")
                .eq("content_type", "application/pdf")
                .limit(1)
                .execute()
            )
            return bool(response.data)
        except Exception:
            # A missing/unreadable reports table must not break the chatbot.
            return None

    def _recommended_activities(self, total_months: int | None) -> list[dict[str, Any]]:
        """Age-appropriate activities with approved links (never invented)."""

        if total_months is None:
            return []
        recommendations = activities_module.recommend_activities(
            total_months,
            None,
            limit=settings.CHATBOT_MAX_ACTIVITY_RECOMMENDATIONS,
            require_age_match=True,
        )
        return [
            {
                "activity_id": item.get("activity_id"),
                "title": item.get("title"),
                "domain": item.get("domain"),
                "purpose": item.get("objective") or item.get("description"),
                "duration_minutes": item.get("duration_minutes"),
                "link": item.get("link"),
            }
            for item in recommendations
        ]

    def de_identify_context(self, context: dict[str, Any]) -> dict[str, Any]:
        """Return a minimized context that may be sent to an external provider.

        The child name, child id, assessment ids and all identifiers are
        dropped. Only non-identifying age in months, concern levels/percentages,
        domain results and coverage remain. No conversation text is included -
        only the single current parent message is ever sent to the provider.
        """

        if not context:
            return {}

        age = context.get("current_age_months")
        safe: dict[str, Any] = {
            "assessment_history_count": context.get("assessment_history_count", 0),
            "current_age_months": age if age is not None and age <= MAX_SUPPORTED_MONTHS else None,
        }

        latest = context.get("latest_assessment") or {}
        if latest:
            safe["latest_assessment"] = {
                "age_at_assessment": latest.get("age_at_assessment"),
                "concern_level": latest.get("concern", {}).get("level"),
                "concern_percentage": latest.get("concern", {}).get("percentage"),
                "domain_results": latest.get("domain_results"),
                "response_coverage_percentage": latest.get(
                    "response_coverage_percentage"
                ),
            }

        history = []
        for row in context.get("assessment_history") or []:
            metadata = row.get("assessment_metadata")
            history.append(
                {
                    "age_months": row.get("total_months"),
                    "concern_level": row.get("concern_level"),
                    "concern_percentage": row.get("concern_percentage"),
                    "response_coverage_percentage": (
                        metadata.get("response_coverage_percentage")
                        if isinstance(metadata, dict)
                        else None
                    ),
                }
            )
        if history:
            safe["assessment_history"] = history

        return safe
