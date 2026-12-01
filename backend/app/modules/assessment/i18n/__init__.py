"""Centralized language support for Module 1.

Supported languages: English (default) and Urdu.
"""

from app.modules.assessment.i18n.languages import (
    DEFAULT_LANGUAGE,
    SUPPORTED_LANGUAGES,
    is_supported_language,
    normalize_language,
    language_metadata,
    is_rtl,
)
from app.modules.assessment.i18n.catalog_ur import (
    QUESTION_TEXT_UR,
    TEXT_UR,
)
from app.modules.assessment.i18n.localize import (
    localize_age_result,
    localize_questionnaire,
    localize_follow_up_review,
    localize_assessment_result,
    localize_assessment_details,
    localize_history_row,
    localize_guidance,
)

__all__ = [
    "DEFAULT_LANGUAGE",
    "SUPPORTED_LANGUAGES",
    "is_supported_language",
    "normalize_language",
    "language_metadata",
    "is_rtl",
    "QUESTION_TEXT_UR",
    "TEXT_UR",
    "localize_age_result",
    "localize_questionnaire",
    "localize_follow_up_review",
    "localize_assessment_result",
    "localize_assessment_details",
    "localize_history_row",
    "localize_guidance",
]
