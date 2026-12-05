"""Assessment service.

Questionnaire retrieval and assessment submission both use
``get_child_questionnaire`` and the shared eligibility helper, so the set of
questions shown to a parent is exactly the set accepted on submission.

Age-change behaviour: submission recalculates the child's age from the stored
date of birth. If the child has moved into a different age group between
retrieval and submission, answers for questions that are no longer eligible are
rejected with a 422 response asking the parent to reload the questionnaire.
Scoring is never performed against a mixed or stale question set.
"""

from datetime import date
from typing import Any

from app.config import settings
from app.modules.assessment.age_calculator import calculate_child_age
from app.modules.assessment.drafts import (
    DRAFT_STATUS_ACTIVE,
    DRAFT_STATUS_COMPLETED,
    DRAFT_STATUS_DISCARDED,
    AssessmentNotFoundError,
    DraftConflictError,
    DraftNotFoundError,
    DraftOutdatedError,
    build_resume_view,
    compute_progress,
    questionnaire_fingerprint,
    questionnaire_question_ids,
    utc_now_iso,
    validate_draft_answers,
)
from app.modules.assessment.age_groups import SCORED_ASSESSMENT_MIN_MONTHS
from app.modules.assessment.eligibility import (
    filter_eligible_questions,
    get_developmental_questions,
)
from app.modules.assessment.followups import (
    build_follow_up_review,
    detect_confirmation_patterns,
    validate_follow_up_responses,
)
from app.modules.assessment.guidance import (
    generate_assessment_guidance,
    generate_unavailable_assessment_guidance,
)
from app.modules.assessment.i18n.languages import normalize_language
from app.modules.assessment.i18n.localize import (
    localize_age_result,
    localize_assessment_details,
    localize_assessment_result,
    localize_follow_up_review,
    localize_history_row,
    localize_questionnaire,
)
from app.modules.assessment.scoring import calculate_assessment_score
from app.modules.children.service import get_parent_supabase_client
from app.supabase_client import get_service_supabase_client


def get_child_for_assessment(
    access_token: str,
    child_id: str,
) -> dict[str, Any]:

    client = get_parent_supabase_client(access_token)

    response = (
        client.table("children")
        .select("id, date_of_birth")
        .eq("id", child_id)
        .limit(1)
        .execute()
    )

    if not response.data:
        raise ValueError(
            "Child not found or you do not have permission to access this child."
        )

    return response.data[0]


def get_child_questionnaire(
    access_token: str,
    child_id: str,
    language: str = "en",
) -> dict[str, Any]:

    client = get_parent_supabase_client(access_token)

    child = get_child_for_assessment(access_token, child_id)

    dob = date.fromisoformat(child["date_of_birth"])
    age_data = calculate_child_age(dob)

    total_months = age_data["total_months"]

    # Fetch active questions once, then apply the shared eligibility rules in
    # Python. This keeps nullable min/max/display_from fields explicit and
    # avoids PostgREST excluding rows whose nullable bounds are null.
    questions_response = (
        client.table("assessment_questions")
        .select("*")
        .eq("is_active", True)
        .order("sort_order")
        .execute()
    )

    questions = filter_eligible_questions(
        questions_response.data,
        total_months,
    )

    developmental_questions = get_developmental_questions(questions)

    warnings: list[str] = []

    if not questions:
        warnings.append(
            "No active assessment questions are currently eligible for this "
            "child's age."
        )
    elif not developmental_questions:
        warnings.append(
            "The eligible questionnaire contains no developmental questions, "
            "so an assessment cannot be scored."
        )

    options_response = (
        client.table("assessment_answer_options")
        .select("*")
        .eq("is_active", True)
        .execute()
    )

    # Scored assessment is only offered when at least one developmental
    # question is eligible. Below 2 months the live questionnaire has none,
    # and no questions are invented to fill the gap.
    assessment_available = bool(developmental_questions)
    assessment_unavailable_reason = None
    assessment_guidance = None

    if not assessment_available:
        if total_months < SCORED_ASSESSMENT_MIN_MONTHS:
            assessment_unavailable_reason = (
                "Scored developmental assessment becomes available at "
                f"{SCORED_ASSESSMENT_MIN_MONTHS} months of age. General "
                "developmental guidance is provided in the meantime."
            )
        else:
            assessment_unavailable_reason = (
                "No developmental assessment questions are currently "
                "eligible for this child's age."
            )

        assessment_guidance = generate_unavailable_assessment_guidance(
            total_months
        )

    result = {
        "child_id": child["id"],
        "age": age_data,
        "questions": questions,
        "total_questions": len(questions),
        "eligible_developmental_questions": len(developmental_questions),
        "assessment_available": assessment_available,
        "assessment_unavailable_reason": assessment_unavailable_reason,
        "answer_options": options_response.data,
        "guidance": assessment_guidance,
        "warnings": warnings,
    }

    return localize_questionnaire(result, language)


