"""Pydantic schemas for the chatbot module."""

from typing import Any, Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator


class ChatMessageCreate(BaseModel):
    """Input to add_message. role is strictly user or assistant."""

    conversation_id: UUID
    role: str
    content: str
    language: str = "en"
    assessment_id: Optional[UUID] = None
    metadata: dict[str, Any] = Field(default_factory=dict)
    request_id: Optional[UUID] = None


class ChatMessageResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    conversation_id: UUID
    role: str
    message_type: str
    content: str
    language: str
    assessment_id: Optional[UUID] = None
    metadata: dict[str, Any]
    request_id: Optional[UUID] = None
    status: str
    created_at: str


class ChatConversationBase(BaseModel):
    child_id: str
    parent_id: str
    id: UUID
    created_at: str
    updated_at: str


class ChatConversationResponse(ChatConversationBase):
    pass


class ChatMessageRequest(BaseModel):
    """Flutter request payload."""

    message: str = Field(min_length=1, max_length=6000)
    language: str = Field(default="en", max_length=32)
    child_id: str = Field(min_length=1, max_length=128)
    request_id: Optional[UUID] = None

    @field_validator("message")
    @classmethod
    def nonblank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("A message is required.")
        return value.strip()


class ChatActivityCard(BaseModel):
    """A home-activity recommendation card rendered by the Flutter client."""

    activity_id: str
    title: str = ""
    purpose: str = ""
    domain: Optional[str] = None
    instructions: list[str] = Field(default_factory=list)
    materials: list[str] = Field(default_factory=list)
    duration_minutes: Optional[int] = None
    safety_guidance: str = ""
    link: Optional[str] = None
    non_therapy_notice: str = ""


class ChatAssistantResponse(BaseModel):
    """Structured, validated chatbot response."""

    reply: str
    language: str
    message_type: str = "assistant_reply"
    follow_up_question: Optional[str] = None
    recommended_activity_ids: list[str] = Field(default_factory=list)
    recommended_activities: list[ChatActivityCard] = Field(default_factory=list)
    referenced_assessment_ids: list[UUID] = Field(default_factory=list)
    safety_notice: Optional[str] = None
    response_source: str = "deterministic"
    request_id: Optional[UUID] = None
    child_id: Optional[str] = None
    child_name: Optional[str] = None
    child_age: Optional[str] = None
