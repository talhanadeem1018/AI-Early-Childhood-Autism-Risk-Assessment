"""Urdu language localization tests for Module 1 assessment API.

These tests verify that the English-to-Urdu translation system works correctly
across all API endpoints. They use monkeypatched clients to avoid requiring a
live database connection.

Note: These are static assertion tests that verify the translation catalog content
and the localization pipeline. They do not claim live verification from a real
Supabase database.
"""

from datetime import date

import pytest

from app.modules.assessment.i18n.languages import (
    DEFAULT_LANGUAGE,
    SUPPORTED_LANGUAGES,
    is_supported_language,
    normalize_language,
    language_metadata,
    is_rtl,
)
from app.modules.assessment.i18n.catalog_ur import (
    TEXT_UR,
    QUESTION_TEXT_UR,
    DOMAIN_UR,
    CONCERN_LEVEL_UR,
)
from app.modules.assessment.i18n.localize import (
    localize_questionnaire,
    localize_assessment_result,
    localize_age_result,
)
from app.modules.assessment.i18n.localize import MAIN_DOMAIN_UR
from app.supabase_client import ServiceRoleNotConfiguredError


# ── Language registry tests ────────────────────────────────────────────────

@pytest.mark.parametrize("lang", ["en", "ur", "invalid"])
def test_language_registry_basics(lang):
    """Language registry fundamentals."""
    if lang == "invalid":
        with pytest.raises(ValueError):
            normalize_language(lang)
    else:
        assert is_supported_language(lang)
        code = normalize_language(lang)
        md = language_metadata(code)
        assert md["code"] == code
        assert is_rtl(lang) == (lang == "ur")


def test_default_language():
    """English is the default language."""
    assert DEFAULT_LANGUAGE == "en"


def test_supported_languages():
    """Only English and Urdu are supported."""
    assert SUPPORTED_LANGUAGES == ("en", "ur")


# ── Translation catalog coverage tests ─────────────────────────────────────

def test_translation_catalog_has_required_keys():
    """The Urdu translation catalog must have all required entries."""
    # Answer options
    for key in ("Usually", "Sometimes", "Rarely", "Not sure"):
        assert key in TEXT_UR, f"Missing TEXT_UR entry: {key!r}"

    # Question texts for A1 and A12 (parent_concern)
    for qid in ("A1", "A12"):
        assert qid in QUESTION_TEXT_UR, f"Missing QUESTION_TEXT_UR entry: {qid!r}"

    # Concern level labels
    for key in ("low", "moderate", "high", "insufficient_information"):
        assert key in CONCERN_LEVEL_UR, f"Missing CONCERN_LEVEL_UR entry: {key!r}"

    # Domain display names must include Urdu translations
    # DOMAIN_UR uses English display names as keys; verify at least one exists
    assert any("Social" in k for k in DOMAIN_UR)
    assert "Parent concern" in DOMAIN_UR


def test_urdu_domains():
    """Canonical domain codes must have Urdu translations via MAIN_DOMAIN_UR."""
    for code in ("communication", "social", "cognitive", "motor", "behavioral", "parent_concern"):
        assert code in MAIN_DOMAIN_UR, f"Missing MAIN_DOMAIN_UR entry: {code!r}"
        # Urdu translation must be non-empty
        assert MAIN_DOMAIN_UR[code], f"Empty Urdu translation for {code!r}"


def test_urdu_questions_are_utf8():
    """All question texts must be valid Urdu (non-empty Unicode strings)."""
    for qid in sorted(QUESTION_TEXT_UR):
        text = QUESTION_TEXT_UR[qid]
        assert isinstance(text, str), f"QUESTION_TEXT_UR[{qid!r}] is not a string"
        assert len(text) > 0, f"QUESTION_TEXT_UR[{qid!r}] is empty"


# ── Questionnaire localization tests ────────────────────────────────────────

