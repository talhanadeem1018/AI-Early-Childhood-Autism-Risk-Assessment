"""Deterministic (offline) chatbot provider.

Produces a genuinely useful, non-diagnostic Module 1 reply without any network
call. It reuses the same explanation tables and home-activity dataset the rest
of the app uses, so the wording and links are identical to the trusted backend
content. ``response_source`` is always ``"deterministic"`` so the UI can label
it as a non-AI fallback.
"""

from __future__ import annotations

from typing import Any

from app.modules.chatbot import activities as activities_module
from app.modules.chatbot import explanations
from app.modules.chatbot.app_guidance import app_navigation_reply
from app.modules.chatbot.language import normalise_language
from app.modules.chatbot.parent_guidance import everyday_guidance, practical_request
from app.modules.chatbot.providers.base import ChatbotProvider
from app.modules.chatbot.providers.recorded_answers import recorded_reply
from app.modules.chatbot.providers import conversation

_GREETING_WORDS = ("hello", "hi", "salam", "assalam", "hey", "start")
_ACTIVITY_WORDS = ("activity", "activities", "play", "game", "home", "sargarmi", "khail")
_REPORT_WORDS = ("report", "pdf", "download", "natija")
_COMPARE_WORDS = ("compare", "comparison", "previous", "before", "change", "improve")
_DOMAIN_WORDS = ("domain", "communication", "social", "cognitive", "motor", "behaviour", "behavior")

# Short replies that only make sense relative to the previous assistant question.
_AFFIRMATIVE = frozenset(
    {
        "yes",
        "yeah",
        "yep",
        "ok",
        "okay",
        "sure",
        "please",
        "haan",
        "haanji",
        "han",
        "ji",
        "ji haan",
        "karo",
        "kardo",
        "chahiye",
        "theek",
        "theek hai",
        "sahi",
        " sahi hai",
    }
)
_NEGATIVE = frozenset(
    {
        "no",
        "nope",
        "nahi",
        "nahin",
        "na",
        "not",
        "skip",
        "chhoro",
        "rehne do",
        "nahi chahiye",
        "shukriya",
        "thank you",
    }
)


def _normalise_short(text: str) -> str:
    return " ".join((text or "").strip().lower().split())


def _is_affirmative(text: str) -> bool:
    return _normalise_short(text) in _AFFIRMATIVE


def _is_negative(text: str) -> bool:
    return _normalise_short(text) in _NEGATIVE


def _pending_intent(pending: str) -> str:
    low = (pending or "").lower()
    if any(w in low for w in ("prepare", "review", "professional", "specialist", "doctor", "tayari", "mahir")):
        return "prepare"
    if any(w in low for w in ("activit", "play", "sargarmi", "khail", "game")):
        return "activities"
    if any(w in low for w in ("questionnaire", "answer", "swal", "sawal")):
        return "questionnaire"
    if any(w in low for w in ("domain", "communication", "social", "cognitive", "motor")):
        return "domain"
    if any(w in low for w in ("compare", "comparison", "previous")):
        return "compare"
    return "activities"


def _base(language: str, reply: str) -> dict[str, Any]:
    return {
        "reply": reply,
        "language": language,
        "message_type": "assistant_reply",
        "follow_up_question": None,
        "recommended_activity_ids": [],
        "recommended_activities": [],
        "referenced_assessment_ids": [],
        "safety_notice": None,
        "response_source": "deterministic",
    }


def _activity_cards(age_months: int | None, domain: str | None, language: str,
                    *, all_matches: bool = False) -> list[dict[str, Any]]:
    cards = []
    limit = len(activities_module.load_activities()) if all_matches else None
    for item in activities_module.recommend_activities(age_months, domain, limit=limit, require_age_match=True):
        cards.append(
            {
                "activity_id": item["activity_id"],
                "title": item["title"],
                "purpose": item["objective"] or item["description"],
                "domain": item["domain"],
                "instructions": item["instructions"],
                "materials": item["materials"],
                "duration_minutes": item["duration_minutes"],
                "safety_guidance": item["safety_guidance"],
                "link": item["link"],
                "non_therapy_notice": item["non_therapy_notice"],
            }
        )
    return cards


