"""Multiple-conversation support for the chatbot (Task 3).

Uses the real service, repository and context manager against a small in-memory
Supabase fake. Covers conversation creation/listing, independent per-conversation
memory, switching, preserved assessment context, backward compatibility,
unauthorized access and parent/child isolation. No live Supabase is used.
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
        self.clock = 0
        self.tables = {
            "children": [
                {
                    "id": CHILD,
                    "parent_id": PARENT,
                    "child_name": "Ayesha",
                    "date_of_birth": "2024-01-15",
                }
            ],
            "assessment_history": [_assessment_row()],
            "chatbot_conversations": [],
            "chatbot_messages": [],
        }

    def tick(self):
        self.clock += 1
        return f"2026-02-01T00:00:{self.clock:02d}Z"


class _Query:
    def __init__(self, store, name):
        self.store = store
        self.name = name
        self.filters = []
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

    def order(self, column, desc=False):
        self.order_by = (column, desc)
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
        if self.order_by:
            col, desc = self.order_by
            rows = sorted(rows, key=lambda r: str(r.get(col) or ""), reverse=desc)
        return rows

    def execute(self):
        if self.insert_data is not None:
            row = dict(self.insert_data)
            row.setdefault("id", str(uuid.uuid4()))
            stamp = self.store.tick()
            row.setdefault("created_at", stamp)
            row.setdefault("updated_at", stamp)
            row.setdefault("title", None)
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
        if self.range_:
            start, end = self.range_
            rows = rows[start : end + 1]
        if self.limit_n is not None:
            rows = rows[: self.limit_n]
        return SimpleNamespace(data=rows)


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
    monkeypatch.setattr(
        chatbot_service, "_create_provider", lambda: DeterministicProvider()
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


def _new_conversation(child_id=CHILD, title=None):
    return _client().post(
        "/api/v1/chatbot/conversations",
        params={"child_id": child_id},
        json={"title": title} if title is not None else {},
    )


def _post(message, child_id=CHILD, conversation_id=None, language="en"):
    body = {"message": message, "language": language, "child_id": child_id}
    if conversation_id is not None:
        body["conversation_id"] = conversation_id
    return _client().post("/api/v1/chatbot/message", json=body)


def _history(child_id=CHILD, conversation_id=None):
    params = {"conversation_id": conversation_id} if conversation_id else {}
    return _client().get(f"/api/v1/chatbot/history/{child_id}", params=params)


def test_create_multiple_conversations_for_one_child(wired):
    first = _new_conversation(title="First chat")
    second = _new_conversation(title="Second chat")
    assert first.status_code == 200, first.text
    assert second.status_code == 200, second.text
    assert first.json()["id"] != second.json()["id"]
    assert first.json()["title"] == "First chat"
    assert second.json()["title"] == "Second chat"
    assert len(wired.tables["chatbot_conversations"]) == 2


def test_list_conversations_returns_titles_and_dates(wired):
    _new_conversation(title="Alpha")
    _new_conversation(title="Beta")
    resp = _client().get(f"/api/v1/chatbot/conversations/{CHILD}")
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert len(body) == 2
    assert {c["title"] for c in body} == {"Alpha", "Beta"}
    for conversation in body:
        assert conversation["created_at"]
        assert conversation["updated_at"]
        assert conversation["child_id"] == CHILD
        assert conversation["parent_id"] == PARENT


def test_conversations_have_independent_memory(wired):
    conv_a = _new_conversation(title="A").json()["id"]
    conv_b = _new_conversation(title="B").json()["id"]

    assert _post("explain my child's result", conversation_id=conv_a).status_code == 200
    assert _post("hello", conversation_id=conv_b).status_code == 200

    hist_a = _history(conversation_id=conv_a).json()
    hist_b = _history(conversation_id=conv_b).json()
    assert len(hist_a) == 2
    assert len(hist_b) == 2
    assert all(m["conversation_id"] == conv_a for m in hist_a)
    assert all(m["conversation_id"] == conv_b for m in hist_b)
    # Each conversation keeps only its own messages; nothing is copied across.
    assert hist_a[0]["content"] == "explain my child's result"
    assert hist_b[0]["content"] == "hello"
    assert len(hist_a) == 2 and len(hist_b) == 2


def test_switching_conversations_loads_only_selected_messages(wired):
    conv_a = _new_conversation(title="A").json()["id"]
    conv_b = _new_conversation(title="B").json()["id"]

    _post("first in A", conversation_id=conv_a)
    assert len(_history(conversation_id=conv_a).json()) == 2
    assert _history(conversation_id=conv_b).json() == []

    _post("first in B", conversation_id=conv_b)
    assert len(_history(conversation_id=conv_a).json()) == 2
    assert len(_history(conversation_id=conv_b).json()) == 2


def test_new_conversation_preserves_assessment_context(wired):
    conv = _new_conversation(title="Fresh").json()["id"]
    resp = _post("explain my child's result", conversation_id=conv)
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["child_name"] == "Ayesha"
    assert "2 years" in body["child_age"]
    # The brand-new conversation has no prior messages to copy.
    assert len(_history(conversation_id=conv).json()) == 2


def test_message_without_conversation_id_uses_latest(wired):
    first = _new_conversation(title="First").json()["id"]
    second = _new_conversation(title="Second").json()["id"]

    resp = _post("hello")
    assert resp.status_code == 200, resp.text
    # Newest conversation (second) is selected when none is supplied.
    assert _history().json()[0]["conversation_id"] == second
    assert all(m["conversation_id"] != first for m in _history().json())


def test_existing_conversation_compatibility(wired):
    # A single conversation created by the legacy path still works.
    legacy = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "hi", "child_id": CHILD},
    )
    assert legacy.status_code == 200, legacy.text
    history = _client().get(f"/api/v1/chatbot/history/{CHILD}")
    assert history.status_code == 200
    assert len(history.json()) == 2


def test_unauthorized_conversation_access(wired):
    conv = _new_conversation().json()["id"]
    # A conversation owned by another parent must not be readable.
    wired.tables["chatbot_conversations"][0]["parent_id"] = "other-parent"
    resp = _history(conversation_id=conv)
    assert resp.status_code == 403
    sent = _post("hello", conversation_id=conv)
    assert sent.status_code == 403


def test_conversation_child_mismatch_is_rejected(wired):
    second_child = uuid.uuid4()
    wired.tables["children"].append(
        {
            "id": str(second_child),
            "parent_id": PARENT,
            "child_name": "Bilal",
            "date_of_birth": "2023-06-01",
        }
    )
    conv = _new_conversation(child_id=str(second_child)).json()["id"]
    # The conversation belongs to Bilal, not Ayesha.
    resp = _history(child_id=CHILD, conversation_id=conv)
    assert resp.status_code == 403
    sent = _post("hello", child_id=CHILD, conversation_id=conv)
    assert sent.status_code == 403


def test_isolation_between_children(wired):
    second_child = uuid.uuid4()
    wired.tables["children"].append(
        {
            "id": str(second_child),
            "parent_id": PARENT,
            "child_name": "Bilal",
            "date_of_birth": "2023-06-01",
        }
    )
    _new_conversation(child_id=CHILD, title="Ayesha chat")
    _new_conversation(child_id=str(second_child), title="Bilal chat")

    one = _client().get(f"/api/v1/chatbot/conversations/{CHILD}").json()
    two = _client().get(f"/api/v1/chatbot/conversations/{second_child}").json()
    assert [c["title"] for c in one] == ["Ayesha chat"]
    assert [c["title"] for c in two] == ["Bilal chat"]


def test_message_routing_during_switching(wired):
    conv_a = _new_conversation(title="A").json()["id"]
    conv_b = _new_conversation(title="B").json()["id"]

    _post("a1", conversation_id=conv_a)
    _post("b1", conversation_id=conv_b)
    _post("a2", conversation_id=conv_a)

    hist_a = _history(conversation_id=conv_a).json()
    hist_b = _history(conversation_id=conv_b).json()
    assert [m["content"] for m in hist_a if m["role"] == "user"] == ["a1", "a2"]
    assert [m["content"] for m in hist_b if m["role"] == "user"] == ["b1"]
    assert all(m["conversation_id"] == conv_a for m in hist_a)
    assert all(m["conversation_id"] == conv_b for m in hist_b)