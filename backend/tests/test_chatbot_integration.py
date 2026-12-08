"""Full chatbot integration tests with realistic database-shaped fixtures.

Uses the REAL ``ChatbotContextManager`` and ``DeterministicSummary`` (the context
manager is not mocked). The Supabase client is a small in-memory fake that
returns ISO date strings and nested assessment results exactly as the database
does, so integration type/field errors surface instead of being hidden.
"""

import uuid
from types import SimpleNamespace

import pytest
from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials
from fastapi.testclient import TestClient

from app.main import app
from app.modules.auth.dependencies import get_current_parent, security
from app.modules.chatbot import service as chatbot_service
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider
from app.modules.assessment import service as assessment_service

PARENT = "parent-1"
CHILD = "child-1"
ASSESS = uuid.uuid4()
CONV = uuid.uuid4()


def _assessment_row():
    return {
        "id": str(ASSESS),
        "child_id": CHILD,
        "parent_id": PARENT,
        "age_years": 2,
        "age_months": 1,
        "total_months": 25,
        "age_group": "2 years",
        "answers": {},
        "concern_level": "moderate",
        "concern_percentage": 40.0,
        "total_score": 8.0,
        "maximum_score": 20.0,
        "counted_answers": 10,
        "not_sure_answers": 1,
        "domains": {
            "communication": {
                "concern_percentage": 50.0,
                "counted_questions": 3,
                "eligible_questions": 3,
                "total_score": 3.0,
                "maximum_score": 6.0,
                "status": "available",
            }
        },
        "main_domains": {
            "communication": {
                "concern_percentage": 50.0,
                "counted_questions": 3,
                "total_score": 3.0,
                "maximum_score": 6.0,
                "status": "available",
            },
            "social": {
                "concern_percentage": None,
                "counted_questions": 0,
                "total_score": 0,
                "maximum_score": 0,
                "status": "insufficient_information",
            },
            "cognitive": {
                "concern_percentage": 30.0,
                "counted_questions": 2,
                "total_score": 2.0,
                "maximum_score": 6.0,
                "status": "available",
            },
            "motor": {
                "concern_percentage": 20.0,
                "counted_questions": 2,
                "total_score": 1.0,
                "maximum_score": 5.0,
                "status": "available",
            },
            "behavioral": {
                "concern_percentage": None,
                "counted_questions": 0,
                "total_score": 0,
                "maximum_score": 0,
                "status": "insufficient_information",
            },
        },
        "parent_concerns": [],
        "disclaimer": "This assessment is for developmental monitoring.",
        "guidance": {
            "title": "Moderate Developmental Concern",
            "explanation": "Some developmental concerns may require attention.",
            "recommendations": ["Discuss the results with a pediatrician."],
            "warnings": [],
            "domain_guidance": [],
            "disclaimer": "Not a medical diagnosis.",
        },
        "assessment_metadata": {"response_coverage_percentage": 90.0},
        "created_at": "2026-01-10T09:30:00Z",
    }


class _Store:
    def __init__(self):
        self.tables = {
            "children": [
                {
                    "id": CHILD,
                    "parent_id": PARENT,
                    "child_name": "Ayesha",
                    "date_of_birth": "2024-01-15",  # ISO string, not a date
                }
            ],
            "assessment_history": [_assessment_row()],
            "assessment_reports": [],
            "assessment_questions": [],
            "chatbot_conversations": [],
            "chatbot_messages": [],
        }


