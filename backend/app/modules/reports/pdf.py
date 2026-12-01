"""PDF report rendering for completed assessment records.

The renderer is deliberately read-only: it only uses values already stored in
``assessment_history`` and the child profile. It never calls the scoring engine
or re-evaluates questionnaire eligibility, so historical results cannot change
when the questionnaire or scoring rules change.

Only English is implemented in Batch 4. All user-facing text is kept in
``LABELS`` and the font names are module constants so that a later Urdu/RTL
batch can add a font and right-to-left paragraph styles without rewriting the
document structure.
"""

from __future__ import annotations

import io
import json
from datetime import datetime, timezone
from typing import Any
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.pdfgen import canvas
from reportlab.platypus import (
    BaseDocTemplate,
    Frame,
    HRFlowable,
    PageTemplate,
    Paragraph,
    Spacer,
    Table,
    TableStyle,
)

from app.config import settings


FONT_REGULAR = "Helvetica"
FONT_BOLD = "Helvetica-Bold"

NAVY = colors.HexColor("#1F3A5F")
TEAL = colors.HexColor("#2A7F7F")
TEXT = colors.HexColor("#24323D")
MUTED = colors.HexColor("#5B6B78")
LINE = colors.HexColor("#D5DEE5")
LIGHT_TEAL = colors.HexColor("#E8F4F4")
LIGHT_GRAY = colors.HexColor("#F4F6F8")
LOW_BG = colors.HexColor("#E7F4E8")
LOW_FG = colors.HexColor("#1F5C2E")
MODERATE_BG = colors.HexColor("#FFF4D6")
MODERATE_FG = colors.HexColor("#6B4E00")
HIGH_BG = colors.HexColor("#FDE8E8")
HIGH_FG = colors.HexColor("#7A1F1F")
UNKNOWN_BG = colors.HexColor("#E9EEF2")
UNKNOWN_FG = colors.HexColor("#33434F")

PAGE_WIDTH, PAGE_HEIGHT = A4
LEFT_MARGIN = 18 * mm
RIGHT_MARGIN = 18 * mm
TOP_MARGIN = 30 * mm
BOTTOM_MARGIN = 20 * mm
CONTENT_WIDTH = PAGE_WIDTH - LEFT_MARGIN - RIGHT_MARGIN

DOMAIN_ORDER = (
    "communication",
    "social",
    "cognitive",
    "motor",
    "behavioral",
)

DOMAIN_LABELS = {
    "communication": "Communication development",
    "social": "Social interaction",
    "cognitive": "Cognitive development",
    "motor": "Motor development",
    "behavioral": "Behavioral indicators",
}

CONCERN_LABELS = {
    "low": "Low concern",
    "moderate": "Moderate concern",
    "high": "High concern",
    "insufficient_information": "Insufficient information",
}

ANSWER_LABELS = {
    "usually": "Usually",
    "sometimes": "Sometimes",
    "rarely": "Rarely",
    "not_sure": "Not sure",
    "observed_consistently": "Observed consistently",
    "observed_occasionally": "Observed occasionally",
    "not_observed": "Not observed",
    "still_unsure": "Still unsure",
}

DOMAIN_STATUS_LABELS = {
    "available": "Available",
    "insufficient_information": "Not enough information",
    "no_scored_answers": "No scored answers",
    "no_eligible_questions": "No eligible questions",
}

DEFAULT_INTERPRETATIONS = {
    "low": (
        "The scored responses indicate fewer developmental concerns under "
        "the assessment rules used at the time."
    ),
    "moderate": (
        "The scored responses indicate some developmental concerns that may "
        "require further attention."
    ),
    "high": (
        "The scored responses indicate more developmental concerns under the "
        "assessment rules used at the time."
    ),
    "insufficient_information": (
        "Not enough developmental answers could be scored to assign a concern "
        "level. This is not a low-concern result; it means the available "
        "information is incomplete."
    ),
}

MEDICAL_DISCLAIMER = (
    "GrowSteps supports developmental monitoring and early identification of "
    "concerns. GrowSteps is not a diagnostic tool and does not determine "
    "whether a child has autism. This report must not be used to diagnose or "
    "rule out autism or any other developmental condition."
)