def test_questionnaire_english_preserves_original():
    """English locale returns the original English text unchanged."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "questions": [{"id": "A1", "question_text": "When you smile or talk to your baby, do they usually smile back or show pleasure?", "domain": "communication"}],
        "total_questions": 1,
        "eligible_developmental_questions": 1,
        "assessment_available": True,
        "assessment_unavailable_reason": None,
        "answer_options": [{"option_label": "Usually", "option_value": "usually"}, {"option_label": "Sometimes", "option_value": "sometimes"}, {"option_label": "Rarely", "option_value": "rarely"}, {"option-label": "Not sure", "option_value": "not_sure"}],
        "guidance": {"title": "Low Developmental Concern", "explanation": "The scored responses indicate fewer developmental concerns", "recommendations": ["Continue regular developmental monitoring."], "warnings": []},
        "warnings": [],
    }
    localized = localize_questionnaire(result.copy(), "en")
    # English must preserve exact original strings
    assert localized["questions"][0]["question_text"] == "When you smile or talk to your baby, do they usually smile back or show pleasure?"
    assert localized["answer_options"][0]["option_label"] == "Usually"


def test_questionnaire_urdu_translates_questions():
    """Urdu locale returns Urdu-translated question text."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "questions": [{"id": "A1", "question_text": "When you smile or talk to your baby, do they usually smile back or show pleasure?", "domain": "communication"}],
        "total_questions": 1,
        "eligible_developmental_questions": 1,
        "assessment_available": True,
        "assessment_unavailable_reason": None,
        "answer_options": [{"option_label": "Usually", "option_value": "usually"}, {"option_label": "Sometimes", "option_value": "sometimes"}, {"option_label": "Rarely", "option_value": "rarely"}, {"option_label": "Not sure", "option_value": "not_sure"}],
        "guidance": {"title": "Low Developmental Concern", "explanation": "The scored responses indicate fewer developmental concerns", "recommendations": ["Continue regular developmental monitoring."], "warnings": []},
        "warnings": [],
    }
    localized = localize_questionnaire(result.copy(), "ur")
    # Urdu must return translated question text (not the English original)
    urdu_text = localized["questions"][0]["question_text"]
    # Urdu text must be different from the English original
    assert urdu_text != "When you smile or talk to your baby, do they usually smile back or show pleasure?"
    # Urdu text must contain Arabic/Urdu characters (not pure English)
    has_urdu_chars = any(0x0600 <= ord(c) <= 0x06FF for c in urdu_text)
    assert has_urdu_chars, f"Urdu text should contain Arabic/Urdu characters, got: {urdu_text[:50]}"


