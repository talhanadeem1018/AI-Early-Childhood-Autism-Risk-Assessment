"""Payload localization helpers for Module 1.

These helpers translate display text only. Canonical identifiers (question IDs,
answer values, concern levels, domain keys, age group codes) are preserved so
scoring, storage and client logic remain unchanged.
"""

from typing import Any

from app.modules.assessment.i18n.catalog_ur import (
    QUESTION_TEXT_UR,
    TEXT_UR,
    DOMAIN_UR,
    MAIN_DOMAIN_UR,
    AGE_GROUP_UR,
    CONCERN_LEVEL_UR,
    question_text,
)
from app.modules.assessment.i18n.languages import normalize_language, is_rtl


ALL_DOMAIN_UR = {**DOMAIN_UR, **MAIN_DOMAIN_UR}


def _lang(language: str | None) -> str:
    return normalize_language(language)


def _t(text: Any, language: str) -> Any:
    if language != "ur" or not isinstance(text, str):
        return text
    return TEXT_UR.get(text, text)


def _add_meta(data: dict[str, Any], language: str) -> None:
    data["language"] = language
    data["direction"] = "rtl" if is_rtl(language) else "ltr"


def _age_group_label(age_group: Any, language: str) -> Any:
    if language != "ur" or not isinstance(age_group, str):
        return age_group
    return AGE_GROUP_UR.get(age_group, age_group)


def localize_guidance(guidance: Any, language: str) -> Any:
    language = _lang(language)
    if not isinstance(guidance, dict):
        return guidance

    result = dict(guidance)

    if "title" in result:
        result["title"] = _t(result.get("title"), language)
    if "explanation" in result:
        result["explanation"] = _t(result.get("explanation"), language)
    if isinstance(result.get("recommendations"), list):
        result["recommendations"] = [
            _t(item, language) for item in result["recommendations"]
        ]
    if isinstance(result.get("warnings"), list):
        result["warnings"] = [_t(item, language) for item in result["warnings"]]
    if "disclaimer" in result:
        result["disclaimer"] = _t(result.get("disclaimer"), language)

    age_guidance = result.get("age_guidance")
    if isinstance(age_guidance, dict):
        localized = dict(age_guidance)
        if "age_group" in localized:
            localized["age_group"] = _age_group_label(
                localized.get("age_group"), language
            )
        if isinstance(localized.get("activities"), dict):
            localized["activities"] = {
                key: _t(value, language)
                for key, value in localized["activities"].items()
            }
        if "disclaimer" in localized:
            localized["disclaimer"] = _t(localized.get("disclaimer"), language)
        result["age_guidance"] = localized

    domain_guidance = result.get("domain_guidance")
    if isinstance(domain_guidance, list):
        localized_list = []
        for item in domain_guidance:
            if not isinstance(item, dict):
                localized_list.append(item)
                continue
            localized_item = dict(item)
            domain = localized_item.get("domain")
            if language == "ur":
                localized_item["domain_label"] = MAIN_DOMAIN_UR.get(
                    domain, domain
                )
            else:
                localized_item["domain_label"] = domain
            if isinstance(localized_item.get("recommendations"), list):
                localized_item["recommendations"] = [
                    _t(r, language)
                    for r in localized_item["recommendations"]
                ]
            localized_list.append(localized_item)
        result["domain_guidance"] = localized_list

    return result