def build_assessment_metadata(result: dict[str, Any]) -> dict[str, Any]:
    """Return the reliability metadata persisted with an assessment.

    Reliability fields come from the scoring layer and must exist. Follow-up
    audit fields are optional so previous result shapes remain persistable;
    when absent they are stored as null or empty, never invented.
    """

    return {
        "eligible_developmental_questions": result[
            "eligible_developmental_questions"
        ],
        "response_coverage_percentage": result[
            "response_coverage_percentage"
        ],
        "information_status": result["information_status"],
        "domain_coverage": result["domain_coverage"],
        "warnings": result["warnings"],
        "original_answers": result.get("original_answers"),
        "confirmed_answers": result.get("confirmed_answers"),
        "clarifications": result.get("clarifications", []),
        "response_patterns": result.get("response_patterns", []),
        "draft_id": result.get("draft_id"),
    }


def get_follow_up_review(
    access_token: str,
    child_id: str,
    answers: dict[str, str],
    language: str = "en",
) -> dict[str, Any]:
    """Return follow-up questions and proactive clarification rules.

    Uses the same questionnaire and eligibility path as submission, so child
    ownership and age eligibility cannot diverge between endpoints.
    """

    questionnaire = get_child_questionnaire(access_token, child_id)

    review: dict[str, Any] = {
        "child_id": child_id,
        "age": questionnaire["age"],
        "assessment_available": questionnaire["assessment_available"],
        "assessment_unavailable_reason": questionnaire[
            "assessment_unavailable_reason"
        ],
        "guidance": questionnaire["guidance"],
        "warnings": questionnaire["warnings"],
    }

    if not questionnaire["assessment_available"]:
        review.update(
            {
                "age_group": questionnaire["age"]["age_group"],
                "eligible_developmental_questions": 0,
                "counted_answers": 0,
                "response_coverage_percentage": 0.0,
                "information_status": "unavailable",
                "requires_more_information": False,
                "unresolved_question_ids": [],
                "follow_ups": [],
                "total_follow_ups": 0,
                "max_follow_ups_per_question": 1,
                "proactive_clarifications": [],
                "domain_coverage": {},
            }
        )
        return review

    review.update(
        build_follow_up_review(
            questions=questionnaire["questions"],
            answers=answers,
            age_group=questionnaire["age"]["age_group"],
            min_scored_answers=settings.ASSESSMENT_MIN_SCORED_ANSWERS,
            min_response_coverage_percentage=(
                settings.ASSESSMENT_MIN_RESPONSE_COVERAGE_PERCENTAGE
            ),
        )
    )

    return review


def _get_trusted_history_client(
    access_token: str,
    parent_id: str,
    child_id: str,
):
    """Return the server-only client allowed to write assessment history.

    Two independent checks run before the privileged write:

    1. The parent JWT must be able to read the child through RLS. This proves
       the bearer token belongs to a parent who owns the child.
    2. A server-side read confirms that the stored ``children.parent_id``
       equals the parent identity taken from the verified authentication
       context. The row is inserted with that stored identity only; a value
       supplied by a request body is never trusted.
    """

    get_child_for_assessment(access_token, child_id)

    client = get_service_supabase_client()

    response = (
        client.table("children")
        .select("id, parent_id")
        .eq("id", child_id)
        .limit(1)
        .execute()
    )

    if not response.data:
        raise ValueError(
            "Child not found or you do not have permission to access this child."
        )

    if str(response.data[0].get("parent_id")) != str(parent_id):
        raise ValueError(
            "Child not found or you do not have permission to access this child."
        )

    return client