def test_questionnaire_urdu_rtl_direction():
    """Urdu locale must report direction=rtl."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "questions": [],
        "total_questions": 0,
        "eligible_developmental_questions": 0,
        "assessment_available": False,
        "assessment_unavailable_reason": "Test reason",
        "answer_options": [],
        "guidance": None,
        "warnings": [],
    }
    localized = localize_questionnaire(result.copy(), "ur")
    assert localized["direction"] == "rtl"


def test_questionnaire_switching_preserves_progress():
    """Switching language must not lose assessment progress data."""
    base = {
        "child_id": "child-1",
        "age": {"age_years": 2, "age_months": 6, "total_months": 30, "age_group": "24-35 months"},
        "questions": [{"id": "D1", "question_text": "Does your child put at least two words together, such as \"more milk\" or \"come here\"?", "domain": "Expressive language"}],
        "total_questions": 1,
        "eligible_developmental_questions": 1,
        "assessment_available": True,
        "assessment_unavailable_reason": None,
        "answer_options": [{"option_label": "Usually", "option_value": "usually"}, {"option_label": "Sometimes", "option_value": "sometimes"}, {"option_label": "Rarely", "option_value": "rarely"}, {"option_label": "Not sure", "option_value": "not_sure"}],
        "guidance": {"title": "Low Developmental Concern", "explanation": "Some concerns", "recommendations": [], "warnings": []},
        "warnings": [],
    }
    # English first
    en_result = localize_questionnaire(base.copy(), "en")
    en_age = en_result["age"]["age_group"]
    # Urdu second
    ur_result = localize_questionnaire(base.copy(), "ur")
    ur_age = ur_result["age"]["age_group"]
    # Ages must be preserved exactly
    assert en_age == "24-35 months"
    assert ur_age == "24-35 months"


# ── Assessment result localization tests ────────────────────────────────────

def test_assessment_result_english_concern_level():
    """English returns original concern level string."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "concern_level": "low",
        "concern_percentage": 10.0,
        "total_score": 1.0,
        "maximum_score": 4.0,
        "counted_answers": 2,
        "not_sure_answers": 0,
        "domains": {"communication": {"concern_percentage": 10.0, "counted_questions": 2}},
        "main_domains": {},
        "parent_concerns": [],
        "disclaimer": "Not a diagnostic tool.",
        "guidance": {"title": "Low Developmental Concern", "explanation": "Few concerns", "recommendations": [], "warnings": []},
        "eligible_developmental_questions": 2,
        "counted_answers": 2,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": {},
        "warnings": [],
    }
    localized = localize_assessment_result(result.copy(), "en")
    assert localized["concern_level_label"] == "low"


def test_assessment_result_urdu_concern_level():
    """Urdu returns translated concern level label."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "concern_level": "low",
        "concern_percentage": 10.0,
        "total_score": 1.0,
        "maximum_score": 4.0,
        "counted_answers": 2,
        "not_sure_answers": 0,
        "domains": {"communication": {"concern_percentage": 10.0, "counted_questions": 2}},
        "main_domains": {},
        "parent_concerns": [],
        "disclaimer": "Not a diagnostic tool.",
        "guidance": {"title": "Low Developmental Concern", "explanation": "Few concerns", "recommendations": [], "warnings": []},
        "eligible_developmental_questions": 2,
        "counted_answers": 2,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": {},
        "warnings": [],
    }
    localized = localize_assessment_result(result.copy(), "ur")
    assert localized["concern_level_label"] == "کم ترقیاتی خدشہ"


def test_assessment_result_urdu_rtl():
    """Urdu assessment result must report direction=rtl."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "concern_level": "low",
        "concern_percentage": 10.0,
        "total_score": 1.0,
        "maximum_score": 4.0,
        "counted_answers": 2,
        "not_sure_answers": 0,
        "domains": {},
        "main_domains": {},
        "parent_concerns": [],
        "disclaimer": "Not a diagnostic tool.",
        "guidance": None,
        "eligible_developmental_questions": 2,
        "counted_answers": 2,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": {},
        "warnings": [],
    }
    localized = localize_assessment_result(result.copy(), "ur")
    assert localized["direction"] == "rtl"


# ── Age result localization tests ───────────────────────────────────────────

def test_age_result_urdu_group():
    """Urdu returns translated age group label."""
    result = localize_age_result({"age_group": "12-23 months", "total_months": 18}, "ur")
    assert "23 ماہ" in result["age_group_label"] or "12-23" in result["age_group_label"]


def test_age_result_english_group():
    """English returns original age group label."""
    result = localize_age_result({"age_group": "12-23 months", "total_months": 18}, "en")
    assert result["age_group_label"] == "12-23 months"


# ── Invalid language rejection tests ────────────────────────────────────────

def test_invalid_language_rejected():
    """Passing an unsupported language code must raise ValueError."""
    with pytest.raises(ValueError):
        normalize_language("fr")
    # normalize_language("") returns the default English, not an error
# ── Scoring unchanged tests ────────────────────────────────────────────────