def localize_questionnaire(data: Any, language: str) -> Any:
    language = _lang(language)
    if not isinstance(data, dict):
        return data

    result = dict(data)
    _add_meta(result, language)

    age = result.get("age")
    if isinstance(age, dict):
        localized_age = dict(age)
        if "age_group" in localized_age:
            localized_age["age_group_label"] = _age_group_label(
                localized_age.get("age_group"), language
            )
        result["age"] = localized_age

    questions = result.get("questions")
    if isinstance(questions, list):
        localized_questions = []
        for question in questions:
            if not isinstance(question, dict):
                localized_questions.append(question)
                continue
            localized_question = dict(question)
            qid = localized_question.get("id")
            original_text = localized_question.get("question_text")
            if original_text is None:
                original_text = localized_question.get("text")
            translated = question_text(qid, language, original_text)
            if "question_text" in localized_question or "question_text" not in localized_question:
                localized_question["question_text"] = translated
            if "text" in localized_question:
                localized_question["text"] = translated
            domain = localized_question.get("domain")
            if language == "ur":
                localized_question["domain"] = DOMAIN_UR.get(domain, domain)
            if "age_group" in localized_question:
                localized_question["age_group"] = _age_group_label(
                    localized_question.get("age_group"), language
                )
            localized_questions.append(localized_question)
        result["questions"] = localized_questions

    options = result.get("answer_options")
    if isinstance(options, list):
        localized_options = []
        for option in options:
            if not isinstance(option, dict):
                localized_options.append(option)
                continue
            localized_option = dict(option)
            for key in ("option_label", "label"):
                if key in localized_option and isinstance(
                    localized_option.get(key), str
                ):
                    localized_option[key] = _t(
                        localized_option.get(key), language
                    )
            localized_options.append(localized_option)
        result["answer_options"] = localized_options

    if result.get("guidance") is not None:
        result["guidance"] = localize_guidance(result.get("guidance"), language)

    if isinstance(result.get("warnings"), list):
        result["warnings"] = [_t(w, language) for w in result["warnings"]]

    reason = result.get("assessment_unavailable_reason")
    if isinstance(reason, str):
        result["assessment_unavailable_reason"] = _t(reason, language)

    if language == "ur":
        result["domain_labels"] = {
            key: ALL_DOMAIN_UR.get(key, key) for key in ALL_DOMAIN_UR
        }
    else:
        result["domain_labels"] = {key: key for key in ALL_DOMAIN_UR}

    return result


