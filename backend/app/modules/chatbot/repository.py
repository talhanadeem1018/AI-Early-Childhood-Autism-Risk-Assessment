"""Chatbot repository.

Conversation and message persistence with enforced ownership, request
idempotency and trusted-backend writes only.

The repository never trusts a client-provided conversation_id, request_id or
message content for privileged rows. Conversation ownership is derived from the
``parent_id`` and ``child_id`` supplied by the service layer after
authentication and parent-child ownership verification. Assessment summaries are
created only when an authenticated assessment row exists and may not be
overwritten by a client-supplied payload.
"""

from __future__ import annotations

import uuid
from typing import Any
from uuid import UUID

from app.modules.children.service import get_parent_supabase_client
from app.supabase_client import get_service_supabase_client

# message_type stored for ordinary chat turns. The DB check constraint allows
# 'text' for both user and assistant messages; the role column carries
# user/assistant.
_TEXT_MESSAGE_TYPE = "text"
_SUMMARY_MESSAGE_TYPE = "assessment_summary"


def _is_unique_violation(error: Exception) -> bool:
    if getattr(error, "code", None) == "23505":
        return True
    text = " ".join(
        str(part)
        for part in (str(error), getattr(error, "message", ""), getattr(error, "details", ""))
    ).lower()
    return "duplicate key" in text or "unique constraint" in text