class _Query:
    def __init__(self, store, name):
        self.store = store
        self.name = name
        self.filters = []
        self.in_filters = {}
        self.order_by = None
        self.limit_n = None
        self.range_ = None
        self.insert_data = None
        self.update_data = None

    def select(self, *a, **k):
        return self

    def eq(self, column, value):
        self.filters.append((column, str(value)))
        return self

    def is_(self, column, value):
        return self.eq(column, None if value == "null" else value)

    def order(self, column, desc=False):
        self.order_by = (column, desc)
        return self

    def in_(self, column, values):
        self.in_filters[column] = set(values)
        return self

    def limit(self, n):
        self.limit_n = n
        return self

    def range(self, start, end):
        self.range_ = (start, end)
        return self

    def insert(self, data):
        self.insert_data = dict(data)
        return self

    def update(self, data):
        self.update_data = dict(data)
        return self

    def _rows(self):
        rows = [r for r in self.store.tables[self.name]]
        for col, val in self.filters:
            rows = [r for r in rows if str(r.get(col)) == val]
        for col, values in self.in_filters.items():
            rows = [r for r in rows if r.get(col) in values]
        if self.order_by:
            col, desc = self.order_by
            rows = sorted(rows, key=lambda r: str(r.get(col) or ""), reverse=desc)
        return rows

    def execute(self):
        if self.insert_data is not None:
            row = dict(self.insert_data)
            row.setdefault("id", str(uuid.uuid4()))
            row.setdefault("created_at", f"2026-02-01T00:00:00.{len(self.store.tables[self.name]):06d}Z")
            self.store.tables[self.name].append(row)
            return SimpleNamespace(data=[row])
        if self.update_data is not None:
            updated = []
            for r in self.store.tables[self.name]:
                if all(str(r.get(c)) == v for c, v in self.filters):
                    r.update(self.update_data)
                    updated.append(r)
            return SimpleNamespace(data=updated)
        rows = self._rows()
        count = len(rows)
        if self.range_:
            start, end = self.range_
            rows = rows[start : end + 1]
        if self.limit_n is not None:
            rows = rows[: self.limit_n]
        return SimpleNamespace(data=rows, count=count)


class _Client:
    def __init__(self, store):
        self.store = store

    def table(self, name):
        return _Query(self.store, name)


@pytest.fixture()
def wired(monkeypatch):
    store = _Store()
    parent_client = _Client(store)
    service_client = _Client(store)

    monkeypatch.setattr(chatbot_service.repository, "_client", lambda token: parent_client)
    monkeypatch.setattr(
        chatbot_service.repository, "_service_client", lambda: service_client
    )
    monkeypatch.setattr(
        chatbot_service.context_manager, "_parent_client", lambda token: parent_client
    )
    monkeypatch.setattr(
        assessment_service, "get_parent_supabase_client", lambda token: parent_client
    )

    async def _async_parent():
        return SimpleNamespace(id=PARENT)

    app.dependency_overrides[get_current_parent] = _async_parent
    app.dependency_overrides[security] = lambda: HTTPAuthorizationCredentials(
        scheme="Bearer", credentials="test-token"
    )
    yield store
    app.dependency_overrides.pop(get_current_parent, None)
    app.dependency_overrides.pop(security, None)


def _client():
    return TestClient(app)


def test_message_natural_response_and_persistence(wired):
    resp = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "hello", "language": "en", "child_id": CHILD},
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["child_name"] == "Ayesha"
    assert "2 years" in body["child_age"]
    msgs = wired.tables["chatbot_messages"]
    assert [m["role"] for m in msgs] == ["user", "assistant"]
    # No raw dict / None leaked into stored assistant content.
    assert "{'" not in msgs[1]["content"]
    assert "None" not in msgs[1]["content"]


def test_history_returns_messages(wired):
    _client().post(
        "/api/v1/chatbot/message",
        json={"message": "hi", "child_id": CHILD},
    )
    resp = _client().get(f"/api/v1/chatbot/history/{CHILD}")
    assert resp.status_code == 200, resp.text
    assert len(resp.json()) == 2


def test_summary_is_natural_and_complete(wired):
    resp = _client().post(f"/api/v1/chatbot/summary/{ASSESS}")
    assert resp.status_code == 200, resp.text
    summaries = [m for m in wired.tables["chatbot_messages"] if m["message_type"] == "assessment_summary"]
    assert len(summaries) == 1
    content = summaries[0]["content"]
    assert "Ayesha" in content
    assert "Assessment score: 8.0 out of 20.0" in content
    assert "Developmental concern index: 40.0%" in content
    assert "Communication" in content
    assert "non-diagnostic" in content.lower()
    assert "None" not in content
    assert "{'" not in content


def test_summary_idempotent(wired):
    _client().post(f"/api/v1/chatbot/summary/{ASSESS}")
    _client().post(f"/api/v1/chatbot/summary/{ASSESS}")
    summaries = [m for m in wired.tables["chatbot_messages"] if m["message_type"] == "assessment_summary"]
    assert len(summaries) == 1


