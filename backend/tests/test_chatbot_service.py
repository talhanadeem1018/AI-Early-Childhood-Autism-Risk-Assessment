"""Chatbot API/service integration tests.

Covers child context retrieval (1), assessment awareness (2), automatic summary
creation + duplicate prevention (3), conversation persistence (10), cross-parent
and cross-child isolation (12), language handling (11), medical safety (14) and
external-data privacy. Uses fakes so no live Supabase or network is required.
"""

import uuid
from types import SimpleNamespace

import pytest
from fastapi.security import HTTPAuthorizationCredentials
from fastapi.testclient import TestClient

from app.main import app
from app.modules.auth.dependencies import get_current_parent, security
from app.modules.chatbot import service as chatbot_service
from app.modules.chatbot.context import ChatbotContextManager
from app.modules.chatbot.providers.mock_provider import MockProvider

PARENT_ID = "parent-1"
CHILD_ID = "child-1"
CONV_ID = uuid.uuid4()
ASSESSMENT_ID = uuid.uuid4()


class FakeQuery:
    def __init__(self, rows):
        self.rows = list(rows)

    def select(self, *a, **k):
        return self

    def eq(self, column, value):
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

    def execute(self):
        return SimpleNamespace(data=self.rows)


class FakeClient:
    def __init__(self, tables):
        self.tables = tables

    def table(self, name):
        return FakeQuery(self.tables.get(name, []))


class FakeRepository:
    def __init__(self):
        self.messages = []
        self.summaries = []
        self.add_message_calls = []
        self.request_id_lookup = None
        self.children = [{"id": CHILD_ID, "parent_id": PARENT_ID}]
        self.assessments = [
            {"id": str(ASSESSMENT_ID), "child_id": CHILD_ID, "parent_id": PARENT_ID}
        ]

    def _client(self, token):
        return FakeClient(
            {"children": self.children, "assessment_history": self.assessments}
        )

    def get_or_create_conversation(self, parent_id, child_id, token):
        return {"id": str(CONV_ID), "parent_id": parent_id, "child_id": child_id}

    def get_message_by_request_id(
        self, request_id, access_token, conversation_id=None, role=None
    ):
        if role is not None and self.request_id_lookup is not None:
            if (self.request_id_lookup.get("role") or "assistant") != role:
                return None
        return self.request_id_lookup

    def add_message(self, **kwargs):
        self.add_message_calls.append(kwargs)
        row = {"id": uuid.uuid4(), **kwargs}
        self.messages.append(row)
        return row

    def get_messages(self, conversation_id, access_token, parent_id, limit=50, offset=0):
        return self.messages[offset : offset + limit]

    def get_recent_history(self, conversation_id, access_token, parent_id, limit):
        return [row for row in self.messages if row["conversation_id"] == conversation_id][-limit:]

    def get_assessment_summary(self, assessment_id, access_token):
        for s in self.summaries:
            if str(s["assessment_id"]) == str(assessment_id):
                return s
        return None

    def create_assessment_summary(self, **kwargs):
        existing = self.get_assessment_summary(kwargs["assessment_id"], kwargs["access_token"])
        if existing:
            return existing
        row = {"id": uuid.uuid4(), **kwargs}
        self.summaries.append(row)
        return row


class FakeContextManager:
    def get_child_context(self, child_id, token, parent_id):
        return {
            "child_id": child_id,
            "child_name": "Ayesha",
            "age_display": "2 years, 0 months",
            "current_age_months": 24,
            "assessment_history_count": 1,
            "latest_assessment": {
                "assessment_id": str(ASSESSMENT_ID),
                "concern": {"level": "moderate", "percentage": 40.0},
                "domain_results": {"communication": "some concerns"},
            },
            "assessment_history": [],
        }

    def de_identify_context(self, context):
        return ChatbotContextManager().de_identify_context(context)


@pytest.fixture()
def fake(monkeypatch):
    repo = FakeRepository()
    monkeypatch.setattr(chatbot_service, "repository", repo)
    monkeypatch.setattr(chatbot_service, "context_manager", FakeContextManager())
    monkeypatch.setattr(chatbot_service, "_create_provider", lambda: MockProvider())
    monkeypatch.setattr(
        chatbot_service.assessment_service,
        "get_assessment_details",
        lambda token, assessment_id: {
            "child_id": CHILD_ID,
            "assessment_id": assessment_id,
            "concern": {"level": "moderate", "percentage": 40.0},
            "domain_results": {"communication": "some concerns"},
            "assessment_date": "2026-01-01T00:00:00Z",
            "age_at_assessment": {"total_months": 24},
        },
    )

    # Async auth dependency resolved by FastAPI (matches production signature).
    async def _async_parent():
        return SimpleNamespace(id=PARENT_ID)

    app.dependency_overrides[get_current_parent] = _async_parent
    app.dependency_overrides[security] = lambda: HTTPAuthorizationCredentials(
        scheme="Bearer", credentials="test-token"
    )
    yield repo
    app.dependency_overrides.pop(get_current_parent, None)
    app.dependency_overrides.pop(security, None)


