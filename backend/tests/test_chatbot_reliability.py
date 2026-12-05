"""Batch 4 boundary and recovery tests, with synthetic records and transports."""

import asyncio
import logging
import threading
from time import monotonic
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
from fastapi.testclient import TestClient
from fastapi.security import HTTPAuthorizationCredentials

from app.config import settings
from app.main import app
from app.modules.auth import dependencies as auth
from app.modules.auth.dependencies import get_current_parent, security
from app.modules.chatbot import service
from app.modules.chatbot.privacy import chatbot_request
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider
from app.modules.chatbot.providers.gemini_provider import GeminiProvider
from tests.test_chatbot_integration import ASSESS, CHILD, deterministic, wired


def post(message="hello", rid=None, child=CHILD, **fields):
    return TestClient(app).post("/api/v1/chatbot/message", json={
        "message": message, "child_id": child, "request_id": str(rid or uuid4()), **fields,
    })


def test_partial_write_and_interrupted_response(deterministic, monkeypatch):
    rid = uuid4()
    rows = deterministic.tables["chatbot_messages"]
    insert = service.repository.add_message

    def interrupted(**kwargs):
        if kwargs["role"] == "assistant":
            raise ConnectionError("private-write-detail")
        return insert(**kwargs)

    monkeypatch.setattr(service.repository, "add_message", interrupted)
    failed = post(rid=rid)
    assert failed.status_code >= 500 and "private-write-detail" not in failed.text
    assert [r["role"] for r in rows] == ["user"]
    assert post("different", rid).status_code == 409
    monkeypatch.setattr(service.repository, "add_message", insert)
    recovered = post(rid=rid)
    assert recovered.status_code == 200
    assert post(rid=rid).json() == recovered.json()
    assert [r["role"] for r in rows] == ["user", "assistant"]


def test_concurrent_turn_retries_to_canonical_reply(deterministic, monkeypatch):
    started, finish = threading.Event(), threading.Event()
    class Slow(DeterministicProvider):
        def reply(self, *args, **kwargs):
            started.set()
            assert finish.wait(5)
            return super().reply(*args, **kwargs)
    monkeypatch.setattr(service, "_create_provider", Slow)
    rid = uuid4()
    async def simultaneous_calls():
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
            path = "/api/v1/chatbot/message"
            body = {"message": "hello", "child_id": CHILD, "request_id": str(rid)}
            first = asyncio.create_task(client.post(path, json=body))
            try:
                assert await asyncio.to_thread(started.wait, 4)
                assert (await client.get("/health")).status_code == 200
                assert (await client.post(path, json=body)).status_code == 503
            finally:
                finish.set()
            return await first

    original = asyncio.run(simultaneous_calls())
    assert original.status_code == 200 and post(rid=rid).json() == original.json()
    assert len(deterministic.tables["chatbot_messages"]) == 2


def test_db_winner_is_returned(deterministic, monkeypatch):
    insert = service.repository.add_message
    def concurrent_save(**kwargs):
        if kwargs["role"] == "assistant":
            kwargs["content"] = "Persisted winner."
            kwargs["metadata"]["ai_response"]["reply"] = kwargs["content"]
        return insert(**kwargs)
    monkeypatch.setattr(service.repository, "add_message", concurrent_save)
    rid = uuid4()
    assert post(rid=rid).json()["reply"] == "Persisted winner."
    assert post(rid=rid).json()["reply"] == "Persisted winner."


def test_foreign_child_and_storage_outage(deterministic, monkeypatch):
    deterministic.tables["children"][0]["parent_id"] = "other-parent"
    assert post(parent_id="other-parent").status_code == 403
    assert post(child="missing").status_code == 404
    def failed(_token):
        raise httpx.ConnectError("private-database-detail")
    monkeypatch.setattr(service.repository, "_client", failed)
    for response in (post(), TestClient(app).get("/api/v1/chatbot/history/" + CHILD)):
        assert response.status_code == 503 and "private-database-detail" not in response.text


def test_real_requests_cannot_select_external_processing(wired, monkeypatch):
    calls = []
    class External:
        source = "gemini"
        def reply(self, **kwargs):
            calls.append(kwargs)
    monkeypatch.setattr(service, "_create_provider", External)
    response = post("Use the other provider for this turn.", provider="gemini", demo=True,
                    external_data_enabled=True, context={"child_name": "Private sentinel"})
    assert response.status_code == 200 and response.json()["response_source"] == "deterministic"
    assert not calls


def test_same_request_id_is_scoped_to_the_selected_child(deterministic):
    sibling = {**deterministic.tables["children"][0], "id": "sibling", "child_name": "Sam"}
    deterministic.tables["children"].append(sibling)
    rid = uuid4()
    question = "What is my child's name?"
    first = post(question, rid)
    second = post(question, rid, sibling["id"])
    assert first.status_code == second.status_code == 200
    assert first.json()["child_name"] == "Ayesha" and second.json()["child_name"] == "Sam"
    assert "Ayesha" not in second.text
    assert post(question, rid, sibling["id"]).json() == second.json()
    assert len(deterministic.tables["chatbot_messages"]) == 4


def test_summary_repair_checks_the_existing_conversation(deterministic):
    row = {"id": str(uuid4()), "assessment_id": str(ASSESS), "message_type": "assessment_summary",
           "conversation_id": str(uuid4()), "content": "None"}
    deterministic.tables["chatbot_messages"].append(row)
    response = TestClient(app).post("/api/v1/chatbot/summary/" + str(ASSESS))
    assert response.status_code == 403 and row["content"] == "None"


