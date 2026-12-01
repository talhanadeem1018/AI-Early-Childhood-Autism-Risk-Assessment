"""Gemini provider for the chatbot module.

Thin wrapper around the official ``google-genai`` SDK. The provider:

* only ever receives the de-identified context produced by
  ``ChatbotContextManager.de_identify_context`` (no name, DOB, identifiers or
  report payloads), plus bounded conversation history and the public activity
  catalog,
* validates the model output against the structured contract and retries a
  malformed/incomplete generation,
* retries temporary failures (429/5xx/timeout/high-demand) with bounded
  exponential backoff,
* writes sanitized diagnostics (exception type + scrubbed message) without ever
  logging the API key or child data, and
* falls back to the deterministic responder whenever the live call still fails,
  so the module always returns a valid, clearly-labelled response.

``response_source`` is ``"gemini"`` only for a genuine, validated AI answer and
``"deterministic"`` for every fallback.
"""

from __future__ import annotations

import json
import logging
import re
import time
from typing import Any

from app.config import settings
from app.modules.chatbot.language import normalise_language
from app.modules.chatbot.providers.base import ChatbotProvider
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider

logger = logging.getLogger("app.chatbot.gemini")

# Patterns that must never appear in logs.
_SECRET_PATTERNS = (
    re.compile(r"AIza[0-9A-Za-z_\-]{10,}"),
    re.compile(r"(?i)api[_-]?key\s*[=:]\s*\S+"),
    re.compile(r"(?i)bearer\s+\S+"),
)

# Substrings that identify a temporary/retryable provider failure.
_TEMPORARY_MARKERS = (
    "503",
    "429",
    "500",
    "unavailable",
    "resource_exhausted",
    "deadline",
    "timeout",
    "timed out",
    "high demand",
    "temporar",
    "overloaded",
    "try again",
)

_SYSTEM_INSTRUCTION = (
    "You are GrowSteps AI Assistant, a warm, knowledgeable developmental "
    "monitoring and guidance assistant for a childhood development app "
    "(Module 1, ages 0-60 months). You are NOT a diagnostic system. Never "
    "diagnose or rule out autism, never give autism probabilities, never "
    "prescribe medication or treatment, never claim clinical validation, and "
    "never invent assessment findings. Answer the parent's question naturally "
    "and in their own words on any Module 1 developmental topic: milestones, "
    "the child's recorded assessment results, developmental domains, parent "
    "concerns, and suitable home activities. Use the provided de-identified "
    "child/assessment context and the recent conversation to understand "
    "contextual references and short replies. Ask one intelligent follow-up "
    "question only when it would genuinely help; do not ask about something "
    "the parent already requested. Recommend activities ONLY by id from the "
    "provided activity catalog, and never invent links. Reply in the same "
    "language and script as the parent (English, Urdu, or Roman Urdu, "
    "including mixed language). Respond ONLY with a JSON object matching this "
    "schema: "
    '{"reply": string, "language": "en"|"ur"|"roman_ur", '
    '"follow_up_question": string|null, '
    '"recommended_activity_ids": string[], '
    '"referenced_assessment_ids": string[], '
    '"safety_notice": string|null}. '
    "Do not include any other keys."
)


def _sanitize(value: Any, limit: int = 300) -> str:
    """Return a log-safe string with secrets removed and length bounded."""

    text = str(value)
    for pattern in _SECRET_PATTERNS:
        text = pattern.sub("[redacted]", text)
    text = " ".join(text.split())
    return text[:limit]


def _is_temporary(error: Exception) -> bool:
    status = getattr(error, "status_code", None) or getattr(error, "code", None)
    if status is not None and str(status) in ("429", "500", "503", "504"):
        return True
    message = _sanitize(error, 500).lower()
    return any(marker in message for marker in _TEMPORARY_MARKERS)


def _is_model_retired(error: Exception) -> bool:
    message = _sanitize(error, 500).lower()
    return "404" in message or "no longer available" in message


