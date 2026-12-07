from typing import Literal

from pydantic import BaseModel, Field, field_validator, model_validator

from app.modules.children.schemas import normalize_phone, normalize_relationship


class ParentProfileUpdate(BaseModel):
    full_name: str | None = Field(default=None, max_length=100)
    phone: str | None = Field(default=None, max_length=32)
    relationship: str | None = Field(default=None, max_length=40)
    relationship_other: str | None = Field(default=None, max_length=60)

    avatar_id: Literal[
        "bear",
        "deer",
        "elephant",
        "fox",
        "giraffe",
        "koala",
        "lion",
        "monkey",
        "owl",
        "panda",
        "penguin",
    ] | None = None

    @field_validator("avatar_id")
    @classmethod
    def validate_avatar_id(cls, value: str | None) -> str:
        if value is None:
            raise ValueError("Avatar ID cannot be null.")
        return value

    @field_validator("relationship")
    @classmethod
    def validate_relationship(cls, value: str | None) -> str | None:
        return normalize_relationship(value)

    @field_validator("phone")
    @classmethod
    def validate_phone(cls, value: str | None) -> str | None:
        return normalize_phone(value)

    @field_validator("full_name")
    @classmethod
    def validate_full_name(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = value.strip()
        return cleaned or None

    @model_validator(mode="after")
    def require_other_relationship(self) -> "ParentProfileUpdate":
        if self.relationship == "other_caregiver" and not (
            self.relationship_other or ""
        ).strip():
            raise ValueError(
                "relationship_other is required when relationship is other_caregiver"
            )
        return self