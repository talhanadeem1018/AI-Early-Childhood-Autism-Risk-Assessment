"""Rule-based assessment scoring.

The thresholds below are project-defined prototype rules and are not
clinically validated. They must not be changed without project approval.

Scoring only uses the eligible questions supplied by the service layer.
"""

from typing import Any

from app.modules.assessment.domain_aggregation import aggregate_domain_scores
from app.modules.assessment.domain_mapping import DOMAIN_GROUPS, get_main_domain


DISCLAIMER = (
    "This assessment is for developmental monitoring and early "
    "identification of concerns. It is not a diagnostic tool and "
    "does not determine whether a child has autism."
)

LOW_CONCERN_THRESHOLD = 20.0
MODERATE_CONCERN_THRESHOLD = 40.0

INSUFFICIENT_INFORMATION = "insufficient_information"
SUFFICIENT_INFORMATION = "sufficient"


def _build_option_maps(
    answer_options: list[dict[str, Any]],
) -> dict[str, str]:
    """Return answer value -> option id. Values must be unambiguous."""

    value_to_id: dict[str, str] = {}
    seen_ids: set[str] = set()

    for option in answer_options:
        option_id = option.get("id")
        value = option.get("option_value")

        if not option_id or not value:
            raise ValueError("An answer option is missing its id or value.")

        if option_id in seen_ids:
            raise ValueError(f"Duplicate answer option id: {option_id}.")

        if value in value_to_id:
            raise ValueError(
                f"Duplicate answer option value: {value}. "
                "Answer values must be unambiguous."
            )

        seen_ids.add(option_id)
        value_to_id[value] = option_id

    return value_to_id


def _normalise_rule(rule: dict[str, Any]) -> tuple[bool, Any]:
    return bool(rule.get("is_counted")), rule.get("score")


def _build_rules_map(
    scoring_rules: list[dict[str, Any]],
    eligible_question_ids: set[str],
) -> dict[tuple[str, str], dict[str, Any]]:
    """Map (question_id, answer_option_id) to a scoring rule.

    Rules for questions outside the eligible set are ignored so an ineligible
    question can never influence the score. Conflicting duplicate mappings are
    rejected explicitly; identical duplicates are harmless.
    """

    rules_map: dict[tuple[str, str], dict[str, Any]] = {}

    for rule in scoring_rules:
        question_id = rule.get("question_id")
        option_id = rule.get("answer_option_id")

        if not question_id or not option_id:
            raise ValueError(
                "A scoring rule is missing its question_id or answer_option_id."
            )

        if question_id not in eligible_question_ids:
            continue

        key = (question_id, option_id)

        existing = rules_map.get(key)
        if existing is not None:
            if _normalise_rule(existing) == _normalise_rule(rule):
                continue
            raise ValueError(
                "Conflicting duplicate scoring rule for "
                f"question {question_id} and answer option {option_id}."
            )

        rules_map[key] = rule

    return rules_map


def _validate_score(rule: dict[str, Any], question_id: str) -> float:
    score = rule.get("score")

    if isinstance(score, bool) or not isinstance(score, (int, float)):
        raise ValueError(
            f"Scoring value is missing or invalid for question {question_id}."
        )

    if score < 0:
        raise ValueError(
            f"Scoring value must not be negative for question {question_id}."
        )

    return score


def _domain_coverage(
    eligible_counts: dict[str, int],
    counted_counts: dict[str, int],
    not_sure_counts: dict[str, int],
) -> dict[str, dict[str, Any]]:
    coverage: dict[str, dict[str, Any]] = {}

    for domain in DOMAIN_GROUPS:
        eligible = eligible_counts.get(domain, 0)
        counted = counted_counts.get(domain, 0)
        not_sure = not_sure_counts.get(domain, 0)

        if eligible == 0:
            status = "no_eligible_questions"
        elif counted == 0:
            status = "no_scored_answers"
        else:
            status = "available"

        coverage[domain] = {
            "eligible_questions": eligible,
            "counted_answers": counted,
            "not_sure_answers": not_sure,
            "coverage_percentage": (
                round(counted / eligible * 100, 2) if eligible else 0.0
            ),
            "status": status,
        }

    return coverage


