from datetime import date

import pytest

from app.modules.assessment.age_calculator import add_months, calculate_child_age
from app.modules.assessment.age_guidance import generate_age_guidance


TODAY = date(2026, 11, 28)


@pytest.mark.parametrize(
    "date_of_birth,total_months,label",
    [
        (date(2026, 11, 28), 0, "0-5 months"),
        (date(2026, 10, 28), 1, "0-5 months"),
        (date(2026, 9, 28), 2, "0-5 months"),
        (date(2026, 6, 28), 5, "0-5 months"),
        (date(2026, 5, 28), 6, "6-11 months"),
        (date(2025, 12, 28), 11, "6-11 months"),
        (date(2025, 11, 28), 12, "12-23 months"),
        (date(2024, 12, 28), 23, "12-23 months"),
        (date(2024, 11, 28), 24, "24-35 months"),
        (date(2023, 12, 28), 35, "24-35 months"),
        (date(2023, 11, 28), 36, "36-60 months"),
        (date(2021, 12, 28), 59, "36-60 months"),
        (date(2021, 11, 28), 60, "36-60 months"),
    ],
)
def test_age_boundaries(date_of_birth, total_months, label):
    result = calculate_child_age(date_of_birth, today=TODAY)

    assert result["total_months"] == total_months
    assert result["age_group"] == label


def test_age_61_is_rejected():
    with pytest.raises(ValueError, match="60"):
        calculate_child_age(date(2021, 10, 28), today=TODAY)


def test_future_date_of_birth_is_rejected():
    with pytest.raises(ValueError, match="future"):
        calculate_child_age(date(2026, 11, 29), today=TODAY)


def test_negative_age_is_rejected():
    with pytest.raises(ValueError, match="at least"):
        generate_age_guidance(-1)


def test_month_end_dates():
    result = calculate_child_age(
        date(2026, 1, 31),
        today=date(2026, 3, 31),
    )
    assert result["total_months"] == 2

    # 31 January -> 28 February is one completed month in a non-leap year.
    result = calculate_child_age(
        date(2026, 1, 31),
        today=date(2026, 2, 28),
    )
    assert result["total_months"] == 1


def test_leap_year_date_of_birth():
    result = calculate_child_age(
        date(2024, 2, 29),
        today=date(2026, 2, 28),
    )
    assert result["total_months"] == 24


def test_add_months_handles_month_end():
    assert add_months(date(2026, 1, 31), 1) == date(2026, 2, 28)
    assert add_months(date(2024, 1, 31), 1) == date(2024, 2, 29)


def test_age_60_guidance_is_supported():
    guidance = generate_age_guidance(60)
    assert guidance["age_group"] == "36-60 months"
    assert set(guidance["activities"]) == {
        "communication",
        "social",
        "cognitive",
        "motor",
        "behavioral",
    }


def test_age_61_guidance_is_rejected():
    with pytest.raises(ValueError):
        generate_age_guidance(61)