def save_assessment_history(
    access_token: str,
    parent_id: str,
    child_id: str,
    answers: dict[str, str],
    result: dict[str, Any],
) -> dict[str, Any]:
    """Persist a scored assessment with the server-only database client.

    Authenticated parents are read-only on ``assessment_history``, so a
    completed result can only be produced by this scoring path. Scores are
    never recomputed here; the values come from the result just calculated.
    """

    client = _get_trusted_history_client(access_token, parent_id, child_id)

    age = result["age"]

    # Reliability fields are persisted in a single JSONB column so history
    # reloads do not lose coverage or warning information.
    history_data = {
        "child_id": child_id,
        "parent_id": str(parent_id),
        "age_years": age["age_years"],
        "age_months": age["age_months"],
        "total_months": age["total_months"],
        "age_group": age["age_group"],
        "answers": result.get("confirmed_answers", answers),
        "concern_level": result["concern_level"],
        "concern_percentage": result["concern_percentage"],
        "total_score": result["total_score"],
        "maximum_score": result["maximum_score"],
        "counted_answers": result["counted_answers"],
        "not_sure_answers": result["not_sure_answers"],
        "domains": result["domains"],
        "main_domains": result["main_domains"],
        "parent_concerns": result["parent_concerns"],
        "disclaimer": result["disclaimer"],
        "guidance": result["guidance"],
        "assessment_metadata": build_assessment_metadata(result),
    }

    if result.get("draft_id") is not None:
        history_data["draft_id"] = result["draft_id"]

    response = (
        client.table("assessment_history")
        .insert(history_data)
        .execute()
    )

    if not response.data:
        raise ValueError("Assessment history could not be saved.")

    return response.data[0]


def get_assessment_history(
    access_token: str,
    child_id: str,
) -> list[dict[str, Any]]:
    rows, _ = get_assessment_history_page(access_token, child_id)
    return rows


def get_assessment_history_page(
    access_token: str, child_id: str, limit: int | None = None
) -> tuple[list[dict[str, Any]], int | None]:
    """Read owned rows newest first, with the full count for bounded reads."""

    client = get_parent_supabase_client(access_token)

    get_child_for_assessment(access_token, child_id)

    table = client.table("assessment_history")
    query = table.select("*", count="exact") if limit is not None else table.select("*")
    query = query.eq("child_id", child_id).order("created_at", desc=True)
    if limit is not None:
        query = query.limit(limit)
    response = query.execute()

    # Historical rows predate assessment_metadata and keep it NULL. The key is
    # normalised to None for a stable response shape; nothing is fabricated.
    rows = response.data or []

    for row in rows:
        row.setdefault("assessment_metadata", None)

    return rows, getattr(response, "count", None)


def _fetch_draft(client, draft_id: str) -> dict[str, Any]:
    response = (
        client.table("assessment_drafts")
        .select("*")
        .eq("id", draft_id)
        .limit(1)
        .execute()
    )

    if not response.data:
        raise DraftNotFoundError(
            "Draft not found or you do not have permission to access it."
        )

    return response.data[0]


def _fetch_active_draft(
    client,
    child_id: str,
) -> dict[str, Any] | None:
    response = (
        client.table("assessment_drafts")
        .select("*")
        .eq("child_id", child_id)
        .eq("status", DRAFT_STATUS_ACTIVE)
        .limit(1)
        .execute()
    )

    return response.data[0] if response.data else None


def _draft_payload(
    access_token: str,
    child_id: str,
    answers: dict[str, str],
    confirmed_answers: dict[str, str] | None,
    clarifications: list[dict[str, Any]],
    current_question_id: str | None,
) -> tuple[dict[str, Any], dict[str, Any]]:
    questionnaire = get_child_questionnaire(access_token, child_id)

    if not questionnaire["assessment_available"]:
        raise ValueError(
            questionnaire["assessment_unavailable_reason"]
            or "Scored assessment is not available for this child's age."
        )

    questions = questionnaire["questions"]

    validate_draft_answers(
        questions=questions,
        answers=answers,
        confirmed_answers=confirmed_answers,
        clarifications=clarifications,
        current_question_id=current_question_id,
    )

    age = questionnaire["age"]

    payload = {
        "original_answers": dict(answers),
        "confirmed_answers": dict(confirmed_answers or {}),
        "follow_up_responses": [dict(item) for item in clarifications],
        "current_question_id": current_question_id,
        "progress": compute_progress(questions, answers),
        "age_group": age["age_group"],
        "total_months": age["total_months"],
        "questionnaire_fingerprint": questionnaire_fingerprint(questions),
        "questionnaire_question_ids": questionnaire_question_ids(questions),
    }

    return payload, questionnaire