def calculate_assessment_score(
    questions: list[dict[str, Any]],
    scoring_rules: list[dict[str, Any]],
    answer_options: list[dict[str, Any]],
    answers: dict[str, str],
    min_scored_answers: int = 3,
    min_response_coverage_percentage: float = 50.0,
) -> dict[str, Any]:
    """Score a validated set of eligible questions.

    ``min_scored_answers`` and ``min_response_coverage_percentage`` are the
    approved Module 1 reliability policy: both must be satisfied before a
    Low/Moderate/High concern level is assigned. They are provisional
    engineering safeguards, not clinically validated thresholds.
    """

    if not questions:
        raise ValueError(
            "No eligible assessment questions are available for this child."
        )

    if (
        isinstance(min_scored_answers, bool)
        or not isinstance(min_scored_answers, int)
        or min_scored_answers < 0
    ):
        raise ValueError("Minimum scored answers must be a non-negative integer.")

    if (
        isinstance(min_response_coverage_percentage, bool)
        or not isinstance(min_response_coverage_percentage, (int, float))
        or min_response_coverage_percentage < 0
        or min_response_coverage_percentage > 100
    ):
        raise ValueError(
            "Minimum response coverage must be between 0 and 100 percent."
        )

    question_map = {question["id"]: question for question in questions}
    eligible_question_ids = set(question_map)

    developmental_questions = [
        question
        for question in questions
        if question.get("question_type") == "developmental"
    ]

    parent_questions = [
        question
        for question in questions
        if question.get("question_type") == "parent_concern"
    ]

    if not developmental_questions:
        raise ValueError(
            "The current questionnaire contains no eligible developmental "
            "questions, so no reliable score can be calculated."
        )

    expected_ids = set(question_map)
    submitted_ids = set(answers)

    unknown_ids = submitted_ids - expected_ids
    missing_ids = expected_ids - submitted_ids

    if unknown_ids:
        message = (
            "Submission contains unknown or ineligible question IDs: "
            + ", ".join(sorted(unknown_ids))
            + "."
        )
        if missing_ids:
            message += (
                " The questionnaire appears to have changed, possibly because "
                "the child's age changed. Reload the questionnaire and submit "
                "again."
            )
        raise ValueError(message)

    if missing_ids:
        raise ValueError(
            "Please answer every eligible question exactly once. Missing: "
            + ", ".join(sorted(missing_ids))
            + "."
        )

    value_to_option_id = _build_option_maps(answer_options)
    rules_map = _build_rules_map(scoring_rules, eligible_question_ids)

    # Maximum possible concern score per question comes from its configured
    # counted scoring rules, not a hard-coded value.
    maximum_by_question: dict[str, float] = {}

    for question in developmental_questions:
        question_id = question["id"]

        configured_scores = [
            _validate_score(rule, question_id)
            for (rule_question_id, _), rule in rules_map.items()
            if rule_question_id == question_id
            and bool(rule.get("is_counted"))
        ]

        if not configured_scores:
            raise ValueError(
                "No counted scoring rules are configured for question "
                f"{question_id}."
            )

        maximum_by_question[question_id] = max(configured_scores)

    total_score: float = 0
    maximum_score: float = 0
    counted_answers = 0
    not_sure_answers = 0

    detailed_stats: dict[str, dict[str, Any]] = {}
    main_eligible: dict[str, int] = {domain: 0 for domain in DOMAIN_GROUPS}
    main_counted: dict[str, int] = {domain: 0 for domain in DOMAIN_GROUPS}
    main_not_sure: dict[str, int] = {domain: 0 for domain in DOMAIN_GROUPS}
    main_scores: dict[str, dict[str, Any]] = {}

    for question in developmental_questions:
        question_id = question["id"]
        domain = question.get("domain")

        if not domain:
            raise ValueError(f"Question {question_id} has no domain.")

        main_domain = get_main_domain(question_id)

        detailed = detailed_stats.setdefault(
            domain,
            {
                "score": 0.0,
                "maximum_score": 0.0,
                "counted_questions": 0,
                "not_sure_answers": 0,
                "eligible_questions": 0,
            },
        )
        detailed["eligible_questions"] += 1
        main_eligible[main_domain] += 1

        answer_value = answers[question_id]
        option_id = value_to_option_id.get(answer_value)

        if option_id is None:
            raise ValueError(
                f"Invalid answer option '{answer_value}' for question "
                f"{question_id}."
            )

        rule = rules_map.get((question_id, option_id))

        if rule is None:
            raise ValueError(
                f"Scoring rule missing for question {question_id} and answer "
                f"option '{answer_value}'."
            )

        if not bool(rule.get("is_counted")):
            not_sure_answers += 1
            detailed["not_sure_answers"] += 1
            main_not_sure[main_domain] += 1
            continue

        score = _validate_score(rule, question_id)
        question_maximum = maximum_by_question[question_id]

        if score > question_maximum:
            raise ValueError(
                "Scoring value exceeds the configured maximum for question "
                f"{question_id}."
            )

        total_score += score
        maximum_score += question_maximum
        counted_answers += 1

        detailed["score"] += score
        detailed["maximum_score"] += question_maximum
        detailed["counted_questions"] += 1

        main_totals = main_scores.setdefault(
            main_domain,
            {
                "score": 0.0,
                "maximum_score": 0.0,
                "counted_questions": 0,
            },
        )
        main_totals["score"] += score
        main_totals["maximum_score"] += question_maximum
        main_totals["counted_questions"] += 1
        main_counted[main_domain] += 1

    eligible_developmental_questions = len(developmental_questions)
    response_coverage_percentage = round(
        counted_answers / eligible_developmental_questions * 100,
        2,
    )

    insufficient_information = (
        counted_answers == 0
        or counted_answers < min_scored_answers
        or response_coverage_percentage < min_response_coverage_percentage
    )

    if insufficient_information:
        status = INSUFFICIENT_INFORMATION
        concern_level = INSUFFICIENT_INFORMATION
        percentage = None
    else:
        if maximum_score <= 0:
            raise ValueError(
                "Configured maximum score must be greater than zero for the "
                "scored questions."
            )

        status = "complete"
        percentage = round((total_score / maximum_score) * 100, 2)
        percentage = min(100.0, max(0.0, percentage))

        if percentage < LOW_CONCERN_THRESHOLD:
            concern_level = "low"
        elif percentage < MODERATE_CONCERN_THRESHOLD:
            concern_level = "moderate"
        else:
            concern_level = "high"

    domain_results: dict[str, dict[str, Any]] = {}

    for domain, values in detailed_stats.items():
        maximum = values["maximum_score"]

        domain_results[domain] = {
            "concern_percentage": (
                round(values["score"] / maximum * 100, 2)
                if maximum > 0
                else None
            ),
            "counted_questions": values["counted_questions"],
            "eligible_questions": values["eligible_questions"],
            "not_sure_answers": values["not_sure_answers"],
            "total_score": values["score"],
            "maximum_score": maximum,
            "status": (
                "available" if maximum > 0 else INSUFFICIENT_INFORMATION
            ),
        }

    domain_coverage = _domain_coverage(
        main_eligible,
        main_counted,
        main_not_sure,
    )

    warnings: list[str] = []

    if not_sure_answers > 0:
        warnings.append(
            "Some answers were marked Not Sure and were excluded from the "
            "score. The result may not fully reflect the child's development."
        )

    if counted_answers == 1:
        warnings.append(
            "Only one developmental answer was scored. This is very limited "
            "information and the result should be interpreted with caution."
        )

    if counted_answers == 0:
        warnings.append(
            "No developmental answers could be scored. No concern level has "
            "been assigned because there is insufficient information."
        )
    elif insufficient_information:
        warnings.append(
            "There is insufficient information to assign a concern level "
            "under the current assessment reliability policy."
        )

    domains_without_scores = [
        domain
        for domain, values in domain_coverage.items()
        if values["eligible_questions"] > 0
        and values["counted_answers"] == 0
    ]

    if domains_without_scores:
        warnings.append(
            "No scored answers are available for these domains: "
            + ", ".join(domains_without_scores)
            + "."
        )

    parent_concerns = [
        {
            "question_id": question["id"],
            "answer": answers[question["id"]],
        }
        for question in parent_questions
    ]

    return {
        "status": status,
        "concern_level": concern_level,
        "concern_percentage": percentage,
        "total_score": total_score,
        "maximum_score": maximum_score,
        "eligible_developmental_questions": eligible_developmental_questions,
        "counted_answers": counted_answers,
        "not_sure_answers": not_sure_answers,
        "response_coverage_percentage": response_coverage_percentage,
        "information_status": (
            INSUFFICIENT_INFORMATION
            if insufficient_information
            else SUFFICIENT_INFORMATION
        ),
        "domain_coverage": domain_coverage,
        "warnings": warnings,
        "domains": domain_results,
        "main_domains": aggregate_domain_scores(main_scores),
        "parent_concerns": parent_concerns,
        "disclaimer": DISCLAIMER,
    }