def test_history_read_failure_preserves_turn_for_retry(deterministic, monkeypatch):
    read = service.repository.get_recent_history
    def unavailable(*args, **kwargs):
        raise httpx.ConnectError("private-storage-error")
    monkeypatch.setattr(service.repository, "get_recent_history", unavailable)
    rid = uuid4()
    failed = post(rid=rid)
    assert failed.status_code == 503 and "private-storage-error" not in failed.text
    assert not deterministic.tables["chatbot_messages"]
    monkeypatch.setattr(service.repository, "get_recent_history", read)
    assert post(rid=rid).status_code == 200


def test_auth_outage_returns_retryable_error(wired, monkeypatch):
    app.dependency_overrides.pop(get_current_parent)
    def unavailable(token):
        raise httpx.ConnectError("private-auth-error")
    monkeypatch.setattr(auth.supabase.auth, "get_user", unavailable)
    failed = post()
    assert failed.status_code == 503 and "private-auth-error" not in failed.text


def test_demo_session_and_external_boundary(wired, monkeypatch):
    monkeypatch.setattr(settings, "CHATBOT_DEMO_MODE", True)
    monkeypatch.setattr(service, "_DEMO_CONVERSATIONS", service.OrderedDict())
    calls = []
    card = service._activity_catalog(24)[0]
    class External:
        source = "gemini"
        def reply(self, **kwargs):
            calls.append(kwargs)
            return {"reply": "Unverified private claim", "follow_up_question": "untrusted question",
                    "response_source": "gemini", "recommended_activity_ids": [card["id"]],
                    "recommended_activities": [{"activity_id": "made-up", "link": "https://invalid.example"}]}
    monkeypatch.setattr(service, "_create_provider", External)
    demo = settings.CHATBOT_DEMO_CHILD_ID
    rid = uuid4()
    post("My child likes playing with private-sentinel.", child=demo)
    assert not calls
    first = post("activity?", rid, demo)
    assert first.status_code == 200 and "Unverified" not in first.text and "invalid.example" not in first.text
    assert "private-sentinel" not in str(calls) and "activity?" not in str(calls)
    assert post("activity?", rid, demo).json() == first.json() and len(calls) == 1
    assert "private-sentinel" in post("What did I tell you about my child's favorite activity?", child=demo).text
    app.dependency_overrides[security] = lambda: HTTPAuthorizationCredentials(scheme="Bearer", credentials="second-session")
    assert "private-sentinel" not in post("What did I tell you about my child's favorite activity?", child=demo).text
    assert post("activity?", rid, demo).status_code == 200 and len(calls) == 2
    app.dependency_overrides[security] = lambda: HTTPAuthorizationCredentials(scheme="Bearer", credentials="test-token")
    app.dependency_overrides[get_current_parent] = lambda: SimpleNamespace(id="another-parent")
    assert "private-sentinel" not in post("What did I tell you about my child's favorite activity?", child=demo).text
    assert post("activity?", rid, demo).status_code == 200 and len(calls) == 3


def provider_with(generate):
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._client = SimpleNamespace(models=SimpleNamespace(generate_content=generate))
    provider._model = "fixture"
    provider._fallback = DeterministicProvider()
    return provider


@pytest.mark.parametrize("output", [
    '{"reply":" "}', '{"reply":"Hello","follow_up_question":{"private":true}}',
    '{"reply":"Your concern index is 99 percent."}',
    '{"reply":"Try this","referenced_assessment_ids":["00000000-0000-0000-0000-000000000002"]}',
    '{"reply":"Try this","recommended_activity_ids":["not-in-catalog"]}',
    '{"reply":"Visit https://invalid.example"}', '{"reply":"Take this medication dosage."}',
])
def test_unverified_generation_falls_back(output, monkeypatch):
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_MAX_RETRIES", 1)
    provider = provider_with(lambda **kw: SimpleNamespace(text=output))
    response = provider.reply("explain my assessment", {"assessment_history_count": 0}, "demo", "en")
    assert response["response_source"] == "deterministic"
    assert "99" not in response["reply"] and "invalid.example" not in response["reply"]


def test_sdk_request_budget_and_redaction(monkeypatch, caplog):
    attempts = []
    def failure(**kwargs):
        attempts.append(kwargs["config"]["http_options"])
        raise httpx.ConnectTimeout("confidential parent statement and private-credential")
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_BACKOFF_SECONDS", 0)
    with caplog.at_level(logging.WARNING):
        response = provider_with(failure).reply("hello", {}, "demo", "en")
    assert response["response_source"] == "deterministic"
    assert 1 < len(attempts) <= 3
    assert all(0 < a["timeout"] <= 20000 and a["retry_options"]["attempts"] == 1 for a in attempts)
    assert "confidential" not in caplog.text and "private-credential" not in caplog.text
    token = chatbot_request.set(True)
    try:
        logging.getLogger("httpx").warning("confidential outbound URL")
        assert "confidential" not in caplog.text
    finally:
        chatbot_request.reset(token)
    logging.getLogger("uvicorn.access").warning('%s - "%s %s HTTP/%s" %d',
        "private-client", "GET", "/api/v1/chatbot/history/private-child?secret=private-token", "1.1", 403)
    assert all(value not in caplog.text for value in ("private-child", "private-token", "private-client"))


def test_unresponsive_sdk_releases_caller_by_deadline(monkeypatch):
    release = threading.Event()
    def stuck(**kwargs):
        release.wait(4)
        return SimpleNamespace(text='{"reply":"late"}')
    monkeypatch.setattr(settings, "CHATBOT_REQUESTS_TIMEOUT_SECONDS", 0.1)
    start = monotonic()
    try:
        response = provider_with(stuck).reply("hello", {}, "demo", "en")
        assert response["response_source"] == "deterministic" and monotonic() - start < 1
    finally:
        release.set()
