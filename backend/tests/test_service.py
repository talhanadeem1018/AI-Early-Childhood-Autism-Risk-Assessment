from datetime import date
from types import SimpleNamespace

import pytest

from app.modules.assessment.age_calculator import add_months
from app.modules.assessment import service


class FakeQuery:
    def __init__(self, rows):
        self.rows = list(rows)
        self.inserted = None

    def select(self, *args, **kwargs):
        return self

    def eq(self, column, value):
        self.rows = [row for row in self.rows if row.get(column) == value]
        return self

    def order(self, column, desc=False):
        self.rows.sort(
            key=lambda row: (row.get(column) is None, row.get(column)),
            reverse=desc,
        )
        return self

    def limit(self, count):
        self.rows = self.rows[:count]
        return self

    def in_(self, column, values):
        allowed = set(values)
        self.rows = [
            row for row in self.rows if row.get(column) in allowed
        ]
        return self

    def insert(self, data):
        self.inserted = dict(data)
        return self

    def execute(self):
        if self.inserted is not None:
            return SimpleNamespace(data=[self.inserted])
        return SimpleNamespace(data=self.rows)


class FakeClient:
    def __init__(self, tables):
        self.tables = tables

    def table(self, name):
        return FakeQuery(self.tables.get(name, []))


QUESTIONS = [
    {
        "id": "C1",
        "question_type": "developmental",
        "domain": "communication",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 1,
    },
    {
        "id": "C9",
        "question_type": "developmental",
        "domain": "cognitive",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": 18,
        "sort_order": 2,
    },
    {
        "id": "C10",
        "question_type": "developmental",
        "domain": "behavioral",
        "is_active": False,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 3,
    },
    {
        "id": "C12",
        "question_type": "parent_concern",
        "domain": "parent_concern",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 4,
    },
]

OPTIONS = [
    {"id": "o_usually", "option_value": "usually", "is_active": True},
    {"id": "o_not_sure", "option_value": "not_sure", "is_active": True},
]


AGE_SCOPE_QUESTIONS = [
    {
        "id": "D1",
        "question_type": "developmental",
        "domain": "communication",
        "is_active": True,
        "min_age_months": 2,
        "max_age_months": 60,
        "display_from_months": None,
        "sort_order": 1,
    },
    {
        "id": "P1",
        "question_type": "parent_concern",
        "domain": "parent_concern",
        "is_active": True,
        "min_age_months": 0,
        "max_age_months": 60,
        "display_from_months": None,
        "sort_order": 2,
    },
]


def questionnaire_with_questions(monkeypatch, months, questions):
    dob = add_months(date.today(), -months)
    client = FakeClient(
        {
            "assessment_questions": questions,
            "assessment_answer_options": OPTIONS,
        }
    )

    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {
            "id": child_id,
            "date_of_birth": dob.isoformat(),
        },
    )

    return service.get_child_questionnaire("token", "child-1")


def questionnaire_for_age(monkeypatch, months):
    dob = add_months(date.today(), -months)
    client = FakeClient(
        {
            "assessment_questions": QUESTIONS,
            "assessment_answer_options": OPTIONS,
        }
    )

    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {
            "id": child_id,
            "date_of_birth": dob.isoformat(),
        },
    )

    return service.get_child_questionnaire("token", "child-1")


def test_questionnaire_applies_display_from_months(monkeypatch):
    at_16 = questionnaire_for_age(monkeypatch, 16)
    at_18 = questionnaire_for_age(monkeypatch, 18)

    assert [item["id"] for item in at_16["questions"]] == ["C1", "C12"]
    assert [item["id"] for item in at_18["questions"]] == ["C1", "C9", "C12"]


def test_questionnaire_excludes_inactive_questions(monkeypatch):
    result = questionnaire_for_age(monkeypatch, 20)
    assert "C10" not in [item["id"] for item in result["questions"]]


def test_questionnaire_supports_dynamic_question_count(monkeypatch):
    result = questionnaire_for_age(monkeypatch, 20)

    assert result["total_questions"] == len(result["questions"])
    assert result["total_questions"] != 12
    assert result["eligible_developmental_questions"] == 2
    assert result["age"]["age_group"] == "12-23 months"


