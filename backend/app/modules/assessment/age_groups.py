"""Approved age-group configuration for Module 1.

All age-group boundaries in the assessment package are derived from this
module so questionnaire eligibility, age calculation and age-specific
guidance cannot drift apart again.

Approved scope: completed ages from 0 through 60 months inclusive.
"""

from typing import Any

MIN_SUPPORTED_MONTHS = 0
MAX_SUPPORTED_MONTHS = 60

# The live questionnaire has no eligible developmental questions below this
# age. Scored assessment therefore becomes available at 2 completed months.
SCORED_ASSESSMENT_MIN_MONTHS = 2

AGE_GROUPS: tuple[dict[str, Any], ...] = (
    {
        "id": "group_a",
        "label": "0-5 months",
        "min_months": 0,
        "max_months": 5,
    },
    {
        "id": "group_b",
        "label": "6-11 months",
        "min_months": 6,
        "max_months": 11,
    },
    {
        "id": "group_c",
        "label": "12-23 months",
        "min_months": 12,
        "max_months": 23,
    },
    {
        "id": "group_d",
        "label": "24-35 months",
        "min_months": 24,
        "max_months": 35,
    },
    {
        "id": "group_e",
        "label": "36-60 months",
        "min_months": 36,
        "max_months": 60,
    },
)

AGE_GROUP_LABELS = tuple(group["label"] for group in AGE_GROUPS)


def validate_total_months(total_months: int) -> int:
    """Validate a completed age in months against the approved scope."""

    if isinstance(total_months, bool) or not isinstance(total_months, int):
        raise ValueError("Age in months must be a whole number.")

    if total_months < MIN_SUPPORTED_MONTHS:
        raise ValueError(
            f"Age must be at least {MIN_SUPPORTED_MONTHS} completed months."
        )

    if total_months > MAX_SUPPORTED_MONTHS:
        raise ValueError(
            f"Child age must not exceed {MAX_SUPPORTED_MONTHS} completed months."
        )

    return total_months


def get_age_group(total_months: int) -> dict[str, Any]:
    """Return the approved age group for a completed age in months."""

    validate_total_months(total_months)

    for group in AGE_GROUPS:
        if group["min_months"] <= total_months <= group["max_months"]:
            return dict(group)

    # Defensive: validate_total_months already guarantees coverage.
    raise ValueError("Unsupported age for questionnaire selection.")
