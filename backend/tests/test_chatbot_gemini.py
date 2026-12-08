"""Gemini open-ended, multi-turn, privacy-gate, demo-mode and hydration tests.

A fake Gemini client stands in for the network so CI is deterministic; the live
behaviour is covered by scripts/gemini_live_test.py. No API key is used.
"""

import uuid
from types import SimpleNamespace

import pytest
from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials
from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.modules.auth.dependencies import get_current_parent, security
from app.modules.chatbot import activities as activities_module
from app.modules.chatbot import service as chatbot_service
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider
from app.modules.chatbot.providers.gemini_provider import GeminiProvider
from app.modules.chatbot.providers import gemini_provider


def test_slow_attempt_leaves_time_for_retry(monkeypatch, caplog):
    clock = 0.0
    timeouts = []

    def generate_content(**kwargs):
        nonlocal clock
        http_options = kwargs["config"]["http_options"]
        timeout = http_options["timeout"]
        assert int(http_options["headers"]["X-Server-Timeout"]) >= 10
        timeouts.append(timeout)
        if len(timeouts) == 1:
            clock += timeout / 1000
            raise TimeoutError("private diagnostic sentinel")
        return SimpleNamespace(text='{"reply":"Try taking turns with a toy."}')

    monkeypatch.setattr(gemini_provider.settings, "CHATBOT_GEMINI_MAX_RETRIES", 2)
    monkeypatch.setattr(gemini_provider.settings, "CHATBOT_GEMINI_BACKOFF_SECONDS", 0)
    monkeypatch.setattr(gemini_provider, "time", SimpleNamespace(
        monotonic=lambda: clock, sleep=lambda _: None,
    ))
    caplog.set_level("INFO", logger="app.chatbot.gemini")
    provider = GeminiProvider()
    provider._client = SimpleNamespace(models=SimpleNamespace(generate_content=generate_content))
    response, reason = provider._generate_with_retries("fictional prompt", 20, {})
    assert response["reply"] == "Try taking turns with a toy."
    assert not reason
    assert timeouts == [10000, 10000]
    assert "transport_error" in caplog.text
    assert "private diagnostic sentinel" not in caplog.text

PARENT = "parent-1"
CHILD = "child-1"


def _provider_with_fake_client(captured, reply_text):
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._model = "gemini-3.5-flash"
    provider._fallback = DeterministicProvider()

    class _Models:
        @staticmethod
        def generate_content(**kwargs):
            captured["prompt"] = kwargs.get("contents", "")
            captured["model"] = kwargs.get("model")
            return SimpleNamespace(text=reply_text)

    provider._client = SimpleNamespace(models=_Models())
    return provider


def test_open_ended_unseen_question_uses_gemini():
    captured = {}
    provider = _provider_with_fake_client(
        captured, '{"reply": "Here is what to watch for.", "language": "en"}'
    )
    context = {
        "current_age_months": 24,
        "latest_assessment": {"concern": {"level": "moderate", "percentage": 40.0}},
        "conversation_history": [],
        "activity_catalog": [],
    }
    result = provider.reply(
        "My 2 year old does not say many words yet. What should I watch for?",
        context,
        CHILD,
        "en",
    )
    assert result["response_source"] == "gemini"
    assert result["reply"] == "Here is what to watch for."
    assert captured["model"] == "gemini-3.5-flash"


def test_multi_turn_prompt_includes_previous_messages():
    captured = {}
    provider = _provider_with_fake_client(
        captured, '{"reply": "Yes, try singing together.", "language": "en"}'
    )
    context = {
        "current_age_months": 24,
        "conversation_history": [
            {"role": "user", "content": "What should I watch for?"},
            {"role": "assistant", "content": "Watch for new words."},
        ],
        "activity_catalog": [],
    }
    provider.reply("yes", context, CHILD, "en")
    assert "What should I watch for?" in captured["prompt"]
    assert "Watch for new words." in captured["prompt"]


