"""Age-appropriate home-activity recommendations.

The chatbot never invents activities or links. Everything returned here comes
from the project dataset at ``assets/datasets/home_activities/*.json`` and every
link is the URL already recorded in that dataset's ``source_reference`` field.
If the dataset cannot be read, the recommender returns an empty list rather than
guessing.
"""

from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path
from typing import Any, Final

from app.config import BASE_DIR, settings
from app.modules.chatbot.explanations import canonical_domain

_URL = re.compile(r"https?://[^\s);]+")

_NON_THERAPY_FALLBACK: Final[str] = (
    "Parent-guided developmental support activity. Not a substitute for "
    "clinical therapy."
)


def _dataset_dir() -> Path:
    """Resolve the home-activity dataset directory."""

    configured = (settings.CHATBOT_ACTIVITY_DATASET_DIR or "").strip()
    if configured:
        return Path(configured)

    # BASE_DIR is the backend/ directory, so its parent is the repository root.
    repo_root = Path(BASE_DIR).resolve().parent
    return repo_root / "assets" / "datasets" / "home_activities"


def _extract_link(*candidates: str | None) -> str | None:
    for candidate in candidates:
        if not candidate:
            continue
        match = _URL.search(candidate)
        if match:
            return match.group(0)
    return None


@lru_cache(maxsize=1)
def load_activities() -> tuple[dict[str, Any], ...]:
    """Load and flatten every activity in the dataset.

    The dataset is read once per process. A missing or malformed file is
    skipped so one bad file cannot disable recommendations entirely.
    """

    directory = _dataset_dir()
    if not directory.is_dir():
        return ()

    collected: list[dict[str, Any]] = []

    for path in sorted(directory.glob("*.json")):
        if path.name == "source_metadata.json":
            continue
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue

        dataset_link = _extract_link(payload.get("source_reference"))
        notice = payload.get("non_therapy_notice") or _NON_THERAPY_FALLBACK
        domain_default = canonical_domain(payload.get("domain"))

        for activity in payload.get("activities") or []:
            if not isinstance(activity, dict):
                continue
            activity_id = activity.get("activity_id")
            if not activity_id:
                continue
            age_range = activity.get("suitable_age_range_months") or []
            if len(age_range) != 2:
                continue
            try:
                min_months, max_months = int(age_range[0]), int(age_range[1])
            except (TypeError, ValueError):
                continue

            collected.append(
                {
                    "activity_id": str(activity_id),
                    "title": str(activity.get("title") or ""),
                    "description": str(activity.get("description") or ""),
                    "domain": canonical_domain(activity.get("developmental_domain"))
                    or domain_default,
                    "objective": str(activity.get("objective") or ""),
                    "min_months": min_months,
                    "max_months": max_months,
                    "materials": [
                        str(item) for item in activity.get("required_materials") or []
                    ],
                    "instructions": [
                        str(item)
                        for item in activity.get("step_by_step_instructions") or []
                    ],
                    "duration_minutes": activity.get("estimated_duration_minutes"),
                    "safety_guidance": str(activity.get("safety_guidance") or ""),
                    "link": _extract_link(
                        activity.get("source_reference"), dataset_link
                    ),
                    "source_reference": str(activity.get("source_reference") or ""),
                    "non_therapy_notice": notice,
                }
            )

    return tuple(collected)


def _rank(activity: dict[str, Any], age_months: int) -> tuple[int, int, str]:
    """Prefer the narrowest band that contains the age, then lower bands."""

    width = activity["max_months"] - activity["min_months"]
    distance = 0 if activity["min_months"] <= age_months else activity["min_months"]
    return (distance, width, activity["activity_id"])


def recommend_activities(
    age_months: int | None,
    domain: str | None = None,
    limit: int | None = None,
    *,
    require_age_match: bool = False,
) -> list[dict[str, Any]]:
    """Return dataset activities suitable for ``age_months``.

    ``domain`` narrows the result when the parent is asking about one
    developmental area. Recommendations are deterministic and never exceed the
    configured maximum.
    """

    activities = load_activities()
    if not activities:
        return []

    cap = limit if limit is not None else settings.CHATBOT_MAX_ACTIVITY_RECOMMENDATIONS
    wanted_domain = canonical_domain(domain)

    if age_months is None:
        if require_age_match:
            return []
        candidates = [
            item
            for item in activities
            if wanted_domain is None or item["domain"] == wanted_domain
        ]
        candidates.sort(key=lambda item: (item["min_months"], item["activity_id"]))
        return candidates[: max(cap, 0)]

    in_band = [
        item
        for item in activities
        if item["min_months"] <= age_months <= item["max_months"]
        and (wanted_domain is None or item["domain"] == wanted_domain)
    ]

    if require_age_match and not in_band:
        return []
    if not in_band and wanted_domain is not None:
        # Fall back to the same domain outside the exact band so the parent is
        # never left without any suggestion.
        in_band = [item for item in activities if item["domain"] == wanted_domain]

    if not in_band:
        in_band = list(activities)

    in_band.sort(key=lambda item: _rank(item, age_months))
    return in_band[: max(cap, 0)]