def test_malformed_summary_repaired_in_place(wired):
    # Pre-store a malformed legacy summary (raw dict / None output).
    wired.tables["chatbot_conversations"].append({"id": str(CONV), "parent_id": PARENT, "child_id": CHILD})
    wired.tables["chatbot_messages"].append(
        {
            "id": str(uuid.uuid4()),
            "conversation_id": str(CONV),
            "role": "assistant",
            "message_type": "assessment_summary",
            "content": "Child score: None\nAge at assessment: {'total_months': 25}",
            "language": "en",
            "assessment_id": str(ASSESS),
            "metadata": {"source": "backend"},
            "request_id": str(uuid.uuid4()),
            "status": "sent",
            "created_at": "2026-01-01T00:00:00Z",
        }
    )
    resp = _client().post(f"/api/v1/chatbot/summary/{ASSESS}")
    assert resp.status_code == 200, resp.text
    summaries = [m for m in wired.tables["chatbot_messages"] if m["message_type"] == "assessment_summary"]
    assert len(summaries) == 1  # repaired, not duplicated
    assert "None" not in summaries[0]["content"]
    assert "Ayesha" in summaries[0]["content"]


def test_provider_failure_falls_back(wired, monkeypatch):
    class _Boom:
        source = "gemini"

        def reply(self, **kwargs):
            raise RuntimeError("provider down")

    monkeypatch.setattr(chatbot_service, "_create_provider", lambda: _Boom())
    resp = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "how is my child", "child_id": CHILD},
    )
    assert resp.status_code == 200, resp.text
    assert resp.json()["response_source"] == "deterministic"
    assert resp.json()["safety_notice"]


def test_cross_parent_isolation(wired):
    wired.tables["children"][0]["parent_id"] = "other-parent"
    resp = _client().get(f"/api/v1/chatbot/history/{CHILD}")
    assert resp.status_code == 403


# ---------------------------------------------------------------------------
# Multi-turn acceptance tests (deterministic provider, real context manager)
# ---------------------------------------------------------------------------

@pytest.fixture()
def deterministic(wired, monkeypatch):
    monkeypatch.setattr(
        chatbot_service, "_create_provider", lambda: DeterministicProvider()
    )
    return wired


def _post(message, child_id=CHILD, language="en"):
    return _client().post(
        "/api/v1/chatbot/message",
        json={"message": message, "language": language, "child_id": child_id},
    )


@pytest.fixture
def recorded_child(deterministic):
    tables = deterministic.tables
    latest = tables["assessment_history"][0]
    latest["assessment_metadata"].update({
        "original_answers": {"a": "not_sure", "b": "not_sure", "c": "usually", "d": "sometimes"},
        "confirmed_answers": {"a": "rarely", "b": "not_sure", "c": "usually", "d": "sometimes"},
        "clarifications": [{"question_id": "a", "follow_up_id": "fu-a-not-sure",
                            "response": "observed_occasionally"}],
    })
    latest["parent_concerns"] = [{"question_id": "p", "answer": "sometimes"}]
    tables["assessment_questions"] = [
        {"id": key, "text": text, "is_active": False} for key, text in
        [("a", "Copies a gesture?"), ("b", "Turns toward sound?"),
         ("c", "Looks up?"), ("d", "Takes turns?"), ("p", "Concern about sleep?")]
    ]
    tables["assessment_history"].append({
        **latest, "id": str(uuid.uuid4()), "created_at": "2025-06-01",
        "concern_level": "low", "concern_percentage": 10.0,
    })
    tables["assessment_reports"].append({
        "id": "report", "child_id": CHILD, "parent_id": PARENT,
        "status": "ready", "content_type": "application/pdf",
    })
    return tables


