"""Age calculation for the approved 0-60 completed-month scope."""

from datetime import date
import calendar

from app.modules.assessment.age_groups import (
    get_age_group,
    validate_total_months,
)


def add_months(original_date: date, months: int) -> date:
    """Add or subtract calendar months while handling month-end dates."""

    month_index = original_date.month - 1 + months

    year = original_date.year + month_index // 12
    month = month_index % 12 + 1

    day = min(
        original_date.day,
        calendar.monthrange(year, month)[1]
    )

    return date(year, month, day)


def calculate_child_age(
    date_of_birth: date,
    today: date | None = None
) -> dict:
    """Calculate exact child age and automatically assign an age group.

    Completed ages from 0 through 60 months are supported. Future dates of
    birth and ages above 60 completed months are rejected.
    """

    if today is None:
        today = date.today()

    if date_of_birth > today:
        raise ValueError("Date of birth cannot be in the future.")

    total_months = (
        (today.year - date_of_birth.year) * 12
        + today.month - date_of_birth.month
    )

    anniversary_date = add_months(date_of_birth, total_months)

    # The monthly anniversary has not happened yet, so the child has not
    # completed the current month.
    if anniversary_date > today:
        total_months -= 1

    validate_total_months(total_months)
    age_group = get_age_group(total_months)

    return {
        "date_of_birth": date_of_birth.isoformat(),
        "age_years": total_months // 12,
        "age_months": total_months % 12,
        "total_months": total_months,
        "age_group": age_group["label"],
        "age_group_id": age_group["id"],
        "age_group_min_months": age_group["min_months"],
        "age_group_max_months": age_group["max_months"],
    }
