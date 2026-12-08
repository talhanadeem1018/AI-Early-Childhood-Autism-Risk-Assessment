"""Exercise the real chatbot and consent routes without an external service."""

import json
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.modules.chatbot import service
from app.modules.chatbot.external_context import project_text
from app.modules.chatbot.providers.gemini_provider import GeminiProvider
from app.modules.consent import gemini
from app.modules.consent import router as consent_router
from tests.test_chatbot_integration import ASSESS, CHILD, PARENT, _Client, wired


@pytest.fixture()
def configured(wired, monkeypatch):
    calls = []
    answer = {
        "reply": "Try taking turns with a favourite toy.",
        "follow_up_question": "What does your child enjoy playing with?",
    }

    def generate_content(**kwargs):
        calls.append(kwargs["contents"])
        return SimpleNamespace(text=json.dumps(answer))

    provider = GeminiProvider()
    provider._client = SimpleNamespace(models=SimpleNamespace(generate_content=generate_content))
    monkeypatch.setattr(service, "_create_provider", lambda: provider)
    monkeypatch.setattr(settings, "CHATBOT_EXTERNAL_DATA_ENABLED", True)
    monkeypatch.setattr(gemini, "get_parent_supabase_client", lambda _: _Client(wired))
    monkeypatch.setattr(consent_router, "get_parent_supabase_client", lambda _: _Client(wired))
    wired.tables["parent_consents"] = [{
        "parent_id": PARENT, "general_consent": True,
        "accepted_at": "2024-01-01T00:00:00+00:00", "withdrawn_at": None,
    }]
    return wired, calls, answer


_CONSENT = "/api/v1/consent/chatbot-gemini"


def send(client, text, child=CHILD):
    response = client.post("/api/v1/chatbot/message", json={"child_id": child, "message": text})
    assert response.status_code == 200
    return response.json()


def consent(client, enabled):
    response = client.post(_CONSENT, json={"enabled": enabled, "consent_version": "1.0"})
    assert response.status_code == 200
    return response.json()["data"]


def test_explicit_opt_in_and_revocation(configured):
    store, calls, _ = configured
    with TestClient(app) as client:
        assert client.get(_CONSENT).json()["data"]["enabled"] is False
        assert send(client, "My child cries when we leave the playground.")["response_source"] == "deterministic"
        assert not calls
        assert client.post(_CONSENT, json={"enabled": "true", "consent_version": "1.0"}).status_code == 422
        assert client.post(_CONSENT, json={"enabled": True, "consent_version": "old"}).status_code == 409
        assert consent(client, True)["enabled"] is True
        assert send(client, "How can I help with transitions?")["response_source"] == "gemini"
        assert consent(client, False)["enabled"] is False
        assert send(client, "How can I help with transitions?")["response_source"] == "deterministic"
        assert len(calls) == 1
        assert store.tables["parent_consents"][0]["gemini_consent_at"] is None


def test_payload_projection_and_child_scoped_history(configured):
    store, calls, _ = configured
    store.tables["children"].append({
        "id": "sibling", "parent_id": PARENT, "child_name": "Different Child",
        "date_of_birth": store.tables["children"][0]["date_of_birth"],
    })
    with TestClient(app) as client:
        consent(client, True)
        reply = send(client, "Ayesha is crying near the playground. Email test@example.com or call 0123456789.")
        assert reply["response_source"] == "gemini"
        follow = send(client, "She likes blocks.")
        assert follow["response_source"] == "gemini"
        send(client, "How can we play together?", "sibling")
    assert "playground" in calls[1]
    assert "enjoy playing" in calls[1]
    assert "playground" not in calls[2]
    for private_value in [CHILD, PARENT, str(ASSESS), "ayesha", "test@example.com", "0123456789", "2024-01-15"]:
        assert all(private_value.lower() not in payload.lower() for payload in calls)
    assert '"age_band"' in calls[0] and '"concern_percentage"' not in calls[0]


@pytest.mark.parametrize(("message", "language"), [
    ("He cries when we leave the playground.", "en"),
    ("میرا بچہ کم بولتا ہے۔ میں کیسے مدد کروں؟", "ur"),
    ("Mera bacha kam bolta hai. Kaise madad karun?", "roman_ur"),
])
def test_language_routing(configured, message, language):
    _, calls, _ = configured
    with TestClient(app) as client:
        consent(client, True)
        reply = send(client, message)
    assert reply["response_source"] == "gemini"
    assert reply["language"] == language
    assert f"Reply language code: {language}" in calls[0]