def localize_follow_up_review(data: Any, language: str) -> Any:
    language = _lang(language)
    if not isinstance(data, dict):
        return data

    result = dict(data)
    _add_meta(result, language)

    age = result.get("age")
    if isinstance(age, dict):
        localized_age = dict(age)
        if "age_group" in localized_age:
            localized_age["age_group_label"] = _age_group_label(
                localized_age.get("age_group"), language
            )
        result["age"] = localized_age

    if result.get("guidance") is not None:
        result["guidance"] = localize_guidance(result.get("guidance"), language)

    if isinstance(result.get("warnings"), list):
        result["warnings"] = [_t(w, language) for w in result["warnings"]]

    reason = result.get("assessment_unavailable_reason")
    if isinstance(reason, str):
        result["assessment_unavailable_reason"] = _t(reason, language)

    follow_ups = result.get("follow_ups")
    if isinstance(follow_ups, list):
        localized_follow_ups = []
        for item in follow_ups:
            if not isinstance(item, dict):
                localized_follow_ups.append(item)
                continue
            localized_item = dict(item)
            qid = localized_item.get("question_id")
            original_text = localized_item.get("question_text")
            localized_item["question_text"] = question_text(
                qid, language, original_text
            )
            domain = localized_item.get("domain")
            if language == "ur":
                localized_item["domain"] = DOMAIN_UR.get(domain, domain)
            age_group = localized_item.get("age_group")
            if language == "ur":
                localized_item["age_group"] = AGE_GROUP_UR.get(
                    age_group, age_group
                )
            # prompt
            age_phrase_key = None
            age_group_value = localized_item.get("age_group")
            # determine phrase from original age group code stored? use english mapping reverse
            # Build prompt using translated age phrase based on age group code.
            original_age_group = item.get("age_group")
            if language == "ur":
                if original_age_group in {"0-5 months", "6-11 months"}:
                    age_phrase = "آپ کے بچے کے لیے"
                elif original_age_group == "12-23 months":
                    age_phrase = "آپ کے نو عمر بچے کے لیے"
                else:
                    age_phrase = "آپ کے بچے کے لیے"
                localized_item["prompt"] = (
                    "آپ نے اس سوال کے لیے \"یقین نہیں\" منتخب کیا۔ "
                    f"{age_phrase}، حال ہی میں آپ نے جو دیکھا اس کی بہترین تفصیل کیا ہے؟"
                )
            else:
                # keep original prompt (already english)
                pass

            options = localized_item.get("response_options")
            if isinstance(options, list):
                localized_options = []
                for opt in options:
                    if not isinstance(opt, dict):
                        localized_options.append(opt)
                        continue
                    localized_opt = dict(opt)
                    if "label" in localized_opt:
                        localized_opt["label"] = _t(
                            localized_opt.get("label"), language
                        )
                    localized_options.append(localized_opt)
                localized_item["response_options"] = localized_options

            trigger = localized_item.get("trigger")
            if isinstance(trigger, dict):
                localized_trigger = dict(trigger)
                if "reason" in localized_trigger:
                    localized_trigger["reason"] = _t(
                        localized_trigger.get("reason"), language
                    )
                localized_item["trigger"] = localized_trigger

            localized_follow_ups.append(localized_item)
        result["follow_ups"] = localized_follow_ups

    proactive = result.get("proactive_clarifications")
    if isinstance(proactive, list):
        localized_proactive = []
        for item in proactive:
            if not isinstance(item, dict):
                localized_proactive.append(item)
                continue
            localized_item = dict(item)
            if "reason" in localized_item:
                reason_text = item.get("reason", "")
                if (
                    language == "ur"
                    and isinstance(reason_text, str)
                    and "domain has no scored answer yet" in reason_text
                ):
                    domain = item.get("domain")
                    localized_domain = DOMAIN_UR.get(domain, domain)
                    localized_item["reason"] = (
                        f"{localized_domain} شعبے میں ابھی کوئی نمبر شدہ جواب نہیں ہے، "
                        "اس لیے یہ تشخیص میں حصہ نہیں ڈال سکتا۔"
                    )
                else:
                    localized_item["reason"] = _t(reason_text, language)
            localized_proactive.append(localized_item)
        result["proactive_clarifications"] = localized_proactive

    if isinstance(result.get("domain_coverage"), dict):
        if language == "ur":
            result["domain_labels"] = {
                key: ALL_DOMAIN_UR.get(key, key)
                for key in result["domain_coverage"]
            }
        else:
            result["domain_labels"] = {
                key: key for key in result["domain_coverage"]
            }

    if "rules_notice" in result:
        result["rules_notice"] = _t(result.get("rules_notice"), language)

    if "domain_groups" in result and isinstance(result["domain_groups"], list):
        if language == "ur":
            result["domain_group_labels"] = {
                g: MAIN_DOMAIN_UR.get(g, g) for g in result["domain_groups"]
            }
        else:
            result["domain_group_labels"] = {
                g: g for g in result["domain_groups"]
            }

    return result


def localize_assessment_result(data: Any, language: str) -> Any:
    language = _lang(language)
    if not isinstance(data, dict):
        return data

    result = dict(data)
    _add_meta(result, language)

    age = result.get("age")
    if isinstance(age, dict):
        localized_age = dict(age)
        if "age_group" in localized_age:
            localized_age["age_group_label"] = _age_group_label(
                localized_age.get("age_group"), language
            )
        result["age"] = localized_age

    if "concern_level" in result:
        level = result.get("concern_level")
        if language == "ur":
            result["concern_level_label"] = CONCERN_LEVEL_UR.get(
                level, level
            )
        else:
            result["concern_level_label"] = level

    if isinstance(result.get("warnings"), list):
        result["warnings"] = [_t(w, language) for w in result["warnings"]]

    if "disclaimer" in result:
        result["disclaimer"] = _t(result.get("disclaimer"), language)

    if result.get("guidance") is not None:
        result["guidance"] = localize_guidance(result.get("guidance"), language)

    for key in ("domains", "main_domains", "domain_coverage"):
        value = result.get(key)
        if isinstance(value, dict):
            if language == "ur":
                result["domain_labels"] = {
                    k: ALL_DOMAIN_UR.get(k, MAIN_DOMAIN_UR.get(k, k))
                    for k in value
                }
            else:
                result["domain_labels"] = {k: k for k in value}

    return result


