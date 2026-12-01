from app.modules.assessment.eligibility import (
    filter_eligible_questions,
    is_question_eligible,
)


def question(question_id, **overrides):
    data = {
        "id": question_id,
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "question_type": "developmental",
        "domain": "cognitive",
        "sort_order": 1,
    }
    data.update(overrides)
    return data


def test_c9_is_excluded_at_16_months_and_included_at_18_months():
    c9 = question("C9", display_from_months=18)

    assert is_question_eligible(c9, 16) is False
    assert is_question_eligible(c9, 17) is False
    assert is_question_eligible(c9, 18) is True


def test_inactive_question_is_excluded():
    assert is_question_eligible(question("C1", is_active=False), 20) is False


def test_min_and_max_age_bounds_are_applied():
    assert is_question_eligible(question("C1"), 11) is False
    assert is_question_eligible(question("C1"), 12) is True
    assert is_question_eligible(question("C1"), 23) is True
    assert is_question_eligible(question("C1"), 24) is False


def test_nullable_bounds_mean_no_restriction():
    unrestricted = question(
        "C1",
        min_age_months=None,
        max_age_months=None,
        display_from_months=None,
    )

    assert is_question_eligible(unrestricted, 0) is True
    assert is_question_eligible(unrestricted, 60) is True


def test_filter_preserves_order_and_supports_dynamic_count():
    questions = [
        question("A1", min_age_months=0, max_age_months=5, sort_order=1),
        question("A2", min_age_months=0, max_age_months=5, sort_order=2),
        question("A3", min_age_months=0, max_age_months=5, sort_order=3),
        question("C1", min_age_months=12, max_age_months=23, sort_order=4),
        question("C9", min_age_months=12, max_age_months=23, sort_order=5, display_from_months=18),
        question("C12", min_age_months=12, max_age_months=23, sort_order=6, question_type="parent_concern"),
    ]

    eligible = filter_eligible_questions(questions, 16)

    assert [item["id"] for item in eligible] == ["C1", "C12"]
    assert len(eligible) != 12


def test_empty_question_list_is_handled():
    assert filter_eligible_questions([], 20) == []
