"""Application configuration.

Reads values from the environment (or a test override). Secrets such as the
Supabase service role key and the Gemini API key must never be committed; the
project ships a template placeholder file at ``.env.example`` for creators to
fill in locally.

Recovery notes
--------------
The previous revision of this module declared ``REPORT_MAX_FILE_SIZE_BYTES``
and ``ASSESSMENT_MIN_SCORED_ANSWERS`` twice inside ``Settings`` and defined the
name ``settings`` first as a factory function and then rebound it to an
instance. Pydantic silently kept the last declaration of each duplicate field,
so the effective scoring threshold had drifted to the wrong value. Every field
is now declared exactly once and the documented thresholds (three scored
answers, fifty percent response coverage) are the single source of truth.
"""

from __future__ import annotations

from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


BASE_DIR = Path(__file__).resolve().parent.parent


class Settings(BaseSettings):
    APP_NAME: str = "Early Childhood Development Assessment API"
    API_PREFIX: str = "/api/v1"
    CORS_ALLOW_ORIGINS: str = "*"

    # Supabase. Supply real values through backend/.env (see .env.example);
    # never commit live keys to the repository.
    SUPABASE_URL: str = ""
    SUPABASE_KEY: str = ""
    SUPABASE_SERVICE_ROLE_KEY: str = ""

    # Gemini. Only used when CHATBOT_PROVIDER is "gemini" *and* external
    # transmission has been explicitly enabled (see CHATBOT_EXTERNAL_DATA_ENABLED).
    GOOGLE_API_KEY: str = ""
    # A currently supported Gemini model. Older 1.0/1.5 models are retired.
    GEMINI_MODEL: str = "gemini-3.5-flash"

    # Chatbot behaviour (defaults per the requirements).
    CHATBOT_PROVIDER: str = "mock"
    CHATBOT_MAX_HISTORY: int = 10
    CHATBOT_TEMPERATURE: float = 0.3
    CHATBOT_EXTERNAL_DATA_ENABLED: bool = False
    # Server-controlled synthetic demo mode. When true, the chatbot answers
    # open-ended Gemini conversations using ONLY synthetic child data (never a
    # real child), so Gemini can be exercised without enabling external
    # processing of real child data.
    CHATBOT_DEMO_MODE: bool = False
    CHATBOT_DEMO_CHILD_ID: str = "demo-child"
    # Optional override for the home-activity dataset directory. Empty means
    # "locate ../assets/datasets/home_activities relative to the backend".
    CHATBOT_ACTIVITY_DATASET_DIR: str = ""
    CHATBOT_MAX_ACTIVITY_RECOMMENDATIONS: int = 3
    CHATBOT_REQUESTS_TIMEOUT_SECONDS: int = 20
    CHATBOT_GEMINI_MAX_RETRIES: int = 3
    CHATBOT_GEMINI_BACKOFF_SECONDS: float = 0.5

    # Assessment rules. These values are asserted by backend/tests/test_scoring.py
    # and drive the eligibility checks in assessment/service.py - change them
    # only together with the scoring tests.
    ASSESSMENT_MIN_SCORED_ANSWERS: int = 3
    ASSESSMENT_MIN_RESPONSE_COVERAGE_PERCENTAGE: float = 50.0
    ASSESSMENT_MAX_AGE_RANGE: int = 60

    # Report configuration.
    REPORT_FORMAT_VERSION: str = "1.0"
    # Private Storage bucket that holds generated report PDFs. Must match the
    # bucket name asserted by backend/migrations/20261128_assessment_reports.sql.
    REPORT_STORAGE_BUCKET: str = "assessment-reports"
    # 15 MB ceiling for a generated report PDF.
    REPORT_MAX_FILE_SIZE_BYTES: int = 15_728_640
    REPORT_SIGNED_URL_EXPIRY_SECONDS: int = 300

    model_config = SettingsConfigDict(
        env_file=BASE_DIR / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    """Return the process-wide, cached Settings instance."""

    return Settings()


# Every consumer imports this name directly (`from app.config import settings`)
# and reads attributes from it, so it must stay a Settings instance.
settings: Settings = get_settings()


# Backwards-compatible module-level aliases for code that imports individual
# configuration names rather than the whole Settings object.
API_PREFIX: str = settings.API_PREFIX
APP_NAME: str = settings.APP_NAME
SUPABASE_URL: str = settings.SUPABASE_URL
SUPABASE_KEY: str = settings.SUPABASE_KEY
SUPABASE_SERVICE_ROLE_KEY: str = settings.SUPABASE_SERVICE_ROLE_KEY
GOOGLE_API_KEY: str = settings.GOOGLE_API_KEY
GEMINI_MODEL: str = settings.GEMINI_MODEL
CHATBOT_PROVIDER: str = settings.CHATBOT_PROVIDER
CHATBOT_MAX_HISTORY: int = settings.CHATBOT_MAX_HISTORY
CHATBOT_TEMPERATURE: float = settings.CHATBOT_TEMPERATURE
CHATBOT_EXTERNAL_DATA_ENABLED: bool = settings.CHATBOT_EXTERNAL_DATA_ENABLED
ASSESSMENT_MIN_SCORED_ANSWERS: int = settings.ASSESSMENT_MIN_SCORED_ANSWERS
ASSESSMENT_MIN_RESPONSE_COVERAGE_PERCENTAGE: float = (
    settings.ASSESSMENT_MIN_RESPONSE_COVERAGE_PERCENTAGE
)
ASSESSMENT_MAX_AGE_RANGE: int = settings.ASSESSMENT_MAX_AGE_RANGE
REPORT_FORMAT_VERSION: str = settings.REPORT_FORMAT_VERSION
REPORT_STORAGE_BUCKET: str = settings.REPORT_STORAGE_BUCKET
REPORT_MAX_FILE_SIZE_BYTES: int = settings.REPORT_MAX_FILE_SIZE_BYTES
REPORT_SIGNED_URL_EXPIRY_SECONDS: int = settings.REPORT_SIGNED_URL_EXPIRY_SECONDS
CHATBOT_ACTIVITY_DATASET_DIR: str = settings.CHATBOT_ACTIVITY_DATASET_DIR
CHATBOT_MAX_ACTIVITY_RECOMMENDATIONS: int = (
    settings.CHATBOT_MAX_ACTIVITY_RECOMMENDATIONS
)