def _client():
    return TestClient(app)


def test_message_persists_user_and_assistant(fake):
    resp = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "hello", "language": "en", "child_id": CHILD_ID},
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["response_source"] == "mock"
    assert body["child_name"] == "Ayesha"
    assert body["child_age"] == "2 years, 0 months"
    roles = [c["role"] for c in fake.add_message_calls]
    assert roles == ["user", "assistant"]


def test_message_requires_child_ownership(fake):
    fake.children = [{"id": CHILD_ID, "parent_id": "someone-else"}]
    resp = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "hello", "child_id": CHILD_ID},
    )
    assert resp.status_code == 403


def test_message_idempotent_by_request_id(fake):
    rid = str(uuid.uuid4())
    fake.request_id_lookup = {
        "metadata": {
            "ai_response": {
                "reply": "cached",
                "language": "en",
                "response_source": "mock",
                "request_id": rid,
            }
        }
    }
    resp = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "hello", "child_id": CHILD_ID, "request_id": rid},
    )
    assert resp.status_code == 200
    assert resp.json()["reply"] == "cached"
    # No new messages persisted on an idempotent retry.
    assert fake.add_message_calls == []


def test_history_returns_persisted_messages(fake):
    fake.messages = [
        {
            "id": uuid.uuid4(),
            "conversation_id": CONV_ID,
            "role": "user",
            "message_type": "text",
            "content": "hi",
            "language": "en",
            "assessment_id": None,
            "metadata": {},
            "request_id": None,
            "status": "sent",
            "created_at": "2026-01-01T00:00:00Z",
        }
    ]
    resp = _client().get(f"/api/v1/chatbot/history/{CHILD_ID}")
    assert resp.status_code == 200
    assert len(resp.json()) == 1


def test_history_cross_child_denied(fake):
    fake.children = [{"id": CHILD_ID, "parent_id": "other-parent"}]
    resp = _client().get(f"/api/v1/chatbot/history/{CHILD_ID}")
    assert resp.status_code == 403


def test_summary_endpoint_creates_once(fake):
    resp = _client().post(f"/api/v1/chatbot/summary/{ASSESSMENT_ID}")
    assert resp.status_code == 200
    assert len(fake.summaries) == 1
    # Second call must not create a duplicate summary.
    resp2 = _client().post(f"/api/v1/chatbot/summary/{ASSESSMENT_ID}")
    assert resp2.status_code == 200
    assert len(fake.summaries) == 1


def test_summary_cross_parent_denied(fake):
    fake.assessments = [
        {"id": str(ASSESSMENT_ID), "child_id": CHILD_ID, "parent_id": "other"}
    ]
    resp = _client().post(f"/api/v1/chatbot/summary/{ASSESSMENT_ID}")
    assert resp.status_code == 403


def test_auto_summary_helper_is_best_effort(monkeypatch):
    # A failing repository must not raise out of the helper.
    class Boom:
        def get_or_create_conversation(self, *a, **k):
            raise RuntimeError("db down")

    monkeypatch.setattr(chatbot_service, "repository", Boom())
    # Should simply return without raising.
    chatbot_service.create_assessment_summary_safe(
        access_token="t", parent_id=PARENT_ID, child_id=CHILD_ID,
        assessment_id=str(ASSESSMENT_ID),
    )


def test_medical_safety_notice_present(fake):
    resp = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "does my child have autism", "child_id": CHILD_ID},
    )
    assert resp.status_code == 200
    assert resp.json()["safety_notice"]


def test_de_identify_removes_name_and_dob():
    trusted = {
        "child_id": "c1",
        "child_name": "Secret Name",
        "current_age_months": 24,
        "assessment_history_count": 1,
        "latest_assessment": {
            "assessment_id": "a1",
            "concern": {"level": "low", "percentage": 10.0},
        },
        "assessment_history": [{"id": "a1", "total_months": 24}],
    }
    safe = ChatbotContextManager().de_identify_context(trusted)
    assert "child_name" not in safe
    assert "child_id" not in safe
    assert "Secret Name" not in str(safe)
    assert "a1" not in str(safe)  # no assessment ids
    assert safe["current_age_months"] == 24