def assessment_result(**overrides):
    result = {
        "age": {
            "age_years": 1,
            "age_months": 6,
            "total_months": 18,
            "age_group": "12-23 months",
        },
        "concern_level": "low",
        "concern_percentage": 10.0,
        "total_score": 1.0,
        "maximum_score": 4.0,
        "counted_answers": 2,
        "not_sure_answers": 0,
        "domains": {"communication": {"concern_percentage": 10.0}},
        "main_domains": {},
        "parent_concerns": [],
        "disclaimer": "Not a diagnostic tool.",
        "guidance": {"summary": "Routine monitoring."},
        "eligible_developmental_questions": 2,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": {
            "communication": {
                "eligible_questions": 2,
                "counted_answers": 2,
                "not_sure_answers": 0,
                "coverage_percentage": 100.0,
                "status": "available",
            }
        },
        "warnings": [],
    }
    result.update(overrides)
    return result


def save_with_fake_client(monkeypatch, result):
    client = FakeClient(
        {
            "children": [{"id": "child-1", "parent_id": "parent-1"}],
            "assessment_history": [],
        }
    )
    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)
    monkeypatch.setattr(service, "get_service_supabase_client", lambda: client)

    return service.save_assessment_history(
        access_token="token",
        parent_id="parent-1",
        child_id="child-1",
        answers={},
        result=result,
    )


def test_save_assessment_history_persists_reliability_metadata(monkeypatch):
    result = assessment_result()
    saved = save_with_fake_client(monkeypatch, result)

    assert saved["concern_percentage"] == 10.0
    assert saved["assessment_metadata"] == {
        "eligible_developmental_questions": 2,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": result["domain_coverage"],
        "warnings": [],
        "original_answers": None,
        "confirmed_answers": None,
        "clarifications": [],
        "response_patterns": [],
        "draft_id": None,
    }


def test_save_assessment_history_persists_insufficient_information(monkeypatch):
    result = assessment_result(
        concern_level="insufficient_information",
        concern_percentage=None,
        counted_answers=0,
        response_coverage_percentage=0.0,
        information_status="insufficient_information",
        warnings=["No developmental answers could be scored."],
    )
    saved = save_with_fake_client(monkeypatch, result)

    assert saved["concern_level"] == "insufficient_information"
    assert saved["concern_percentage"] is None
    assert saved["assessment_metadata"]["information_status"] == (
        "insufficient_information"
    )
    assert saved["assessment_metadata"]["response_coverage_percentage"] == 0.0
    assert saved["assessment_metadata"]["warnings"] == [
        "No developmental answers could be scored."
    ]


def test_history_returns_stored_metadata_and_null_for_legacy_rows(monkeypatch):
    metadata = {
        "eligible_developmental_questions": 2,
        "response_coverage_percentage": 50.0,
        "information_status": "sufficient",
        "domain_coverage": {},
        "warnings": [],
    }
    rows = [
        {
            "id": "new",
            "child_id": "child-1",
            "created_at": "2026-11-28T10:00:00Z",
            "assessment_metadata": metadata,
        },
        {
            "id": "legacy",
            "child_id": "child-1",
            "created_at": "2026-10-01T10:00:00Z",
            "concern_level": "low",
        },
    ]
    client = FakeClient({"assessment_history": rows})

    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {"id": child_id},
    )

    history = service.get_assessment_history("token", "child-1")

    by_id = {row["id"]: row for row in history}
    assert by_id["new"]["assessment_metadata"] == metadata
    assert by_id["legacy"]["assessment_metadata"] is None
    assert by_id["legacy"]["concern_level"] == "low"

@pytest.mark.parametrize("months", [0, 1])
def test_newborn_questionnaire_is_structured_as_unavailable(monkeypatch, months):
    result = questionnaire_with_questions(monkeypatch, months, AGE_SCOPE_QUESTIONS)

    assert result["assessment_available"] is False
    assert result["eligible_developmental_questions"] == 0
    assert "2 months" in result["assessment_unavailable_reason"]
    assert result["guidance"]["title"] == "Scored Assessment Not Available"
    assert "2 months" in result["guidance"]["explanation"]
    assert result["guidance"]["age_guidance"]["age_group"] == "0-5 months"
    # Only the existing parent-concern item is returned; nothing is invented.
    assert [item["id"] for item in result["questions"]] == ["P1"]


@pytest.mark.parametrize("months", [2, 59, 60])
def test_questionnaire_is_available_from_two_through_sixty_months(
    monkeypatch, months
):
    result = questionnaire_with_questions(monkeypatch, months, AGE_SCOPE_QUESTIONS)

    assert result["assessment_available"] is True
    assert result["assessment_unavailable_reason"] is None
    assert result["guidance"] is None
    assert result["eligible_developmental_questions"] == 1
    assert [item["id"] for item in result["questions"]] == ["D1", "P1"]


