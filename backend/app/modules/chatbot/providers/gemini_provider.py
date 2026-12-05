"""Gemini provider for the chatbot module.

Thin wrapper around the official ``google-genai`` SDK. The provider:

* receives only server-authored synthetic inputs from the chatbot API,
* validates the model output against the structured contract and retries a
  malformed/incomplete generation,
* retries temporary failures (429/5xx/timeout/high-demand) with bounded
  exponential backoff,
* logs only fixed diagnostic categories without ever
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
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutureTimeout
from threading import BoundedSemaphore
from contextvars import copy_context
from functools import lru_cache
from uuid import UUID

import httpx
from pydantic import BaseModel, ConfigDict, Field, ValidationError
from typing import Literal
from typing import Any

from app.config import settings
from app.modules.chatbot.language import normalise_language
from app.modules.chatbot.providers.base import ChatbotProvider
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider

logger = logging.getLogger("app.chatbot.gemini")

# A slow or stuck transport cannot occupy the API thread beyond its budget.
# Saturation falls back locally without enqueueing more model work.
_CALLS = ThreadPoolExecutor(max_workers=4, thread_name_prefix="chatbot-gemini")
_SLOTS = BoundedSemaphore(4)
_MAX_BUDGET_SECONDS = 20.0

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
    "provided activity catalog, and never invent links. Use the supplied reply "
    "language code. An explicit switch takes priority over the language of the "
    "question. On a switch, preserve the prior answer's meaning, topic and figures. "
    "Respond ONLY with a JSON object matching this "
    "schema: "
    '{"reply": string, "language": "en"|"ur"|"roman_ur", '
    '"follow_up_question": string|null, '
    '"recommended_activity_ids": string[], '
    '"referenced_assessment_ids": string[], '
    '"safety_notice": string|null}. '
    "Do not include any other keys."
)


class _Generation(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, str_strip_whitespace=True)
    reply: str = Field(min_length=1, max_length=6000)
    language: Literal["en", "ur", "roman_ur"] | None = None
    message_type: Literal["assistant_reply"] = "assistant_reply"
    follow_up_question: str | None = Field(default=None, max_length=400)
    recommended_activity_ids: list[str] = Field(default_factory=list, max_length=10)
    referenced_assessment_ids: list[str] = Field(default_factory=list, max_length=5)
    safety_notice: str | None = Field(default=None, max_length=800)


def _is_temporary(error: Exception) -> bool:
    if isinstance(error, (httpx.TransportError, TimeoutError, ConnectionError)):
        return True
    status = getattr(error, "status_code", None) or getattr(error, "code", None)
    if status is not None:
        return str(status) in {"408", "429", "500", "502", "503", "504"}
    return any(marker in str(error).lower() for marker in _TEMPORARY_MARKERS)


def _grounded(data, context):
    latest = context.get("latest_assessment") or {}
    known_refs = {str(latest.get("assessment_id") or "")}
    known_refs.update(str(row["id"]) for row in context.get("assessment_history", []) if row.get("id"))
    ids = {item["id"] for item in context.get("activity_catalog", []) if item.get("id")}
    if any(i not in ids for i in data["recommended_activity_ids"]):
        return False
    for ref in data["referenced_assessment_ids"]:
        try:
            if str(UUID(ref)) not in known_refs:
                return False
        except ValueError:
            return False
    prose = " ".join(str(data.get(k) or "") for k in ("reply", "follow_up_question", "safety_notice"))
    # Free-text numbers cannot reliably be bound to a particular score, child,
    # or domain. The local renderer owns numerical and clinical explanations.
    return not re.search(r"\d|%|https?://|www\.|\b(?:autis\w*|diagnos\w*|medicin\w*|prescri\w*|dosage|mg)\b", prose, re.I)


@lru_cache(maxsize=1)
def _sdk_client():
    from google import genai
    return genai.Client(api_key=settings.GOOGLE_API_KEY, http_options={"retry_options": {"attempts": 1}})


class GeminiProvider(ChatbotProvider):
    source = "gemini"

    def __init__(self) -> None:
        self._client = None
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

        budget = min(_MAX_BUDGET_SECONDS, max(0.001, settings.CHATBOT_REQUESTS_TIMEOUT_SECONDS))
        deadline = time.monotonic() + budget
        parsed, reason = None, "capacity"
        if _SLOTS.acquire(blocking=False):
            try:
                work = _CALLS.submit(copy_context().run, self._generate_with_retries, prompt, deadline, context)
            except RuntimeError:
                _SLOTS.release()
            else:
                work.add_done_callback(lambda _: _SLOTS.release())
                try:
                    parsed, reason = work.result(timeout=max(0, deadline - time.monotonic()))
                except FutureTimeout:
                    reason = "deadline"
                except Exception:
                    reason = "provider_error"
        if parsed is not None:
            parsed["language"] = lang
            parsed["response_source"] = "gemini"
            parsed.setdefault("recommended_activities", [])
            return parsed

        # Sanitized diagnostics only: no key, no child data.
        logger.warning("Gemini fallback: %s; provider details [redacted]", reason)
        return self._fallback.reply(message, context, child_id, lang)

    def _generate_with_retries(self, prompt, deadline, context):
        attempts = min(3, max(1, settings.CHATBOT_GEMINI_MAX_RETRIES))
        backoff = max(0, settings.CHATBOT_GEMINI_BACKOFF_SECONDS)
        for attempt in range(attempts):
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return None, "deadline"
            try:
                client = self._client or _sdk_client()
                response = client.models.generate_content(
                    model=self._model, contents=prompt, config={
                        "temperature": settings.CHATBOT_TEMPERATURE,
                        "system_instruction": _SYSTEM_INSTRUCTION,
                        "response_mime_type": "application/json",
                        "max_output_tokens": 1200,
                        "http_options": {"timeout": max(1, int(1000 * remaining)),
                                         "retry_options": {"attempts": 1}},
                    },
                )
            except Exception as error:
                if not _is_temporary(error):
                    return None, "provider_error"
                code = str(getattr(error, "code", "") or getattr(error, "status_code", ""))
                reason = "http_" + code if code in {"408", "429", "500", "502", "503", "504"} else "transport_error"
            else:
                parsed = self._parse(getattr(response, "text", "") or "")
                if parsed is not None:
                    if not _grounded(parsed, context):
                        return None, "unverified_response"
                    return parsed, ""
                reason = "invalid_response"
            if attempt + 1 < attempts:
                delay = backoff * (2 ** attempt)
                if time.monotonic() + delay >= deadline:
                    return None, "deadline"
                time.sleep(delay)
        return None, reason

    def _build_prompt(self, message: str, context: dict[str, Any], lang: str) -> str:
        # The HTTP route supplies a server-authored synthetic task. Developer
        # smoke tests can also supply synthetic conversation fixtures directly.
        context_data = {key: context[key] for key in ("current_age_months", "assessment_history_count")
                        if isinstance(context.get(key), int)}
        latest = context.get("latest_assessment") or {}
        context_data["latest_assessment"] = {
            key: latest[key] for key in ("concern_percentage", "response_coverage_percentage")
            if isinstance(latest.get(key), (int, float))
        }
        if latest.get("concern_level") in ("low", "moderate", "high", "insufficient_information"):
            context_data["latest_assessment"]["concern_level"] = latest["concern_level"]
        domains = latest.get("domain_results") or {}
        context_data["latest_assessment"]["domain_results"] = {
            name: {"concern_percentage": domains[name].get("concern_percentage")}
            for name in ("communication", "social", "cognitive", "motor", "behavioral")
            if isinstance(domains.get(name), dict)
            and isinstance(domains[name].get("concern_percentage"), (int, float, type(None)))
        }
        history = [{"role": row["role"], "content": row["content"]}
                   for row in (context.get("conversation_history") or [])[-20:]
                   if row.get("role") in ("user", "assistant") and isinstance(row.get("content"), str)]
        catalog = [{k: row.get(k) for k in ("id", "title", "domain")}
                   for row in context.get("activity_catalog") or []]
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
        if len(text) > 16000:
            return None
        try:
            data = _Generation.model_validate_json(text).model_dump()
        except ValidationError:
            return None
        data.update(recommended_activities=[], response_source="gemini")
        return data