LABELS = {
    "app_name": "GrowSteps",
    "report_title": "Developmental Assessment Report",
    "report_id": "Report ID",
    "assessment_id": "Assessment ID",
    "generated_at": "Report generation date",
    "completed_at": "Assessment completion date",
    "child_information": "Child Information",
    "child_name": "Child name (current profile)",
    "date_of_birth": "Date of birth (current profile)",
    "gender": "Gender (current profile)",
    "age_at_assessment": "Age at assessment (stored)",
    "age_group": "Assessment age group (stored)",
    "current_profile_note": (
        "Name, date of birth and gender are current profile values. Age at "
        "assessment and the assessment age group are the historical values "
        "stored with this assessment and are not recalculated."
    ),
    "overall_result": "Overall Assessment Result",
    "concern_level": "Concern level",
    "concern_percentage": "Concern percentage",
    "score": "Total score",
    "information_status": "Assessment information status",
    "percentage_note": (
        "The concern percentage reflects the scored responses in this "
        "assessment. It is not the probability of autism."
    ),
    "domains": "Domain-Wise Results",
    "domain_column": "Developmental domain",
    "percentage_column": "Concern",
    "responses_column": "Scored / eligible",
    "information_column": "Information",
    "coverage": "Assessment Response Coverage",
    "eligible_questions": "Total eligible developmental questions",
    "scored_responses": "Scored responses",
    "not_sure_responses": "Not Sure responses",
    "coverage_percentage": "Response coverage",
    "coverage_note": (
        "Not Sure answers are excluded from the score and from the coverage "
        "calculation. Unavailable historical values are shown as not recorded."
    ),
    "warnings": "Reliability warnings",
    "parent_concerns": "Parent-Reported Concerns",
    "clarifications": "Clarification summaries",
    "concern_question": "Question ID",
    "concern_answer": "Saved response",
    "clarification_follow_up": "Follow-up ID",
    "clarification_response": "Clarification",
    "concern_wording_note": (
        "Historical question wording is not stored with the assessment result. "
        "Question IDs and saved response values are shown exactly as recorded; "
        "wording is not reconstructed."
    ),
    "recommendations": "Personalized Recommendations",
    "overall_guidance": "Overall guidance",
    "domain_guidance": "Domain-specific guidance",
    "age_activities": "Age-specific developmental activities",
    "consultation_note": (
        "Professional consultation guidance is reproduced from the saved "
        "assessment recommendations. No new medical advice is added by this "
        "report."
    ),
    "disclaimer": "Medical Disclaimer",
    "footer": "GrowSteps | Confidential developmental report",
    "not_available": "Not available",
    "not_recorded": "Not recorded",
    "no_data": "No saved data is available for this section.",
}


class NumberedCanvas(canvas.Canvas):
    """Canvas that prints ``Page X of Y`` after all pages are known."""

    def __init__(self, *args: Any, report_id: str = "", **kwargs: Any) -> None:
        canvas.Canvas.__init__(self, *args, **kwargs)
        self._saved_page_states: list[dict[str, Any]] = []
        self._report_id = report_id

    def showPage(self) -> None:  # noqa: N802 - ReportLab API
        self._saved_page_states.append(dict(self.__dict__))
        self._startPage()

    def save(self) -> None:
        total_pages = len(self._saved_page_states)

        for state in self._saved_page_states:
            self.__dict__.update(state)
            self._draw_footer(total_pages)
            canvas.Canvas.showPage(self)

        canvas.Canvas.save(self)

    def _draw_footer(self, total_pages: int) -> None:
        self.saveState()
        self.setStrokeColor(LINE)
        self.setLineWidth(0.5)
        self.line(LEFT_MARGIN, 15 * mm, PAGE_WIDTH - RIGHT_MARGIN, 15 * mm)

        self.setFont(FONT_REGULAR, 7.5)
        self.setFillColor(MUTED)
        self.drawString(LEFT_MARGIN, 10 * mm, LABELS["footer"])

        if self._report_id:
            self.drawCentredString(
                PAGE_WIDTH / 2,
                10 * mm,
                f"Report {self._report_id[:8]}",
            )

        self.drawRightString(
            PAGE_WIDTH - RIGHT_MARGIN,
            10 * mm,
            f"Page {self._pageNumber} of {total_pages}",
        )
        self.restoreState()


def _as_dict(value: Any) -> dict[str, Any]:
    if isinstance(value, dict):
        return value
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except (TypeError, ValueError):
            return {}
        return parsed if isinstance(parsed, dict) else {}
    return {}


def _as_list(value: Any) -> list[Any]:
    if isinstance(value, list):
        return value
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except (TypeError, ValueError):
            return []
        return parsed if isinstance(parsed, list) else []
    return []


def _text(value: Any) -> str:
    """Escape a dynamic value for use inside a ReportLab Paragraph."""

    if value is None:
        return ""
    if isinstance(value, (dict, list)):
        value = json.dumps(value, ensure_ascii=False, sort_keys=True)
    return escape(str(value))


