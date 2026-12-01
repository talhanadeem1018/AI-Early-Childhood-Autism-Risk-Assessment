"""Standalone Gemini connectivity / provider verification (synthetic data only).

Run from the backend directory:

    .\\.venv\\Scripts\\python.exe -m scripts.gemini_smoke_test

It prints which provider is configured, whether a key is present (never the key
itself), the configured model, and the result of a synthetic-data call. No real
child data is used and nothing is transmitted beyond the synthetic message.
"""

from __future__ import annotations

from app.config import settings
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider
from app.modules.chatbot.providers.gemini_provider import GeminiProvider

# Synthetic, non-identifying context only (matches real DB/assessment shapes).
SYNTHETIC_CONTEXT = {
    "current_age_months": 24,
    "assessment_history_count": 1,
    "latest_assessment": {
        "age_at_assessment": {"total_months": 24},
        "concern": {"level": "moderate", "percentage": 40.0},
        "concern_level": "moderate",
        "concern_percentage": 40.0,
        "domain_results": {
            "communication": {"concern_percentage": 50.0},
            "social": {"concern_percentage": None},
            "cognitive": {"concern_percentage": 30.0},
            "motor": {"concern_percentage": 20.0},
            "behavioral": {"concern_percentage": None},
        },
        "response_coverage_percentage": 90.0,
    },
    "conversation_history": [],
    "activity_catalog": [],
}
SYNTHETIC_MESSAGE = "What can I do at home to help my 2 year old with communication?"


def main() -> None:
    print("== GrowSteps chatbot provider verification ==")
    print(f"CHATBOT_PROVIDER      : {settings.CHATBOT_PROVIDER}")
    print(f"GEMINI_MODEL          : {settings.GEMINI_MODEL}")
    print(f"GOOGLE_API_KEY set    : {bool(settings.GOOGLE_API_KEY)}")
    print(f"CHATBOT_EXTERNAL_DATA : {settings.CHATBOT_EXTERNAL_DATA_ENABLED}")
    print(f"CHATBOT_TEMPERATURE   : {settings.CHATBOT_TEMPERATURE}")
    print(f"CHATBOT_MAX_HISTORY   : {settings.CHATBOT_MAX_HISTORY}")
    print("------------------------------------------------")

    if not settings.GOOGLE_API_KEY:
        print("No GOOGLE_API_KEY configured; using deterministic provider.")
        result = DeterministicProvider().reply(
            SYNTHETIC_MESSAGE, SYNTHETIC_CONTEXT, "synthetic-child", "en"
        )
        print(f"response_source: {result['response_source']}")
        print(f"reply: {result['reply'][:200]}")
        return

    try:
        provider = GeminiProvider()
    except Exception as error:  # SDK missing / client init failure
        print(f"GeminiProvider init failed: {type(error).__name__}: {error}")
        print("Falling back to deterministic provider.")
        result = DeterministicProvider().reply(
            SYNTHETIC_MESSAGE, SYNTHETIC_CONTEXT, "synthetic-child", "en"
        )
        print(f"response_source: {result['response_source']}")
        return

    try:
        result = provider.reply(
            SYNTHETIC_MESSAGE, SYNTHETIC_CONTEXT, "synthetic-child", "en"
        )
        print(f"response_source: {result['response_source']}")
        print(f"reply: {result['reply'][:200]}")
        if result["response_source"] == "gemini":
            print("Gemini is reachable and returned a validated structured response.")
        else:
            print("Gemini call failed or returned invalid JSON; deterministic fallback used.")
    except Exception as error:
        print(f"Gemini call raised: {type(error).__name__}: {error}")


if __name__ == "__main__":
    main()