def create_assessment_draft(
    access_token: str,
    parent_id: str,
    child_id: str,
    answers: dict[str, str],
    confirmed_answers: dict[str, str] | None = None,
    clarifications: list[dict[str, Any]] | None = None,
    current_question_id: str | None = None,
) -> dict[str, Any]:
    """Create an incomplete draft. Never scores or writes history."""

    clarifications = clarifications or []

    payload, _ = _draft_payload(
        access_token=access_token,
        child_id=child_id,
        answers=answers,
        confirmed_answers=confirmed_answers,
        clarifications=clarifications,
        current_question_id=current_question_id,
    )

    client = get_parent_supabase_client(access_token)

    if _fetch_active_draft(client, child_id) is not None:
        raise DraftConflictError(
            "An active draft already exists for this child. Update the "
            "existing draft instead of creating a duplicate."
        )

    now = utc_now_iso()

    draft_data = {
        "child_id": child_id,
        "parent_id": parent_id,
        "status": DRAFT_STATUS_ACTIVE,
        "created_at": now,
        "updated_at": now,
        **payload,
    }

    response = (
        client.table("assessment_drafts")
        .insert(draft_data)
        .execute()
    )

    if not response.data:
        raise ValueError("Assessment draft could not be saved.")

    return response.data[0]


def update_assessment_draft(
    access_token: str,
    draft_id: str,
    answers: dict[str, str],
    confirmed_answers: dict[str, str] | None = None,
    clarifications: list[dict[str, Any]] | None = None,
    current_question_id: str | None = None,
) -> dict[str, Any]:
    """Update an active draft, rejecting an outdated questionnaire/age."""

    clarifications = clarifications or []
    client = get_parent_supabase_client(access_token)
    draft = _fetch_draft(client, draft_id)

    if draft.get("status") != DRAFT_STATUS_ACTIVE:
        raise DraftConflictError(
            "Only an active draft can be updated. This draft is "
            f"{draft.get('status')}."
        )

    child_id = draft["child_id"]
    get_child_for_assessment(access_token, child_id)

    questionnaire = get_child_questionnaire(access_token, child_id)
    resume = build_resume_view(
        draft=draft,
        questions=questionnaire["questions"],
        age=questionnaire["age"],
    )

    if resume["age_group_changed"] or resume["questionnaire_changed"]:
        raise DraftOutdatedError(
            "The child's age group or eligible questionnaire changed. Review "
            "or restart the draft before saving new answers.",
            resume,
        )

    payload, _ = _draft_payload(
        access_token=access_token,
        child_id=child_id,
        answers=answers,
        confirmed_answers=confirmed_answers,
        clarifications=clarifications,
        current_question_id=current_question_id,
    )

    payload["updated_at"] = utc_now_iso()

    response = (
        client.table("assessment_drafts")
        .update(payload)
        .eq("id", draft_id)
        .eq("status", DRAFT_STATUS_ACTIVE)
        .execute()
    )

    if not response.data:
        raise DraftNotFoundError(
            "Draft not found or you do not have permission to access it."
        )

    return response.data[0]


def get_active_assessment_draft(
    access_token: str,
    child_id: str,
) -> dict[str, Any]:
    """Return the active draft with a non-destructive resume analysis."""

    client = get_parent_supabase_client(access_token)
    draft = _fetch_active_draft(client, child_id)

    if draft is None:
        raise DraftNotFoundError(
            "No active assessment draft exists for this child."
        )

    questionnaire = get_child_questionnaire(access_token, child_id)
    resume = build_resume_view(
        draft=draft,
        questions=questionnaire["questions"],
        age=questionnaire["age"],
    )

    warnings = list(questionnaire["warnings"])

    if resume["requires_restart"]:
        warnings.append(
            "The saved draft has no answers that are eligible for the "
            "current questionnaire. Review the draft and restart, or discard it."
        )
    elif resume["requires_review"]:
        warnings.append(
            "The saved draft was created for a different age group or "
            "questionnaire. Review the separated valid and invalid answers "
            "before continuing."
        )

    return {
        "draft": draft,
        "resume": resume,
        "age": questionnaire["age"],
        "assessment_available": questionnaire["assessment_available"],
        "assessment_unavailable_reason": questionnaire[
            "assessment_unavailable_reason"
        ],
        "warnings": warnings,
    }