@pytest.mark.parametrize(("question", "expected"), [
    ("What is my child's name?", ["Ayesha"]),
    ("How old is my child?", ["years", "months"]),
    ("Explain my child's latest assessment.", ["2026-01-10", "8.0 out of 20.0", "40.0%", "moderate", "90.0%"]),
    ("Why did my child receive this concern level?", ["8.0 out of 20.0", "Scored answers: 10", "Copies a gesture? — rarely"]),
    ("Which questions did I answer Rarely?", ["Final answers", "Copies a gesture? — rarely"]),
    ("Which questions did I answer Not Sure?", ["Turns toward sound? — not sure"]),
    ("What were my original answers?", ["Original answers", "Copies a gesture? — not sure"]),
    ("Which answers did I confirm or change?", ["rarely (changed from not sure)", "usually (same as original)"]),
    ("What were my follow-up responses?", ["Copies a gesture?", "You selected Not Sure", "I have seen this only occasionally"]),
    ("What concerns did I mention?", ["Concern about sleep? — sometimes"]),
    ("Explain my child's communication development.", ["Communication", "50.0%"]),
    ("Explain my child's social interaction.", ["Social", "no scored information"]),
    ("Explain my child's cognitive development.", ["Cognitive", "30.0%"]),
    ("Explain my child's motor development.", ["Motor", "20.0%"]),
    ("Explain my child's behavioral indicators.", ["Behaviour", "no scored information"]),
    ("How many assessments have I completed?", ["Completed assessments: 2"]),
    ("Tell me about my previous assessment.", ["Previous", "2025-06-01", "low", "10.0%"]),
    ("Is my PDF report available?", ["PDF report is ready"]),
    ("What activities are suitable for my child?", ["age-appropriate"]),
])
def test_recorded_child_communication(recorded_child, question, expected):
    response = _post(question)
    assert response.status_code == 200, response.text
    body = response.json()
    for part in expected:
        assert part.casefold() in body["reply"].casefold()
    if question.startswith("How old"):
        assert body["reply"] == body["child_age"]
    if "activities" in question:
        assert body["recommended_activity_ids"] and body["recommended_activities"]
    if "previous" in question:
        assert body["referenced_assessment_ids"] == [recorded_child["assessment_history"][1]["id"]]
    if "answer Not Sure" in question:
        assert "Copies a gesture?" not in body["reply"]


def test_answer_filters_missing_labels_and_saved_guidance(recorded_child):
    assert "Looks up? — usually" in _post("Which questions did I answer Usually?").json()["reply"]
    assert "Takes turns? — sometimes" in _post("Which questions did I answer Sometimes?").json()["reply"]
    assert "Discuss the results with a pediatrician." in _post("What is my guidance?").json()["reply"]
    latest = recorded_child["assessment_history"][0]
    latest["assessment_metadata"] = None
    latest["answers"] = {"retired": "sometimes"}
    assert "original answers are unavailable" in _post("My original answers?").json()["reply"].lower()
    assert "Question retired (wording unavailable) — sometimes" in _post("My confirmed answers?").json()["reply"]
    assert "unavailable" in _post("My follow-up responses?").json()["reply"]


def test_private_records_are_scoped_to_selected_child(recorded_child):
    second = str(uuid.uuid4())
    recorded_child["children"].append({**recorded_child["children"][0], "id": second, "child_name": "Second"})
    for question in ("My confirmed answers?", "What concerns did I mention?", "My follow-up responses?"):
        answer = _post(question, second).json()["reply"]
        assert "unavailable" in answer.lower()
        assert "sleep" not in answer and "gesture" not in answer
    assert "no ready PDF" in _post("Is my PDF report available?", second).json()["reply"]
    recorded_child["assessment_reports"][0]["status"] = "failed"
    assert "no ready PDF" in _post("Is my PDF report available?").json()["reply"]


def test_partial_answers_and_skipped_follow_up(recorded_child):
    audit = recorded_child["assessment_history"][0]["assessment_metadata"]
    del audit["confirmed_answers"]["d"]
    audit["clarifications"][0].update(response=None, skipped=True)
    assert "Takes turns?" in _post("Which questions were unanswered?").json()["reply"]
    reply = _post("What were my follow-up responses?").json()["reply"]
    assert "skipped" in reply and "occasionally" not in reply


def test_history_count_includes_rows_beyond_context_window(recorded_child):
    previous = recorded_child["assessment_history"][1]
    for _ in range(7):
        recorded_child["assessment_history"].append({**previous, "id": str(uuid.uuid4())})
    assert "Completed assessments: 9" in _post("How many assessments have I completed?").json()["reply"]


def test_record_lookup_failure_and_missing_dob(recorded_child):
    del recorded_child["assessment_reports"]
    recorded_child["children"][0]["date_of_birth"] = None
    assert "could not be verified" in _post("Is my PDF report available?").json()["reply"]
    assert "unavailable" in _post("How old is my child?").json()["reply"].lower()
    assert _post("What activities are suitable for my child?").json()["recommended_activities"] == []