def test_recommended_ids_are_validated_and_hydrated_by_service():
    age = chatbot_service._demo_context()["current_age_months"]
    activity_id = activities_module.recommend_activities(age, require_age_match=True)[0]["activity_id"]
    captured = {}
    provider = _provider_with_fake_client(
        captured,
        '{"reply": "Try this.", "language": "en", '
        f'"recommended_activity_ids": ["{activity_id}"]}}',
    )

    async def _parent():
        return SimpleNamespace(id=PARENT)

    app.dependency_overrides[get_current_parent] = _parent
    app.dependency_overrides[security] = lambda: HTTPAuthorizationCredentials(
        scheme="Bearer", credentials="t"
    )
    original = chatbot_service._create_provider
    chatbot_service._create_provider = lambda: provider
    try:
        # Demo mode avoids needing a real child row while still using Gemini.
        settings.CHATBOT_DEMO_MODE = True
        resp = TestClient(app).post(
            "/api/v1/chatbot/message",
            json={"message": "activity?", "child_id": settings.CHATBOT_DEMO_CHILD_ID},
        )
        assert resp.status_code == 200, resp.text
        body = resp.json()
        assert body["response_source"] == "gemini"
        assert body["recommended_activities"]
        assert body["recommended_activities"][0]["activity_id"] == activity_id
    finally:
        settings.CHATBOT_DEMO_MODE = False
        chatbot_service._create_provider = original
        app.dependency_overrides.pop(get_current_parent, None)
        app.dependency_overrides.pop(security, None)


def test_ten_consecutive_turns_keep_context(monkeypatch):
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_BACKOFF_SECONDS", 0.0)
    captured = []
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._model = "gemini-3.5-flash"
    provider._fallback = DeterministicProvider()

    class _Models:
        @staticmethod
        def generate_content(**kwargs):
            captured.append(kwargs.get("contents", ""))
            return SimpleNamespace(text='{"reply": "ok", "language": "en"}')

    provider._client = SimpleNamespace(models=_Models())

    history = []
    sources = []
    for turn in range(10):
        context = {"current_age_months": 24, "conversation_history": history}
        result = provider.reply(f"question {turn}", context, CHILD, "en")
        sources.append(result["response_source"])
        history.append({"role": "user", "content": f"question {turn}"})
        history.append({"role": "assistant", "content": result["reply"]})

    assert sources == ["gemini"] * 10
    # Each turn's prompt includes the prior turn.
    assert "question 0" in captured[1]
    assert "question 8" in captured[9]


def test_temporary_failure_retries_with_backoff(monkeypatch):
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_BACKOFF_SECONDS", 0.0)
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_MAX_RETRIES", 3)
    calls = {"n": 0}
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._model = "gemini-3.5-flash"
    provider._fallback = DeterministicProvider()

    class _Models:
        @staticmethod
        def generate_content(**kwargs):
            calls["n"] += 1
            if calls["n"] < 3:
                raise RuntimeError("503 UNAVAILABLE: high demand, try again later")
            return SimpleNamespace(text='{"reply": "recovered", "language": "en"}')

    provider._client = SimpleNamespace(models=_Models())
    result = provider.reply("hello", {"conversation_history": []}, CHILD, "en")
    assert result["response_source"] == "gemini"
    assert result["reply"] == "recovered"
    assert calls["n"] == 3


def test_invalid_structured_output_is_retried(monkeypatch):
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_BACKOFF_SECONDS", 0.0)
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_MAX_RETRIES", 3)
    calls = {"n": 0}
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._model = "gemini-3.5-flash"
    provider._fallback = DeterministicProvider()

    class _Models:
        @staticmethod
        def generate_content(**kwargs):
            calls["n"] += 1
            if calls["n"] == 1:
                return SimpleNamespace(text="not json at all")
            return SimpleNamespace(text='{"reply": "valid", "language": "en"}')

    provider._client = SimpleNamespace(models=_Models())
    result = provider.reply("hello", {"conversation_history": []}, CHILD, "en")
    assert result["response_source"] == "gemini"
    assert calls["n"] == 2


