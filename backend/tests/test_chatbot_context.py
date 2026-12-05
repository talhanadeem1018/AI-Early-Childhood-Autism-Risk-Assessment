"""Targeted chatbot context tests (Task 1).

Uses the REAL ``ChatbotContextManager`` and the REAL assessment service against
an in-memory, database-shaped fake client (ISO date strings, nested results).
The context manager itself is not mocked.
"""

import uuid
from types import SimpleNamespace

import pytest

from app.modules.assessment import service as assessment_service
from app.modules.chatbot.context import ChatbotContextManager

PARENT = "parent-1"
CHILD = "child-1"
ASSESS = uuid.uuid4()


def _row(child_id=CHILD, parent_id=PARENT, dob="2024-01-15"):
    return {"id": child_id, "parent_id": parent_id, "child_name": "Ayesha",
            "date_of_birth": dob}


def _assessment(child_id=CHILD, parent_id=PARENT, created="2026-01-10T09:30:00Z",
                level="moderate", pct=40.0, total=8.0, maximum=20.0):
    return {
        "id": str(uuid.uuid4()),
        "child_id": child_id,
        "parent_id": parent_id,
        "age_years": 2, "age_months": 1, "total_months": 25,
        "age_group": "2 years",
        "answers": {"q1": "Sometimes"},
        "confirmed_answers": {"q1": "Usually"},
        "follow_up_responses": {"q1": "At home"},
        "concern_level": level,
        "concern_percentage": pct,
        "total_score": total,
        "maximum_score": maximum,
        "counted_answers": 10,
        "not_sure_answers": 1,
        "domains": {"communication": {"concern_percentage": 50.0}},
        "main_domains": {
            "communication": {"concern_percentage": 50.0, "counted_questions": 3,
                              "total_score": 3.0, "maximum_score": 6.0, "status": "available"},
            "social": {"concern_percentage": None, "counted_questions": 0,
                       "total_score": 0, "maximum_score": 0, "status": "insufficient_information"},
            "cognitive": {"concern_percentage": 30.0, "counted_questions": 2,
                         "total_score": 2.0, "maximum_score": 6.0, "status": "available"},
            "motor": {"concern_percentage": 20.0, "counted_questions": 2,
                      "total_score": 1.0, "maximum_score": 5.0, "status": "available"},
            "behavioral": {"concern_percentage": None, "counted_questions": 0,
                           "total_score": 0, "maximum_score": 0, "status": "insufficient_information"},
        },
        "parent_concerns": [{"question_id": "p1", "answer": "Yes"}],
        "disclaimer": "monitoring only",
        "guidance": {"title": "Moderate", "explanation": "some concerns",
                     "recommendations": ["See a pediatrician"], "warnings": [],
                     "domain_guidance": [], "disclaimer": "not a diagnosis"},
        "assessment_metadata": {
            "response_coverage_percentage": 90.0,
            "original_answers": {"q1": "Sometimes"},
            "confirmed_answers": {"q1": "Usually"},
            "clarifications": [{"question_id": "q1", "answer": "At home"}],
        },
        "created_at": created,
    }


class _Query:
    def __init__(self, store, name):
        self.store = store
        self.name = name
        self.filters = []
        self.in_filters = {}
        self.limit_n = None

    def select(self, *a, **k):
        return self

    def eq(self, col, val):
        self.filters.append((col, str(val)))
        return self

    def order(self, *a, **k):
        return self

    def in_(self, column, values):
        self.in_filters[column] = set(values)
        return self

    def limit(self, n):
        self.limit_n = n
        return self

    def execute(self):
        rows = list(self.store.tables.get(self.name, []))
        for col, val in self.filters:
            rows = [r for r in rows if str(r.get(col)) == val]
        for col, values in self.in_filters.items():
            rows = [r for r in rows if r.get(col) in values]
        count = len(rows)
        if self.limit_n is not None:
            rows = rows[: self.limit_n]
        return SimpleNamespace(data=rows, count=count)


class _Client:
    def __init__(self, store):
        self.store = store

    def table(self, name):
        return _Query(self.store, name)


class _Store:
    def __init__(self, tables):
        self.tables = tables


def _wire(monkeypatch, tables):
    store = _Store(tables)
    client = _Client(store)
    monkeypatch.setattr(
        assessment_service, "get_parent_supabase_client", lambda token: client
    )
    manager = ChatbotContextManager()
    monkeypatch.setattr(manager, "_parent_client", lambda token: client)
    return manager


