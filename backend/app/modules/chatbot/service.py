"""Chatbot service and router.

Endpoints:
  POST /api/v1/chatbot/message
  GET  /api/v1/chatbot/history/{child_id}
  POST /api/v1/chatbot/summary/{assessment_id}

The service owns authentication, parent-child and assessment-child ownership,
request_id idempotency, bounded context, provider selection (mock / deterministic
/ Gemini) and trusted-only assessment-summary writes. It never recalculates or
modifies assessment scores and never sends identifying child data to an external
provider.
"""

from __future__ import annotations

import threading
import hashlib
import logging
import re
from contextlib import contextmanager
from collections import OrderedDict
import uuid
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.security import HTTPAuthorizationCredentials
from fastapi.routing import APIRoute
from fastapi.exceptions import RequestValidationError
from pydantic import ValidationError

from app.config import settings
from app.modules.assessment import service as assessment_service
from app.modules.chatbot import activities as activities_module
from app.modules.chatbot.context import ChatbotContextManager
from app.modules.chatbot.deterministic_summary import DeterministicSummary, is_malformed
from app.modules.chatbot.explanations import disclaimer
from app.modules.chatbot.external_context import build_external_context, project_text
from app.modules.chatbot.language import detect_language, explicit_language, normalise_language
from app.modules.chatbot.parent_guidance import practical_request
from app.modules.chatbot.providers.conversation import normalise
from app.modules.chatbot.providers.base import ChatbotProvider
from app.modules.chatbot.privacy import chatbot_request
from app.modules.chatbot.providers.deterministic_provider import DeterministicProvider
from app.modules.chatbot.providers.mock_provider import MockProvider
from app.modules.chatbot.repository import ChatbotRepository
from app.modules.chatbot.schemas import (
    ChatActivityCard,
    ChatAssistantResponse,
    ChatMessageRequest,
    ChatMessageResponse,
)
from app.modules.auth.dependencies import get_current_parent, security
from app.modules.consent.gemini import has_gemini_consent
from app.supabase_client import ServiceRoleNotConfiguredError

logger = logging.getLogger(__name__)

class ChatbotRoute(APIRoute):
    def get_route_handler(self):
        handle = super().get_route_handler()

        async def safe_handle(request):
            token = chatbot_request.set(True)
            try:
                return await handle(request)
            except RequestValidationError:
                raise HTTPException(422, "Invalid chatbot request.") from None
            except HTTPException:
                raise
            except PermissionError:
                raise HTTPException(403, "Access to this record was denied.") from None
            except Exception:
                raise HTTPException(503, "Chatbot storage is temporarily unavailable. Please retry.") from None
            finally:
                chatbot_request.reset(token)

        return safe_handle


router = APIRouter(prefix="/chatbot", tags=["Chatbot"], route_class=ChatbotRoute)
repository = ChatbotRepository()
context_manager = ChatbotContextManager()
summary_builder = DeterministicSummary()

# Server-controlled synthetic demo conversations (never persisted, never real
# child data). Each authenticated parent has a separate synthetic history.
_DEMO_CONVERSATIONS: OrderedDict[tuple, list[dict[str, Any]]] = OrderedDict()
_DEMO_LOCK = threading.Lock()
_IN_FLIGHT: set[tuple] = set()
_TURN_LOCK = threading.Lock()


@contextmanager
def _one_turn(key):
    # Fail quickly rather than queueing a second turn on stale context.
    with _TURN_LOCK:
        if key in _IN_FLIGHT:
            raise HTTPException(503, "A reply is in progress. Please retry the same message.")
        _IN_FLIGHT.add(key)
    try:
        yield
    finally:
        with _TURN_LOCK:
            _IN_FLIGHT.discard(key)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _activity_catalog(age_months: int) -> list[dict[str, Any]]:
    """Only age-eligible public catalog entries may be selected."""

    catalog: list[dict[str, Any]] = []
    for item in activities_module.load_activities():
        if not item["min_months"] <= age_months <= item["max_months"]:
            continue
        catalog.append(
            {
                "id": item.get("activity_id"),
                "title": item.get("title"),
                "domain": item.get("domain"),
                "link": item.get("link"),
            }
        )
    return catalog