class GeminiProvider(ChatbotProvider):
    source = "gemini"

    # Current, supported model used if the configured model is retired (404).
    _FALLBACK_MODEL = "gemini-3.5-flash"

    def __init__(self) -> None:
        from google import genai  # local import keeps module importable without the SDK

        timeout_ms = max(settings.CHATBOT_REQUESTS_TIMEOUT_SECONDS, 1) * 1000
        self._client = genai.Client(
            api_key=settings.GOOGLE_API_KEY,
            http_options={"timeout": timeout_ms},
        )
        self._model = settings.GEMINI_MODEL
        self._fallback = DeterministicProvider()

    def reply(
        self,
        message: str,
        context: dict[str, Any],
        child_id: str,
        language: str,
    ) -> dict[str, Any]:
        lang = normalise_language(language)
        prompt = self._build_prompt(message, context, lang)

        parsed, reason = self._generate_with_retries(prompt)
        if parsed is not None:
            parsed["language"] = parsed.get("language") or lang
            parsed["response_source"] = "gemini"
            parsed.setdefault("recommended_activities", [])
            return parsed

        # Sanitized diagnostics only: no key, no child data.
        logger.warning(
            "Gemini unavailable (model=%s); deterministic fallback used. reason=%s",
            self._model,
            reason or "invalid_response",
        )
        return self._fallback.reply(message, context, child_id, lang)

    # ------------------------------------------------------------------
    def _generate_with_retries(
        self, prompt: str
    ) -> tuple[dict[str, Any] | None, str]:
        attempts = max(settings.CHATBOT_GEMINI_MAX_RETRIES, 1)
        backoff = max(settings.CHATBOT_GEMINI_BACKOFF_SECONDS, 0.0)
        last_reason = "invalid_response"

        for attempt in range(1, attempts + 1):
            try:
                response = self._client.models.generate_content(
                    model=self._model,
                    contents=prompt,
                    config={
                        "temperature": settings.CHATBOT_TEMPERATURE,
                        "system_instruction": _SYSTEM_INSTRUCTION,
                        "response_mime_type": "application/json",
                    },
                )
                text = getattr(response, "text", "") or ""
            except Exception as error:
                if _is_model_retired(error) and self._model != self._FALLBACK_MODEL:
                    logger.warning(
                        "Gemini model %s retired; switching to %s",
                        self._model,
                        self._FALLBACK_MODEL,
                    )
                    self._model = self._FALLBACK_MODEL
                    continue
                last_reason = f"{type(error).__name__}: {_sanitize(error, 200)}"
                if _is_temporary(error) and attempt < attempts:
                    delay = backoff * (2 ** (attempt - 1))
                    logger.warning(
                        "Gemini temporary error (attempt %d/%d): %s; retrying in %.2fs",
                        attempt,
                        attempts,
                        last_reason,
                        delay,
                    )
                    if delay > 0:
                        time.sleep(delay)
                    continue
                return None, last_reason

            parsed = self._parse(text)
            if parsed is not None:
                return parsed, ""

            # Retry a malformed/empty generation a bounded number of times.
            last_reason = "invalid_response"
            if attempt < attempts:
                delay = backoff * (2 ** (attempt - 1))
                logger.warning(
                    "Gemini invalid structured output (attempt %d/%d); retrying in %.2fs",
                    attempt,
                    attempts,
                    delay,
                )
                if delay > 0:
                    time.sleep(delay)
                continue
            return None, last_reason

        return None, last_reason

    # ------------------------------------------------------------------
    def _build_prompt(self, message: str, context: dict[str, Any], lang: str) -> str:
        # Only the de-identified context, bounded conversation history and the
        # public activity catalog are serialised. No identifiers, DOB, names,
        # photographs or report payloads are present here.
        context_data = dict(context or {})
        history = context_data.pop("conversation_history", []) or []
        catalog = context_data.pop("activity_catalog", []) or []
        return (
            f"Parent message: {message}\n"
            f"Reply language code: {lang}\n"
            f"De-identified child/assessment context (JSON): "
            f"{json.dumps(context_data, ensure_ascii=False)}\n"
            f"Recent conversation, oldest first (JSON): "
            f"{json.dumps(history, ensure_ascii=False)}\n"
            f"Available activity catalog (JSON): "
            f"{json.dumps(catalog, ensure_ascii=False)}"
        )

    def _parse(self, text: str) -> dict[str, Any] | None:
        text = (text or "").strip()
        if not text:
            return None
        # Tolerate code fences around the JSON object.
        if text.startswith("```"):
            text = text.strip("`")
            if text.lower().startswith("json"):
                text = text[4:]
        start = text.find("{")
        end = text.rfind("}")
        if start == -1 or end == -1 or end < start:
            return None
        try:
            data = json.loads(text[start : end + 1])
        except ValueError:
            return None
        if not isinstance(data, dict) or not isinstance(data.get("reply"), str):
            return None

        def _string_list(value: Any) -> list[str]:
            if not isinstance(value, list):
                return []
            return [str(item) for item in value if item is not None]

        return {
            "reply": data["reply"],
            "language": data.get("language"),
            "message_type": "assistant_reply",
            "follow_up_question": data.get("follow_up_question"),
            "recommended_activity_ids": _string_list(
                data.get("recommended_activity_ids")
            ),
            "recommended_activities": [],
            "referenced_assessment_ids": _string_list(
                data.get("referenced_assessment_ids")
            ),
            "safety_notice": data.get("safety_notice"),
            "response_source": "gemini",
        }