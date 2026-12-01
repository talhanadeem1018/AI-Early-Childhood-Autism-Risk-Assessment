import pytest

from app.config import settings
from app.modules.assessment.scoring import calculate_assessment_score


OPTIONS = [
    {"id": "o_usually", "option_value": "usually"},
    {"id": "o_sometimes", "option_value": "sometimes"},
    {"id": "o_rarely", "option_value": "rarely"},
    {"id": "o_not_sure", "option_value": "not_sure"},
]

DOMAINS = {
    "C1": "communication",
    "C2": "social",
    "C3": "social",
    "C9": "cognitive",
    "C11": "motor",
    "C10": "behavioral",
    "C4": "communication",
    "C5": "social",
    "C6": "cognitive",
    "C7": "motor",
    "C8": "behavioral",
    "C12": "parent_concern",
}

DEVELOPMENTAL_IDS = ("C1", "C2", "C3", "C9", "C11", "C10")


def make_questions(ids=("C1", "C2", "C3", "C9", "C11", "C10", "C12")):
    questions = []
    for question_id in ids:
        is_parent = question_id == "C12"
        questions.append(
            {
                "id": question_id,
                "question_type": "parent_concern" if is_parent else "developmental",
                "domain": DOMAINS[question_id],
                "text": question_id,
            }
        )
    return questions


def make_rules(reverse_ids=("C2", "C11"), ids=None):
    rules = []
    for question_id in ids if ids is not None else DEVELOPMENTAL_IDS:
        reverse = question_id in reverse_ids
        values = {
            "o_usually": 2 if reverse else 0,
            "o_sometimes": 1,
            "o_rarely": 0 if reverse else 2,
        }
        for option_id, score in values.items():
            rules.append(
                {
                    "question_id": question_id,
                    "answer_option_id": option_id,
                    "score": score,
                    "is_counted": True,
                }
            )
        rules.append(
            {
                "question_id": question_id,
                "answer_option_id": "o_not_sure",
                "score": 0,
                "is_counted": False,
            }
        )
    return rules


def all_answers(value="usually", ids=("C1", "C2", "C3", "C9", "C11", "C10", "C12")):
    return {question_id: value for question_id in ids}


def score(answers, questions=None, rules=None, options=None, **kwargs):
    return calculate_assessment_score(
        questions=questions if questions is not None else make_questions(),
        scoring_rules=rules if rules is not None else make_rules(),
        answer_options=options if options is not None else OPTIONS,
        answers=answers,
        **kwargs,
    )


def test_all_usually():
    result = score(all_answers("usually"))

    assert result["counted_answers"] == 6
    assert result["total_score"] == 4
    assert result["maximum_score"] == 12
    assert result["concern_percentage"] == 33.33
    assert result["concern_level"] == "moderate"
    assert result["status"] == "complete"


def test_all_sometimes():
    result = score(all_answers("sometimes"))

    assert result["total_score"] == 6
    assert result["concern_percentage"] == 50.0
    assert result["concern_level"] == "high"


def test_all_rarely():
    result = score(all_answers("rarely"))

    assert result["total_score"] == 8
    assert result["concern_percentage"] == 66.67
    assert result["concern_level"] == "high"


def test_all_not_sure_is_insufficient_without_crashing():
    result = score(all_answers("not_sure"))

    assert result["status"] == "insufficient_information"
    assert result["concern_level"] == "insufficient_information"
    assert result["concern_percentage"] is None
    assert result["counted_answers"] == 0
    assert result["not_sure_answers"] == 6
    assert result["response_coverage_percentage"] == 0.0
    assert result["information_status"] == "insufficient_information"
    assert result["warnings"]


def test_approved_reliability_policy_defaults():
    assert settings.ASSESSMENT_MIN_SCORED_ANSWERS == 3
    assert settings.ASSESSMENT_MIN_RESPONSE_COVERAGE_PERCENTAGE == 50.0


