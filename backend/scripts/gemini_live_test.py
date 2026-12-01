"""Live open-ended Gemini conversation test on synthetic data only.

Run from the backend directory:

    .\\.venv\\Scripts\\python.exe -m scripts.gemini_live_test

It sends two unseen, open-ended questions with multi-turn history using the
configured Gemini provider and prints the response source and reply. No real
child data is used and no API key is printed. If Gemini is unavailable the
provider falls back to the deterministic responder and says so.
"""

from __future__ import annotations

from app.config import settings
from app.modules.chatbot.providers.gemini_provider import GeminiProvider

CHILD = "synthetic-demo-child"

BASE_CONTEXT = {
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
    "activity_catalog": [],
}


def main() -> None:
    print(f"provider={settings.CHATBOT_PROVIDER} model={settings.GEMINI_MODEL} "
          f"key_set={bool(settings.GOOGLE_API_KEY)} external={settings.CHATBOT_EXTERNAL_DATA_ENABLED}")
    provider = GeminiProvider()

    history: list[dict] = []
    turns = [
        "My 2 year old does not say many words yet. What should I watch for?",
        "Yes, please suggest something practical we can do at home.",
        "Now explain the social interaction domain result.",
        "Can we compare this with a previous assessment?",
    ]
    for index, message in enumerate(turns, start=1):
        context = {**BASE_CONTEXT, "conversation_history": history}
        result = provider.reply(message, context, CHILD, "en")
        print(f"\n--- turn {index} (source={result['response_source']}) ---")
        print("parent:", message)
        print("assistant:", result["reply"][:400])
        if result.get("follow_up_question"):
            print("follow_up:", result["follow_up_question"])
        history.append({"role": "user", "content": message})
        history.append(
            {
                "role": "assistant",
                "content": result["reply"],
                "follow_up_question": result.get("follow_up_question"),
            }
        )


if __name__ == "__main__":
    main()