def _hydrate_activities(ids: list[str]) -> list[ChatActivityCard]:
    by_id = {item.get("activity_id"): item for item in activities_module.load_activities()}
    cards: list[ChatActivityCard] = []
    for activity_id in ids or []:
        item = by_id.get(activity_id)
        if not item:
            continue
        cards.append(
            ChatActivityCard(
                activity_id=item["activity_id"],
                title=item.get("title") or "",
                purpose=item.get("objective") or item.get("description") or "",
                domain=item.get("domain"),
                instructions=item.get("instructions") or [],
                materials=item.get("materials") or [],
                duration_minutes=item.get("duration_minutes"),
                safety_guidance=item.get("safety_guidance") or "",
                link=item.get("link"),
                non_therapy_notice=item.get("non_therapy_notice") or "",
            )
        )
    return cards


def _demo_context() -> dict[str, Any]:
    """Synthetic, non-identifying child context for demo mode only."""

    return {
        "child_id": settings.CHATBOT_DEMO_CHILD_ID,
        "child_name": "Demo Child",
        "age_display": "2 years, 0 months",
        "current_age_months": 24,
        "assessment_history_count": 1,
        "latest_assessment": {
            "assessment_id": "00000000-0000-0000-0000-000000000001",
            "concern": {"level": "moderate", "percentage": 40.0},
            "concern_level": "moderate",
            "concern_percentage": 40.0,
            "age_at_assessment": {"total_months": 24},
            "domain_results": {
                "communication": {"concern_percentage": 50.0},
                "social": {"concern_percentage": None},
                "cognitive": {"concern_percentage": 30.0},
                "motor": {"concern_percentage": 20.0},
                "behavioral": {"concern_percentage": None},
            },
            "response_coverage_percentage": 90.0,
        },
        "assessment_history": [],
    }


def _create_provider() -> ChatbotProvider:
    provider = (settings.CHATBOT_PROVIDER or "mock").strip().lower()
    if provider == "gemini":
        if not settings.GOOGLE_API_KEY:
            logger.info("Chatbot provider selection: deterministic (gemini_key_missing)")
            # No key configured: degrade to the deterministic responder rather
            # than failing the request.
            return DeterministicProvider()
        try:
            from app.modules.chatbot.providers.gemini_provider import GeminiProvider

            selected = GeminiProvider()
            logger.info("Chatbot provider selection: gemini")
            return selected
        except Exception:
            logger.warning("Chatbot provider selection: deterministic (gemini_init_error)")
            return DeterministicProvider()
    if provider == "deterministic":
        logger.info("Chatbot provider selection: deterministic")
        return DeterministicProvider()
    logger.info("Chatbot provider selection: mock")
    return MockProvider()


def _verify_child_ownership(child_id: str, parent_id: str, token: str) -> None:
    client = repository._client(token)
    response = (
        client.table("children")
        .select("id, parent_id")
        .eq("id", child_id)
        .limit(1)
        .execute()
    )
    if not response.data:
        raise HTTPException(status_code=404, detail="Child not found.")
    if str(response.data[0].get("parent_id")) != str(parent_id):
        raise HTTPException(
            status_code=403, detail="Child does not belong to this parent."
        )


def _normalise_response(
    raw: dict[str, Any],
    child_id: str,
    child_name: str | None,
    child_age: str | None,
    request_id: UUID,
) -> ChatAssistantResponse:
    """Validate provider output and attach trusted display fields."""

    payload = dict(raw)
    payload.setdefault("reply", "")
    payload.setdefault("language", "en")
    payload["request_id"] = str(request_id)
    payload["child_id"] = child_id
    payload["child_name"] = child_name
    payload["child_age"] = child_age
    # Guarantee a medical-safety notice is always present (Feature 14).
    if not payload.get("safety_notice"):
        payload["safety_notice"] = disclaimer(payload.get("language") or "en")
    try:
        return ChatAssistantResponse.model_validate(payload)
    except ValidationError as error:
        raise HTTPException(
            status_code=502, detail="The AI provider returned an invalid response."
        ) from error