def discard_assessment_draft(
    access_token: str,
    draft_id: str,
) -> dict[str, Any]:
    client = get_parent_supabase_client(access_token)
    draft = _fetch_draft(client, draft_id)

    get_child_for_assessment(access_token, draft["child_id"])

    if draft.get("status") != DRAFT_STATUS_ACTIVE:
        raise DraftConflictError(
            "Only an active draft can be discarded."
        )

    now = utc_now_iso()

    response = (
        client.table("assessment_drafts")
        .update(
            {
                "status": DRAFT_STATUS_DISCARDED,
                "discarded_at": now,
                "updated_at": now,
            }
        )
        .eq("id", draft_id)
        .eq("status", DRAFT_STATUS_ACTIVE)
        .execute()
    )

    if not response.data:
        raise DraftNotFoundError(
            "Draft not found or you do not have permission to access it."
        )

    return response.data[0]


def complete_assessment_draft(
    access_token: str,
    draft_id: str,
    assessment_id: str,
) -> dict[str, Any]:
    """Mark the draft completed only after history was saved."""

    client = get_parent_supabase_client(access_token)
    draft = _fetch_draft(client, draft_id)
    get_child_for_assessment(access_token, draft["child_id"])

    if draft.get("status") == DRAFT_STATUS_COMPLETED:
        existing_id = draft.get("completed_assessment_id")
        if existing_id == assessment_id:
            return draft
        raise DraftConflictError("The draft is already completed.")

    if draft.get("status") != DRAFT_STATUS_ACTIVE:
        raise DraftConflictError(
            "The draft cannot be completed because it is not active."
        )

    now = utc_now_iso()

    response = (
        client.table("assessment_drafts")
        .update(
            {
                "status": DRAFT_STATUS_COMPLETED,
                "completed_at": now,
                "completed_assessment_id": assessment_id,
                "updated_at": now,
            }
        )
        .eq("id", draft_id)
        .eq("status", DRAFT_STATUS_ACTIVE)
        .execute()
    )

    if not response.data:
        raise DraftConflictError(
            "The draft could not be completed; it may have changed."
        )

    return response.data[0]


def _normalise_metadata(value: Any) -> dict[str, Any] | None:
    if isinstance(value, dict):
        return value
    if isinstance(value, str):
        import json

        try:
            parsed = json.loads(value)
        except (TypeError, ValueError):
            return None
        return parsed if isinstance(parsed, dict) else None
    return None


def get_assessment_details(
    access_token: str,
    assessment_id: str,
) -> dict[str, Any]:
    """Return one completed assessment without fabricating legacy fields."""

    client = get_parent_supabase_client(access_token)

    response = (
        client.table("assessment_history")
        .select("*")
        .eq("id", assessment_id)
        .limit(1)
        .execute()
    )

    if not response.data:
        raise AssessmentNotFoundError(
            "Assessment not found or you do not have permission to access it."
        )

    row = response.data[0]
    get_child_for_assessment(access_token, row["child_id"])

    metadata = _normalise_metadata(row.get("assessment_metadata"))
    guidance = row.get("guidance") or None

    if metadata is not None:
        original_answers = metadata.get("original_answers")
        confirmed_answers = metadata.get("confirmed_answers")
        follow_up_responses = metadata.get("clarifications")
        response_coverage = metadata.get("response_coverage_percentage")
        information_status = metadata.get("information_status")
        warnings = metadata.get("warnings")
        domain_coverage = metadata.get("domain_coverage")
    else:
        # Historical rows have no metadata. The stored answers column is the
        # real scored answer set, so it may be returned as confirmed answers.
        # Original answers, clarifications and coverage are genuinely unknown.
        original_answers = None
        confirmed_answers = row.get("answers")
        follow_up_responses = None
        response_coverage = None
        information_status = None
        warnings = None
        domain_coverage = None

    age_at_assessment = {
        "age_years": row.get("age_years"),
        "age_months": row.get("age_months"),
        "total_months": row.get("total_months"),
        "age_group": row.get("age_group"),
    }

    activities = None
    if isinstance(guidance, dict):
        activities = guidance.get("age_guidance")

    return {
        "assessment_id": row.get("id"),
        "child_id": row.get("child_id"),
        "assessment_date": row.get("created_at"),
        "age_at_assessment": age_at_assessment,
        "original_answers": original_answers,
        "confirmed_answers": confirmed_answers,
        "follow_up_responses": follow_up_responses,
        "concern": {
            "level": row.get("concern_level"),
            "percentage": row.get("concern_percentage"),
            "status": (
                "insufficient_information"
                if row.get("concern_level") == "insufficient_information"
                else "complete"
            ),
        },
        "total_score": row.get("total_score"),
        "maximum_score": row.get("maximum_score"),
        "counted_answers": row.get("counted_answers"),
        "not_sure_answers": row.get("not_sure_answers"),
        "domain_results": row.get("main_domains") or row.get("domains"),
        "domains": row.get("domains"),
        "response_coverage_percentage": response_coverage,
        "information_status": information_status,
        "domain_coverage": domain_coverage,
        "warnings": warnings,
        "guidance": guidance,
        "age_based_activities": activities,
        "parent_concerns": row.get("parent_concerns"),
        "medical_disclaimer": row.get("disclaimer"),
        "metadata_available": metadata is not None,
    }