def test_recorded_context_is_local_only(recorded_child):
    manager = chatbot_service.context_manager
    ctx = manager.get_child_context(CHILD, "tok", PARENT)
    safe = manager.de_identify_context(ctx)
    assert ctx["latest_assessment"]["question_labels"]["p"] == "Concern about sleep?"
    for private in ("Ayesha", "question_labels", "sleep?", "original_answers",
                    "confirmed_answers", "follow_up_responses", "observed_occasionally",
                    "parent_concerns", "guidance", "pdf_report_available"):
        assert private not in str(safe)


def test_multi_turn_yes_answers_followup(deterministic):
    first = _post("explain my child's result")
    assert first.status_code == 200, first.text
    first_reply = first.json()["reply"]

    second = _post("yes")
    assert second.status_code == 200, second.text
    body = second.json()
    # The follow-up must be answered, not the same explanation repeated.
    assert body["reply"] != first_reply
    assert body["recommended_activities"], "affirmative follow-up should recommend activities"


def test_activities_have_approved_links(deterministic):
    resp = _post("suggest home activities")
    cards = resp.json()["recommended_activities"]
    assert cards
    for card in cards:
        if card.get("link"):
            assert card["link"].startswith("http")


def test_domain_explanation(deterministic):
    resp = _post("explain the developmental domains")
    reply = resp.json()["reply"].lower()
    assert "communication" in reply
    assert "social" in reply


def test_compare_two_assessments(deterministic):
    earlier = _assessment_row()
    earlier["id"] = str(uuid.uuid4())
    earlier["created_at"] = "2025-06-01T00:00:00Z"
    earlier["concern_level"] = "low"
    earlier["concern_percentage"] = 10.0
    earlier["total_months"] = 18
    deterministic.tables["assessment_history"].append(earlier)

    resp = _post("compare the assessments")
    reply = resp.json()["reply"].lower()
    assert "previous" in reply or "latest" in reply
    assert "clinical" in reply  # must caution against clinical claims


def test_urdu_response(deterministic):
    resp = _post("میرے بچے کی نشوونما کیسے ہے؟")
    body = resp.json()
    assert body["language"] == "ur"
    assert any("\u0600" <= ch <= "\u06FF" for ch in body["reply"])


def test_roman_urdu_response(deterministic):
    resp = _post("aap ka bacha kaisa hai")
    assert resp.json()["language"] == "roman_ur"


def test_malformed_summary_repaired_on_history(deterministic):
    deterministic.tables["chatbot_conversations"].append(
        {"id": str(CONV), "parent_id": PARENT, "child_id": CHILD,
         "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}
    )
    deterministic.tables["chatbot_messages"].append(
        {
            "id": str(uuid.uuid4()),
            "conversation_id": str(CONV),
            "role": "assistant",
            "message_type": "assessment_summary",
            "content": "Child score: None\nAge: {'total_months': 25}",
            "language": "en",
            "assessment_id": str(ASSESS),
            "metadata": {"source": "backend"},
            "request_id": str(uuid.uuid4()),
            "status": "sent",
            "created_at": "2026-01-01T00:00:00Z",
        }
    )
    resp = _client().get(f"/api/v1/chatbot/history/{CHILD}")
    assert resp.status_code == 200, resp.text
    summaries = [m for m in resp.json() if m.get("message_type") == "assessment_summary"]
    assert len(summaries) == 1
    assert "None" not in summaries[0]["content"]
    assert "Ayesha" in summaries[0]["content"]
    # Repair must not duplicate the stored row.
    stored = [m for m in deterministic.tables["chatbot_messages"] if m["message_type"] == "assessment_summary"]
    assert len(stored) == 1


def test_separate_conversations_per_child(deterministic):
    # Add a second child with its own assessment.
    second_child = uuid.uuid4()
    deterministic.tables["children"].append(
        {
            "id": str(second_child),
            "parent_id": PARENT,
            "child_name": "Bilal",
            "date_of_birth": "2023-06-01",
        }
    )
    first = _post("hello child one", child_id=CHILD)
    assert first.status_code == 200
    second = _post("hello child two", child_id=str(second_child))
    assert second.status_code == 200
    assert second.json()["child_name"] == "Bilal"

    hist_one = _client().get(f"/api/v1/chatbot/history/{CHILD}").json()
    hist_two = _client().get(f"/api/v1/chatbot/history/{second_child}").json()
    assert len(hist_one) == 2
    assert len(hist_two) == 2
    # Histories are isolated.
    assert all(m["conversation_id"] != hist_two[0]["conversation_id"] for m in hist_one)