def _follow_up_question(age_months: int | None, level: str | None, language: str) -> str | None:
    if level == "insufficient_information":
        return explanations._pick(
            {
                "en": "Would you like tips on answering the questionnaire so a concern level can be calculated?",
                "ur": "کیا آپ سوالنامہ بھرنے کے بارے میں رہنمائی چاہتے ہیں تاکہ تشویش کی سطح معلوم ہو سکے؟",
                "roman_ur": "Kya aap questionnaire bharne ke baare mein rehnumai chahte hain taake tashweesh ki level nikal sake?",
            },
            language,
        )
    if level == "high":
        return explanations._pick(
            {
                "en": "Would you like me to suggest how to prepare for a professional developmental review?",
                "ur": "کیا آپ ماہرین کے ترقیاتی جائزے کی تیاری کے بارے میں جاننا چاہتے ہیں؟",
                "roman_ur": "Kya aap professionals ke developmental review ki tayari ke baare mein janna chahte hain?",
            },
            language,
        )
    return explanations._pick(
        {
            "en": "Would you like age-appropriate home activities for your child?",
            "ur": "کیا آپ اپنے بچے کی عمر کے مطابق گھریلو سرگرمیاں چاہتے ہیں؟",
            "roman_ur": "Kya aap apne bachay ki age ke mutabiq ghar ki activities chahte hain?",
        },
        language,
    )