def calculate_child_assessment(
    access_token: str,
    child_id: str,
    answers: dict[str, str],
    clarifications: list[dict[str, Any]] | None = None,
    confirmed_answers: dict[str, str] | None = None,
) -> dict[str, Any]:

    client = get_parent_supabase_client(access_token)

    questionnaire = get_child_questionnaire(
        access_token,
        child_id,
    )

    questions = questionnaire["questions"]

    if not questions:
        raise ValueError(
            "Scored assessment is not available because no developmental "
            "questions are eligible for this child's age. Scored assessment "
            f"becomes available at {SCORED_ASSESSMENT_MIN_MONTHS} months of "
            "age."
        )

    developmental_questions = get_developmental_questions(questions)
    developmental_ids = [
        question["id"]
        for question in developmental_questions
    ]

    if not developmental_ids:
        raise ValueError(
            "Scored assessment is not available because no developmental "
            "questions are eligible for this child's age. Scored assessment "
            f"becomes available at {SCORED_ASSESSMENT_MIN_MONTHS} months of "
            "age."
        )

    clarifications = clarifications or []
    validate_follow_up_responses(questions, answers, clarifications)

    # Only explicitly confirmed answers are scored. A clarification response
    # is never mapped onto a scored value automatically.
    final_answers = (
        confirmed_answers if confirmed_answers is not None else answers
    )

    rules_response = (
        client.table("assessment_question_scoring")
        .select("*")
        .in_("question_id", developmental_ids)
        .execute()
    )

    result = calculate_assessment_score(
        questions=questions,
        scoring_rules=rules_response.data,
        answer_options=questionnaire["answer_options"],
        answers=final_answers,
        min_scored_answers=settings.ASSESSMENT_MIN_SCORED_ANSWERS,
        min_response_coverage_percentage=(
            settings.ASSESSMENT_MIN_RESPONSE_COVERAGE_PERCENTAGE
        ),
    )

    result["child_id"] = child_id
    result["age"] = questionnaire["age"]
    result["assessment_available"] = True
    result["assessment_unavailable_reason"] = None
    result["original_answers"] = dict(answers)
    result["confirmed_answers"] = dict(final_answers)
    result["clarifications"] = [dict(item) for item in clarifications]
    result["response_patterns"] = detect_confirmation_patterns(
        answers,
        final_answers,
        clarifications,
    )

    for pattern in result["response_patterns"]:
        result["warnings"].append(pattern["reason"])

    result["guidance"] = generate_assessment_guidance(result)

    return result


def _is_duplicate_draft_history_error(error: Exception) -> bool:
    """Detect the unique violation from assessment_history.draft_id."""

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
        "draft_id" in text
        or "assessment_history_draft_id_key" in text
        or "assessment_history" in text
    )


def _complete_draft_idempotently(
    access_token: str,
    client,
    draft_id: str,
    assessment_id: str,
) -> None:
    """Complete an active draft, tolerating a simultaneous retry."""

    current = _fetch_draft(client, draft_id)

    if (
        current.get("status") == DRAFT_STATUS_COMPLETED
        and current.get("completed_assessment_id") == assessment_id
    ):
        return

    if current.get("status") != DRAFT_STATUS_ACTIVE:
        raise DraftConflictError(
            "The draft is not active and is not linked to this assessment."
        )

    try:
        complete_assessment_draft(access_token, draft_id, assessment_id)
    except DraftConflictError:
        refreshed = _fetch_draft(client, draft_id)
        if not (
            refreshed.get("status") == DRAFT_STATUS_COMPLETED
            and refreshed.get("completed_assessment_id") == assessment_id
        ):
            raise