def test_one_scored_answer_is_insufficient_under_approved_policy():
    answers = all_answers("not_sure")
    answers["C1"] = "usually"

    result = score(answers)

    assert result["status"] == "insufficient_information"
    assert result["concern_level"] == "insufficient_information"
    assert result["concern_percentage"] is None
    assert result["counted_answers"] == 1
    assert result["information_status"] == "insufficient_information"


def test_two_scored_answers_are_insufficient_under_approved_policy():
    answers = all_answers("not_sure")
    answers["C1"] = "usually"
    answers["C2"] = "usually"

    result = score(answers)

    assert result["status"] == "insufficient_information"
    assert result["counted_answers"] == 2
    assert result["concern_percentage"] is None


def test_three_scored_answers_with_insufficient_coverage_are_withheld():
    ids = DEVELOPMENTAL_IDS + ("C4", "C5")
    questions = make_questions(ids)
    answers = {question_id: "not_sure" for question_id in ids}
    for question_id in ids[:3]:
        answers[question_id] = "usually"

    result = score(
        answers,
        questions=questions,
        rules=make_rules(ids=ids),
    )

    assert result["counted_answers"] == 3
    assert result["response_coverage_percentage"] == 37.5
    assert result["status"] == "insufficient_information"
    assert result["concern_level"] == "insufficient_information"
    assert result["concern_percentage"] is None


def test_exactly_half_coverage_with_three_scored_answers_is_sufficient():
    ids = DEVELOPMENTAL_IDS
    questions = make_questions(ids)
    answers = {question_id: "not_sure" for question_id in ids}
    for question_id in ids[:3]:
        answers[question_id] = "usually"

    result = score(
        answers,
        questions=questions,
        rules=make_rules(ids=ids),
    )

    assert result["counted_answers"] == 3
    assert result["response_coverage_percentage"] == 50.0
    assert result["status"] == "complete"
    assert result["concern_level"] in {"low", "moderate", "high"}
    assert result["information_status"] == "sufficient"


def test_full_response_coverage_is_sufficient():
    result = score(all_answers("usually"))

    assert result["response_coverage_percentage"] == 100.0
    assert result["status"] == "complete"
    assert result["information_status"] == "sufficient"


def test_normal_and_reverse_scoring():
    answers = all_answers("usually")

    result = score(answers)

    # C1 is a skill question (usually = 0); C2 is a concern question
    # (usually = 2).
    assert result["domains"]["communication"]["concern_percentage"] == 0.0
    assert result["domains"]["social"]["concern_percentage"] == 50.0


def test_parent_concerns_are_excluded_from_scoring():
    healthy = all_answers("usually")
    concerning = dict(healthy, C12="rarely")

    healthy_result = score(healthy)
    concerning_result = score(concerning)

    assert healthy_result["concern_percentage"] == concerning_result["concern_percentage"]
    assert healthy_result["total_score"] == concerning_result["total_score"]
    assert concerning_result["parent_concerns"] == [
        {"question_id": "C12", "answer": "rarely"}
    ]


def test_concerning_boundaries():
    questions = make_questions(("C1", "C2", "C3", "C9", "C11"))
    ids = ("C1", "C2", "C3", "C9", "C11")

    def answers_with(sometimes_count):
        answers = {question_id: "usually" for question_id in ids}
        for question_id in ids[:sometimes_count]:
            answers[question_id] = "sometimes"
        return answers

    low = score(answers_with(1), questions=questions, rules=make_rules(reverse_ids=()))
    moderate = score(answers_with(2), questions=questions, rules=make_rules(reverse_ids=()))
    high = score(answers_with(4), questions=questions, rules=make_rules(reverse_ids=()))

    assert (low["concern_percentage"], low["concern_level"]) == (10.0, "low")
    assert (moderate["concern_percentage"], moderate["concern_level"]) == (20.0, "moderate")
    assert (high["concern_percentage"], high["concern_level"]) == (40.0, "high")


def test_overall_and_domain_totals_are_consistent():
    result = score(all_answers("sometimes"))

    domain_total = sum(item["total_score"] for item in result["domains"].values())
    domain_maximum = sum(item["maximum_score"] for item in result["domains"].values())
    main_total = sum(item["total_score"] for item in result["main_domains"].values())
    main_maximum = sum(item["maximum_score"] for item in result["main_domains"].values())

    assert domain_total == result["total_score"] == main_total
    assert domain_maximum == result["maximum_score"] == main_maximum