def _display(value: Any, fallback: str | None = None) -> str:
    if value is None or value == "":
        return fallback or LABELS["not_available"]
    return _text(value)


def _format_datetime(value: Any, fallback: str) -> str:
    if value is None or value == "":
        return fallback

    parsed: datetime | None = None

    if isinstance(value, datetime):
        parsed = value
    elif isinstance(value, str):
        candidate = value.strip()
        if candidate.endswith("Z"):
            candidate = candidate[:-1] + "+00:00"
        try:
            parsed = datetime.fromisoformat(candidate)
        except ValueError:
            parsed = None

    if parsed is None:
        # Keep the stored value visible rather than inventing a date.
        return _text(value)

    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    parsed = parsed.astimezone(timezone.utc)
    return parsed.strftime("%d %b %Y, %H:%M UTC")


def _format_date(value: Any) -> str:
    if not value:
        return LABELS["not_available"]
    if isinstance(value, str):
        try:
            parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
            return parsed.strftime("%d %b %Y")
        except ValueError:
            return _text(value)
    return _text(value)


def _format_percentage(value: Any) -> str:
    if value is None or isinstance(value, bool):
        return LABELS["not_available"]
    if isinstance(value, (int, float)):
        return f"{float(value):.1f}%"
    return _text(value)


def _format_number(value: Any) -> str:
    if value is None or isinstance(value, bool):
        return LABELS["not_available"]
    if isinstance(value, (int, float)):
        if float(value).is_integer():
            return str(int(value))
        return f"{float(value):.1f}"
    return _text(value)


def _format_age(age: dict[str, Any]) -> str:
    years = age.get("age_years")
    months = age.get("age_months")
    total = age.get("total_months")

    if years is None and months is None and total is None:
        return LABELS["not_recorded"]

    parts: list[str] = []
    if years is not None:
        parts.append(f"{_format_number(years)} year" + ("" if years == 1 else "s"))
    if months is not None:
        parts.append(
            f"{_format_number(months)} month" + ("" if months == 1 else "s")
        )

    if total is not None:
        parts.append(f"({_format_number(total)} completed months)")

    return ", ".join(parts) if parts else LABELS["not_recorded"]


def _domain_label(domain: Any) -> str:
    key = str(domain or "").strip().lower()
    return DOMAIN_LABELS.get(key, key.replace("_", " ").title() or "Unknown")


def _concern_label(level: Any) -> str:
    key = str(level or "").strip().lower()
    if key in CONCERN_LABELS:
        return CONCERN_LABELS[key]
    return key.replace("_", " ").title() or LABELS["not_recorded"]


def _badge_colors(level: Any) -> tuple[colors.Color, colors.Color]:
    key = str(level or "").strip().lower()
    if key == "low":
        return LOW_BG, LOW_FG
    if key == "moderate":
        return MODERATE_BG, MODERATE_FG
    if key == "high":
        return HIGH_BG, HIGH_FG
    return UNKNOWN_BG, UNKNOWN_FG


def _information_status(assessment: dict[str, Any], metadata: dict[str, Any]) -> str:
    status = metadata.get("information_status")
    if status:
        return str(status).replace("_", " ").title()

    level = str(assessment.get("concern_level") or "").strip().lower()
    if level == "insufficient_information":
        return "Insufficient information"
    if level in {"low", "moderate", "high"}:
        return "Sufficient information"
    return LABELS["not_recorded"]


def _domain_rows(
    assessment: dict[str, Any],
    metadata: dict[str, Any],
) -> list[list[Any]]:
    main_domains = _as_dict(assessment.get("main_domains"))
    detailed_domains = _as_dict(assessment.get("domains"))
    domain_coverage = _as_dict(metadata.get("domain_coverage"))

    rows: list[list[Any]] = []

    for domain in DOMAIN_ORDER:
        result = _as_dict(main_domains.get(domain))
        if not result:
            result = _as_dict(detailed_domains.get(domain))

        coverage = _as_dict(domain_coverage.get(domain))

        percentage = result.get("concern_percentage")
        counted = result.get("counted_questions", coverage.get("counted_answers"))
        eligible = coverage.get(
            "eligible_questions",
            result.get("eligible_questions"),
        )

        if counted is None:
            response_count = LABELS["not_recorded"]
        elif eligible is None:
            response_count = (
                f"{_format_number(counted)} / {LABELS['not_recorded']}"
            )
        else:
            response_count = (
                f"{_format_number(counted)} / {_format_number(eligible)}"
            )

        raw_status = coverage.get("status") or result.get("status")
        if raw_status:
            info = DOMAIN_STATUS_LABELS.get(
                str(raw_status),
                str(raw_status).replace("_", " ").title(),
            )
        elif not result:
            info = LABELS["not_recorded"]
        elif percentage is None:
            info = DOMAIN_STATUS_LABELS["insufficient_information"]
        else:
            info = DOMAIN_STATUS_LABELS["available"]

        rows.append(
            [
                _domain_label(domain),
                _format_percentage(percentage),
                response_count,
                info,
            ]
        )

    return rows


