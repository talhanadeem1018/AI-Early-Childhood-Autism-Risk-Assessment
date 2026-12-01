"""Deterministic assessment summary builder.

Generates the ``assessment_summary`` message from the stored assessment row so
the chatbot can explain Module 1 results without calling an AI provider. The
content is pure Python formatting of data already persisted by the assessment
service; no external model is consulted, no score is recalculated and no value
is invented. The wording is parent-friendly and available in English, Urdu and
Roman Urdu. A concern percentage is always described as a developmental concern
index, never as an autism probability.
"""

from __future__ import annotations

from datetime import datetime
from typing import Any

from app.config import settings
from app.modules.assessment import service as assessment_service
from app.modules.chatbot import activities as activities_module
from app.modules.chatbot import explanations
from app.modules.chatbot.language import ENGLISH, normalise_language

# Markers that identify a previously stored, malformed (raw dict / None) summary.
_MALFORMED_MARKERS = (
    "child score: none",
    "age_at_assessment':",
    "domain_results':",
    "{'",
    '{"',
)


def is_malformed(content: str | None) -> bool:
    """True when a stored summary is empty or contains raw dict/None output."""

    if not content or not content.strip():
        return True
    lowered = content.lower()
    return any(marker in lowered for marker in _MALFORMED_MARKERS)


def _pick(table: dict[str, Any], language: str) -> Any:
    code = normalise_language(language)
    return table.get(code) or table[ENGLISH]


def _readable_date(value: Any, language: str) -> str:
    if not value:
        return _pick(
            {
                ENGLISH: "date unavailable",
                "ur": "تاریخ دستیاب نہیں",
                "roman_ur": "date available nahi",
            },
            language,
        )
    try:
        parsed = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    except (ValueError, TypeError):
        return str(value)
    months = [
        "January",
        "February",
        "March",
        "April",
        "May",
        "June",
        "July",
        "August",
        "September",
        "October",
        "November",
        "December",
    ]
    return f"{parsed.day} {months[parsed.month - 1]} {parsed.year}"