def test_safety_features_and_provider_failure(configured):
    _, calls, answer = configured
    with TestClient(app) as client:
        consent(client, True)
        assert "Official PDF Report" in send(client, "Where is the PDF report?")["reply"]
        assert send(client, "Does my child have autism?")["response_source"] == "deterministic"
        assert send(client, "What is my assessment score?")["response_source"] == "deterministic"
        assert not calls
        answer["reply"] = "The assessment confirms a delay."
        assert send(client, "My child cries at bedtime.")["response_source"] == "deterministic"
        answer.clear()
        assert send(client, "How can we help with bedtime?")["response_source"] == "deterministic"
        assert len(calls) >= 2


def test_development_questions_reach_gemini_after_a_record_turn(configured):
    _, calls, _ = configured
    with TestClient(app) as client:
        consent(client, True)
        assert send(client, "What is my assessment score?")["response_source"] == "deterministic"
        assert send(client, "What about bedtime?")["response_source"] == "gemini"
        reply = send(client, "Based on the assessment results, how can I improve communication?")
        assert reply["response_source"] == "gemini"
    assert len(calls) == 2


@pytest.mark.parametrize("greeting", ["Hello!", "Salam", "السلام علیکم"])
def test_greeting_reaches_gemini_with_consent(configured, greeting):
    _, calls, answer = configured
    answer.update(reply="Hello! What would you like to talk about today?", follow_up_question=None)
    with TestClient(app) as client:
        consent(client, True)
        reply = send(client, greeting)
    assert reply["response_source"] == "gemini"
    assert reply["reply"] == answer["reply"]
    assert len(calls) == 1


@pytest.mark.parametrize(("message", "expected"), [
    ("How can I improve communication?", "Try naming"),
    ("میرا بچہ کم بولتا ہے۔ میں کیسے مدد کروں؟", "اس کا نام لیں"),
    ("Mera bacha kam bolta hai. Kaise madad karun?", "Phir thora rukain"),
])
def test_local_guidance_answers_before_assessment(configured, message, expected):
    _, calls, _ = configured
    reply = send(TestClient(app), message)
    assert reply["response_source"] == "deterministic"
    assert expected in reply["reply"]
    assert reply["follow_up_question"]
    assert not reply["referenced_assessment_ids"]
    assert not calls


def test_consent_lookup_failure_retains_local_processing(configured, monkeypatch):
    _, calls, _ = configured
    with TestClient(app) as client:
        consent(client, True)

        def unavailable(_):
            raise ConnectionError("private transport detail")

        monkeypatch.setattr(gemini, "get_parent_supabase_client", unavailable)
        reply = send(client, "My child cries when we leave the playground.")
        assert reply["response_source"] == "deterministic"
        assert not calls


def test_real_turn_hydrates_only_an_age_eligible_catalog_activity(configured, monkeypatch):
    _, calls, answer = configured
    activity = service._activity_catalog(24)[0]
    monkeypatch.setattr(service, "_activity_catalog", lambda _: [activity])
    answer["recommended_activity_ids"] = [activity["id"]]
    with TestClient(app) as client:
        consent(client, True)
        reply = send(client, "Can we try an activity with toys?")
        assert reply["response_source"] == "gemini"
        assert reply["recommended_activities"][0]["activity_id"] == activity["id"]
        answer["recommended_activity_ids"] = ["invented-activity"]
        reply = send(client, "What should we play next?")
        assert reply["response_source"] == "deterministic"
        assert "invented-activity" not in reply["recommended_activity_ids"]
        assert len(calls) == 2


def test_projection_preserves_negation_and_drops_identifiers():
    assert project_text("Ayesha doesn’t play with toys. Call +923001234567.", "Ayesha") == "does not play with toys"


@pytest.mark.parametrize("field,value", [
    ("withdrawn_at", "2026-12-01T00:00:00+00:00"),
    ("general_consent", False),
    ("accepted_at", "2099-12-01T00:00:00+00:00"),
])
def test_general_consent_withdrawal_or_renewal_invalidates_gemini_opt_in(configured, field, value):
    store, calls, _ = configured
    with TestClient(app) as client:
        consent(client, True)
        store.tables["parent_consents"][0][field] = value
        assert client.get(_CONSENT).json()["data"]["enabled"] is False
        assert send(client, "What games can help with sharing?")["response_source"] == "deterministic"
    assert not calls