class DeterministicProvider(ChatbotProvider):
    source = "deterministic"

    def reply(
        self,
        message: str,
        context: dict[str, Any],
        child_id: str,
        language: str,
    ) -> dict[str, Any]:
        lang = normalise_language(language)
        text = conversation.normalise(message)
        latest = context.get("latest_assessment") or {}
        if latest and isinstance(latest, dict):
            concern = latest.get("concern") if isinstance(latest.get("concern"), dict) else {}
            level = latest.get("concern_level") or concern.get("level")
            percentage = (
                latest.get("concern_percentage")
                if latest.get("concern_percentage") is not None
                else concern.get("percentage")
            )
            latest = {
                **latest,
                "concern_level": level,
                "concern_percentage": percentage,
                "domain_results": (
                    latest.get("domain_results")
                    or latest.get("main_domains")
                    or latest.get("domains")
                    or {}
                ),
            }
        else:
            level = None
            latest = {}
        age_months = context.get("current_age_months")
        referenced = []
        if latest.get("assessment_id"):
            referenced.append(latest["assessment_id"])

        response = _base(lang, "")

        if not conversation._safety(text):
            navigation = app_navigation_reply(text, lang)
            if navigation:
                response.update(
                    reply=navigation,
                    referenced_assessment_ids=referenced,
                    _topic={"kind": "app_navigation"},
                )
                return response
            if practical_request(text) and not any(word in text for word in ("activit", "sargarmi", "سرگرمی")):
                guidance = everyday_guidance(text, lang)
                if guidance:
                    response.update(guidance)
                    return response

        turn = conversation.contextual_reply(message, text, context, latest, lang, _activity_cards)
        if turn is not None:
            response.update(turn)
            response["safety_notice"] = explanations.disclaimer(lang)
            return response

        # Resolve short replies (yes/no/okay/haan/ji/Urdu) against the pending
        # assistant question instead of repeating the assessment explanation.
        history = context.get("conversation_history") or []
        pending = (context.get("pending_follow_up") or "").strip()
        if pending and _is_affirmative(text):
            intent = _pending_intent(pending)
            if intent == "prepare":
                response["reply"] = self._prepare_reply(lang)
            elif intent == "questionnaire":
                response["reply"] = self._questionnaire_reply(lang)
            elif intent == "domain":
                response["reply"] = self._domain_reply(latest, lang)
            elif intent == "compare":
                response["reply"] = self._compare(context, lang)
            else:
                prior = next((m.get("topic") or {} for m in reversed(history) if m.get("role") == "assistant"), {})
                cards = _activity_cards(age_months, prior.get("domain"), lang)
                response["recommended_activities"] = cards
                response["recommended_activity_ids"] = [c["activity_id"] for c in cards]
                if cards:
                    response["_topic"] = {"kind": "activity", "domain": prior.get("domain"),
                                          "activity_id": cards[0]["activity_id"]}
                response["reply"] = explanations._pick(
                    {
                        "en": "Here are age-appropriate home activities from the approved dataset:",
                        "ur": "منظور شدہ ڈیٹا سے عمر کے مطابق گھریلو سرگرمیاں:",
                        "roman_ur": "Manzoor shuda dataset se age ke mutabiq ghar ki activities:",
                    },
                    lang,
                )
            response["referenced_assessment_ids"] = referenced
            response["safety_notice"] = explanations.safety_notice(lang)
            return response

        if pending and _is_negative(text):
            response["reply"] = explanations._pick(
                {
                    "en": "No problem. I can explain your child's results, suggest home activities, or compare assessments. What would you like?",
                    "ur": "کوئی بات نہیں۔ میں آپ کے بچے کے نتائج سمجھا سکتا ہوں، گھریلو سرگرمیاں تجویز کر سکتا ہوں یا موازنہ کر سکتا ہوں۔ آپ کیا چاہتے ہیں؟",
                    "roman_ur": "Koi baat nahi. Main aap ke bachay ke natije samjha sakta hoon, ghar ki activities suggest kar sakta hoon ya comparison kar sakta hoon. Aap kya chahte hain?",
                },
                lang,
            )
            response["referenced_assessment_ids"] = referenced
            response["safety_notice"] = explanations.disclaimer(lang)
            return response

        domains = tuple(dict.fromkeys(
            domain for alias, domain in explanations.DOMAIN_ALIASES.items() if alias in text
        ))
        direct = recorded_reply(text, context, latest) if lang == "en" else None
        if direct is not None and not (domains and "score" in text):
            response["reply"] = direct
            response["_topic"] = {"kind": "concerns" if "concerns" in text else "record", "query": text,
                                  "assessment_id": latest.get("assessment_id")}
            response["safety_notice"] = explanations.disclaimer(lang)
            if "previous assessment" in text:
                history_rows = context.get("assessment_history") or []
                if len(history_rows) > 1 and history_rows[1].get("id"):
                    response["referenced_assessment_ids"] = [history_rows[1]["id"]]
            elif latest and not any(term in text for term in ("name", "how old", "current age", "how many", "pdf", "report")):
                response["referenced_assessment_ids"] = referenced
            return response

        if any(word in text for word in _REPORT_WORDS):
            response["reply"] = explanations._pick(
                {
                    "en": (
                        "Your assessment report is a private PDF you generate from the "
                        "assessment result screen using the 'Official PDF Report' button. "
                        "The report is stored privately and is never sent to any external "
                        "AI service. I can explain what is inside it, but I cannot open or "
                        "transmit the file itself."
                    ),
                    "ur": (
                        "آپ کی رپورٹ ایک نجی PDF ہے جو آپ اسیسمنٹ کے نتیجے کے صفحے سے "
                        "'Official PDF Report' بٹن سے بنا سکتے ہیں۔ یہ نجی طور پر محفوظ "
                        "ہوتی ہے اور کسی بیرونی اے آئی سروس کو نہیں بھیجی جاتی۔"
                    ),
                    "roman_ur": (
                        "Aap ki report ek private PDF hai jo aap assessment result screen se "
                        "'Official PDF Report' button se bana sakte hain. Yeh privately store "
                        "hoti hai aur kisi external AI service ko nahi bheji jati."
                    ),
                },
                lang,
            )
            response["referenced_assessment_ids"] = referenced
            response["safety_notice"] = explanations.disclaimer(lang)
            return response

        if any(word in text for word in _COMPARE_WORDS):
            response["reply"] = self._compare(context, lang)
            response["referenced_assessment_ids"] = referenced
            response["safety_notice"] = explanations.disclaimer(lang)
            return response

        if any(word in text for word in _ACTIVITY_WORDS):
            cards = _activity_cards(age_months, domains[0] if domains else None, lang)
            response["recommended_activities"] = cards
            response["recommended_activity_ids"] = [c["activity_id"] for c in cards]
            response["_topic"] = {"kind": "activity", "domain": domains[0] if domains else None,
                                  "activity_id": cards[0]["activity_id"] if cards else None}
            response["reply"] = explanations._pick(
                {
                    "en": "Here are age-appropriate home activities from the approved dataset:",
                    "ur": "منظور شدہ ڈیٹا سے عمر کے مطابق گھریلو سرگرمیاں:",
                    "roman_ur": "Manzoor shuda dataset se age ke mutabiq ghar ki activities:",
                },
                lang,
            )
            response["follow_up_question"] = None
            if not cards:
                response["reply"] = explanations._pick({
                    "en": "I could not match an approved activity to this child's age and request.",
                    "ur": "اس عمر اور درخواست کے مطابق کوئی سرگرمی دستیاب نہیں۔",
                    "roman_ur": "Is umar aur darkhwast ke mutabiq koi activity dastiyab nahi.",
                }, lang)
            response["safety_notice"] = explanations.safety_notice(lang)
            return response

        if any(word in text for word in _DOMAIN_WORDS):
            response["reply"] = self._domain_reply(latest, lang, domains)
            response["_topic"] = {"kind": "domain", "domain": domains[0] if len(domains) == 1 else None,
                                  "assessment_id": latest.get("assessment_id")}
            if len(domains) == 1 and age_months is not None:
                label = explanations.explain_domain(domains[0], lang)["label"]
                response["follow_up_question"] = explanations._pick({
                    "en": f"Would you like a {label.lower()} activity for a child of {age_months} months?",
                    "ur": f"کیا آپ {age_months} ماہ کے بچے کے لیے {label} کی سرگرمی چاہتے ہیں؟",
                    "roman_ur": f"Kya aap {age_months} maheenay ke bachay ke liye {label} ki activity chahte hain?",
                }, lang)
            response["referenced_assessment_ids"] = referenced
            response["safety_notice"] = explanations.disclaimer(lang)
            return response

        if text in _GREETING_WORDS:
            response["reply"] = explanations._pick(
                {
                    "en": "Hello! I am the GrowSteps AI Assistant. I can explain your child's assessment results, suggest home activities and answer Module 1 questions.",
                    "ur": "سلام! میں GrowSteps AI Assistant ہوں۔ میں آپ کے بچے کے نتائج سمجھا سکتا ہوں، گھریلو سرگرمیاں تجویز کر سکتا ہوں اور سوالات کے جواب دے سکتا ہوں۔",
                    "roman_ur": "Salam! Main GrowSteps AI Assistant hoon. Main aap ke bachay ke natije samjha sakta hoon, ghar ki activities suggest kar sakta hoon aur sawal jawab de sakta hoon.",
                },
                lang,
            )
            if history:
                response["reply"] = explanations._pick({
                    "en": "What would you like to talk about today?",
                    "ur": "آج آپ کس بارے میں بات کرنا چاہتے ہیں؟",
                    "roman_ur": "Aaj aap kis baare mein baat karna chahte hain?",
                }, lang)
            response["safety_notice"] = explanations.disclaimer(lang)
            return response

        asks_about_results = text in ("how is my child", "how is my child doing") or any(
            word in text for word in ("result", "assess", "نتیج", "اسیسمنٹ")
        )
        if not asks_about_results or practical_request(text):
            guidance = everyday_guidance(text, lang)
            if guidance:
                response.update(guidance)
                return response
            response["reply"] = explanations._pick({
                "en": "Could you tell me what you’ve noticed or what you’d like to try at home? A recent example would help.",
                "ur": "آپ نے کیا دیکھا، یا گھر پر کیا آزمانا چاہتے ہیں؟ کوئی حالیہ مثال بتا دیں تو مدد ملے گی۔",
                "roman_ur": "Aap ne kya dekha, ya ghar par kya try karna chahte hain? Koi haal ki misaal bata dein.",
            }, lang)
            response["safety_notice"] = explanations.disclaimer(lang)
            return response
        response["_topic"] = {"kind": "assessment", "assessment_id": latest.get("assessment_id")}
        # Default: explain the latest concern result, but never repeat the
        # previous assistant message verbatim.
        reply = self._concern_reply(latest, lang)
        last_assistant = next(
            (m.get("content") for m in reversed(history) if m.get("role") == "assistant"),
            None,
        )
        if last_assistant and reply.strip() == str(last_assistant).strip():
            reply = explanations._pick(
                {
                    "en": "I can also explain a specific developmental domain, suggest home activities, or compare this assessment with a previous one. Which would you like?",
                    "ur": "میں کسی خاص ترقیاتی شعبے کی وضاحت کر سکتا ہوں، گھریلو سرگرمیاں تجویز کر سکتا ہوں یا اس اسیسمنٹ کا پچھلے سے موازنہ کر سکتا ہوں۔ آپ کیا چاہتے ہیں؟",
                    "roman_ur": "Main kisi khaas developmental domain ki wazahat kar sakta hoon, ghar ki activities suggest kar sakta hoon ya is assessment ka pichle se muqabla kar sakta hoon. Aap kya chahte hain?",
                },
                lang,
            )
        response["reply"] = reply
        response["referenced_assessment_ids"] = referenced
        response["follow_up_question"] = _follow_up_question(age_months, level, lang)
        response["safety_notice"] = explanations.disclaimer(lang)
        return response

    # ------------------------------------------------------------------
    def _prepare_reply(self, lang: str) -> str:
        return explanations._pick(
            {
                "en": (
                    "To prepare for a professional developmental review: "
                    "1) Write down the specific behaviors you have noticed and when they happen. "
                    "2) Note your child's strengths and what they enjoy. "
                    "3) Bring the assessment summary and any questions. "
                    "4) Mention any family history or concerns. "
                    "5) Ask the specialist what to observe at home before the visit."
                ),
                "ur": (
                    "ماہرین کے ترقیاتی جائزے کی تیاری کے لیے: "
                    "۱) جو رویے آپ نے دیکھے ہیں اور کب ہوئے، لکھ لیں۔ "
                    "۲) بچے کی خوبیوں اور پسندیدہ چیزوں کو نوٹ کریں۔ "
                    "۳) اسیسمنٹ کا خلاصہ اور اپنے سوالات ساتھ لائیں۔ "
                    "۴) خاندانی تاریخ یا تشویشیں بتائیں۔ "
                    "۵) ماہر سے پوچھیں کہ ملاقات سے پہلے گھر پر کیا مشاہدہ کریں۔"
                ),
                "roman_ur": (
                    "Professionals ke developmental review ki tayari ke liye: "
                    "1) Jo behaviors aap ne dekhe aur kab hue, likh lein. "
                    "2) Bachay ki khoobiyon aur pasandeeda cheezon ko note karein. "
                    "3) Assessment ka khulasa aur apne sawalat saath layein. "
                    "4) Family history ya tashweeshein batayein. "
                    "5) Mahir se poochein ke mulaqat se pehle ghar par kya observe karein."
                ),
            },
            lang,
        )

    def _questionnaire_reply(self, lang: str) -> str:
        return explanations._pick(
            {
                "en": (
                    "To answer the questionnaire more reliably: choose Usually, Sometimes or Rarely "
                    "based on what you have actually seen over the last month, rather than Not Sure. "
                    "If you are unsure, observe your child during a few daily routines first, then answer."
                ),
                "ur": (
                    "سوالنامہ زیادہ درست بھرنے کے لیے: گزشتہ مہینے میں جو آپ نے واقعی دیکھا ہو، "
                    "Usually، Sometimes یا Rarely منتخب کریں، Not Sure نہیں۔ اگر یقین نہ ہو تو "
                    "چند روز معمول کی سرگرمیوں میں بچے کو دیکھ کر جواب دیں۔"
                ),
                "roman_ur": (
                    "Questionnaire zyada durust bharne ke liye: pichle mahine mein jo aap ne waqai dekha ho, "
                    "Usually, Sometimes ya Rarely choose karein, Not Sure nahi. Agar yaqeen na ho to "
                    "chand din rozmarra ki activities mein bachay ko dekh kar jawab dein."
                ),
            },
            lang,
        )

    # ------------------------------------------------------------------
    def _concern_reply(self, latest: dict[str, Any], lang: str) -> str:
        if not latest:
            return explanations._pick(
                {
                    "en": "There is no completed assessment for this child yet. Complete the questionnaire and I can explain the result here.",
                    "ur": "اس بچے کی ابھی تک کوئی مکمل اسیسمنٹ نہیں ہے۔ سوالنامہ مکمل کریں اور میں نتیجہ یہاں سمجھا دوں گا۔",
                    "roman_ur": "Is bachay ki abhi tak koi mukammal assessment nahi hai. Questionnaire mukammal karein aur main natija yahan samjha doonga.",
                },
                lang,
            )
        if not latest.get("concern_level"):
            return explanations._pick({
                "en": "The concern level was not recorded for this assessment.",
                "ur": "اس اسیسمنٹ میں تشویش کی سطح درج نہیں ہے۔",
                "roman_ur": "Is assessment mein tashweesh ki satah darj nahi hai.",
            }, lang)
        info = explanations.explain_concern(latest.get("concern_level"), lang)
        parts = [info["label"] + ".", info["explanation"]]
        if latest.get("concern_percentage") is not None:
            parts.append(
                explanations._pick(
                    {
                        "en": f"Recorded concern index: {latest['concern_percentage']}%.",
                        "ur": f"درج شدہ تشویش کا تناسب: {latest['concern_percentage']}%۔",
                        "roman_ur": f"Recorded tashweesh index: {latest['concern_percentage']}%.",
                    },
                    lang,
                )
            )
        parts.append(" ".join(info["next_steps"]))
        return " ".join(parts)

    def _domain_reply(self, latest: dict[str, Any], lang: str, domains: tuple = ()) -> str:
        domain_results = latest.get("domain_results") or {}
        lines = []
        for domain in domains or explanations.DOMAIN_ORDER:
            info = explanations.explain_domain(domain, lang)
            if info is None:
                continue
            recorded = domain_results.get(domain)
            if not isinstance(recorded, dict):
                status = explanations._pick(
                    {
                        "en": "no information recorded",
                        "ur": "کوئی معلومات درج نہیں",
                        "roman_ur": "koi maloomat recorded nahi",
                    },
                    lang,
                )
            else:
                pct = recorded.get("concern_percentage")
                status = (
                    explanations._pick(
                        {
                            "en": f"{pct}% concern",
                            "ur": f"{pct}% تشویش",
                            "roman_ur": f"{pct}% tashweesh",
                        },
                        lang,
                    )
                    if pct is not None
                    else explanations._pick(
                        {
                            "en": "no scored information",
                            "ur": "کوئی اسکور شدہ معلومات نہیں",
                            "roman_ur": "koi scored maloomat nahi",
                        },
                        lang,
                    )
                )
            lines.append(f"{info['label']}: {status}. {info['covers']}")
        return "\n".join(lines)

    def _compare(self, context: dict[str, Any], lang: str) -> str:
        history = context.get("assessment_history") or []
        if len(history) < 2:
            return explanations._pick(
                {
                    "en": "A comparison needs at least two completed assessments. Only one (or none) is available so far.",
                    "ur": "موازنے کے لیے کم از کم دو مکمل اسیسمنٹس درکار ہیں۔ ابھی صرف ایک یا کوئی نہیں موجود۔",
                    "roman_ur": "Comparison ke liye kam az kam do mukammal assessments chahiye. Abhi sirf ek ya koi nahi maujood.",
                },
                lang,
            )
        latest, previous = history[0], history[1]
        def result_line(row):
            values = [row.get("concern_level")]
            if row.get("concern_percentage") is not None:
                values.append(f"{row['concern_percentage']}%")
            if row.get("total_months") is not None:
                values.append(f"{row['total_months']}m")
            return ", ".join(str(v) for v in values if v) or explanations._pick(
                {"en": "result unavailable", "ur": "نتیجہ دستیاب نہیں", "roman_ur": "natija dastiyab nahi"}, lang
            )

        parts = [
            explanations._pick(
                {
                    "en": "Comparing the two most recent completed assessments (differences in age band, eligible questions and coverage can affect scores):",
                    "ur": "دو تازہ ترین مکمل اسیسمنٹس کا موازنہ (عمر، سوالات اور کوریج کے فرق سے اسکور متاثر ہو سکتا ہے):",
                    "roman_ur": "Do tazah tarin mukammal assessments ka muqabla (age, sawalon aur coverage ke farq se score mutasir ho sakta hai):",
                },
                lang,
            ),
            f"- {explanations._pick({'en': 'Latest', 'ur': 'تازہ ترین', 'roman_ur': 'Latest'}, lang)}: "
            f"{result_line(latest)}",
            f"- {explanations._pick({'en': 'Previous', 'ur': 'پچھلی', 'roman_ur': 'Previous'}, lang)}: "
            f"{result_line(previous)}",
            explanations._pick(
                {
                    "en": "Score differences alone do not indicate clinical improvement or deterioration; only a qualified professional can interpret change.",
                    "ur": "صرف اسکور کے فرق سے طبی بہتری یا خرابی کا مطلب نہیں نکلتا؛ تبدیلی کی تشریح صرف ماہر کر سکتا ہے۔",
                    "roman_ur": "Sirf score ke farq se clinical behtari ya kharabi ka matlab nahi nikalta; tabdeeli ki tashreeh sirf mahir kar sakta hai.",
                },
                lang,
            ),
        ]
        return "\n".join(parts)
