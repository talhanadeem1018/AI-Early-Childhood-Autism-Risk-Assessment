"""Draft and resume rules for Module 1 assessments.

Drafts are deliberately separate from scoring. Saving a draft never creates an
assessment_history record and never assigns a concern level. The draft stores
the original answers, explicit confirmations, follow-up responses and the
questionnaire fingerprint so an outdated draft can be detected safely.

No answer is discarded silently: resume analysis separates currently eligible
answers from answers that are no longer valid and returns both.
"""

import hashlib
import json
from datetime import datetime, timezone
from typing import Any

from app.modules.assessment.followups import (
    NOT_SURE,
    validate_follow_up_responses,
    validate_review_answers,
)

DRAFT_STATUS_ACTIVE = "active"
DRAFT_STATUS_COMPLETED = "completed"
DRAFT_STATUS_DISCARDED = "discarded"

DRAFT_STATUSES = (
    DRAFT_STATUS_ACTIVE,
    DRAFT_STATUS_COMPLETED,
    DRAFT_STATUS_DISCARDED,
)


class DraftConflictError(ValueError):
    """An active draft already exists, or the requested draft is not active."""


class DraftOutdatedError(ValueError):
    """The draft belongs to an older age group or questionnaire."""

    def __init__(self, message: str, details: dict[str, Any]):
        super().__init__(message)
        self.details = details


class DraftNotFoundError(LookupError):
    """No draft was found that the current parent may access."""


class AssessmentNotFoundError(LookupError):
    """No completed assessment was found that the current parent may access."""


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def questionnaire_fingerprint(questions: list[dict[str, Any]]) -> str:
    """Return a stable fingerprint of the eligible questionnaire structure.

    Only structural fields are hashed, so unrelated presentation changes do
    not invalidate a draft. Order, bounds, type and domain changes do.
    """

    payload = [
        {
            "id": question.get("id"),
            "sort_order": question.get("sort_order"),
            "min_age_months": question.get("min_age_months"),
            "max_age_months": question.get("max_age_months"),
            "display_from_months": question.get("display_from_months"),
            "question_type": question.get("question_type"),
            "domain": question.get("domain"),
        }
        for question in sorted(
            questions,
            key=lambda item: (
                item.get("sort_order") if item.get("sort_order") is not None else 0,
                str(item.get("id")),
            ),
        )
    ]

    encoded = json.dumps(
        payload,
        sort_keys=True,
        separators=(",", ":"),
        default=str,
    ).encode("utf-8")

    return hashlib.sha256(encoded).hexdigest()


def questionnaire_question_ids(questions: list[dict[str, Any]]) -> list[str]:
    return [question["id"] for question in questions]


def compute_progress(
    questions: list[dict[str, Any]],
    answers: dict[str, str],
) -> dict[str, Any]:
    total = len(questions)
    answered_ids = [question["id"] for question in questions if question["id"] in answers]

    not_sure_ids = [
        question["id"]
        for question in questions
        if answers.get(question["id"]) == NOT_SURE
    ]

    remaining_ids = [
        question["id"]
        for question in questions
        if question["id"] not in answers
    ]

    return {
        "answered_questions": len(answered_ids),
        "total_questions": total,
        "percentage": (
            round(len(answered_ids) / total * 100, 2) if total else 0.0
        ),
        "remaining_question_ids": remaining_ids,
        "not_sure_question_ids": not_sure_ids,
        "is_complete": total > 0 and len(answered_ids) == total,
    }


def validate_draft_answers(
    questions: list[dict[str, Any]],
    answers: dict[str, str],
    confirmed_answers: dict[str, str] | None,
    clarifications: list[dict[str, Any]],
    current_question_id: str | None,
) -> None:
    """Validate a draft without scoring it."""

    validate_review_answers(questions, answers)

    if confirmed_answers is not None:
        confirmed_ids = set(confirmed_answers)

        if not confirmed_ids.issubset(set(answers)):
            raise ValueError(
                "Confirmed answers must reference questions present in the "
                "draft answers."
            )

        validate_review_answers(questions, confirmed_answers)

    validate_follow_up_responses(questions, answers, clarifications)

    if current_question_id is not None:
        eligible_ids = {question["id"] for question in questions}
        if current_question_id not in eligible_ids:
            raise ValueError(
                "current_question_id is not eligible for this child: "
                f"{current_question_id}."
            )


