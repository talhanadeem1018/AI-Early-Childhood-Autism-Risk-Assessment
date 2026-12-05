"""Local answers based on the selected child's stored assessment."""

import re
from typing import Any

from app.modules.assessment.followups import (
    ALLOWED_ANSWER_VALUES,
    FOLLOW_UP_RESPONSE_OPTIONS,
    build_follow_up,
    follow_up_id_for,
)

_RESPONSE_LABELS = {item["value"]: item["label"] for item in FOLLOW_UP_RESPONSE_OPTIONS}


def _label(value: Any) -> str:
    if not isinstance(value, str) or not value.strip():
        return "no answer recorded"
    return value.replace("_", " ") if value in ALLOWED_ANSWER_VALUES else str(value)


def _answer_lines(assessment: dict, text: str) -> str:
    originals = assessment.get("original_answers")
    finals = assessment.get("confirmed_answers")
    labels = assessment.get("question_labels") or {}
    original_only = "original" in text
    compare = any(term in text for term in ("change", "confirm")) and not original_only
    chosen = originals if original_only else finals
    source = "Original" if original_only else "Final"
    if not isinstance(chosen, dict) or not chosen:
        return f"{source} answers are unavailable for this assessment."

    wanted = {v for v in ALLOWED_ANSWER_VALUES if _label(v) in text}
    lines = []
    for qid, answer in chosen.items():
        if wanted and _label(answer).lower().replace(" ", "_") not in wanted:
            continue
        name = labels.get(qid) or f"Question {qid} (wording unavailable)"
        line = f"{name} — {_label(answer)}"
        if compare:
            if not isinstance(originals, dict) or qid not in originals:
                line += " (original unavailable)"
            elif originals[qid] != answer:
                line += f" (changed from {_label(originals[qid])})"
            else:
                line += " (same as original)"
        lines.append(line)
    if not lines:
        return f"No matching {source.lower()} answers in the available record."
    return f"{source} answers (questionnaire catalog wording):\n" + "\n".join(lines)


def _observations(assessment: dict, field: str) -> str:
    entries = assessment.get(field)
    labels = assessment.get("question_labels") or {}
    subject = "Parent concerns" if field == "parent_concerns" else "Follow-up responses"
    if not isinstance(entries, list):
        return f"{subject} are unavailable for this assessment."
    if not entries:
        return f"No {subject.lower()} were recorded for this assessment."
    lines = []
    for entry in entries:
        if not isinstance(entry, dict):
            continue
        qid = entry.get("question_id")
        question = entry.get("question_text") or labels.get(qid) or f"Question {qid or '(ID unavailable)'}"
        if field == "parent_concerns":
            lines.append(f"{question} — {_label(entry.get('answer'))}")
            continue
        prompt = entry.get("prompt")
        age_group = (assessment.get("age_at_assessment") or {}).get("age_group")
        if not prompt and qid and age_group and entry.get("follow_up_id") == follow_up_id_for(qid):
            prompt = build_follow_up({"id": qid}, age_group, 0, "")["prompt"]
        value = entry.get("response") or entry.get("answer")
        answer = _RESPONSE_LABELS.get(value, _label(value)) if isinstance(value, str) else "no response recorded"
        if entry.get("skipped"):
            answer = "skipped"
        lines.append(f"{question} — {prompt or 'Follow-up wording unavailable'} — {answer}")
    return "\n".join(lines) or f"{subject} are unavailable for this assessment."


def _result(assessment: dict) -> str:
    def field(key: str, suffix: str = "") -> str:
        value = assessment.get(key)
        return f"{value}{suffix}" if value is not None else "unavailable"

    return (
        f"Assessment date: {assessment.get('assessment_date') or assessment.get('created_at') or 'unavailable'}. "
        f"Recorded concern level: {field('concern_level')}. "
        f"Score: {field('total_score')} out of {field('maximum_score')}. "
        f"Developmental concern index: {field('concern_percentage', '%')}. "
        f"Response coverage: {field('response_coverage_percentage', '%')}."
    )


def recorded_reply(text: str, context: dict, assessment: dict) -> str | None:
    if re.search(r"\b(child'?s? name|name of my child)\b", text):
        name = context.get("child_name")
        return f"Your child's name is {name}." if name else "Your child's name is unavailable."
    if "how old" in text or re.search(r"\b(child'?s? age|age of my child|current age)\b", text):
        return context.get("age_display") or "Current age unavailable."
    if "how many" in text and "assessment" in text:
        count = context.get("assessment_history_count")
        return f"Completed assessments: {count}." if count is not None else "Assessment count unavailable."
    if "previous assessment" in text and "compar" not in text and "latest" not in text:
        history = context.get("assessment_history") or []
        if len(history) < 2:
            return "No previous completed assessment is available."
        previous = history[1]
        metadata = previous.get("assessment_metadata") or {}
        coverage = metadata.get("response_coverage_percentage") if isinstance(metadata, dict) else None
        return "Previous assessment. " + _result({**previous, "response_coverage_percentage": coverage})
    if ("report" in text or "pdf" in text) and ("available" in text or "ready" in text):
        status = context.get("pdf_report_available")
        if status is None:
            return "PDF report availability could not be verified."
        return ("A PDF report is ready for this child." if status
                else "There is no ready PDF report recorded for this child.")

    if "follow-up" in text or "follow up" in text or "clarification" in text:
        return _observations(assessment, "follow_up_responses")
    if "concerns" in text and any(word in text for word in ("mention", "record", "parent", "my concerns")):
        return _observations(assessment, "parent_concerns")
    if ("answer" in text or "question" in text) and any(
        word in text for word in ("my ", "did i", "original", "confirm", "change", "recorded",
                                  "usually", "sometimes", "rarely", "not sure", "unanswered")
    ):
        if "unanswered" in text:
            original = assessment.get("original_answers") or {}
            final = assessment.get("confirmed_answers") or {}
            labels = assessment.get("question_labels") or {}
            if not isinstance(final, dict) or not isinstance(original, dict) or not (original or final):
                return "The available record does not identify unanswered questions."
            missing = [
                labels.get(key, key) for key in original.keys() | final.keys() if not final.get(key)
            ]
            return ("No final answer recorded for: " + ", ".join(sorted(missing)) if missing
                    else "No unanswered items identifiable in the stored answers.")
        return _answer_lines(assessment, text)
    if "guidance" in text or "recommendations from" in text:
        guidance = assessment.get("guidance") or {}
        if isinstance(guidance, dict):
            lines = [guidance.get("explanation"), *(guidance.get("recommendations") or [])]
            if any(isinstance(line, str) and line for line in lines):
                return "\n".join(line for line in lines if isinstance(line, str) and line)
        return "Personalized guidance was not recorded for this assessment."
    result_terms = ("latest assessment", "concern level", "score", "assessment date",
                    "coverage", "concern percentage", "receive this result")
    if "compar" not in text and any(term in text for term in result_terms):
        if not assessment:
            return "There is no completed assessment for this child."
        parts = [_result(assessment)]
        if "why" in text:
            parts.append("The assessment uses the scored developmental answers. Not Sure answers are excluded.")
            if assessment.get("counted_answers") is not None:
                parts.append(f"Scored answers: {assessment['counted_answers']}.")
            guidance = assessment.get("guidance")
            if isinstance(guidance, dict) and guidance.get("explanation"):
                parts.append(guidance["explanation"])
            if assessment.get("confirmed_answers"):
                parts.append(_answer_lines(assessment, ""))
        return " ".join(parts)
    return None
