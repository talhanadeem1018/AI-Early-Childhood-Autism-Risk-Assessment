import pytest
from pydantic import ValidationError

from app.modules.assessment.followups import (
    FOLLOW_UP_RESPONSE_VALUES,
    build_follow_up_review,
    detect_confirmation_patterns,
    follow_up_id_for,
    validate_follow_up_responses,
)
from app.modules.assessment.schemas import (
    FollowUpClarification,
    FollowUpReviewRequest,
)


QUESTIONS = [
    {
        "id": "C1",
        "question_type": "developmental",
        "domain": "communication",
        "text": "Communication item 1",
    },
    {
        "id": "C2",
        "question_type": "developmental",
        "domain": "social",
        "text": "Social item 1",
    },
    {
        "id": "C3",
        "question_type": "developmental",
        "domain": "social",
        "text": "Social item 2",
    },
    {
        "id": "C9",
        "question_type": "developmental",
        "domain": "cognitive",
        "text": "Cognitive item",
    },
    {
        "id": "C11",
        "question_type": "developmental",
        "domain": "motor",
        "text": "Motor item",
    },
    {
        "id": "C12",
        "question_type": "parent_concern",
        "domain": "parent_concern",
        "text": "Parent concern item",
    },
]


def clear_answers():
    return {
        "C1": "usually",
        "C2": "usually",
        "C3": "usually",
        "C9": "usually",
        "C11": "usually",
        "C12": "not_sure",
    }


def review(answers, questions=None):
    return build_follow_up_review(
        questions=questions if questions is not None else QUESTIONS,
        answers=answers,
        age_group="12-23 months",
        min_scored_answers=3,
        min_response_coverage_percentage=50.0,
    )


def test_not_sure_triggers_relevant_linked_follow_up():
    answers = clear_answers()
    answers["C1"] = "not_sure"

    result = review(answers)

    assert result["total_follow_ups"] == 1
    follow_up = result["follow_ups"][0]

    assert follow_up["follow_up_id"] == "fu-C1-not-sure"
    assert follow_up["follow_up_id"] == follow_up_id_for("C1")
    assert follow_up["question_id"] == "C1"
    assert follow_up["question_text"] == "Communication item 1"
    assert follow_up["domain"] == "communication"
    assert follow_up["age_group"] == "12-23 months"
    assert follow_up["trigger"]["code"] == "not_sure"
    assert follow_up["trigger"]["rule"] == "parent_selected_not_sure"
    assert follow_up["trigger"]["reason"]
    assert "toddler" in follow_up["prompt"]
    assert follow_up["allows_skip"] is True
    assert follow_up["scoring_impact"] == "none"
    assert follow_up["requires_explicit_final_answer"] is True
    assert {
        option["value"] for option in follow_up["response_options"]
    } == set(FOLLOW_UP_RESPONSE_VALUES)


def test_clear_responses_do_not_trigger_unnecessary_follow_ups():
    result = review(clear_answers())

    assert result["follow_ups"] == []
    assert result["total_follow_ups"] == 0
    assert result["proactive_clarifications"] == []
    assert result["information_status"] == "sufficient"
    assert result["unresolved_question_ids"] == []


def test_all_not_sure_triggers_transparent_proactive_rules():
    answers = {question_id: "not_sure" for question_id in clear_answers()}

    result = review(answers)

    assert len(result["follow_ups"]) == 5
    codes = [item["code"] for item in result["proactive_clarifications"]]

    assert "all_developmental_responses_unclear" in codes
    assert "insufficient_information" in codes
    assert codes.count("domain_without_scored_answers") == 4
    assert result["information_status"] == "insufficient_information"
    assert result["requires_more_information"] is True
    assert result["scoring_policy"] == {
        "minimum_scored_answers": 3,
        "minimum_response_coverage_percentage": 50.0,
    }


def test_follow_ups_prioritize_domains_without_scored_answers():
    answers = {
        "C1": "not_sure",   # communication has no scored answer
        "C2": "not_sure",   # social still has C3 scored
        "C3": "usually",
        "C9": "usually",
        "C11": "usually",
        "C12": "not_sure",
    }

    result = review(answers)

    assert [item["question_id"] for item in result["follow_ups"]] == [
        "C1",
        "C2",
    ]
    by_id = {
        item["question_id"]: item["priority"]
        for item in result["follow_ups"]
    }
    assert by_id["C1"] == 1
    assert by_id["C2"] == 2