def _build_styles() -> dict[str, ParagraphStyle]:
    base = getSampleStyleSheet()

    body = ParagraphStyle(
        "GrowStepsBody",
        parent=base["BodyText"],
        fontName=FONT_REGULAR,
        fontSize=9.5,
        leading=13.5,
        textColor=TEXT,
        alignment=TA_LEFT,
        spaceAfter=4,
        splitLongWords=1,
    )
    small = ParagraphStyle(
        "GrowStepsSmall",
        parent=body,
        fontSize=8,
        leading=11,
        textColor=MUTED,
        spaceAfter=3,
    )
    tiny = ParagraphStyle(
        "GrowStepsTiny",
        parent=body,
        fontSize=7.5,
        leading=10,
        textColor=MUTED,
    )
    label = ParagraphStyle(
        "GrowStepsLabel",
        parent=body,
        fontName=FONT_BOLD,
        fontSize=8.5,
        leading=11,
        textColor=MUTED,
    )
    value = ParagraphStyle(
        "GrowStepsValue",
        parent=body,
        fontSize=9,
        leading=12,
    )
    heading = ParagraphStyle(
        "GrowStepsHeading",
        parent=base["Heading2"],
        fontName=FONT_BOLD,
        fontSize=13,
        leading=16,
        textColor=NAVY,
        spaceBefore=8,
        spaceAfter=2,
        keepWithNext=1,
    )
    subheading = ParagraphStyle(
        "GrowStepsSubheading",
        parent=body,
        fontName=FONT_BOLD,
        fontSize=9.5,
        leading=12,
        textColor=TEAL,
        spaceBefore=5,
        spaceAfter=2,
        keepWithNext=1,
    )
    title = ParagraphStyle(
        "GrowStepsTitle",
        parent=base["Title"],
        fontName=FONT_BOLD,
        fontSize=20,
        leading=24,
        textColor=NAVY,
        spaceAfter=2,
    )
    subtitle = ParagraphStyle(
        "GrowStepsSubtitle",
        parent=body,
        fontSize=8.5,
        leading=11,
        textColor=MUTED,
    )
    badge = ParagraphStyle(
        "GrowStepsBadge",
        parent=body,
        fontName=FONT_BOLD,
        fontSize=10,
        leading=13,
        spaceAfter=0,
    )
    table_header = ParagraphStyle(
        "GrowStepsTableHeader",
        parent=body,
        fontName=FONT_BOLD,
        fontSize=8.5,
        leading=11,
        textColor=colors.white,
    )
    table_cell = ParagraphStyle(
        "GrowStepsTableCell",
        parent=body,
        fontSize=8.5,
        leading=11,
    )

    return {
        "body": body,
        "small": small,
        "tiny": tiny,
        "label": label,
        "value": value,
        "heading": heading,
        "subheading": subheading,
        "title": title,
        "subtitle": subtitle,
        "badge": badge,
        "table_header": table_header,
        "table_cell": table_cell,
    }


def _section(title: str, styles: dict[str, ParagraphStyle]) -> list[Any]:
    return [
        Paragraph(_text(title), styles["heading"]),
        HRFlowable(
            width="100%",
            thickness=0.7,
            color=TEAL,
            spaceBefore=0,
            spaceAfter=5,
        ),
    ]


def _info_table(
    rows: list[tuple[str, Any]],
    styles: dict[str, ParagraphStyle],
    label_width: float = 58 * mm,
) -> Table:
    data = [
        [
            Paragraph(_text(label), styles["label"]),
            Paragraph(value, styles["value"]),
        ]
        for label, value in rows
    ]

    table = Table(
        data,
        colWidths=[label_width, CONTENT_WIDTH - label_width],
        hAlign="LEFT",
    )
    table.setStyle(
        TableStyle(
            [
                ("VALIGN", (0, 0), (-1, -1), "TOP"),
                ("LEFTPADDING", (0, 0), (-1, -1), 5),
                ("RIGHTPADDING", (0, 0), (-1, -1), 5),
                ("TOPPADDING", (0, 0), (-1, -1), 3),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
                ("ROWBACKGROUNDS", (0, 0), (-1, -1), [colors.white, LIGHT_GRAY]),
                ("BOX", (0, 0), (-1, -1), 0.4, LINE),
                ("INNERGRID", (0, 0), (-1, -1), 0.25, LINE),
            ]
        )
    )
    return table