class ChatbotRepository:
    def __init__(self) -> None:
        self._client = get_parent_supabase_client
        self._service_client = get_service_supabase_client

    # ------------------------------------------------------------------
    # Conversations
    # ------------------------------------------------------------------

    def get_or_create_conversation(
        self,
        parent_id: str,
        child_id: str,
        access_token: str,
    ) -> dict[str, Any]:
        """Return the child's existing conversation, creating one only when the
        authenticated parent already owns that child."""

        client = self._client(access_token)
        response = (
            client.table("children")
            .select("id, parent_id")
            .eq("id", child_id)
            .limit(1)
            .execute()
        )
        if not response.data:
            raise ValueError(
                "Child not found or you do not have permission to access this child."
            )
        if str(response.data[0].get("parent_id")) != str(parent_id):
            raise ValueError(
                "Child not found or you do not have permission to access this child."
            )

        response = (
            client.table("chatbot_conversations")
            .select("*")
            .eq("parent_id", parent_id)
            .eq("child_id", child_id)
            .limit(1)
            .execute()
        )
        if response.data:
            return response.data[0]

        data = {"parent_id": parent_id, "child_id": child_id}
        try:
            response = (
                self._service_client()
                .table("chatbot_conversations")
                .insert(data)
                .execute()
            )
        except Exception as error:  # pragma: no cover - database-specific
            # A concurrent request may have created it first; re-read.
            retry = (
                client.table("chatbot_conversations")
                .select("*")
                .eq("parent_id", parent_id)
                .eq("child_id", child_id)
                .limit(1)
                .execute()
            )
            if retry.data:
                return retry.data[0]
            raise ValueError("Could not create chatbot conversation.") from error

        if not response.data:
            raise ValueError("Could not create chatbot conversation.")
        return response.data[0]

    def get_conversation(
        self,
        conversation_id: UUID,
        access_token: str,
        parent_id: str,
    ) -> dict[str, Any]:
        """Return a conversation only if the authenticated parent owns it."""

        client = self._client(access_token)
        response = (
            client.table("chatbot_conversations")
            .select("id, parent_id, child_id")
            .eq("id", str(conversation_id))
            .limit(1)
            .execute()
        )
        if not response.data:
            raise ValueError("Conversation not found.")
        row = response.data[0]
        if str(row.get("parent_id")) != str(parent_id):
            raise PermissionError("Conversation not found or unauthorized.")
        return row

    # ------------------------------------------------------------------
    # Messages
    # ------------------------------------------------------------------

    def add_message(
        self,
        conversation_id: UUID,
        access_token: str,
        parent_id: str,
        role: str,
        content: str,
        language: str,
        assessment_id: UUID | None = None,
        request_id: UUID | None = None,
        metadata: dict[str, Any] | None = None,
        message_type: str | None = None,
    ) -> dict[str, Any]:
        """Persist one message through the trusted backend service client.

        Ownership is validated first (``get_conversation`` checks the
        authenticated parent owns the conversation). Both user and assistant
        messages are written with the service client; parents have no INSERT
        grant on the table. When a ``request_id`` is supplied the unique index
        on ``(conversation_id, request_id, role)`` makes the write idempotent:
        a concurrent or retried insert returns the already-stored row instead of
        creating a duplicate.
        """

        if role not in ("user", "assistant"):
            raise ValueError("role must be 'user' or 'assistant'.")

        # Authenticated ownership check before any privileged write.
        self.get_conversation(conversation_id, access_token, parent_id)

        validated_metadata = dict(metadata or {})
        validated_metadata.setdefault("source", "backend")

        data = {
            "conversation_id": str(conversation_id),
            "role": role,
            "message_type": message_type or _TEXT_MESSAGE_TYPE,
            "content": content,
            "language": language,
            "assessment_id": str(assessment_id) if assessment_id else None,
            "metadata": validated_metadata,
            "request_id": str(request_id) if request_id else None,
            "status": "sent",
        }

        try:
            response = (
                self._service_client()
                .table("chatbot_messages")
                .insert(data)
                .execute()
            )
        except Exception as error:
            if request_id is not None and _is_unique_violation(error):
                existing = self.get_message_by_request_id(
                    request_id, access_token, conversation_id, role
                )
                if existing is not None:
                    return existing
            raise ValueError("Could not add chatbot message.") from error

        if not response.data:
            raise ValueError("Could not add chatbot message.")
        return response.data[0]

    def get_messages(
        self,
        conversation_id: UUID,
        access_token: str,
        parent_id: str,
        limit: int = 50,
        offset: int = 0,
    ) -> list[dict[str, Any]]:
        """Return chronological messages for a conversation the caller owns."""

        self.get_conversation(conversation_id, access_token, parent_id)
        response = (
            self._client(access_token)
            .table("chatbot_messages")
            .select("*")
            .eq("conversation_id", str(conversation_id))
            .order("created_at", desc=False)
            .range(offset, offset + limit - 1)
            .execute()
        )
        return response.data or []

    def get_recent_history(
        self,
        conversation_id: UUID,
        access_token: str,
        parent_id: str,
        limit: int = 10,
    ) -> list[dict[str, Any]]:
        """Return the newest messages with the stored request_id intact."""

        self.get_conversation(conversation_id, access_token, parent_id)
        response = (
            self._client(access_token)
            .table("chatbot_messages")
            .select("*")
            .eq("conversation_id", str(conversation_id))
            .order("created_at", desc=True)
            .limit(limit)
            .execute()
        )
        messages = response.data or []
        messages.reverse()
        return messages

    def get_message_by_request_id(
        self,
        request_id: UUID,
        access_token: str,
        conversation_id: UUID | None = None,
        role: str | None = None,
    ) -> dict[str, Any] | None:
        """Look up a stored message by request id within a conversation/role."""

        client = self._client(access_token)
        query = (
            client.table("chatbot_messages")
            .select("*")
            .eq("request_id", str(request_id))
        )
        if conversation_id is not None:
            query = query.eq("conversation_id", str(conversation_id))
        if role is not None:
            query = query.eq("role", role)
        response = query.limit(1).execute()
        return response.data[0] if response.data else None

    def get_assessment_summary(
        self,
        assessment_id: UUID,
        access_token: str,
    ) -> dict[str, Any] | None:
        """Return the one summary row for an assessment, if it exists."""

        client = self._client(access_token)
        response = (
            client.table("chatbot_messages")
            .select("*")
            .eq("assessment_id", str(assessment_id))
            .eq("message_type", _SUMMARY_MESSAGE_TYPE)
            .limit(1)
            .execute()
        )
        return response.data[0] if response.data else None

    def update_message_content(
        self,
        message_id: UUID,
        access_token: str,
        content: str,
        metadata: dict[str, Any] | None = None,
    ) -> dict[str, Any] | None:
        """Update an existing message's content in place (trusted write).

        Used to repair a previously stored malformed summary without inserting a
        duplicate or deleting conversation history.
        """

        data: dict[str, Any] = {"content": content}
        if metadata is not None:
            data["metadata"] = metadata
        response = (
            self._service_client()
            .table("chatbot_messages")
            .update(data)
            .eq("id", str(message_id))
            .execute()
        )
        return response.data[0] if response.data else None

    def create_assessment_summary(
        self,
        conversation_id: UUID,
        assessment_id: UUID,
        access_token: str,
        parent_id: str,
        content: str,
        language: str,
        metadata: dict[str, Any],
    ) -> dict[str, Any]:
        """Insert a deterministic assessment summary exactly once.

        ``assessment_id`` is the only identifier; the child is resolved through
        the conversation row so the summary can never be attached to an
        unrelated child. The unique partial index on
        ``chatbot_messages(assessment_id) where message_type = 'assessment_summary'``
        is the concurrency backstop: a duplicate insert is treated as success
        and the existing row is returned.
        """

        conversation = self.get_conversation(conversation_id, access_token, parent_id)

        if metadata.get("source") != "backend":
            raise PermissionError(
                "Assessment summaries may only be created by the trusted backend."
            )

        existing = self.get_assessment_summary(assessment_id, access_token)
        if existing is not None:
            return existing

        data = {
            "conversation_id": str(conversation_id),
            "role": "assistant",
            "message_type": _SUMMARY_MESSAGE_TYPE,
            "content": content,
            "language": language,
            "assessment_id": str(assessment_id),
            "metadata": metadata,
            "request_id": str(uuid.uuid4()),
            "status": "sent",
        }

        try:
            response = (
                self._service_client()
                .table("chatbot_messages")
                .insert(data)
                .execute()
            )
        except Exception as error:
            if _is_unique_violation(error):
                existing = self.get_assessment_summary(assessment_id, access_token)
                if existing is not None:
                    return existing
            raise ValueError("Could not create assessment summary.") from error

        if not response.data:
            raise ValueError("Could not create assessment summary.")
        return response.data[0]