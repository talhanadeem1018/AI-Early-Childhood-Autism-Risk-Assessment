"""Predefined, non-scoring follow-up and clarification rules for Module 1.

Design constraints
------------------
* Follow-ups are generic clarification prompts, not new clinical indicators.
  They ask what the parent has observed; they never diagnose and never map a
  response onto a scored answer.
* Only the original questionnaire questions are scored. A follow-up never
  increases the scoring denominator and never changes an answer by itself.
* At most one follow-up exists per question (stable ``follow_up_id``), so a
  clarification cannot spawn another clarification.
* Proactive patterns use transparent, structural rules (Not Sure answers,
  scoring coverage, domains with no scored answers). No cross-domain
  "contradiction" rules are defined, because different developmental
  abilities are not mutually exclusive.

Scoring policy remains the approved Module 1 policy: at least 3 scored
developmental answers and at least 50% response coverage before a concern
level is assigned.
"""

from typing import Any

from app.modules.assessment.domain_mapping import DOMAIN_GROUPS

NOT_SURE = "not_sure"
ALLOWED_ANSWER_VALUES = {"usually", "sometimes", "rarely", NOT_SURE}

FOLLOW_UP_RESPONSE_VALUES = (
    "observed_consistently",
    "observed_occasionally",
    "not_observed",
    "still_unsure",
)

FOLLOW_UP_RESPONSE_OPTIONS = (
    {
        "value": "observed_consistently",
        "label": "I have seen this consistently",
    },
    {
        "value": "observed_occasionally",
        "label": "I have seen this only occasionally",
    },
    {
        "value": "not_observed",
        "label": "I have not seen this",
    },
    {
        "value": "still_unsure",
        "label": "I am still not sure",
    },
)

_ALLOWED_RESPONSE_VALUES = set(FOLLOW_UP_RESPONSE_VALUES)


def follow_up_id_for(question_id: str) -> str:
    """Return the single stable follow-up ID for an original question."""

    return f"fu-{question_id}-not-sure"


def _age_phrase(age_group: str | None) -> str:
    if age_group in {"0-5 months", "6-11 months"}:
        return "For your baby"
    if age_group == "12-23 months":
        return "For your toddler"
    return "For your child"


def _domain_of(question: dict[str, Any]) -> str | None:
    return question.get("domain")


def _question_order(questions: list[dict[str, Any]]) -> dict[str, int]:
    return {question["id"]: index for index, question in enumerate(questions)}


def _domain_coverage(
    developmental_questions: list[dict[str, Any]],
    answers: dict[str, str],
) -> dict[str, dict[str, Any]]:
    coverage: dict[str, dict[str, Any]] = {}

    for question in developmental_questions:
        domain = _domain_of(question)
        if domain is None:
            continue

        entry = coverage.setdefault(
            domain,
            {"eligible_questions": 0, "counted_answers": 0, "not_sure_answers": 0},
        )
        entry["eligible_questions"] += 1

        answer = answers.get(question["id"])
        if answer == NOT_SURE:
            entry["not_sure_answers"] += 1
        elif answer is not None:
            entry["counted_answers"] += 1

    for domain, entry in coverage.items():
        eligible = entry["eligible_questions"]
        entry["coverage_percentage"] = (
            round(entry["counted_answers"] / eligible * 100, 2)
            if eligible
            else 0.0
        )
        entry["status"] = (
            "available"
            if entry["counted_answers"] > 0
            else "no_scored_answers"
        )

    return coverage


def validate_review_answers(
    questions: list[dict[str, Any]],
    answers: dict[str, str],
) -> None:
    """Reject unknown or age-ineligible question IDs in a draft answer set."""

    eligible_ids = {question["id"] for question in questions}
    unknown_ids = set(answers) - eligible_ids

    if unknown_ids:
        raise ValueError(
            "Answers contain unknown or age-ineligible question IDs: "
            + ", ".join(sorted(unknown_ids))
            + "."
        )

    invalid_values = {
        value for value in answers.values() if value not in ALLOWED_ANSWER_VALUES
    }

    if invalid_values:
        raise ValueError(
            "Answers contain invalid values: "
            + ", ".join(sorted(str(value) for value in invalid_values))
            + "."
        )