def _data_table(
    header: list[str],
    rows: list[list[Any]],
    widths: list[float],
    styles: dict[str, ParagraphStyle],
    repeat_header: bool = True,
) -> Table:
    data = [
        [Paragraph(_text(cell), styles["table_header"]) for cell in header]
    ]
    for row in rows:
        # Row values are escaped by their formatting helpers before reaching
        # this function. Escaping them a second time would display XML entities
        # literally (for example C&amp;lt;12&amp;gt;).
        data.append(
            [Paragraph(str(cell), styles["table_cell"]) for cell in row]
        )

    table = Table(data, colWidths=widths, repeatRows=1 if repeat_header else 0)
    table.setStyle(
        TableStyle(
            [
                ("BACKGROUND", (0, 0), (-1, 0), NAVY),
                ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
                ("VALIGN", (0, 0), (-1, -1), "TOP"),
                ("LEFTPADDING", (0, 0), (-1, -1), 5),
                ("RIGHTPADDING", (0, 0), (-1, -1), 5),
                ("TOPPADDING", (0, 0), (-1, -1), 3),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
                ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, LIGHT_GRAY]),
                ("GRID", (0, 0), (-1, -1), 0.3, LINE),
            ]
        )
    )
    return table


def _bullet_list(items: list[Any], styles: dict[str, ParagraphStyle]) -> list[Any]:
    flowables: list[Any] = []
    for item in items:
        text = _text(item)
        if not text:
            continue
        flowables.append(
            Paragraph(f"-&nbsp;&nbsp;{text}", styles["body"])
        )
    return flowables


def _draw_page_header(canv: canvas.Canvas, doc: Any, report_id: str) -> None:
    canv.saveState()
    canv.setFont(FONT_BOLD, 8.5)
    canv.setFillColor(NAVY)
    canv.drawString(LEFT_MARGIN, PAGE_HEIGHT - 16 * mm, LABELS["app_name"])

    canv.setFont(FONT_REGULAR, 7.5)
    canv.setFillColor(MUTED)
    canv.drawRightString(
        PAGE_WIDTH - RIGHT_MARGIN,
        PAGE_HEIGHT - 16 * mm,
        f"{LABELS['report_title']} | {report_id[:8]}",
    )

    canv.setStrokeColor(LINE)
    canv.setLineWidth(0.6)
    canv.line(
        LEFT_MARGIN,
        PAGE_HEIGHT - 19 * mm,
        PAGE_WIDTH - RIGHT_MARGIN,
        PAGE_HEIGHT - 19 * mm,
    )
    canv.restoreState()


def _disclaimer_box(
    stored_disclaimer: Any,
    styles: dict[str, ParagraphStyle],
) -> Table:
    paragraphs = [Paragraph(_text(MEDICAL_DISCLAIMER), styles["body"])]

    stored = _text(stored_disclaimer).strip()
    if stored and stored != _text(MEDICAL_DISCLAIMER).strip():
        paragraphs.append(
            Paragraph(
                f"<b>Saved assessment disclaimer:</b> {stored}",
                styles["small"],
            )
        )

    table = Table([[paragraphs]], colWidths=[CONTENT_WIDTH], hAlign="LEFT")
    table.setStyle(
        TableStyle(
            [
                ("BACKGROUND", (0, 0), (-1, -1), LIGHT_GRAY),
                ("BOX", (0, 0), (-1, -1), 0.6, LINE),
                ("LEFTPADDING", (0, 0), (-1, -1), 8),
                ("RIGHTPADDING", (0, 0), (-1, -1), 8),
                ("TOPPADDING", (0, 0), (-1, -1), 7),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 7),
            ]
        )
    )
    return table


