"""Repository-level tests for the chatbot persistence corrections.

Covers: service-client writes for both roles, authenticated ownership
validation, per-role request idempotency (including unique-violation retries),
role-scoped request lookup, and assessment-summary shape (assistant + valid
assessment reference). No live Supabase is used.
"""

import uuid
from types import SimpleNamespace

import pytest

from app.modules.chatbot.repository import ChatbotRepository

CONV = uuid.uuid4()
PARENT = "parent-1"
CHILD = "child-1"
ASSESS = uuid.uuid4()


class FakeQuery:
    def __init__(self, rows, raise_unique=False):
        self.rows = list(rows)
        self.raise_unique = raise_unique
        self.inserted = None
        self.eq_calls = []

    def select(self, *a, **k):
        return self

    def eq(self, column, value):
        self.eq_calls.append((column, str(value)))
        self.rows = [r for r in self.rows if str(r.get(column)) == str(value)]
        return self

    def order(self, *a, **k):
        return self

    def limit(self, n):
        self.rows = self.rows[:n]
        return self

    def range(self, start, end):
        self.rows = self.rows[start : end + 1]
        return self

    def insert(self, data):
        self.inserted = dict(data)
        return self

    def execute(self):
        if self.inserted is not None:
            if self.raise_unique:
                raise RuntimeError("duplicate key value violates unique constraint")
            return SimpleNamespace(data=[self.inserted])
        return SimpleNamespace(data=self.rows)


class FakeServiceClient:
    def __init__(self, tables=None, raise_unique=False):
        self.tables = tables or {}
        self.raise_unique = raise_unique
        self.inserts = []

    def table(self, name):
        return FakeQuery(self.tables.get(name, []), raise_unique=self.raise_unique)

    def insert_recording(self, name):
        # helper to capture inserts
        return self


def _repo(conversations, messages=None, raise_unique=False):
    repo = ChatbotRepository()
    parent_client = SimpleNamespace(
        table=lambda name: FakeQuery(
            conversations if name == "chatbot_conversations" else (messages or [])
        )
    )
    service = FakeServiceClient(
        tables={"chatbot_messages": messages or []}, raise_unique=raise_unique
    )
    # capture inserts made through the service client
    original_table = service.table

    def table(name):
        q = original_table(name)
        if name == "chatbot_messages":
            base_execute = q.execute

            def execute():
                if q.inserted is not None:
                    service.inserts.append(dict(q.inserted))
                return base_execute()

            q.execute = execute
        return q

    service.table = table
    repo._client = lambda token: parent_client
    repo._service_client = lambda: service
    return repo, service


CONV_ROW = {"id": str(CONV), "parent_id": PARENT, "child_id": CHILD}


def test_both_roles_written_through_service_client():
    repo, service = _repo([CONV_ROW])
    repo.add_message(CONV, "tok", PARENT, "user", "hi", "en", request_id=uuid.uuid4())
    repo.add_message(
        CONV, "tok", PARENT, "assistant", "hello", "en", request_id=uuid.uuid4()
    )
    assert [i["role"] for i in service.inserts] == ["user", "assistant"]


def test_add_message_rejects_non_owner():
    other = {"id": str(CONV), "parent_id": "other", "child_id": CHILD}
    repo, _ = _repo([other])
    with pytest.raises(PermissionError):
        repo.add_message(CONV, "tok", PARENT, "user", "hi", "en")


def test_request_id_unique_violation_returns_existing():
    rid = uuid.uuid4()
    existing = {
        "id": uuid.uuid4(),
        "conversation_id": str(CONV),
        "request_id": str(rid),
        "role": "assistant",
        "content": "stored",
    }
    repo, _ = _repo([CONV_ROW], messages=[existing], raise_unique=True)
    result = repo.add_message(
        CONV, "tok", PARENT, "assistant", "new", "en", request_id=rid
    )
    assert result["content"] == "stored"


def test_get_message_by_request_id_filters_by_role():
    repo, _ = _repo([CONV_ROW])
    repo._client = lambda token: SimpleNamespace(
        table=lambda name: FakeQuery([])
    )
    # capture eq calls
    captured = {}

    class Q(FakeQuery):
        def eq(self, column, value):
            captured[column] = str(value)
            return super().eq(column, value)

    repo._client = lambda token: SimpleNamespace(table=lambda name: Q([]))
    repo.get_message_by_request_id(uuid.uuid4(), "tok", CONV, role="assistant")
    assert captured.get("role") == "assistant"
    assert captured.get("conversation_id") == str(CONV)


def test_summary_is_assistant_with_assessment_reference():
    repo, service = _repo([CONV_ROW])
    saved = repo.create_assessment_summary(
        conversation_id=CONV,
        assessment_id=ASSESS,
        access_token="tok",
        parent_id=PARENT,
        content="summary",
        language="en",
        metadata={"source": "backend"},
    )
    assert saved["role"] == "assistant"
    assert saved["message_type"] == "assessment_summary"
    assert saved["assessment_id"] == str(ASSESS)
    assert service.inserts, "summary must be written through the service client"


def test_summary_requires_backend_source():
    repo, _ = _repo([CONV_ROW])
    with pytest.raises(PermissionError):
        repo.create_assessment_summary(
            conversation_id=CONV,
            assessment_id=ASSESS,
            access_token="tok",
            parent_id=PARENT,
            content="x",
            language="en",
            metadata={"source": "client"},
        )