import re
from datetime import date
from random import choice
from typing import Literal, get_args

from pydantic import BaseModel, Field, field_validator, model_validator


# Supported predefined avatars.
AvatarId = Literal[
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
]

AVATAR_IDS = get_args(AvatarId)


def random_avatar() -> AvatarId:
    return choice(AVATAR_IDS)


# Caregiver relationship is profile information, not an authorization role.
# "parent" is kept for rows created before the explicit options existed.
RELATIONSHIP_VALUES = {
    "parent",
    "father",
    "mother",
    "guardian",
    "grandfather",
    "grandmother",
    "other_caregiver",
}

_PHONE_ALLOWED = re.compile(r"^\+?[0-9(][0-9\s\-().]*$")


def normalize_relationship(value: str | None) -> str | None:
    if value is None:
        return None
    cleaned = value.strip().lower().replace(" ", "_").replace("-", "_")
    if not cleaned:
        return None
    if cleaned not in RELATIONSHIP_VALUES:
        allowed = ", ".join(sorted(RELATIONSHIP_VALUES - {"parent"}))
        raise ValueError(f"relationship must be one of: {allowed}")
    return cleaned


def normalize_phone(value: str | None) -> str | None:
    """Phone is optional. When given it accepts international formats."""
    if value is None:
        return None
    cleaned = value.strip()
    if not cleaned:
        return None
    if not _PHONE_ALLOWED.match(cleaned):
        raise ValueError("phone must contain only digits and an optional leading +")
    digits = re.sub(r"\D", "", cleaned)
    if not 7 <= len(digits) <= 15:
        raise ValueError("phone must contain between 7 and 15 digits")
    return cleaned


class ChildCreateRequest(BaseModel):
    child_name: str = Field(min_length=1, max_length=100)
    date_of_birth: date
    gender: str | None = None
    relationship: str | None = Field(default=None, max_length=40)
    relationship_other: str | None = Field(default=None, max_length=60)
    phone: str | None = Field(default=None, max_length=32)

    # Automatically assign an avatar when none is selected.
    avatar_id: AvatarId = Field(default_factory=random_avatar)

    @field_validator("avatar_id", mode="before")
    @classmethod
    def assign_avatar(cls, value):
        if value is None:
            return random_avatar()
        return value

    @field_validator("relationship")
    @classmethod
    def validate_relationship(cls, value: str | None) -> str | None:
        return normalize_relationship(value)

    @field_validator("phone")
    @classmethod
    def validate_phone(cls, value: str | None) -> str | None:
        return normalize_phone(value)

    @model_validator(mode="after")
    def require_other_relationship(self) -> "ChildCreateRequest":
        if self.relationship == "other_caregiver" and not (
            self.relationship_other or ""
        ).strip():
            raise ValueError(
                "relationship_other is required when relationship is other_caregiver"
            )
        return self


class ChildUpdateRequest(BaseModel):
    child_name: str | None = Field(default=None, min_length=1, max_length=100)
    date_of_birth: date | None = None
    gender: str | None = None
    relationship: str | None = Field(default=None, max_length=40)
    relationship_other: str | None = Field(default=None, max_length=60)
    phone: str | None = Field(default=None, max_length=32)

    # Only update the avatar when explicitly provided.
    avatar_id: AvatarId | None = None

    @field_validator("avatar_id")
    @classmethod
    def validate_avatar_id(cls, value: AvatarId | None) -> AvatarId:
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

    @model_validator(mode="after")
    def require_other_relationship(self) -> "ChildUpdateRequest":
        if self.relationship == "other_caregiver" and not (
            self.relationship_other or ""
        ).strip():
            raise ValueError(
                "relationship_other is required when relationship is other_caregiver"
            )
        return self