def test_language_and_contextual_inputs(monkeypatch):
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_BACKOFF_SECONDS", 0.0)
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._model = "gemini-3.5-flash"
    provider._fallback = DeterministicProvider()
    captured = []

    class _Models:
        @staticmethod
        def generate_content(**kwargs):
            captured.append(kwargs.get("contents", ""))
            return SimpleNamespace(text='{"reply": "ok"}')

    provider._client = SimpleNamespace(models=_Models())

    cases = [
        ("Hello there", "en"),
        ("میرے بچے کی نشوونما", "ur"),
        ("aap ka bacha kaisa hai", "roman_ur"),
        ("hello aap ka bacha kaisa hai", "roman_ur"),
        ("my bachay ko baat krne m", "roman_ur"),
        ("what about social skills now", "en"),
        ("yes tell me more", "en"),
    ]
    history = [{"role": "assistant", "content": "Earlier we discussed speech."}]
    for message, expected in cases:
        result = provider.reply(
            message, {"conversation_history": history}, CHILD, expected
        )
        assert result["response_source"] == "gemini"
        assert "Earlier we discussed speech." in captured[-1]


def test_sanitized_logging_hides_secrets(monkeypatch, caplog):
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_BACKOFF_SECONDS", 0.0)
    monkeypatch.setattr(settings, "CHATBOT_GEMINI_MAX_RETRIES", 1)
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._model = "gemini-3.5-flash"
    provider._fallback = DeterministicProvider()

    class _Models:
        @staticmethod
        def generate_content(**kwargs):
            raise RuntimeError("auth failed key=AIzaSySECRET1234567890")

    provider._client = SimpleNamespace(models=_Models())
    with caplog.at_level("WARNING"):
        result = provider.reply("hi", {"conversation_history": []}, CHILD, "en")
    assert result["response_source"] == "deterministic"
    joined = " ".join(record.getMessage() for record in caplog.records)
    assert "AIzaSySECRET1234567890" not in joined
    assert "[redacted]" in joined


def test_deterministic_activity_has_no_redundant_followup():
    context = {
        "current_age_months": 24,
        "latest_assessment": {"concern": {"level": "moderate", "percentage": 40.0}},
        "conversation_history": [],
    }
    result = DeterministicProvider().reply(
        "please suggest home activities", context, CHILD, "en"
    )
    assert result["recommended_activities"]
    assert result["follow_up_question"] is None


def test_real_child_data_not_sent_to_gemini_when_external_disabled(monkeypatch):
    called = {"count": 0}

    class _Models:
        @staticmethod
        def generate_content(**kwargs):
            called["count"] += 1
            return SimpleNamespace(text='{"reply": "should not happen"}')

    provider = GeminiProvider.__new__(GeminiProvider)
    provider._model = "gemini-3.5-flash"
    provider._fallback = DeterministicProvider()
    provider._client = SimpleNamespace(models=_Models())

    monkeypatch.setattr(settings, "CHATBOT_EXTERNAL_DATA_ENABLED", False)
    monkeypatch.setattr(chatbot_service, "_create_provider", lambda: provider)

    from fastapi import HTTPException

    def _no_child(child_id, parent_id, token):
        raise HTTPException(status_code=404, detail="Child not found.")

    monkeypatch.setattr(chatbot_service, "_verify_child_ownership", _no_child)

    async def _parent():
        return SimpleNamespace(id=PARENT)

    app.dependency_overrides[get_current_parent] = _parent
    app.dependency_overrides[security] = lambda: HTTPAuthorizationCredentials(
        scheme="Bearer", credentials="t"
    )
    try:
        resp = TestClient(app).post(
            "/api/v1/chatbot/message",
            json={"message": "hello", "child_id": CHILD},
        )
        # The privacy gate must switch to deterministic before any child lookup,
        # so Gemini is never called and ownership still blocks the request.
        assert called["count"] == 0
        assert resp.status_code == 404
    finally:
        app.dependency_overrides.pop(get_current_parent, None)
        app.dependency_overrides.pop(security, None)