def test_child_with_no_assessment(monkeypatch):
    manager = _wire(monkeypatch, {
        "children": [_row()],
        "assessment_history": [],
        "reports": [],
    })
    ctx = manager.get_child_context(CHILD, "tok", PARENT)
    assert ctx["child_name"] == "Ayesha"
    assert ctx["current_age_months"] is not None
    assert ctx["latest_assessment"] is None
    assert ctx["assessment_history_count"] == 0
    assert ctx["pdf_report_available"] is False
    assert ctx["recommended_activities"], "age-appropriate activities should be present"


def test_child_with_one_assessment_has_full_context(monkeypatch):
    a = _assessment()
    manager = _wire(monkeypatch, {
        "children": [_row()],
        "assessment_history": [a],
        "assessment_reports": [{"id": "r1", "child_id": CHILD, "parent_id": PARENT,
                                "content_type": "application/pdf", "status": "ready"}],
    })
    ctx = manager.get_child_context(CHILD, "tok", PARENT)
    latest = ctx["latest_assessment"]
    assert latest["total_score"] == 8.0 and latest["maximum_score"] == 20.0
    assert latest["concern"]["level"] == "moderate"
    assert latest["original_answers"] == {"q1": "Sometimes"}
    assert latest["confirmed_answers"] == {"q1": "Usually"}
    assert latest["follow_up_responses"] == [{"question_id": "q1", "answer": "At home"}]
    assert latest["parent_concerns"] == [{"question_id": "p1", "answer": "Yes"}]
    assert latest["guidance"]["title"] == "Moderate"
    assert set(latest["domain_results"]) == {
        "communication", "social", "cognitive", "motor", "behavioral"
    }
    assert latest["domain_results"]["social"]["concern_percentage"] is None
    assert ctx["pdf_report_available"] is True
    assert latest["age_at_assessment"]["total_months"] == 25
    assert ctx["current_age_months"] != latest["age_at_assessment"]["total_months"]


def test_child_with_multiple_assessments_latest_is_most_recent(monkeypatch):
    older = _assessment(created="2025-06-01T00:00:00Z", level="low", pct=10.0)
    newer = _assessment(created="2026-01-10T00:00:00Z", level="high", pct=70.0)
    manager = _wire(monkeypatch, {
        "children": [_row()],
        "assessment_history": [newer, older],
        "reports": [],
    })
    ctx = manager.get_child_context(CHILD, "tok", PARENT)
    assert ctx["assessment_history_count"] == 2
    assert ctx["latest_assessment"]["concern"]["level"] == "high"
    assert len(ctx["assessment_history"]) == 2


def test_recommended_activities_have_links_only_from_dataset(monkeypatch):
    manager = _wire(monkeypatch, {
        "children": [_row()],
        "assessment_history": [],
        "reports": [],
    })
    ctx = manager.get_child_context(CHILD, "tok", PARENT)
    for item in ctx["recommended_activities"]:
        if item["link"] is not None:
            assert item["link"].startswith("http")


def test_switching_children_changes_context(monkeypatch):
    second = uuid.uuid4()
    manager = _wire(monkeypatch, {
        "children": [_row(), _row(child_id=str(second), dob="2023-06-01")],
        "assessment_history": [],
        "reports": [],
    })
    first_ctx = manager.get_child_context(CHILD, "tok", PARENT)
    second_ctx = manager.get_child_context(str(second), "tok", PARENT)
    assert first_ctx["child_id"] == CHILD
    assert second_ctx["child_id"] == str(second)
    assert second_ctx["current_age_months"] > first_ctx["current_age_months"]


def test_unauthorized_child_access(monkeypatch):
    manager = _wire(monkeypatch, {
        "children": [_row(parent_id="other-parent")],
        "assessment_history": [],
        "reports": [],
    })
    with pytest.raises(PermissionError):
        manager.get_child_context(CHILD, "tok", PARENT)


def test_de_identify_removes_identifiers_but_keeps_context(monkeypatch):
    a = _assessment()
    manager = _wire(monkeypatch, {
        "children": [_row()],
        "assessment_history": [a],
        "reports": [],
    })
    ctx = manager.get_child_context(CHILD, "tok", PARENT)
    safe = manager.de_identify_context(ctx)
    assert "child_name" not in safe and "child_id" not in safe
    assert "Ayesha" not in str(safe)
    assert safe["current_age_months"] == ctx["current_age_months"]
    assert safe["latest_assessment"]["concern_level"] == "moderate"
    assert safe["latest_assessment"]["domain_results"]["social"]["concern_percentage"] is None
