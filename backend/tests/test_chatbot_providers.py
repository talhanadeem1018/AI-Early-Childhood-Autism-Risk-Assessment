"""Provider behaviour: deterministic fallback and Gemini parsing/fallback.

Covers Feature 6 (follow-ups), 7 (parent questions), 9 (comparison),
10 (bounded context) and the Gemini failure/fallback + structured validation
requirements. No network call is made.
"""

from app.modules.chatbot.language import ENGLISH
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider
from app.modules.chatbot.providers.gemini_provider import GeminiProvider
from app.modules.chatbot.providers.mock_provider import MockProvider


def _context(history_count=2):
    return {
        "current_age_months": 24,
        "assessment_history_count": history_count,
        "latest_assessment": {
            "assessment_id": "11111111-1111-1111-1111-111111111111",
            "concern_level": "moderate",
            "concern_percentage": 40.0,
            "age_at_assessment": {"total_months": 24},
            "domain_results": {"communication": "some concerns", "motor": None},
        },
        "assessment_history": [
            {
                "id": "11111111-1111-1111-1111-111111111111",
                "total_months": 24,
                "concern_level": "moderate",
                "concern_percentage": 40.0,
            },
            {
                "id": "22222222-2222-2222-2222-222222222222",
                "total_months": 18,
                "concern_level": "low",
                "concern_percentage": 20.0,
            },
        ],
    }


def test_mock_provider_source():
    res = MockProvider().reply("hi", {}, "c1", ENGLISH)
    assert res["response_source"] == "mock"


def test_deterministic_default_has_safety_and_followup():
    res = DeterministicProvider().reply("how is my child", _context(), "c1", ENGLISH)
    assert res["response_source"] == "deterministic"
    assert res["safety_notice"]
    assert res["follow_up_question"]


def test_deterministic_activity_intent_returns_cards():
    res = DeterministicProvider().reply("suggest home activities", _context(), "c1", ENGLISH)
    assert res["recommended_activities"]
    assert res["recommended_activity_ids"]
    for card in res["recommended_activities"]:
        assert card["title"]
        assert "instructions" in card


def test_deterministic_report_awareness():
    res = DeterministicProvider().reply("where is my report", _context(), "c1", ENGLISH)
    assert "report" in res["reply"].lower()
    assert res["referenced_assessment_ids"]


def test_deterministic_compare_requires_two():
    one = _context(history_count=1)
    one["assessment_history"] = one["assessment_history"][:1]
    res = DeterministicProvider().reply("compare assessments", one, "c1", ENGLISH)
    assert "two" in res["reply"].lower() or "one" in res["reply"].lower()

    two = DeterministicProvider().reply("compare assessments", _context(), "c1", ENGLISH)
    assert "previous" in two["reply"].lower() or "latest" in two["reply"].lower()


def test_deterministic_domain_explanation_distinguishes_missing():
    res = DeterministicProvider().reply("explain domains", _context(), "c1", ENGLISH)
    assert "communication" in res["reply"].lower()
    assert "no information recorded" in res["reply"].lower()


def test_gemini_parse_valid_json():
    provider = GeminiProvider.__new__(GeminiProvider)
    parsed = provider._parse('{"reply": "hello", "language": "en"}')
    assert parsed is not None
    assert parsed["reply"] == "hello"
    assert parsed["response_source"] == "gemini"


def test_gemini_parse_fenced_json():
    provider = GeminiProvider.__new__(GeminiProvider)
    parsed = provider._parse('```json\n{"reply": "hi"}\n```')
    assert parsed is not None and parsed["reply"] == "hi"


def test_gemini_parse_rejects_non_json():
    provider = GeminiProvider.__new__(GeminiProvider)
    assert provider._parse("not json at all") is None
    assert provider._parse('{"foo": "bar"}') is None


def test_gemini_falls_back_on_client_error():
    provider = GeminiProvider.__new__(GeminiProvider)
    provider._fallback = DeterministicProvider()
    provider._model = "test-model"

    class _Boom:
        class models:
            @staticmethod
            def generate_content(**kwargs):
                raise RuntimeError("quota exceeded")

    provider._client = _Boom()
    res = provider.reply("hello", _context(), "c1", ENGLISH)
    assert res["response_source"] == "deterministic"
    assert res["safety_notice"]