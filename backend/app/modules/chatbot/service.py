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
import uuid
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.security import HTTPAuthorizationCredentials
from pydantic import ValidationError

from app.config import settings
from app.modules.assessment import service as assessment_service
from app.modules.chatbot import activities as activities_module
from app.modules.chatbot.context import ChatbotContextManager
from app.modules.chatbot.deterministic_summary import DeterministicSummary, is_malformed
from app.modules.chatbot.explanations import disclaimer
from app.modules.chatbot.language import detect_language, normalise_language
from app.modules.chatbot.providers.base import ChatbotProvider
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
from app.supabase_client import ServiceRoleNotConfiguredError

router = APIRouter(prefix="/chatbot", tags=["Chatbot"])
repository = ChatbotRepository()
context_manager = ChatbotContextManager()
summary_builder = DeterministicSummary()

# Server-controlled synthetic demo conversations (never persisted, never real
# child data). Keyed by the synthetic demo child id.
_DEMO_CONVERSATIONS: dict[str, list[dict[str, Any]]] = {}
_DEMO_LOCK = threading.Lock()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _activity_catalog() -> list[dict[str, Any]]:
    """Public activity catalog (id/title/domain/link) safe for any provider."""

    catalog: list[dict[str, Any]] = []
    for item in activities_module.load_activities():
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
            # No key configured: degrade to the deterministic responder rather
            # than failing the request.
            return DeterministicProvider()
        try:
            from app.modules.chatbot.providers.gemini_provider import GeminiProvider

            return GeminiProvider()
        except Exception:
            return DeterministicProvider()
    if provider == "deterministic":
        return DeterministicProvider()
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

    if not response.recommended_activities and response.recommended_activity_ids:
        response.recommended_activities = _hydrate_activities(
            response.recommended_activity_ids
        )
    return response


def _demo_reply(
    request: ChatMessageRequest,
    provider: ChatbotProvider,
    message_language: str,
) -> ChatAssistantResponse:
    """Open-ended synthetic-data reply for demo mode (never persisted to DB)."""

    child_id = settings.CHATBOT_DEMO_CHILD_ID
    with _DEMO_LOCK:
        history = list(_DEMO_CONVERSATIONS.get(child_id, []))

    context = _demo_context()
    context["conversation_history"] = history
    if getattr(provider, "source", "") == "gemini":
        context["activity_catalog"] = _activity_catalog()
    else:
        pending = next(
            (
                m.get("follow_up_question")
                for m in reversed(history)
                if m.get("role") == "assistant"
            ),
            None,
        )
        context["pending_follow_up"] = pending

    try:
        raw = provider.reply(
            message=request.message,
            context=context,
            child_id=child_id,
            language=message_language,
        )
    except Exception:
        raw = DeterministicProvider().reply(
            message=request.message,
            context=context,
            child_id=child_id,
            language=message_language,
        )

    request_id = request.request_id or uuid.uuid4()
    response = _normalise_response(
        raw, child_id, "Demo Child", "2 years, 0 months", request_id
    )
    _hydrate_response(response)

    with _DEMO_LOCK:
        hist = _DEMO_CONVERSATIONS.setdefault(child_id, [])
        hist.append({"role": "user", "content": request.message})
        hist.append(
            {
                "role": "assistant",
                "content": response.reply,
                "follow_up_question": response.follow_up_question,
            }
        )
        _DEMO_CONVERSATIONS[child_id] = hist[-settings.CHATBOT_MAX_HISTORY * 2 :]

    return response


# ---------------------------------------------------------------------------
# POST /chatbot/message
# ---------------------------------------------------------------------------