class DeterministicSummary:
    """Builds the structured assessment summary payload."""

    def build(
        self,
        assessment: dict[str, Any],
        child_id: str,
        language: str = ENGLISH,
        child_name: str | None = None,
        age_display: str | None = None,
    ) -> str:
        # The summary is scoped to a single child; never attach to another.
        if assessment.get("child_id") != child_id:
            raise ValueError(
                "Assessment summary cannot be attached to a different child."
            )

        lang = normalise_language(language)
        concern = assessment.get("concern") or {}
        level = concern.get("level")
        percentage = concern.get("percentage")
        age = assessment.get("age_at_assessment") or {}
        total_months = age.get("total_months")

        name = child_name or _pick(
            {ENGLISH: "Your child", "ur": "آپ کا بچہ", "roman_ur": "Aap ka bacha"},
            lang,
        )
        age_text = age_display or self._age_from_months(total_months, lang)

        concern_info = explanations.explain_concern(level, lang)

        lines: list[str] = []
        lines.append(
            _pick(
                {
                    ENGLISH: "Assessment Summary",
                    "ur": "اسیسمنٹ کا خلاصہ",
                    "roman_ur": "Assessment ka khulasa",
                },
                lang,
            )
        )
        lines.append(f"{name} • {age_text}")
        lines.append(
            _pick(
                {
                    ENGLISH: f"Assessment date: {_readable_date(assessment.get('assessment_date'), lang)}",
                    "ur": f"اسیسمنٹ کی تاریخ: {_readable_date(assessment.get('assessment_date'), lang)}",
                    "roman_ur": f"Assessment ki date: {_readable_date(assessment.get('assessment_date'), lang)}",
                },
                lang,
            )
        )

        # Overall developmental concern (never an autism probability).
        lines.append("")
        lines.append(
            _pick(
                {
                    ENGLISH: "Overall developmental concern",
                    "ur": "مجموعی ترقیاتی تشویش",
                    "roman_ur": "Mukammal developmental tashweesh",
                },
                lang,
            )
        )
        lines.append(f"{concern_info['label']}. {concern_info['explanation']}")

        # Saved score and developmental concern percentage (no recalculation).
        total_score = assessment.get("total_score")
        maximum_score = assessment.get("maximum_score")
        if total_score is not None and maximum_score is not None:
            lines.append(
                _pick(
                    {
                        ENGLISH: f"Assessment score: {total_score} out of {maximum_score}",
                        "ur": f"اسیسمنٹ اسکور: {maximum_score} میں سے {total_score}",
                        "roman_ur": f"Assessment score: {maximum_score} mein se {total_score}",
                    },
                    lang,
                )
            )
        if percentage is not None:
            lines.append(
                _pick(
                    {
                        ENGLISH: f"Developmental concern index: {percentage}% (not an autism probability)",
                        "ur": f"ترقیاتی تشویش کا تناسب: {percentage}% (یہ آٹزم کا امکان نہیں)",
                        "roman_ur": f"Developmental tashweesh index: {percentage}% (yeh autism ki probability nahi)",
                    },
                    lang,
                )
            )
        elif level == "insufficient_information":
            lines.append(
                _pick(
                    {
                        ENGLISH: "There is not enough scored information to assign a concern level. This is not a low-concern result.",
                        "ur": "تشویش کی سطح مقرر کرنے کے لیے کافی اسکور شدہ معلومات موجود نہیں۔ یہ کم تشویش کا نتیجہ نہیں۔",
                        "roman_ur": "Tashweesh ki level maloom karne ke liye kafi scored maloomat maujood nahi. Yeh kam tashweesh ka natija nahi.",
                    },
                    lang,
                )
            )

        # Five developmental domain explanations (missing vs observed concern).
        domain_results = assessment.get("domain_results") or {}
        lines.append("")
        lines.append(
            _pick(
                {
                    ENGLISH: "Developmental domains",
                    "ur": "ترقیاتی شعبے",
                    "roman_ur": "Developmental domains",
                },
                lang,
            )
        )
        for domain in explanations.DOMAIN_ORDER:
            info = explanations.explain_domain(domain, lang)
            if info is None:
                continue
            recorded = domain_results.get(domain)
            status = self._domain_status(recorded, lang)
            lines.append(f"- {info['label']}: {status}. {info['covers']}")

        # Personalized home activities with existing approved links.
        activity_lines = self._activity_lines(total_months, lang)
        if activity_lines:
            lines.append("")
            lines.append(
                _pick(
                    {
                        ENGLISH: "Suggested home activities",
                        "ur": "تجویز کردہ گھریلو سرگرمیاں",
                        "roman_ur": "Tajweez karda ghar ki activities",
                    },
                    lang,
                )
            )
            lines.extend(activity_lines)

        # Recommended next steps.
        if concern_info.get("next_steps"):
            lines.append("")
            lines.append(
                _pick(
                    {
                        ENGLISH: "Recommended next steps",
                        "ur": "تجویز کردہ اگلے اقدامات",
                        "roman_ur": "Tajweez karda agle qadam",
                    },
                    lang,
                )
            )
            for step in concern_info["next_steps"]:
                lines.append(f"- {step}")

        # Non-diagnostic disclaimer + safety notice.
        lines.append("")
        lines.append(explanations.disclaimer(lang))
        lines.append(explanations.safety_notice(lang))

        return "\n".join(lines)

    # ------------------------------------------------------------------
    def _age_from_months(self, total_months: Any, language: str) -> str:
        if total_months is None:
            return _pick(
                {ENGLISH: "age unavailable", "ur": "عمر دستیاب نہیں", "roman_ur": "age available nahi"},
                language,
            )
        years = total_months // 12
        months = total_months % 12
        return _pick(
            {
                ENGLISH: f"{years} years, {months} months",
                "ur": f"{years} سال، {months} ماہ",
                "roman_ur": f"{years} saal, {months} mah",
            },
            language,
        )

    def _domain_status(self, recorded: Any, language: str) -> str:
        if not isinstance(recorded, dict):
            return _pick(
                {
                    ENGLISH: "no information recorded",
                    "ur": "کوئی معلومات درج نہیں",
                    "roman_ur": "koi maloomat recorded nahi",
                },
                language,
            )
        pct = recorded.get("concern_percentage")
        if pct is None:
            return _pick(
                {
                    ENGLISH: "no scored information",
                    "ur": "کوئی اسکور شدہ معلومات نہیں",
                    "roman_ur": "koi scored maloomat nahi",
                },
                language,
            )
        return _pick(
            {
                ENGLISH: f"{pct}% concern",
                "ur": f"{pct}% تشویش",
                "roman_ur": f"{pct}% tashweesh",
            },
            language,
        )

    def _activity_lines(self, total_months: Any, language: str) -> list[str]:
        if total_months is None:
            return []
        recs = activities_module.recommend_activities(
            total_months, None, limit=settings.CHATBOT_MAX_ACTIVITY_RECOMMENDATIONS
        )
        lines: list[str] = []
        for item in recs:
            title = item.get("title") or item.get("activity_id")
            purpose = item.get("objective") or item.get("description") or ""
            duration = item.get("duration_minutes")
            line = f"- {title}"
            if purpose:
                line += f" — {purpose}"
            if duration:
                line += (
                    f" ({duration} min)"
                    if language == ENGLISH
                    else f" ({duration} منٹ)"
                )
            lines.append(line)
            link = item.get("link")
            if link:
                label = _pick(
                    {
                        ENGLISH: "Approved reference",
                        "ur": "منظور شدہ حوالہ",
                        "roman_ur": "Manzoor shuda hawala",
                    },
                    language,
                )
                lines.append(f"  {label}: {link}")
        return lines