def test_submission_is_rejected_without_eligible_developmental_questions(
    monkeypatch,
):
    dob = add_months(date.today(), -1)
    parent_only = [AGE_SCOPE_QUESTIONS[1]]
    client = FakeClient(
        {
            "assessment_questions": parent_only,
            "assessment_answer_options": OPTIONS,
        }
    )

    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {
            "id": child_id,
            "date_of_birth": dob.isoformat(),
        },
    )

    with pytest.raises(ValueError, match="2 months"):
        service.calculate_child_assessment("token", "child-1", {"P1": "usually"})


FOLLOW_UP_QUESTIONS = [
    {
        "id": "C1",
        "question_type": "developmental",
        "domain": "communication",
        "text": "Communication item 1",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 1,
    },
    {
        "id": "C2",
        "question_type": "developmental",
        "domain": "social",
        "text": "Social item 1",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 2,
    },
    {
        "id": "C3",
        "question_type": "developmental",
        "domain": "social",
        "text": "Social item 2",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 3,
    },
    {
        "id": "C12",
        "question_type": "parent_concern",
        "domain": "parent_concern",
        "text": "Parent concern item",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 4,
    },
]

FULL_OPTIONS = [
    {"id": "o_usually", "option_value": "usually", "is_active": True},
    {"id": "o_sometimes", "option_value": "sometimes", "is_active": True},
    {"id": "o_rarely", "option_value": "rarely", "is_active": True},
    {"id": "o_not_sure", "option_value": "not_sure", "is_active": True},
]


def scoring_rules():
    rules = []
    for question_id in ("C1", "C2", "C3"):
        for option_id, score in (
            ("o_usually", 0),
            ("o_sometimes", 1),
            ("o_rarely", 2),
        ):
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


def install_child(monkeypatch, client, months):
    dob = add_months(date.today(), -months)
    children = client.tables.setdefault("children", [])
    if not any(row.get("id") == "child-1" for row in children):
        children.append({"id": "child-1", "parent_id": "parent-1"})

    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)
    monkeypatch.setattr(service, "get_service_supabase_client", lambda: client)
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {
            "id": child_id,
            "date_of_birth": dob.isoformat(),
        },
    )


def review_for_age(monkeypatch, months, questions, answers):
    client = FakeClient(
        {
            "assessment_questions": questions,
            "assessment_answer_options": FULL_OPTIONS,
        }
    )
    install_child(monkeypatch, client, months)

    return service.get_follow_up_review("token", "child-1", answers)


def test_follow_up_review_returns_newborn_unavailable_response(monkeypatch):
    result = review_for_age(
        monkeypatch,
        1,
        [AGE_SCOPE_QUESTIONS[1]],
        {},
    )

    assert result["assessment_available"] is False
    assert result["information_status"] == "unavailable"
    assert result["follow_ups"] == []
    assert "2 months" in result["assessment_unavailable_reason"]
    assert result["guidance"]["title"] == "Scored Assessment Not Available"


def test_follow_up_review_returns_one_linked_follow_up(monkeypatch):
    result = review_for_age(
        monkeypatch,
        18,
        FOLLOW_UP_QUESTIONS,
        {"C1": "not_sure", "C2": "usually", "C3": "usually"},
    )

    assert result["assessment_available"] is True
    assert result["total_follow_ups"] == 1
    assert result["follow_ups"][0]["question_id"] == "C1"
    assert result["follow_ups"][0]["follow_up_id"] == "fu-C1-not-sure"
    assert result["follow_ups"][0]["trigger"]["code"] == "not_sure"


def test_follow_up_review_rejects_ineligible_question(monkeypatch):
    with pytest.raises(ValueError, match="unknown or age-ineligible"):
        review_for_age(
            monkeypatch,
            18,
            FOLLOW_UP_QUESTIONS,
            {"E1": "usually"},
        )


def test_follow_up_review_honours_age_eligibility(monkeypatch):
    questions = [
        dict(FOLLOW_UP_QUESTIONS[0]),
        dict(
            FOLLOW_UP_QUESTIONS[1],
            id="C4",
            min_age_months=24,
            sort_order=2,
        ),
        dict(FOLLOW_UP_QUESTIONS[3], sort_order=3),
    ]

    result = review_for_age(monkeypatch, 18, questions, {"C1": "not_sure"})

    assert result["eligible_developmental_questions"] == 1
    assert [item["question_id"] for item in result["follow_ups"]] == ["C1"]