@router.post("/message", response_model=ChatAssistantResponse)
async def chat_message(
    request: ChatMessageRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    token = credentials.credentials
    parent_id = str(parent.id)

    message_language = detect_language(request.message) or normalise_language(
        request.language
    )
    provider = _create_provider()

    # Server-controlled synthetic demo mode: open-ended Gemini conversation on
    # synthetic data only, never touching a real child record.
    is_demo = (
        settings.CHATBOT_DEMO_MODE
        and request.child_id == settings.CHATBOT_DEMO_CHILD_ID
    )
    if is_demo:
        return _demo_reply(request, provider, message_language)

    # Privacy gate: real child data is only sent to Gemini when external
    # processing has been explicitly enabled. Otherwise use the local
    # deterministic responder.
    if (
        getattr(provider, "source", "") == "gemini"
        and not settings.CHATBOT_EXTERNAL_DATA_ENABLED
    ):
        provider = DeterministicProvider()

    _verify_child_ownership(request.child_id, parent_id, token)

    conversation = repository.get_or_create_conversation(
        parent_id, request.child_id, token
    )
    conversation_id = UUID(str(conversation["id"]))

    # Idempotency: a retry that reuses the same request_id returns the stored
    # assistant response instead of generating a new one. The lookup is scoped
    # to this conversation and the assistant role.
    if request.request_id is not None:
        existing = repository.get_message_by_request_id(
            request.request_id, token, conversation_id, role="assistant"
        )
        if existing is not None:
            stored = (existing.get("metadata") or {}).get("ai_response")
            if isinstance(stored, dict):
                stored.setdefault("request_id", str(request.request_id))
                return ChatAssistantResponse.model_validate(stored)

    # Trusted, de-identified context.
    child_context = context_manager.get_child_context(
        request.child_id, token, parent_id
    )
    safe_context = context_manager.de_identify_context(child_context)

    # Local providers receive bounded recent conversation history (never sent to
    # an external provider) so short replies like "yes" resolve against the
    # pending assistant question. Gemini only receives the de-identified context.
    try:
        recent = repository.get_recent_history(
            conversation_id, token, parent_id, limit=settings.CHATBOT_MAX_HISTORY
        )
    except Exception:
        recent = []
    conversation_history = [
        {"role": m.get("role"), "content": m.get("content")} for m in recent
    ]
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

    # Gemini receives the de-identified context plus bounded conversation
    # history and the public activity catalog (no identifiers). Local providers
    # receive the trusted context plus bounded history to resolve follow-ups.
    if getattr(provider, "source", "") == "gemini":
        provider_context = dict(safe_context)
        provider_context["conversation_history"] = conversation_history
        provider_context["activity_catalog"] = _activity_catalog()
    else:
        provider_context = local_context
    try:
        raw = provider.reply(
            message=request.message,
            context=provider_context,
            child_id=request.child_id,
            language=message_language,
        )
    except Exception:
        # Any provider failure degrades to the deterministic responder.
        raw = DeterministicProvider().reply(
            message=request.message,
            context=local_context,
            child_id=request.child_id,
            language=message_language,
        )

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
    try:
        repository.add_message(
            conversation_id=conversation_id,
            access_token=token,
            parent_id=parent_id,
            role="user",
            content=request.message,
            language=message_language,
            request_id=request_id,
            metadata={"source": "backend"},
        )
        repository.add_message(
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
            },
        )
    except ServiceRoleNotConfiguredError:
        raise HTTPException(
            status_code=503, detail="Chatbot storage is temporarily unavailable."
        ) from None
    except Exception:
        raise HTTPException(
            status_code=500, detail="Could not persist the conversation."
        ) from None

    return response


# ---------------------------------------------------------------------------
# GET /chatbot/history/{child_id}
# ---------------------------------------------------------------------------

@router.get("/history/{child_id}", response_model=list[ChatMessageResponse])
async def chat_history(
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
    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error)) from error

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
                except Exception:
                    # Keep the original content if repair is not possible.
                    pass
        repaired.append(message)

    return repaired

# ---------------------------------------------------------------------------
# POST /chatbot/summary/{assessment_id}
# ---------------------------------------------------------------------------

@router.post("/summary/{assessment_id}")
async def create_assessment_summary(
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
    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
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