def validate_follow_up_responses(
    questions: list[dict[str, Any]],
    answers: dict[str, str],
    clarifications: list[dict[str, Any]],
) -> None:
    """Validate confirmations without ever turning them into answers.

    ``clarifications`` entries must reference an eligible original question
    that was answered Not Sure, use the exact predefined follow-up ID, and be
    sent at most once per question. Each entry either skips the clarification
    or records one predefined follow-up response.
    """

    eligible_ids = {question["id"] for question in questions}
    developmental_ids = {
        question["id"]
        for question in questions
        if question.get("question_type") == "developmental"
    }
    seen_question_ids: set[str] = set()

    for clarification in clarifications:
        question_id = clarification.get("question_id")
        follow_up_id = clarification.get("follow_up_id")
        response = clarification.get("response")
        skipped = bool(clarification.get("skipped"))

        if question_id not in eligible_ids:
            raise ValueError(
                "Clarifications contain an unknown or age-ineligible "
                f"question ID: {question_id}."
            )

        if question_id not in developmental_ids:
            raise ValueError(
                "Follow-ups are only available for developmental questions: "
                f"{question_id}."
            )

        if question_id in seen_question_ids:
            raise ValueError(
                "Only one follow-up response is allowed per question: "
                f"{question_id}."
            )
        seen_question_ids.add(question_id)

        if answers.get(question_id) != NOT_SURE:
            raise ValueError(
                "A follow-up can only clarify a question answered Not Sure: "
                f"{question_id}."
            )

        expected_id = follow_up_id_for(question_id)
        if follow_up_id != expected_id:
            raise ValueError(
                f"Invalid follow-up ID for question {question_id}. "
                f"Expected {expected_id}."
            )

        if skipped and response is not None:
            raise ValueError(
                "A skipped follow-up must not include a response: "
                f"{question_id}."
            )

        if not skipped and response is None:
            raise ValueError(
                "A follow-up response is required unless it is skipped: "
                f"{question_id}."
            )

        if response is not None and response not in _ALLOWED_RESPONSE_VALUES:
            raise ValueError(
                f"Invalid follow-up response for question {question_id}."
            )


def build_follow_up(
    question: dict[str, Any],
    age_group: str | None,
    priority: int,
    trigger_reason: str,
) -> dict[str, Any]:
    """Build the single predefined follow-up for a Not Sure answer."""

    question_id = question["id"]

    return {
        "follow_up_id": follow_up_id_for(question_id),
        "question_id": question_id,
        "question_text": question.get("text"),
        "domain": _domain_of(question),
        "age_group": age_group,
        "trigger": {
            "code": "not_sure",
            "rule": "parent_selected_not_sure",
            "reason": trigger_reason,
        },
        "prompt": (
            "You selected Not Sure for this question. "
            f"{_age_phrase(age_group)}, which best describes what you have "
            "observed recently?"
        ),
        "response_options": [dict(option) for option in FOLLOW_UP_RESPONSE_OPTIONS],
        "allows_skip": True,
        "requires_explicit_final_answer": True,
        "scoring_impact": "none",
        "priority": priority,
    }


