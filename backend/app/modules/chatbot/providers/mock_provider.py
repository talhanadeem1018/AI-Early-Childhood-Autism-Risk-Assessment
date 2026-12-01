"""Mock provider used by the test-suite and local development.

Returns a fixed, clearly-labelled response (``response_source == "mock"``) so
tests never depend on the network and the UI can distinguish a mock answer from
a genuine AI or deterministic reply.
"""

from __future__ import annotations

from typing import Any

from app.modules.chatbot.language import normalise_language
from app.modules.chatbot.providers.base import ChatbotProvider


class MockProvider(ChatbotProvider):
    source = "mock"

    def reply(
        self,
        message: str,
        context: dict[str, Any],
        child_id: str,
        language: str,
    ) -> dict[str, Any]:
        lang = normalise_language(language)
        return {
            "reply": "Hello! I can explain your assessment results and ask follow-up questions.",
            "language": lang,
            "message_type": "assistant_reply",
            "follow_up_question": "Would you like to review a specific domain result?",
            "recommended_activity_ids": [],
            "recommended_activities": [],
            "referenced_assessment_ids": [],
            "safety_notice": None,
            "response_source": "mock",
        }