"""Deterministic explanations and medical safety (Features 4, 5, 14)."""

from app.modules.chatbot import explanations
from app.modules.chatbot.language import ENGLISH, ROMAN_URDU, URDU


def test_all_concern_levels_explained():
    for level in ("low", "moderate", "high", "insufficient_information"):
        info = explanations.explain_concern(level, ENGLISH)
        assert info["level"] == level
        assert info["label"]
        assert info["explanation"]
        assert info["next_steps"]


def test_unknown_concern_maps_to_insufficient():
    info = explanations.explain_concern("banana", ENGLISH)
    assert info["level"] == "insufficient_information"


def test_five_domains_explained():
    domains = explanations.explain_all_domains(ENGLISH)
    assert len(domains) == 5
    keys = {d["domain"] for d in domains}
    assert keys == {"communication", "social", "cognitive", "motor", "behavioral"}


def test_domain_alias_resolution():
    assert explanations.canonical_domain("Social Interaction") == "social"
    assert explanations.canonical_domain("fine_motor") == "motor"
    assert explanations.canonical_domain("unknown") is None


def test_disclaimer_is_non_diagnostic():
    text = explanations.disclaimer(ENGLISH).lower()
    assert "non-diagnostic" in text
    assert "cannot" in text and "autism" in text


def test_concern_explanations_available_in_all_languages():
    for lang in (ENGLISH, URDU, ROMAN_URDU):
        info = explanations.explain_concern("high", lang)
        assert info["explanation"]
        assert info["next_steps"]


def test_safety_notice_mentions_professional():
    text = explanations.safety_notice(ENGLISH).lower()
    assert "pediatrician" in text or "specialist" in text