def localize_assessment_details(data: Any, language: str) -> Any:
    language = _lang(language)
    if not isinstance(data, dict):
        return data

    result = dict(data)
    _add_meta(result, language)

    age = result.get("age_at_assessment")
    if isinstance(age, dict):
        localized_age = dict(age)
        if "age_group" in localized_age:
            localized_age["age_group_label"] = _age_group_label(
                localized_age.get("age_group"), language
            )
        result["age_at_assessment"] = localized_age

    if "concern" in result and isinstance(result.get("concern"), dict):
        concern = dict(result["concern"])
        level = concern.get("level")
        if language == "ur":
            concern["level_label"] = CONCERN_LEVEL_UR.get(level, level)
        else:
            concern["level_label"] = level
        result["concern"] = concern

    if isinstance(result.get("warnings"), list):
        result["warnings"] = [_t(w, language) for w in result["warnings"]]

    if result.get("guidance") is not None:
        result["guidance"] = localize_guidance(result.get("guidance"), language)

    if result.get("age_based_activities") is not None:
        # age_based_activities is an age_guidance dict
        localized = dict(result["age_based_activities"])
        if "age_group" in localized:
            localized["age_group"] = _age_group_label(
                localized.get("age_group"), language
            )
        if isinstance(localized.get("activities"), dict):
            localized["activities"] = {
                key: _t(value, language)
                for key, value in localized["activities"].items()
            }
        if "disclaimer" in localized:
            localized["disclaimer"] = _t(localized.get("disclaimer"), language)
        result["age_based_activities"] = localized

    if "medical_disclaimer" in result and isinstance(
        result.get("medical_disclaimer"), str
    ):
        result["medical_disclaimer"] = _t(
            result.get("medical_disclaimer"), language
        )

    for key in ("domain_results", "domains"):
        value = result.get(key)
        if isinstance(value, dict):
            if language == "ur":
                result["domain_labels"] = {
                    k: ALL_DOMAIN_UR.get(k, MAIN_DOMAIN_UR.get(k, k))
                    for k in value
                }
            else:
                result["domain_labels"] = {k: k for k in value}

    return result


def localize_history_row(row: Any, language: str) -> Any:
    language = _lang(language)
    if not isinstance(row, dict):
        return row

    result = dict(row)
    _add_meta(result, language)

    if "age_group" in result:
        result["age_group_label"] = _age_group_label(
            result.get("age_group"), language
        )

    if "concern_level" in result:
        level = result.get("concern_level")
        if language == "ur":
            result["concern_level_label"] = CONCERN_LEVEL_UR.get(level, level)
        else:
            result["concern_level_label"] = level

    if result.get("guidance") is not None:
        result["guidance"] = localize_guidance(result.get("guidance"), language)

    if "disclaimer" in result:
        result["disclaimer"] = _t(result.get("disclaimer"), language)

    metadata = result.get("assessment_metadata")
    if isinstance(metadata, dict):
        localized_metadata = dict(metadata)
        if isinstance(localized_metadata.get("warnings"), list):
            localized_metadata["warnings"] = [
                _t(w, language) for w in localized_metadata["warnings"]
            ]
        result["assessment_metadata"] = localized_metadata

    if isinstance(result.get("warnings"), list):
        result["warnings"] = [_t(w, language) for w in result["warnings"]]

    for key in ("domains", "main_domains"):
        value = result.get(key)
        if isinstance(value, dict):
            if language == "ur":
                result.setdefault(
                    "domain_labels",
                    {
                        k: ALL_DOMAIN_UR.get(k, MAIN_DOMAIN_UR.get(k, k))
                        for k in value
                    },
                )
            else:
                result.setdefault("domain_labels", {k: k for k in value})

    return result


def localize_age_result(data: Any, language: str) -> Any:
    language = _lang(language)
    if not isinstance(data, dict):
        return data

    result = dict(data)
    _add_meta(result, language)

    if "age_group" in result:
        result["age_group_label"] = _age_group_label(
            result.get("age_group"), language
        )

    return result