def build_report_pdf(
    assessment: dict[str, Any],
    child: dict[str, Any],
    report_id: str,
    generated_at: datetime | None = None,
    language: str = "en",
    format_version: str = "1.0",
) -> bytes:
    """Render a completed assessment as a PDF byte string.

    ``assessment`` is a stored ``assessment_history`` row. ``child`` is the
    current child profile row. No score is recalculated here.
    """

    if language != "en":
        raise ValueError("Only English report rendering is available in Batch 4.")
    if not report_id:
        raise ValueError("A report identifier is required.")

    generated_at = generated_at or datetime.now(timezone.utc)
    if generated_at.tzinfo is None:
        generated_at = generated_at.replace(tzinfo=timezone.utc)

    metadata = _as_dict(assessment.get("assessment_metadata"))
    metadata_available = bool(metadata)

    guidance = _as_dict(assessment.get("guidance"))
    age_at_assessment = {
        "age_years": assessment.get("age_years"),
        "age_months": assessment.get("age_months"),
        "total_months": assessment.get("total_months"),
    }

    styles = _build_styles()
    story: list[Any] = []

    # ------------------------------------------------------------------
    # A. Report header
    # ------------------------------------------------------------------
    story.append(Paragraph(_text(LABELS["report_title"]), styles["title"]))
    story.append(
        Paragraph(
            _text(
                "A parent-friendly summary of a saved developmental "
                "assessment. Generated from stored results only."
            ),
            styles["subtitle"],
        )
    )
    story.append(Spacer(1, 4 * mm))

    completion = _format_datetime(
        assessment.get("created_at"),
        LABELS["not_recorded"],
    )

    story.append(
        _info_table(
            [
                (LABELS["report_id"], _text(report_id)),
                (
                    LABELS["assessment_id"],
                    _display(assessment.get("id")),
                ),
                (
                    LABELS["generated_at"],
                    _format_datetime(generated_at, LABELS["not_recorded"]),
                ),
                (LABELS["completed_at"], completion),
                (
                    "Report language / format",
                    f"English / version {_text(format_version)}",
                ),
            ],
            styles,
        )
    )
    story.append(Spacer(1, 2 * mm))

    # ------------------------------------------------------------------
    # B. Child information
    # ------------------------------------------------------------------
    story.extend(_section(LABELS["child_information"], styles))

    child_name = _display(child.get("child_name"), LABELS["not_available"])
    date_of_birth = _format_date(child.get("date_of_birth"))
    gender = _display(child.get("gender"), LABELS["not_available"])

    story.append(
        _info_table(
            [
                (LABELS["child_name"], child_name),
                (LABELS["date_of_birth"], _text(date_of_birth)),
                (LABELS["gender"], gender),
                (LABELS["age_at_assessment"], _text(_format_age(age_at_assessment))),
                (
                    LABELS["age_group"],
                    _display(assessment.get("age_group"), LABELS["not_recorded"]),
                ),
            ],
            styles,
        )
    )
    story.append(
        Paragraph(_text(LABELS["current_profile_note"]), styles["small"])
    )

    # ------------------------------------------------------------------
    # C. Overall result
    # ------------------------------------------------------------------
    story.extend(_section(LABELS["overall_result"], styles))

    level = assessment.get("concern_level")
    level_label = _concern_label(level)
    badge_bg, badge_fg = _badge_colors(level)

    badge = Table(
        [[Paragraph(_text(level_label), styles["badge"])]],
        colWidths=[58 * mm],
        hAlign="LEFT",
    )
    badge.setStyle(
        TableStyle(
            [
                ("BACKGROUND", (0, 0), (-1, -1), badge_bg),
                ("TEXTCOLOR", (0, 0), (-1, -1), badge_fg),
                ("BOX", (0, 0), (-1, -1), 0.6, badge_fg),
                ("LEFTPADDING", (0, 0), (-1, -1), 8),
                ("RIGHTPADDING", (0, 0), (-1, -1), 8),
                ("TOPPADDING", (0, 0), (-1, -1), 6),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 6),
            ]
        )
    )
    story.append(badge)
    story.append(Spacer(1, 2 * mm))

    total_score = assessment.get("total_score")
    maximum_score = assessment.get("maximum_score")
    score_text = (
        f"{_format_number(total_score)} of {_format_number(maximum_score)}"
        if total_score is not None or maximum_score is not None
        else LABELS["not_available"]
    )

    story.append(
        _info_table(
            [
                (
                    LABELS["concern_percentage"],
                    _format_percentage(assessment.get("concern_percentage")),
                ),
                (LABELS["score"], _text(score_text)),
                (
                    LABELS["information_status"],
                    _text(_information_status(assessment, metadata)),
                ),
            ],
            styles,
        )
    )

    interpretation = guidance.get("explanation")
    if not interpretation:
        interpretation = DEFAULT_INTERPRETATIONS.get(
            str(level or "").strip().lower(),
            "No interpretation text was stored with this assessment.",
        )
    story.append(Paragraph(_text(interpretation), styles["body"]))
    story.append(Paragraph(_text(LABELS["percentage_note"]), styles["small"]))

    # ------------------------------------------------------------------
    # D. Domain results
    # ------------------------------------------------------------------
    story.extend(_section(LABELS["domains"], styles))

    domain_widths = [
        CONTENT_WIDTH * 0.40,
        CONTENT_WIDTH * 0.16,
        CONTENT_WIDTH * 0.20,
        CONTENT_WIDTH * 0.24,
    ]
    story.append(
        _data_table(
            [
                LABELS["domain_column"],
                LABELS["percentage_column"],
                LABELS["responses_column"],
                LABELS["information_column"],
            ],
            _domain_rows(assessment, metadata),
            domain_widths,
            styles,
        )
    )
    story.append(
        Paragraph(
            _text(
                "A 0.0% result means no concern points were scored for that "
                "domain. Not available means no stored result exists; the two "
                "are not the same."
            ),
            styles["small"],
        )
    )

    # ------------------------------------------------------------------
    # E. Response coverage
    # ------------------------------------------------------------------
    story.extend(_section(LABELS["coverage"], styles))

    eligible = metadata.get("eligible_developmental_questions")
    scored = assessment.get("counted_answers")
    not_sure = assessment.get("not_sure_answers")
    coverage = metadata.get("response_coverage_percentage")

    story.append(
        _info_table(
            [
                (
                    LABELS["eligible_questions"],
                    _format_number(eligible)
                    if metadata_available
                    else LABELS["not_recorded"],
                ),
                (
                    LABELS["scored_responses"],
                    _format_number(scored)
                    if scored is not None
                    else LABELS["not_recorded"],
                ),
                (
                    LABELS["not_sure_responses"],
                    _format_number(not_sure)
                    if not_sure is not None
                    else LABELS["not_recorded"],
                ),
                (
                    LABELS["coverage_percentage"],
                    _format_percentage(coverage)
                    if metadata_available
                    else LABELS["not_recorded"],
                ),
            ],
            styles,
        )
    )
    story.append(Paragraph(_text(LABELS["coverage_note"]), styles["small"]))

    warnings = _as_list(metadata.get("warnings")) if metadata_available else []

    if warnings:
        story.append(Paragraph(_text(LABELS["warnings"]), styles["subheading"]))
        story.extend(_bullet_list(warnings, styles))
    elif metadata_available:
        story.append(
            Paragraph(
                _text("No reliability warnings were stored for this assessment."),
                styles["small"],
            )
        )
    else:
        story.append(
            Paragraph(
                _text(
                    "Detailed reliability metadata was not stored for this "
                    "assessment. Coverage information is shown as not recorded "
                    "rather than being reconstructed."
                ),
                styles["small"],
            )
        )

    # ------------------------------------------------------------------
    # F. Parent-reported concerns
    # ------------------------------------------------------------------
    story.extend(_section(LABELS["parent_concerns"], styles))

    parent_concerns = _as_list(assessment.get("parent_concerns"))
    concern_rows: list[list[Any]] = []

    for item in parent_concerns:
        if not isinstance(item, dict):
            continue
        answer = item.get("answer")
        concern_rows.append(
            [
                _display(item.get("question_id"), LABELS["not_recorded"]),
                _display(
                    ANSWER_LABELS.get(str(answer), answer),
                    LABELS["not_recorded"],
                ),
            ]
        )

    if concern_rows:
        story.append(
            _data_table(
                [LABELS["concern_question"], LABELS["concern_answer"]],
                concern_rows,
                [CONTENT_WIDTH * 0.35, CONTENT_WIDTH * 0.65],
                styles,
            )
        )
    else:
        story.append(
            Paragraph(
                _text("No parent-reported concerns were saved for this assessment."),
                styles["body"],
            )
        )

    clarifications = (
        _as_list(metadata.get("clarifications")) if metadata_available else []
    )
    clarification_rows: list[list[Any]] = []

    for item in clarifications:
        if not isinstance(item, dict):
            continue
        response = item.get("response")
        if item.get("skipped"):
            response_text = "Skipped"
        elif response is None:
            response_text = LABELS["not_recorded"]
        else:
            response_text = ANSWER_LABELS.get(str(response), str(response))
        clarification_rows.append(
            [
                _display(item.get("question_id"), LABELS["not_recorded"]),
                _display(item.get("follow_up_id"), LABELS["not_recorded"]),
                _text(response_text),
            ]
        )

    if clarification_rows:
        story.append(
            Paragraph(
                _text(LABELS["clarifications"]),
                styles["subheading"],
            )
        )
        story.append(
            _data_table(
                [
                    LABELS["concern_question"],
                    LABELS["clarification_follow_up"],
                    LABELS["clarification_response"],
                ],
                clarification_rows,
                [
                    CONTENT_WIDTH * 0.26,
                    CONTENT_WIDTH * 0.40,
                    CONTENT_WIDTH * 0.34,
                ],
                styles,
            )
        )

    story.append(Paragraph(_text(LABELS["concern_wording_note"]), styles["small"]))

    # ------------------------------------------------------------------
    # G. Personalized recommendations
    # ------------------------------------------------------------------
    story.extend(_section(LABELS["recommendations"], styles))

    if guidance:
        if guidance.get("title"):
            story.append(
                Paragraph(
                    _text(LABELS["overall_guidance"]),
                    styles["subheading"],
                )
            )
            story.append(
                Paragraph(_text(guidance.get("title")), styles["body"])
            )
        if guidance.get("explanation"):
            story.append(
                Paragraph(_text(guidance.get("explanation")), styles["body"])
            )

        overall_recommendations = _as_list(guidance.get("recommendations"))
        if overall_recommendations:
            story.extend(_bullet_list(overall_recommendations, styles))

        domain_guidance = _as_list(guidance.get("domain_guidance"))
        if domain_guidance:
            story.append(
                Paragraph(
                    _text(LABELS["domain_guidance"]),
                    styles["subheading"],
                )
            )
            for item in domain_guidance:
                if not isinstance(item, dict):
                    continue
                domain_name = _domain_label(item.get("domain"))
                status_text = (
                    "More observations are needed"
                    if item.get("status") == "insufficient_information"
                    else "Saved guidance"
                )
                story.append(
                    Paragraph(
                        f"<b>{_text(domain_name)}</b> "
                        f"<font color='#5B6B78'>({_text(status_text)})</font>",
                        styles["body"],
                    )
                )
                story.extend(
                    _bullet_list(_as_list(item.get("recommendations")), styles)
                )

        age_guidance = _as_dict(guidance.get("age_guidance"))
        activities = _as_dict(age_guidance.get("activities"))

        if activities:
            age_group = age_guidance.get("age_group") or assessment.get(
                "age_group"
            )
            story.append(
                Paragraph(
                    _text(
                        f"{LABELS['age_activities']} "
                        f"({_display(age_group, LABELS['not_recorded'])})"
                    ),
                    styles["subheading"],
                )
            )
            activity_rows = [
                [_domain_label(domain), _display(activity)]
                for domain, activity in activities.items()
            ]
            story.append(
                _data_table(
                    ["Developmental area", "Saved activity"],
                    activity_rows,
                    [CONTENT_WIDTH * 0.28, CONTENT_WIDTH * 0.72],
                    styles,
                )
            )

        if guidance.get("disclaimer"):
            story.append(
                Paragraph(_text(guidance.get("disclaimer")), styles["small"])
            )
    else:
        story.append(
            Paragraph(
                _text(
                    "No personalized guidance was stored with this assessment. "
                    "No new recommendations are generated by this report."
                ),
                styles["body"],
            )
        )

    story.append(
        Paragraph(_text(LABELS["consultation_note"]), styles["small"])
    )

    # ------------------------------------------------------------------
    # H. Medical disclaimer
    # ------------------------------------------------------------------
    story.extend(_section(LABELS["disclaimer"], styles))
    story.append(_disclaimer_box(assessment.get("disclaimer"), styles))

    # ------------------------------------------------------------------
    # Render
    # ------------------------------------------------------------------
    buffer = io.BytesIO()

    document = BaseDocTemplate(
        buffer,
        pagesize=A4,
        leftMargin=LEFT_MARGIN,
        rightMargin=RIGHT_MARGIN,
        topMargin=TOP_MARGIN,
        bottomMargin=BOTTOM_MARGIN,
        title=f"{LABELS['report_title']} - {report_id}",
        author=LABELS["app_name"],
        subject="Developmental assessment report generated from stored results",
        creator="GrowSteps",
    )

    frame = Frame(
        document.leftMargin,
        document.bottomMargin,
        document.width,
        document.height,
        id="report-frame",
    )

    def on_page(canv: canvas.Canvas, doc: Any) -> None:
        _draw_page_header(canv, doc, report_id)

    document.addPageTemplates(
        [
            PageTemplate(
                id="report",
                frames=[frame],
                onPage=on_page,
            )
        ]
    )

    def canvas_factory(*args: Any, **kwargs: Any) -> NumberedCanvas:
        return NumberedCanvas(*args, report_id=report_id, **kwargs)

    document.build(story, canvasmaker=canvas_factory)

    content = buffer.getvalue()
    buffer.close()

    return content


def validate_report_pdf_size(content: bytes) -> None:
    """Reject empty, non-PDF or oversized generated content."""

    if not content or not content.startswith(b"%PDF"):
        raise ValueError("Generated report is not a valid PDF document.")

    maximum = settings.REPORT_MAX_FILE_SIZE_BYTES
    if len(content) > maximum:
        raise ValueError(
            "Generated report exceeds the configured maximum file size."
        )