def _hydrate_response(response: ChatAssistantResponse) -> ChatAssistantResponse:
    """Fill activity cards from recommended ids using the approved catalog."""

    response.recommended_activities = _hydrate_activities(list(dict.fromkeys(response.recommended_activity_ids)))
    response.recommended_activity_ids = [card.activity_id for card in response.recommended_activities]
    return response


def _stored_reply(row, child_id, request_id):
    payload = row["metadata"]["ai_response"]
    if payload.get("child_id") is not None and str(payload["child_id"]) != child_id:
        raise PermissionError("Stored reply does not belong to the selected child.")
    # Legacy responses can omit child_id. The repository lookup was scoped to
    # this child's authenticated conversation before reaching this function.
    response = ChatAssistantResponse.model_validate({**payload, "child_id": child_id, "request_id": request_id})
    return _hydrate_response(response)


def _demo_reply(
    request: ChatMessageRequest,
    provider: ChatbotProvider,
    message_language: str,
    key: tuple,
) -> ChatAssistantResponse:
    """Open-ended synthetic-data reply for demo mode (never persisted to DB)."""

    child_id = settings.CHATBOT_DEMO_CHILD_ID
    with _DEMO_LOCK:
        history = list(_DEMO_CONVERSATIONS.get(key, []))
    if request.request_id is not None:
        for turn in history:
            if turn.get("request_id") == request.request_id:
                if turn["question"] != request.message:
                    raise HTTPException(409, "This request ID was already used for a different message.")
                return turn["response"]

    local_context = _demo_context()
    local_context["conversation_history"] = history
    local_context["pending_follow_up"] = next(
        (m.get("follow_up_question") for m in reversed(history) if m.get("role") == "assistant"), None
    )
    context = local_context
    external_prompt = None
    if getattr(provider, "source", "") == "gemini":
        # Only server-authored prompts cross the demo boundary. A user can
        # enter personal details in the demo box just as in a real chat.
        activity_requests = {
            "activity", "activities", "suggest a home activity", "suggest home activities",
            "what activities are suitable for my child", "please suggest home activities",
        }
        if request.message.lower().strip(" .?!") in activity_requests:
            external_prompt = (
                "Select one suitable activity ID from the provided synthetic demo catalog. "
                "Return JSON with reply set to 'Activity selected' and recommended_activity_ids "
                "containing the ID. The application supplies the description and safety notice."
            )
            age = local_context["current_age_months"]
            context = {"current_age_months": age, "activity_catalog": _activity_catalog(age)}
        else:
            provider = DeterministicProvider()

    try:
        raw = provider.reply(
            message=external_prompt or request.message,
            context=context,
            child_id=child_id,
            language=message_language,
        )
    except Exception:
        raw = DeterministicProvider().reply(
            message=request.message,
            context=local_context,
            child_id=child_id,
            language=message_language,
        )

    request_id = request.request_id or uuid.uuid4()
    if external_prompt:
        # Only expose model selections verifiable against server-owned data.
        # Model prose cannot independently establish clinical or numerical facts.
        ids = raw.get("recommended_activity_ids") if isinstance(raw, dict) else None
        allowed = {item["id"] for item in context["activity_catalog"]}
        cards = (_hydrate_activities(ids) if isinstance(ids, list) and len(ids) == 1
                 and isinstance(ids[0], str) and ids[0] in allowed else [])
        if cards and raw.get("response_source") == "gemini":
            raw = {"response_source": "gemini", "language": message_language,
                   "reply": "\n".join(f"{c.title}. {c.purpose}" for c in cards),
                   "recommended_activity_ids": ids, "safety_notice": disclaimer(message_language),
                   "_topic": {"kind": "activity", "activity_id": ids[0], "domain": cards[0].domain}}
        else:
            raw = DeterministicProvider().reply(request.message, local_context, child_id, message_language)
    response = _hydrate_response(_normalise_response(
        raw, child_id, "Demo Child", "2 years, 0 months", request_id
    ))
    if any(m.get("follow_up_question") == response.follow_up_question for m in history):
        response.follow_up_question = None

    with _DEMO_LOCK:
        hist = _DEMO_CONVERSATIONS.setdefault(key, [])
        hist.append({"role": "user", "content": request.message})
        hist.append(
            {
                "role": "assistant",
                "content": response.reply,
                "follow_up_question": response.follow_up_question,
                "topic": raw.get("_topic") or {},
                "activity_ids": response.recommended_activity_ids,
                "language": response.language,
                "request_id": request.request_id, "question": request.message, "response": response,
            }
        )
        _DEMO_CONVERSATIONS[key] = hist[-max(1, settings.CHATBOT_MAX_HISTORY) * 2 :]
        _DEMO_CONVERSATIONS.move_to_end(key)
        if len(_DEMO_CONVERSATIONS) > 128:
            _DEMO_CONVERSATIONS.popitem(last=False)

    return response


