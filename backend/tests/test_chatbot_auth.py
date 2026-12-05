"""HTTP regression tests for chatbot async authentication.

These exercise the real ``Depends(get_current_parent)`` path with an
*asynchronous* dependency override. A synchronous mock would hide the
``'coroutine' object has no attribute 'id'`` bug, so the override here is async
and resolved by FastAPI exactly like the working assessment endpoints.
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
from app.modules.chatbot.context import ChatbotContextManager
from app.modules.chatbot.providers.mock_provider import MockProvider

PARENT_ID = "parent-1"
CHILD_ID = "child-1"
CONV_ID = uuid.uuid4()
ASSESS_ID = uuid.uuid4()


class _Query:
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


class _Client:
    def __init__(self, tables):
        self.tables = tables

    def table(self, name):
        return _Query(self.tables.get(name, []))


class _Repo:
    def __init__(self):
        self.added = []
        self.children = [{"id": CHILD_ID, "parent_id": PARENT_ID}]
        self.assessments = [
            {"id": str(ASSESS_ID), "child_id": CHILD_ID, "parent_id": PARENT_ID}
        ]
        self.summaries = []

    def _client(self, token):
        return _Client(
            {"children": self.children, "assessment_history": self.assessments}
        )

    def get_or_create_conversation(self, parent_id, child_id, token):
        return {"id": str(CONV_ID), "parent_id": parent_id, "child_id": child_id}

    def get_message_by_request_id(self, request_id, token, conversation_id=None, role=None):
        return None

    def add_message(self, **kwargs):
        self.added.append(kwargs)
        return {"id": uuid.uuid4(), **kwargs}

    def get_messages(self, conversation_id, access_token, parent_id, limit=50, offset=0):
        return self.added[offset : offset + limit]

    def get_recent_history(self, conversation_id, access_token, parent_id, limit):
        return [row for row in self.added if row["conversation_id"] == conversation_id][-limit:]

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


class _Ctx:
    def get_child_context(self, child_id, token, parent_id):
        return {
            "child_id": child_id,
            "child_name": "Ayesha",
            "age_display": "2 years, 0 months",
            "current_age_months": 24,
            "assessment_history_count": 1,
            "latest_assessment": {
                "assessment_id": str(ASSESS_ID),
                "concern": {"level": "moderate", "percentage": 40.0},
                "domain_results": {"communication": "some concerns"},
            },
            "assessment_history": [],
        }

    def de_identify_context(self, context):
        return ChatbotContextManager().de_identify_context(context)


@pytest.fixture()
def repo(monkeypatch):
    r = _Repo()
    monkeypatch.setattr(chatbot_service, "repository", r)
    monkeypatch.setattr(chatbot_service, "context_manager", _Ctx())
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

    # Asynchronous authentication dependency, resolved by FastAPI via Depends.
    async def _async_parent():
        return SimpleNamespace(id=PARENT_ID)

    app.dependency_overrides[get_current_parent] = _async_parent
    app.dependency_overrides[security] = lambda: HTTPAuthorizationCredentials(
        scheme="Bearer", credentials="test-token"
    )
    yield r
    app.dependency_overrides.pop(get_current_parent, None)
    app.dependency_overrides.pop(security, None)


def _client():
    return TestClient(app)


def test_message_endpoint_with_async_auth(repo):
    resp = _client().post(
        "/api/v1/chatbot/message",
        json={"message": "hello", "language": "en", "child_id": CHILD_ID},
    )
    assert resp.status_code == 200, resp.text
    assert resp.json()["child_name"] == "Ayesha"
    assert [m["role"] for m in repo.added] == ["user", "assistant"]


def test_history_endpoint_with_async_auth(repo):
    resp = _client().get(f"/api/v1/chatbot/history/{CHILD_ID}")
    assert resp.status_code == 200, resp.text
    assert isinstance(resp.json(), list)


def test_summary_endpoint_with_async_auth(repo):
    resp = _client().post(f"/api/v1/chatbot/summary/{ASSESS_ID}")
    assert resp.status_code == 200, resp.text
    assert len(repo.summaries) == 1


def test_cross_child_still_denied_with_async_auth(repo):
    repo.children = [{"id": CHILD_ID, "parent_id": "other-parent"}]
    resp = _client().get(f"/api/v1/chatbot/history/{CHILD_ID}")
    assert resp.status_code == 403