def test_review_rejects_unknown_or_age_ineligible_question_ids():
    with pytest.raises(ValueError, match="unknown or age-ineligible"):
        review({"Z99": "usually"})


def test_review_rejects_invalid_answer_values_directly():
    with pytest.raises(ValueError, match="invalid values"):
        review({"C1": "maybe"})


def test_review_accepts_partial_answers_without_forcing_completion():
    result = review({"C1": "usually"})

    assert result["counted_answers"] == 1
    assert result["information_status"] == "insufficient_information"
    assert "C2" in result["unresolved_question_ids"]
    assert result["follow_ups"] == []


def test_duplicate_follow_up_responses_are_prevented():
    answers = clear_answers()
    answers["C1"] = "not_sure"
    clarification = {
        "question_id": "C1",
        "follow_up_id": "fu-C1-not-sure",
        "response": "observed_occasionally",
        "skipped": False,
    }

    with pytest.raises(ValueError, match="Only one follow-up"):
        validate_follow_up_responses(
            QUESTIONS,
            answers,
            [clarification, dict(clarification)],
        )


def test_follow_up_requires_original_not_sure_answer():
    clarification = {
        "question_id": "C1",
        "follow_up_id": "fu-C1-not-sure",
        "response": "observed_occasionally",
        "skipped": False,
    }

    with pytest.raises(ValueError, match="answered Not Sure"):
        validate_follow_up_responses(QUESTIONS, clear_answers(), [clarification])


def test_follow_up_id_must_match_the_original_question():
    answers = clear_answers()
    answers["C1"] = "not_sure"

    with pytest.raises(ValueError, match="Invalid follow-up ID"):
        validate_follow_up_responses(
            QUESTIONS,
            answers,
            [
                {
                    "question_id": "C1",
                    "follow_up_id": "fu-C2-not-sure",
                    "response": "observed_occasionally",
                    "skipped": False,
                }
            ],
        )


def test_skip_and_response_are_mutually_exclusive():
    with pytest.raises(ValidationError):
        FollowUpClarification(
            question_id="C1",
            follow_up_id="fu-C1-not-sure",
            response="observed_occasionally",
            skipped=True,
        )

    with pytest.raises(ValidationError):
        FollowUpClarification(
            question_id="C1",
            follow_up_id="fu-C1-not-sure",
        )


def test_explicit_skip_is_accepted_and_changes_no_answer():
    answers = clear_answers()
    answers["C1"] = "not_sure"
    before = dict(answers)

    validate_follow_up_responses(
        QUESTIONS,
        answers,
        [
            {
                "question_id": "C1",
                "follow_up_id": "fu-C1-not-sure",
                "response": None,
                "skipped": True,
            }
        ],
    )

    assert answers == before


def test_confirmation_pattern_only_flags_structural_answer_changes():
    original = {"C1": "not_sure", "C2": "usually"}
    confirmed = {"C1": "rarely", "C2": "usually"}

    patterns = detect_confirmation_patterns(original, confirmed, [])
    assert patterns[0]["code"] == "confirmed_answer_changed_without_clarification"
    assert patterns[0]["question_ids"] == ["C1"]

    clarified = [
        {
            "question_id": "C1",
            "follow_up_id": "fu-C1-not-sure",
            "response": "observed_occasionally",
            "skipped": False,
        }
    ]
    assert detect_confirmation_patterns(original, confirmed, clarified) == []
    assert detect_confirmation_patterns(original, original, []) == []


def test_invalid_answer_value_is_rejected_by_schema():
    with pytest.raises(ValidationError):
        FollowUpReviewRequest(
            child_id="child-1",
            answers={"C1": "maybe"},
        )


def test_invalid_follow_up_response_value_is_rejected_by_schema():
    with pytest.raises(ValidationError):
        FollowUpClarification(
            question_id="C1",
            follow_up_id="fu-C1-not-sure",
            response="yes",
        )