def build_resume_view(
    draft: dict[str, Any],
    questions: list[dict[str, Any]],
    age: dict[str, Any],
) -> dict[str, Any]:
    """Compare a saved draft with the current questionnaire and age.

    Returns both valid and invalid saved answers. Invalid data stays in the
    stored draft; it is never merged into the current questionnaire.
    """

    eligible_ids = {question["id"] for question in questions}
    current_fingerprint = questionnaire_fingerprint(questions)
    saved_fingerprint = draft.get("questionnaire_fingerprint")
    current_age_group = age.get("age_group")
    saved_age_group = draft.get("age_group")

    saved_answers = dict(draft.get("original_answers") or {})
    saved_confirmed = dict(draft.get("confirmed_answers") or {})
    saved_follow_ups = list(draft.get("follow_up_responses") or [])

    valid_answers = {
        question_id: value
        for question_id, value in saved_answers.items()
        if question_id in eligible_ids
    }
    invalid_answers = {
        question_id: value
        for question_id, value in saved_answers.items()
        if question_id not in eligible_ids
    }

    valid_confirmed = {
        question_id: value
        for question_id, value in saved_confirmed.items()
        if question_id in eligible_ids
    }
    invalid_confirmed = {
        question_id: value
        for question_id, value in saved_confirmed.items()
        if question_id not in eligible_ids
    }

    valid_follow_ups = []
    invalid_follow_ups = []

    for follow_up in saved_follow_ups:
        question_id = follow_up.get("question_id")
        still_valid = (
            question_id in eligible_ids
            and valid_answers.get(question_id) == NOT_SURE
        )
        if still_valid:
            valid_follow_ups.append(follow_up)
        else:
            invalid_follow_ups.append(follow_up)

    saved_question_ids = set(draft.get("questionnaire_question_ids") or [])
    current_question_ids = eligible_ids

    added_question_ids = sorted(current_question_ids - saved_question_ids)
    removed_question_ids = sorted(saved_question_ids - current_question_ids)

    age_group_changed = saved_age_group != current_age_group
    questionnaire_changed = saved_fingerprint != current_fingerprint

    if not questions:
        resume_status = "restart_required"
    elif not age_group_changed and not questionnaire_changed:
        resume_status = "current"
    elif valid_answers:
        resume_status = "needs_review"
    else:
        resume_status = "restart_required"

    current_question_id = draft.get("current_question_id")

    return {
        "resume_status": resume_status,
        "requires_review": resume_status in {"needs_review", "restart_required"},
        "requires_restart": resume_status == "restart_required",
        "age_group_changed": age_group_changed,
        "questionnaire_changed": questionnaire_changed,
        "saved_age_group": saved_age_group,
        "current_age_group": current_age_group,
        "saved_questionnaire_fingerprint": saved_fingerprint,
        "current_questionnaire_fingerprint": current_fingerprint,
        "valid_answers": valid_answers,
        "invalid_answers": invalid_answers,
        "valid_confirmed_answers": valid_confirmed,
        "invalid_confirmed_answers": invalid_confirmed,
        "valid_follow_up_responses": valid_follow_ups,
        "invalid_follow_up_responses": invalid_follow_ups,
        "added_question_ids": added_question_ids,
        "removed_question_ids": removed_question_ids,
        "current_question_id": (
            current_question_id if current_question_id in eligible_ids else None
        ),
        "current_question_valid": (
            current_question_id is None or current_question_id in eligible_ids
        ),
        "progress": compute_progress(questions, valid_answers),
    }
