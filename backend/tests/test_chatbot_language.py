"""Chatbot language detection and RTL handling (Feature 11)."""

from app.modules.chatbot.language import (
    ENGLISH,
    ROMAN_URDU,
    URDU,
    detect_language,
    is_rtl,
    normalise_language,
)


def test_detect_english():
    assert detect_language("How is my child doing?") == ENGLISH


def test_detect_urdu_script():
    assert detect_language("میرے بچے کی نشوونما کیسے ہے؟") == URDU


def test_detect_roman_urdu():
    assert detect_language("Aap ka bacha kaisa hai") == ROMAN_URDU


def test_empty_defaults_to_english():
    assert detect_language("") == ENGLISH
    assert detect_language(None) == ENGLISH


def test_normalise_language_variants():
    assert normalise_language("ur") == URDU
    assert normalise_language("Urdu") == URDU
    assert normalise_language("roman-urdu") == ROMAN_URDU
    assert normalise_language("hinglish") == ROMAN_URDU
    assert normalise_language("fr") == ENGLISH


def test_is_rtl_only_for_urdu():
    assert is_rtl(URDU) is True
    assert is_rtl(ENGLISH) is False
    assert is_rtl(ROMAN_URDU) is False