def _history_for_draft(
    client,
    draft_id: str,
) -> dict[str, Any] | None:
    response = (
        client.table("assessment_history")
        .select("*")
        .eq("draft_id", draft_id)
        .limit(1)
        .execute()
    )

    return response.data[0] if response.data else None


def submit_child_assessment(
    access_token: str,
    parent_id: str,
    child_id: str,
    answers: dict[str, str],
    clarifications: list[dict[str, Any]] | None = None,
    confirmed_answers: dict[str, str] | None = None,
    draft_id: str | None = None,
) -> dict[str, Any]:
    """Submit a final assessment, completing a draft idempotently.

    A retry for an already-submitted draft returns the stored assessment
    instead of inserting a second history row. The unique index on
    assessment_history.draft_id is the database backstop for this rule.
    """

    clarifications = clarifications or []
    client = get_parent_supabase_client(access_token)

    if draft_id is not None:
        draft = _fetch_draft(client, draft_id)

        if draft["child_id"] != child_id:
            raise ValueError(
                "The draft does not belong to the submitted child."
            )

        get_child_for_assessment(access_token, child_id)

        if draft.get("status") == DRAFT_STATUS_COMPLETED:
            assessment_id = draft.get("completed_assessment_id")
            if assessment_id is None:
                stored = _history_for_draft(client, draft_id)
                assessment_id = stored.get("id") if stored else None

            if assessment_id is None:
                raise DraftConflictError(
                    "The draft is already completed but its assessment could "
                    "not be found."
                )

            return {
                "duplicate_submission": True,
                "assessment": get_assessment_details(
                    access_token,
                    assessment_id,
                ),
                "result": None,
            }

        if draft.get("status") != DRAFT_STATUS_ACTIVE:
            raise DraftConflictError(
                f"Draft status is {draft.get('status')}; it cannot be submitted."
            )

        # Recovery path for a retry that follows a history insert but precedes
        # the draft being marked completed.
        existing = _history_for_draft(client, draft_id)
        if existing is not None:
            complete_assessment_draft(
                access_token,
                draft_id,
                existing["id"],
            )
            return {
                "duplicate_submission": True,
                "assessment": get_assessment_details(
                    access_token,
                    existing["id"],
                ),
                "result": None,
            }

        # A draft created for an older age group or questionnaire must be
        # reviewed/restarted; it cannot be submitted against the new set.
        questionnaire = get_child_questionnaire(access_token, child_id)
        resume = build_resume_view(
            draft=draft,
            questions=questionnaire["questions"],
            age=questionnaire["age"],
        )

        if resume["age_group_changed"] or resume["questionnaire_changed"]:
            raise DraftOutdatedError(
                "The draft is outdated. Review or restart it before final "
                "submission; it cannot bypass the current eligibility rules.",
                resume,
            )

    result = calculate_child_assessment(
        access_token=access_token,
        child_id=child_id,
        answers=answers,
        clarifications=clarifications,
        confirmed_answers=confirmed_answers,
    )

    if draft_id is not None:
        result["draft_id"] = draft_id

    try:
        saved = save_assessment_history(
            access_token=access_token,
            parent_id=parent_id,
            child_id=child_id,
            answers=answers,
            result=result,
        )
    except Exception as error:
        if draft_id is None or not _is_duplicate_draft_history_error(error):
            raise

        # A concurrent retry won the unique index race. Return its row and
        # finish the draft transition idempotently.
        existing = _history_for_draft(client, draft_id)
        if existing is None:
            existing = _history_for_draft(client, draft_id)

        if existing is None:
            raise DraftConflictError(
                "This draft was submitted concurrently, but the stored "
                "assessment could not be retrieved. Retry the request."
            ) from error

        try:
            _complete_draft_idempotently(
                access_token,
                client,
                draft_id,
                existing["id"],
            )
        except DraftConflictError as conflict:
            raise DraftConflictError(
                "The draft changed while its submission was being saved."
            ) from conflict

        return {
            "duplicate_submission": True,
            "assessment": get_assessment_details(access_token, existing["id"]),
            "result": None,
        }

    result["assessment_id"] = saved["id"]
    result["duplicate_submission"] = False

    if draft_id is not None:
        _complete_draft_idempotently(
            access_token,
            client,
            draft_id,
            saved["id"],
        )
        result["draft_completed"] = True

    return {
        "duplicate_submission": False,
        "assessment": None,
        "result": result,
    }