def test_domain_coverage_identifies_domains_without_scores():
    answers = all_answers("not_sure")
    answers["C1"] = "usually"

    result = score(answers)

    assert result["domain_coverage"]["communication"]["status"] == "available"
    assert result["domain_coverage"]["social"]["status"] == "no_scored_answers"
    assert result["domain_coverage"]["social"]["coverage_percentage"] == 0.0


def test_unknown_question_id_is_rejected():
    answers = all_answers("usually")
    answers["B99"] = "usually"

    with pytest.raises(ValueError, match="unknown or ineligible"):
        score(answers)


def test_wrong_age_group_question_is_rejected():
    answers = all_answers("usually")
    answers["B1"] = "usually"

    with pytest.raises(ValueError, match="unknown or ineligible"):
        score(answers)


def test_missing_required_answer_is_rejected():
    answers = all_answers("usually")
    del answers["C1"]

    with pytest.raises(ValueError, match="Missing"):
        score(answers)


def test_invalid_answer_option_is_rejected():
    answers = all_answers("usually")
    answers["C1"] = "maybe"

    with pytest.raises(ValueError, match="Invalid answer option"):
        score(answers)


def test_missing_scoring_rule_is_rejected():
    rules = [
        rule
        for rule in make_rules()
        if not (
            rule["question_id"] == "C1"
            and rule["answer_option_id"] == "o_usually"
        )
    ]

    with pytest.raises(ValueError, match="Scoring rule missing"):
        score(all_answers("usually"), rules=rules)


def test_invalid_scoring_rule_is_rejected():
    rules = make_rules()
    for rule in rules:
        if rule["question_id"] == "C1" and rule["answer_option_id"] == "o_usually":
            rule["score"] = -1

    with pytest.raises(ValueError, match="negative"):
        score(all_answers("usually"), rules=rules)


def test_conflicting_duplicate_scoring_rules_are_rejected():
    rules = make_rules()
    rules.append(
        {
            "question_id": "C1",
            "answer_option_id": "o_usually",
            "score": 2,
            "is_counted": True,
        }
    )

    with pytest.raises(ValueError, match="duplicate scoring rule"):
        score(all_answers("usually"), rules=rules)


def test_ineligible_question_rules_cannot_affect_the_score():
    baseline = score(all_answers("usually"))

    rules = make_rules()
    rules.append(
        {
            "question_id": "B1",
            "answer_option_id": "o_usually",
            "score": 999,
            "is_counted": True,
        }
    )

    result = score(all_answers("usually"), rules=rules)

    assert result["total_score"] == baseline["total_score"]
    assert result["maximum_score"] == baseline["maximum_score"]


def test_zero_configurable_maximum_is_rejected():
    rules = [
        {
            "question_id": "C1",
            "answer_option_id": "o_usually",
            "score": 0,
            "is_counted": True,
        },
        {
            "question_id": "C1",
            "answer_option_id": "o_not_sure",
            "score": 0,
            "is_counted": False,
        },
    ]

    with pytest.raises(ValueError, match="maximum score"):
        score(
            {"C1": "usually"},
            questions=make_questions(("C1",)),
            rules=rules,
            min_scored_answers=1,
            min_response_coverage_percentage=0.0,
        )


def test_no_developmental_questions_is_rejected():
    with pytest.raises(ValueError, match="no eligible developmental"):
        score({"C12": "usually"}, questions=make_questions(("C12",)))


def test_empty_questionnaire_is_rejected():
    with pytest.raises(ValueError, match="No eligible assessment questions"):
        score({}, questions=[])


def test_duplicate_answer_option_values_are_rejected():
    options = OPTIONS + [{"id": "o_duplicate", "option_value": "usually"}]

    with pytest.raises(ValueError, match="Duplicate answer option value"):
        score(all_answers("usually"), options=options)