def test_follow_up_review_rejects_unauthorized_child(monkeypatch):
    client = FakeClient({})
    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)

    def deny(token, child_id):
        raise ValueError(
            "Child not found or you do not have permission to access this child."
        )

    monkeypatch.setattr(service, "get_child_for_assessment", deny)

    with pytest.raises(ValueError, match="not found"):
        service.get_follow_up_review("token", "child-9", {"C1": "not_sure"})


def confirmation_answers():
    return {"C1": "not_sure", "C2": "not_sure", "C3": "not_sure", "C12": "not_sure"}


def confirmation_clarifications():
    return [
        {
            "question_id": question_id,
            "follow_up_id": f"fu-{question_id}-not-sure",
            "response": "observed_consistently",
            "skipped": False,
        }
        for question_id in ("C1", "C2", "C3")
    ]


def test_submission_scores_only_explicitly_confirmed_answers(monkeypatch):
    client = FakeClient(
        {
            "assessment_questions": FOLLOW_UP_QUESTIONS,
            "assessment_answer_options": FULL_OPTIONS,
            "assessment_question_scoring": scoring_rules(),
            "assessment_history": [],
        }
    )
    install_child(monkeypatch, client, 18)

    result = service.calculate_child_assessment(
        access_token="token",
        child_id="child-1",
        answers=confirmation_answers(),
        clarifications=confirmation_clarifications(),
        confirmed_answers={
            "C1": "usually",
            "C2": "usually",
            "C3": "usually",
            "C12": "not_sure",
        },
    )

    assert result["counted_answers"] == 3
    assert result["not_sure_answers"] == 0
    assert result["status"] == "complete"
    assert result["concern_level"] == "low"
    assert result["original_answers"] == confirmation_answers()
    assert result["confirmed_answers"]["C1"] == "usually"
    assert len(result["clarifications"]) == 3
    assert result["response_patterns"] == []

    saved = service.save_assessment_history(
        access_token="token",
        parent_id="parent-1",
        child_id="child-1",
        answers=confirmation_answers(),
        result=result,
    )

    assert saved["answers"] == result["confirmed_answers"]
    metadata = saved["assessment_metadata"]
    assert metadata["original_answers"] == confirmation_answers()
    assert metadata["confirmed_answers"] == result["confirmed_answers"]
    assert metadata["clarifications"] == confirmation_clarifications()


def test_submission_without_confirmation_keeps_not_sure_unscored(monkeypatch):
    client = FakeClient(
        {
            "assessment_questions": FOLLOW_UP_QUESTIONS,
            "assessment_answer_options": FULL_OPTIONS,
            "assessment_question_scoring": scoring_rules(),
        }
    )
    install_child(monkeypatch, client, 18)

    result = service.calculate_child_assessment(
        access_token="token",
        child_id="child-1",
        answers=confirmation_answers(),
        clarifications=[
            {
                "question_id": "C1",
                "follow_up_id": "fu-C1-not-sure",
                "response": None,
                "skipped": True,
            }
        ],
    )

    assert result["counted_answers"] == 0
    assert result["not_sure_answers"] == 3
    assert result["status"] == "insufficient_information"
    assert result["confirmed_answers"] == confirmation_answers()
    assert result["clarifications"][0]["skipped"] is True


def test_confirmed_answer_change_without_clarification_is_flagged(monkeypatch):
    client = FakeClient(
        {
            "assessment_questions": FOLLOW_UP_QUESTIONS,
            "assessment_answer_options": FULL_OPTIONS,
            "assessment_question_scoring": scoring_rules(),
        }
    )
    install_child(monkeypatch, client, 18)

    result = service.calculate_child_assessment(
        access_token="token",
        child_id="child-1",
        answers=confirmation_answers(),
        confirmed_answers={
            "C1": "usually",
            "C2": "usually",
            "C3": "usually",
            "C12": "not_sure",
        },
    )

    codes = [item["code"] for item in result["response_patterns"]]
    assert codes == ["confirmed_answer_changed_without_clarification"]
    assert set(result["response_patterns"][0]["question_ids"]) == {
        "C1",
        "C2",
        "C3",
    }
    assert result["warnings"]


def test_questionnaire_age_above_60_is_rejected(monkeypatch):
    dob = add_months(date.today(), -61)
    client = FakeClient({})

    monkeypatch.setattr(service, "get_parent_supabase_client", lambda token: client)
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {
            "id": child_id,
            "date_of_birth": dob.isoformat(),
        },
    )

    try:
        service.get_child_questionnaire("token", "child-1")
    except ValueError as error:
        assert "60" in str(error)
    else:  # pragma: no cover
        raise AssertionError("Expected an age-range ValueError.")