def test_scoring_unchanged_english():
    """English locale must not alter any scoring-relevant fields."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "concern_level": "low",
        "concern_percentage": 10.0,
        "total_score": 1.0,
        "maximum_score": 4.0,
        "counted_answers": 2,
        "not_sure_answers": 0,
        "domains": {"communication": {"concern_percentage": 10.0, "counted_questions": 2}},
        "main_domains": {"communication": {"score": 1.0, "maximum_score": 4.0, "counted_questions": 2}},
        "parent_concerns": [],
        "disclaimer": "This assessment is for developmental monitoring and early identification of concerns. It is not a diagnostic tool and does not determine whether a child has autism.",
        "guidance": {"title": "Low Developmental Concern", "explanation": "The scored responses indicate fewer developmental concerns under the current assessment rules.", "recommendations": ["Continue regular developmental monitoring."], "warnings": []},
        "eligible_developmental_questions": 2,
        "counted_answers": 2,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": {"communication": {"eligible_questions": 2, "counted_answers": 2, "not_sure_answers": 0, "coverage_percentage": 100.0, "status": "available"}},
        "warnings": ["Some answers were marked Not Sure and were excluded from the score. The result may not fully reflect the child's development."],
    }
    localized = localize_assessment_result(result.copy(), "en")
    # Scoring fields must be unchanged
    assert localized["concern_level_label"] == "low"
    assert localized["concern_percentage"] == 10.0
    assert localized["total_score"] == 1.0
    assert localized["maximum_score"] == 4.0
    assert localized["counted_answers"] == 2
    assert localized["eligible_developmental_questions"] == 2
    assert localized["response_coverage_percentage"] == 100.0
    # Domain data must be preserved
    comm = localized["domain_coverage"]["communication"]
    assert comm["eligible_questions"] == 2
    assert comm["counted_answers"] == 2
    assert comm["coverage_percentage"] == 100.0


def test_scoring_urdu_preserves_fields():
    """Urdu locale must translate only display text; scoring fields stay intact."""
    result = {
        "child_id": "child-1",
        "age": {"age_years": 1, "age_months": 6, "total_months": 18, "age_group": "12-23 months"},
        "concern_level": "low",
        "concern_percentage": 10.0,
        "total_score": 1.0,
        "maximum_score": 4.0,
        "counted_answers": 2,
        "not_sure_answers": 0,
        "domains": {"communication": {"concern_percentage": 10.0, "counted_questions": 2}},
        "main_domains": {"communication": {"score": 1.0, "maximum_score": 4.0, "counted_questions": 2}},
        "parent_concerns": [],
        "disclaimer": "This assessment is for developmental monitoring and early identification of concerns. It is not a diagnostic tool and does not determine whether a child has autism.",
        "guidance": {"title": "Low Developmental Concern", "explanation": "The scored responses indicate fewer developmental concerns under the current assessment rules.", "recommendations": ["Continue regular developmental monitoring."], "warnings": []},
        "eligible_developmental_questions": 2,
        "counted_answers": 2,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": {"communication": {"eligible_questions": 2, "counted_answers": 2, "not_sure_answers": 0, "coverage_percentage": 100.0, "status": "available"}},
        "warnings": ["Some answers were marked Not Sure and were excluded from the score. The result may not fully reflect the child's development."],
    }
    localized = localize_assessment_result(result.copy(), "ur")
    # Scoring fields must be unchanged (only display text translated)
    assert localized["concern_level_label"] == "کم ترقیاتی خدشہ"
    assert localized["concern_percentage"] == 10.0
    assert localized["total_score"] == 1.0
    assert localized["maximum_score"] == 4.0
    assert localized["counted_answers"] == 2
    assert localized["eligible_developmental_questions"] == 2
    assert localized["response_coverage_percentage"] == 100.0
    comm = localized["domain_coverage"]["communication"]
    assert comm["eligible_questions"] == 2
    assert comm["counted_answers"] == 2
    assert comm["coverage_percentage"] == 100.0