# ---------------------------------------------------------------------------
# POST /chatbot/message
# ---------------------------------------------------------------------------

@router.post("/message", response_model=ChatAssistantResponse)
def chat_message(
    request: ChatMessageRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    token = credentials.credentials
    parent_id = str(parent.id)

    message_language = detect_language(request.message)
    if message_language == "en" and not explicit_language(request.message):
        message_language = normalise_language(request.language)
    provider = _create_provider()

    # Server-controlled synthetic demo mode: open-ended Gemini conversation on
    # synthetic data only, never touching a real child record.
    is_demo = (
        settings.CHATBOT_DEMO_MODE
        and request.child_id == settings.CHATBOT_DEMO_CHILD_ID
    )
    if is_demo:
        key = (parent_id, request.child_id, hashlib.sha256(token.encode()).digest())
        with _one_turn(key):
            return _demo_reply(request, provider, message_language, key)

    _verify_child_ownership(request.child_id, parent_id, token)
    with _one_turn((parent_id, request.child_id)):
        return _real_reply(request, token, parent_id, provider, message_language)


_LOCAL_TOPICS = {"app_navigation", "name", "age", "record", "concerns",
                 "privacy", "medicine", "diagnosis", "education"}
_RECORD_REQUEST = re.compile(
    r"\b(?:score|percentage|questionnaire|assessment|pdf|report|results?|diagnos\w*|autis\w*|"
    r"medication|medicine|dose|diagnose|dawai|dawa|tashkhees|natij\w*)\b"
    r"|اسکور|اسیسمنٹ|نتیجہ|نتائج|رپورٹ|تشخیص|آٹزم|دوا"
)
_UNSAFE_MODEL_PROSE = re.compile(
    r"\d|https?://|www\.|@|%|"
    r"\b(?:diagnos\w*|autis\w*|prescri\w*|dosage|medicin\w*|dawai|tashkhees|"
    r"score\w*|probabilit\w*|assessments?|screening|risk\s+level)\b"
    r"|تشخیص|آٹزم|دوا|اسکور|اسیسمنٹ|نتیجہ|نتائج",
    re.I,
)
_RECORD_FOLLOW_UP = re.compile(
    r"(?:yes|no|why|why is that|what does (?:that|it) mean|tell me more|"
    r"haan|han|ji|nahi|kyun|aur batao|ہاں|نہیں|کیوں|مزید بتائیں)"
)


def _generate_real_turn(request, token, parent_id, provider, context, language):
    query = request.message.casefold()

    profile_request = re.search(
        r"what do you know about my child|tell me about my child|"
        r"(?:bach\w*|child).*(?:bar[ey]|baar[ey]).*(?:jant\w*|jaant\w*|pata|pta)|"
        r"(?:bach\w*).*(?:naam|umar|age)\s*(?:kia|kya)|"
        r"میرے بچے کے بارے میں.*(?:جانتے|معلوم)",
        query,
    )

    if profile_request:
        name = context.get("child_name") or "Child"
        age = context.get("age_display") or "Unknown"
        latest = context.get("latest_assessment") or {}
        concern = latest.get("concern") or {}
        level = concern.get("level") or latest.get("concern_level")
        count = context.get("assessment_history_count") or 0

        if language == "roman_ur":
            reply = (
                f"Aap ke bachay ka naam {name} hai aur umar {age} hai. "
                f"Ab tak {count} assessments record hui hain."
            )
            if level:
                reply += f" Latest assessment ka concern level {level} hai."
            reply += " Main available records ki bunyaad par aap ki madad kar sakta hoon."
        elif language == "ur":
            reply = (
                f"آپ کے بچے کا نام {name} ہے اور عمر {age} ہے۔ "
                f"اب تک {count} اسیسمنٹ ریکارڈ ہوئی ہیں۔"
            )
            if level:
                reply += f" تازہ ترین اسیسمنٹ کی تشویش کی سطح {level} ہے۔"
        else:
            reply = (
                f"Your child's name is {name}, and their age is {age}. "
                f"There are {count} recorded assessments."
            )
            if level:
                reply += f" The latest recorded concern level is {level}."
            reply += " I can help you understand these records."

        return {
            "reply": reply,
            "language": language,
            "response_source": "deterministic",
            "recommended_activity_ids": [],
            "follow_up_question": None,
            "safety_notice": disclaimer(language),
            "_topic": {"kind": "record"},
        }

    if getattr(provider, "source", "") != "gemini":
        try:
            return provider.reply(request.message, context, request.child_id, language)
        except Exception:
            return DeterministicProvider().reply(request.message, context, request.child_id, language)

    local = DeterministicProvider().reply(request.message, context, request.child_id, language)
    if not settings.CHATBOT_EXTERNAL_DATA_ENABLED:
        logger.info("Chatbot local processing: external_disabled")
        return local
    topic = (local.get("_topic") or {}).get("kind")
    text = normalise(request.message)
    if topic in _LOCAL_TOPICS or (_RECORD_REQUEST.search(text) and not practical_request(text)):
        logger.info("Chatbot local processing: protected_intent")
        return local
    previous = next(
        (row for row in reversed(context["conversation_history"]) if row.get("role") == "assistant"),
        {},
    )
    if (previous.get("topic") or {}).get("kind") in _LOCAL_TOPICS | {"assessment", "domain"}:
        if _RECORD_FOLLOW_UP.fullmatch(text) or (
            explicit_language(request.message) and not practical_request(text)
        ):
            logger.info("Chatbot local processing: protected_follow_up")
            return local
    projected = project_text(request.message, context.get("child_name"))
    if not projected:
        logger.info("Chatbot local processing: empty_projection")
        return local
    age = context.get("current_age_months")
    catalog = _activity_catalog(age) if type(age) is int else []
    external = build_external_context(context, catalog)
    if not has_gemini_consent(token, parent_id):
        logger.info("Chatbot local processing: consent_inactive_or_unavailable")
        return local
    try:
        raw = provider.reply(projected, external, "", language)
        model = ChatAssistantResponse.model_validate(raw)
        all_prose = " ".join((model.reply, model.follow_up_question or ""))
        if model.response_source != "gemini":
            logger.info("Chatbot local processing: gemini_adapter_fallback")
            return local
        if not model.reply.strip() or model.referenced_assessment_ids or _UNSAFE_MODEL_PROSE.search(all_prose):
            logger.info("Chatbot local processing: unsafe_or_ungrounded_prose")
            return local
        approved_ids = {item["id"] for item in catalog}
        if any(activity not in approved_ids for activity in model.recommended_activity_ids):
            logger.info("Chatbot local processing: unapproved_activity")
            return local
        return {
            "reply": model.reply,
            "language": language,
            "follow_up_question": model.follow_up_question,
            "recommended_activity_ids": model.recommended_activity_ids[:settings.CHATBOT_MAX_ACTIVITY_RECOMMENDATIONS],
            "response_source": "gemini",
        }
    except ValidationError:
        logger.info("Chatbot local processing: invalid_gemini_response")
        return local
    except Exception:
        logger.warning("Chatbot local processing: gemini_reply_error")
        return local


def _real_reply(request, token, parent_id, provider, message_language):
    conversation = repository.get_or_create_conversation(
        parent_id, request.child_id, token
    )
    conversation_id = UUID(str(conversation["id"]))

    # Idempotency: a retry that reuses the same request_id returns the stored
    # assistant response instead of generating a new one. The lookup is scoped
    # to this conversation and the assistant role.
    original = None
    request_digest = hashlib.sha256(request.message.encode()).hexdigest()
    if request.request_id is not None:
        original = repository.get_message_by_request_id(
            request.request_id, token, conversation_id, role="user"
        )
        if original and original.get("content") != request.message:
            raise HTTPException(409, "This request ID was already used for a different message.")
        existing = repository.get_message_by_request_id(
            request.request_id, token, conversation_id, role="assistant"
        )
        if existing is not None:
            metadata = existing.get("metadata") or {}
            if metadata.get("request_digest", request_digest) != request_digest:
                raise HTTPException(409, "This request ID was already used for a different message.")
            stored = metadata.get("ai_response")
            if isinstance(stored, dict):
                return _stored_reply(existing, request.child_id, request.request_id)

    # Trusted context for this parent's selected child.
    child_context = context_manager.get_child_context(
        request.child_id, token, parent_id
    )

    # Keep the source transcript local. The external payload is derived later
    # from the bounded, completed turns of this conversation.
    recent = repository.get_recent_history(
        conversation_id, token, parent_id, limit=settings.CHATBOT_MAX_HISTORY
    )
    conversation_history = []
    answered = {str(m["request_id"]) for m in recent if m.get("role") == "assistant" and m.get("request_id")}
    for m in recent:
        if request.request_id and str(m.get("request_id")) == str(request.request_id):
            continue
        if m.get("role") == "user" and m.get("request_id") and str(m["request_id"]) not in answered:
            continue  # An interrupted turn has no assistant reply yet.
        metadata = m.get("metadata") or {}
        reply = metadata.get("ai_response") or {}
        conversation_history.append({
            "role": m.get("role"), "content": m.get("content"), "language": m.get("language"),
            "topic": metadata.get("topic") or {},
            "follow_up_question": reply.get("follow_up_question"),
            "activity_ids": reply.get("recommended_activity_ids") or [],
        })
    last_assistant = next(
        (m for m in reversed(recent) if m.get("role") == "assistant"), None
    )
    pending_follow_up = None
    if last_assistant:
        ai = (last_assistant.get("metadata") or {}).get("ai_response") or {}
        if isinstance(ai, dict):
            pending_follow_up = ai.get("follow_up_question")
    local_context = dict(child_context)
    local_context["conversation_history"] = conversation_history
    local_context["pending_follow_up"] = pending_follow_up

    raw = _generate_real_turn(request, token, parent_id, provider, local_context, message_language)

    request_id = request.request_id or uuid.uuid4()
    response = _normalise_response(
        raw,
        request.child_id,
        child_context.get("child_name"),
        child_context.get("age_display"),
        request_id,
    )
    _hydrate_response(response)

    # Persist the user message and the assistant reply. Both are written by the
    # trusted backend service client after ownership was validated above, and
    # both carry the same request_id so a retry cannot duplicate either message
    # (unique index on conversation_id, request_id, role).
    if response.follow_up_question and any(
        m.get("follow_up_question") == response.follow_up_question for m in conversation_history
    ):
        response.follow_up_question = None
    try:
        saved_user = original or repository.add_message(
            conversation_id=conversation_id,
            access_token=token,
            parent_id=parent_id,
            role="user",
            content=request.message,
            language=message_language,
            request_id=request_id,
            metadata={"source": "backend"},
        )
        if saved_user["content"] != request.message:
            raise HTTPException(409, "This request ID was already used for a different message.")
        saved_reply = repository.add_message(
            conversation_id=conversation_id,
            access_token=token,
            parent_id=parent_id,
            role="assistant",
            content=response.reply,
            language=response.language,
            request_id=request_id,
            metadata={
                "source": "backend",
                "ai_response": response.model_dump(mode="json"),
                "request_digest": request_digest,
                "topic": raw.get("_topic") or {},
            },
        )
    except HTTPException:
        raise
    except ServiceRoleNotConfiguredError:
        raise HTTPException(
            status_code=503, detail="Chatbot storage is temporarily unavailable."
        ) from None
    except Exception:
        raise HTTPException(
            status_code=503, detail="Could not save the conversation. Please retry the same message."
        ) from None

    return _stored_reply(saved_reply, request.child_id, request_id)


# ---------------------------------------------------------------------------
# GET /chatbot/history/{child_id}
# ---------------------------------------------------------------------------

@router.get("/history/{child_id}", response_model=list[ChatMessageResponse])
def chat_history(
    child_id: str,
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    parent_id = str(parent.id)
    token = credentials.credentials

    _verify_child_ownership(child_id, parent_id, token)

    try:
        conversation = repository.get_or_create_conversation(
            parent_id, child_id, token
        )
        messages = repository.get_messages(
            UUID(str(conversation["id"])),
            access_token=token,
            parent_id=parent_id,
            limit=limit,
            offset=offset,
        )
    except ServiceRoleNotConfiguredError:
        raise HTTPException(
            status_code=503, detail="Chatbot storage is temporarily unavailable."
        ) from None
    except ValueError:
        raise HTTPException(status_code=503, detail="Chat history is temporarily unavailable.") from None

    # Repair legacy malformed summaries in place and return corrected content
    # immediately (no duplicate message, history preserved).
    repaired: list[dict[str, Any]] = []
    for message in messages:
        if message.get("message_type") == "assessment_summary" and is_malformed(
            message.get("content")
        ):
            assessment_ref = message.get("assessment_id")
            if assessment_ref:
                try:
                    fixed = _store_assessment_summary(
                        access_token=token,
                        parent_id=parent_id,
                        child_id=child_id,
                        assessment_uuid=uuid.UUID(str(assessment_ref)),
                        language=message.get("language") or "en",
                        automatic=False,
                    )
                    message = {**message, "content": fixed.get("content", message.get("content"))}
                except PermissionError:
                    message = {**message, "content": "Assessment summary unavailable.", "metadata": {}}
                except Exception:
                    # Keep the original content if repair is not possible.
                    pass
        repaired.append(message)

    return repaired

# ---------------------------------------------------------------------------
# POST /chatbot/summary/{assessment_id}
# ---------------------------------------------------------------------------

@router.post("/summary/{assessment_id}")
def create_assessment_summary(
    assessment_id: str,
    language: str = "en",
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    parent_id = str(parent.id)
    token = credentials.credentials

    try:
        assessment_uuid = uuid.UUID(assessment_id)
    except ValueError:
        raise HTTPException(status_code=422, detail="Invalid assessment id.")

    client = repository._client(token)
    response = (
        client.table("assessment_history")
        .select("id, child_id, parent_id")
        .eq("id", assessment_id)
        .limit(1)
        .execute()
    )
    if not response.data:
        raise HTTPException(status_code=404, detail="Assessment not found.")
    row = response.data[0]
    if str(row.get("parent_id")) != parent_id:
        raise HTTPException(
            status_code=403, detail="Assessment does not belong to this parent."
        )
    child_id = str(row.get("child_id"))

    try:
        saved = _store_assessment_summary(
            access_token=token,
            parent_id=parent_id,
            child_id=child_id,
            assessment_uuid=assessment_uuid,
            language=language,
            automatic=False,
        )
    except ServiceRoleNotConfiguredError:
        raise HTTPException(
            status_code=503, detail="Chatbot summaries are temporarily unavailable."
        ) from None
    except ValueError:
        raise HTTPException(status_code=422, detail="The assessment summary is unavailable.") from None
    except PermissionError:
        raise HTTPException(status_code=403, detail="Access to this assessment was denied.") from None
    except Exception:
        raise HTTPException(
            status_code=500, detail="Could not save the summary."
        ) from None

    return {
        "success": True,
        "message": "Summary saved.",
        "data": {"id": saved.get("id"), "assessment_id": assessment_id},
    }


# ---------------------------------------------------------------------------
# Automatic summary helper (called after a completed assessment)
# ---------------------------------------------------------------------------

def _store_assessment_summary(
    access_token: str,
    parent_id: str,
    child_id: str,
    assessment_uuid: uuid.UUID,
    language: str,
    automatic: bool,
) -> dict[str, Any]:
    """Build and persist exactly one summary per assessment.

    If a summary already exists it is returned unchanged, unless its stored
    content is malformed (raw dict / ``None`` output from an earlier revision),
    in which case it is repaired in place. No duplicate message is inserted and
    no conversation history is deleted.
    """

    conversation = repository.get_or_create_conversation(
        parent_id, child_id, access_token
    )
    child_context = context_manager.get_child_context(
        child_id, access_token, parent_id
    )
    details = assessment_service.get_assessment_details(
        access_token, str(assessment_uuid)
    )
    if str(details.get("child_id")) != str(child_id):
        raise PermissionError("Assessment does not belong to the selected child.")
    lang = normalise_language(language)
    summary = summary_builder.build(
        details,
        child_id,
        language=lang,
        child_name=child_context.get("child_name"),
        age_display=child_context.get("age_display"),
    )

    metadata = {"source": "backend"}
    if automatic:
        metadata["automatic"] = True

    existing = repository.get_assessment_summary(assessment_uuid, access_token)
    if existing is not None:
        if str(existing.get("conversation_id")) != str(conversation["id"]):
            raise PermissionError("Assessment summary belongs to another conversation.")
        if is_malformed(existing.get("content")):
            return repository.update_message_content(
                existing["id"], access_token, summary, metadata=metadata
            )
        return existing

    return repository.create_assessment_summary(
        conversation_id=UUID(str(conversation["id"])),
        assessment_id=assessment_uuid,
        access_token=access_token,
        parent_id=parent_id,
        content=summary,
        language=lang,
        metadata=metadata,
    )


def create_assessment_summary_safe(
    access_token: str,
    parent_id: str,
    child_id: str,
    assessment_id: str,
    language: str = "en",
) -> None:
    """Create the automatic chatbot summary for a completed assessment.

    This is a best-effort side effect: any failure is swallowed so a chatbot
    problem can never make the assessment submission fail. Exactly one summary
    is created per assessment (repository + unique index guarantee this).
    """

    privacy_token = chatbot_request.set(True)
    try:
        _store_assessment_summary(
            access_token=access_token,
            parent_id=parent_id,
            child_id=child_id,
            assessment_uuid=uuid.UUID(assessment_id),
            language=language,
            automatic=True,
        )
    except Exception:
        # Intentionally ignored: assessment submission must not fail because of
        # the chatbot.
        return
    finally:
        chatbot_request.reset(privacy_token)
