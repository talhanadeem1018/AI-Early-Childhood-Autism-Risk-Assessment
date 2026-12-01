"""Provider-independent chatbot interface.

Every provider (mock, deterministic fallback, Gemini) returns the same
structured envelope so the service layer can validate and persist it without
knowing which provider produced it. Keeping the base class in its own module
avoids a circular import between ``service`` and ``providers.gemini_provider``.
"""

from __future__ import annotations

from typing import Any


class ChatbotProvider:
    """Interface implemented by every chatbot provider."""

    #: Short identifier stored as ``response_source`` so the UI can tell a
    #: genuine AI answer from a deterministic/mock fallback.
    source: str = "deterministic"

    def reply(
        self,
        message: str,
        context: dict[str, Any],
        child_id: str,
        language: str,
    ) -> dict[str, Any]:
        raise NotImplementedError