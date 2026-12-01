"""Eligibility rules for assessment questions.

A question is eligible for a child when all of the following hold:

* it is active (``is_active`` is true; a missing value is treated as active),
* ``min_age_months`` is null or ``<= total_months``,
* ``max_age_months`` is null or ``>= total_months``,
* ``display_from_months`` is null or ``<= total_months``.

Nullable handling is intentional and documented here:

* ``min_age_months`` null means no lower bound.
* ``max_age_months`` null means no upper bound.
* ``display_from_months`` null means the question has no display delay and is
  eligible from its age-group lower bound.

The database query only fetches active questions; this module is the shared
gate used by both questionnaire retrieval and assessment submission so the two
paths cannot disagree.
"""

from typing import Any


def _as_int_or_none(value: Any) -> int | None:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, float) and value.is_integer():
        return int(value)
    if isinstance(value, str) and value.strip().lstrip("-").isdigit():
        return int(value.strip())
    return None


def is_question_eligible(question: dict[str, Any], total_months: int) -> bool:
    """Return whether a question may be shown for ``total_months``."""

    if question.get("is_active") is False:
        return False

    min_age = _as_int_or_none(question.get("min_age_months"))
    max_age = _as_int_or_none(question.get("max_age_months"))
    display_from = _as_int_or_none(question.get("display_from_months"))

    if min_age is not None and total_months < min_age:
        return False

    if max_age is not None and total_months > max_age:
        return False

    if display_from is not None and total_months < display_from:
        return False

    return True


def filter_eligible_questions(
    questions: list[dict[str, Any]],
    total_months: int,
) -> list[dict[str, Any]]:
    """Filter questions while preserving the incoming (sort_order) order."""

    return [
        question
        for question in questions
        if is_question_eligible(question, total_months)
    ]


def get_developmental_questions(
    questions: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    return [
        question
        for question in questions
        if question.get("question_type") == "developmental"
    ]


def get_parent_concern_questions(
    questions: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    return [
        question
        for question in questions
        if question.get("question_type") == "parent_concern"
    ]