def build_follow_up_review(
    questions: list[dict[str, Any]],
    answers: dict[str, str],
    age_group: str | None,
    min_scored_answers: int,
    min_response_coverage_percentage: float,
) -> dict[str, Any]:
    """Return follow-ups, proactive patterns and coverage for draft answers."""

    validate_review_answers(questions, answers)

    developmental_questions = [
        question
        for question in questions
        if question.get("question_type") == "developmental"
    ]

    total_developmental = len(developmental_questions)

    unresolved_ids = [
        question["id"]
        for question in developmental_questions
        if answers.get(question["id"]) in (None, NOT_SURE)
    ]

    counted_answers = sum(
        1
        for question in developmental_questions
        if answers.get(question["id"]) not in (None, NOT_SURE)
    )

    response_coverage_percentage = (
        round(counted_answers / total_developmental * 100, 2)
        if total_developmental
        else 0.0
    )

    information_status = "sufficient"
    if (
        total_developmental == 0
        or counted_answers < min_scored_answers
        or response_coverage_percentage < min_response_coverage_percentage
    ):
        information_status = "insufficient_information"

    domain_coverage = _domain_coverage(developmental_questions, answers)
    order = _question_order(questions)

    domains_without_scores = [
        domain
        for domain, values in domain_coverage.items()
        if values["eligible_questions"] > 0
        and values["counted_answers"] == 0
    ]

    # Higher priority (1) for questions in domains that currently have no
    # scored answer. This is a coverage rule, not a developmental judgement.
    def priority_for(question: dict[str, Any]) -> int:
        if _domain_of(question) in domains_without_scores:
            return 1
        return 2

    follow_ups = [
        build_follow_up(
            question=question,
            age_group=age_group,
            priority=priority_for(question),
            trigger_reason=(
                "The parent selected Not Sure for this eligible "
                "developmental question."
            ),
        )
        for question in developmental_questions
        if answers.get(question["id"]) == NOT_SURE
    ]

    follow_ups.sort(
        key=lambda item: (
            item["priority"],
            order.get(item["question_id"], 0),
        )
    )

    patterns: list[dict[str, Any]] = []

    if (
        total_developmental > 0
        and counted_answers == 0
        and all(
            answers.get(question["id"]) == NOT_SURE
            for question in developmental_questions
        )
    ):
        patterns.append(
            {
                "code": "all_developmental_responses_unclear",
                "rule": "every_developmental_answer_is_not_sure",
                "reason": (
                    "Every eligible developmental question was answered "
                    "Not Sure, so no concern level can be assigned."
                ),
                "question_ids": [
                    question["id"] for question in developmental_questions
                ],
                "priority": 1,
                "allows_skip": True,
            }
        )

    if information_status == "insufficient_information":
        patterns.append(
            {
                "code": "insufficient_information",
                "rule": "scoring_coverage_policy",
                "reason": (
                    f"A concern level requires at least {min_scored_answers} "
                    "scored developmental answers and at least "
                    f"{min_response_coverage_percentage:g}% response "
                    "coverage. Both conditions must be met."
                ),
                "question_ids": unresolved_ids,
                "priority": 1,
                "allows_skip": True,
            }
        )

    for domain in domains_without_scores:
        domain_question_ids = [
            question["id"]
            for question in developmental_questions
            if _domain_of(question) == domain
        ]
        patterns.append(
            {
                "code": "domain_without_scored_answers",
                "rule": "domain_coverage_zero",
                "domain": domain,
                "reason": (
                    f"The {domain} domain has no scored answer yet, so it "
                    "cannot contribute to the assessment."
                ),
                "question_ids": domain_question_ids,
                "priority": 1,
                "allows_skip": True,
            }
        )

    patterns.sort(key=lambda item: item["priority"])

    return {
        "assessment_available": True,
        "age_group": age_group,
        "eligible_developmental_questions": total_developmental,
        "counted_answers": counted_answers,
        "response_coverage_percentage": response_coverage_percentage,
        "information_status": information_status,
        "requires_more_information": (
            information_status == "insufficient_information"
        ),
        "unresolved_question_ids": unresolved_ids,
        "follow_ups": follow_ups,
        "total_follow_ups": len(follow_ups),
        "max_follow_ups_per_question": 1,
        "proactive_clarifications": patterns,
        "domain_coverage": domain_coverage,
        "domain_groups": list(DOMAIN_GROUPS),
        "scoring_policy": {
            "minimum_scored_answers": min_scored_answers,
            "minimum_response_coverage_percentage": (
                min_response_coverage_percentage
            ),
        },
        "rules_notice": (
            "Follow-up responses are clarification only. They are never "
            "converted into scored answers automatically; an explicit final "
            "answer is required."
        ),
    }


def detect_confirmation_patterns(
    original_answers: dict[str, str],
    confirmed_answers: dict[str, str],
    clarifications: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Flag structural confirmation patterns without judging development.

    Only an explicit record-level rule is used: a final answer changed from
    the original without any recorded clarification or skip. This is not a
    claim that the two answers are developmentally contradictory.
    """

    clarified_ids = {
        clarification.get("question_id")
        for clarification in clarifications
    }

    changed_without_clarification = [
        question_id
        for question_id, final_value in confirmed_answers.items()
        if original_answers.get(question_id) != final_value
        and question_id not in clarified_ids
    ]

    if not changed_without_clarification:
        return []

    return [
        {
            "code": "confirmed_answer_changed_without_clarification",
            "rule": "explicit_confirmation_record",
            "reason": (
                "The final answer differs from the original answer and no "
                "follow-up or skip was recorded for it."
            ),
            "question_ids": sorted(changed_without_clarification),
            "priority": 2,
            "severity": "info",
        }
    ]
