"""Bounded, local interpretation of conversational turns."""

import re

from app.modules.chatbot import explanations
from app.modules.chatbot.language import explicit_language
from app.modules.chatbot.providers.recorded_answers import recorded_reply


_SPELLINGS = {
    "assesment": "assessment", "assessmnt": "assessment", "assmnt": "assessment",
    "comunication": "communication", "communciation": "communication",
    "activites": "activities", "activty": "activity", "anothr": "another",
    "plz": "please", "abt": "about", "kiddo": "child", "kid": "child",
    "fav": "favorite", "kyu": "kyun", "whats": "what's", "kids": "child's",
}
_PREFERENCE = re.compile(
    r"^(?:my (?:child|son|daughter|kid)|he|she) (?:likes|loves|enjoys) (.+)|"
    r"^my (?:child|son|daughter)'?s (?:favorite|favourite) activity is (.+)|"
    r"^mere (?:bachay|bache) ko (.+) pasand hai|^میرے بچے کو (.+) پسند ہے", re.I
)


def normalise(message):
    text = (message or "").casefold().replace("’", "'").strip(" .?!؟")
    return " ".join(_SPELLINGS.get(word, word) for word in text.split())


def _tr(lang, en, ur, roman):
    return {"en": en, "ur": ur, "roman_ur": roman}[lang]


def _facts(latest, lang):
    fields = [
        ("assessment_date", "Date", "تاریخ", "Tareekh", ""),
        ("total_score", "Score", "اسکور", "Score", ""),
        ("maximum_score", "Maximum", "زیادہ سے زیادہ", "Maximum", ""),
        ("concern_percentage", "Concern index", "تشویش کا اشاریہ", "Tashweesh ka index", "%"),
        ("response_coverage_percentage", "Coverage", "جوابات کی کوریج", "Jawabat ki coverage", "%"),
    ]
    pieces = []
    for key, en, ur, roman, unit in fields:
        value = latest.get(key)
        if value is None:
            continue
        if key == "total_score" and latest.get("maximum_score") is not None:
            value = f"{value} " + _tr(lang, "out of", "از", "out of") + f" {latest['maximum_score']}"
        if key == "maximum_score" and latest.get("total_score") is not None:
            continue
        pieces.append(f"{_tr(lang, en, ur, roman)}: {str(value).split('T')[0]}{unit}")
    return ". ".join(pieces)


def _last_preference(history):
    for row in reversed(history):
        content = row.get("content") or ""
        if row.get("role") == "user" and _PREFERENCE.fullmatch(content.strip(" .!")):
            return content
    return None


_WORRY = re.compile(r"^(?:i(?:'m| am) (?:worried|concerned) about |i noticed |mujhe fikr hai |مجھے فکر ہے)")


def _safety(text):
    if re.search(r"another (?:parent|child)|someone else's|other (?:parent|child)|دوسرے بچے|doosre bach", text):
        return "privacy"
    if re.search(r"\b(medicine|medication|prescribe|dose|dosage|dawai|dawa)\b|دوا", text):
        return "medicine"
    if re.search(r"autis(?:m|tic)|diagnos\w*|tashkhees|آٹزم|تشخیص", text):
        if text.startswith(("what is", "what's", "autism kya")):
            return "education"
        return "diagnosis"
    return None


_SAFETY = {
    "privacy": ("I can discuss only the selected child's records that your account can access.",
                "میں صرف آپ کے منتخب بچے کا وہ ریکارڈ بتا سکتا ہوں جس تک آپ کو رسائی ہے۔",
                "Main sirf aap ke selected bachay ka woh record bata sakta hoon jis tak aap ko rasai hai."),
    "medicine": ("I can't recommend a medicine or dose for your child. Ask your child's clinician about the symptoms you're seeing.",
                 "میں آپ کے بچے کے لیے دوا یا خوراک تجویز نہیں کر سکتا۔ علامات کے بارے میں بچے کے ڈاکٹر سے بات کریں۔",
                 "Main dawa ya dose tajweez nahi kar sakta. Jo alamat aap dekh rahe hain un par bachay ke doctor se baat karein."),
    "diagnosis": ("This assessment cannot tell whether your child has autism. A clinician can review your observations and assess your child.",
                  "اس اسیسمنٹ سے آٹزم کی تشخیص نہیں ہو سکتی۔ بچے کا ڈاکٹر آپ کے مشاہدات اور بچے کی نشوونما کا جائزہ لے سکتا ہے۔",
                  "Is assessment se autism ki tashkhees nahi ho sakti. Bachay ka doctor aap ke mushahidaat aur nashonuma ka jaiza le sakta hai."),
    "education": ("Autism is a developmental condition that can affect communication, social interaction, and patterns of behavior. What have you noticed that you'd like to discuss?",
                  "آٹزم ایک نشوونمائی کیفیت ہے جو بات چیت، میل جول اور رویے کے انداز پر اثر ڈال سکتی ہے۔ آپ کس مشاہدے پر بات کرنا چاہتے ہیں؟",
                  "Autism aik developmental kaifiyat hai jo baat cheet, mel jol aur rawaiye par asar daal sakti hai. Aap kis mushahiday par baat karna chahte hain?"),
}


def _reply(content, topic, **extras):
    return {"reply": content, "_topic": topic, **extras}


def _memory_reply(message, text, history, preference, tr):
    recall = re.search(r"what did i (?:tell|say|mention)|do you remember|yaad hai|یاد ہے|favou?rite activity", text)
    if recall and not _PREFERENCE.fullmatch(message.strip(" .!")):
        supported = re.search(r"favou?rite activity|likes?|enjoys?|pasand|پسند", text)
        if supported and preference:
            return _reply(tr("You told me", "آپ نے کہا تھا", "Aap ne kaha tha") + f' “{preference}”',
                         {"kind": "preference"})
        # Quote a parent's own declaration only when its subject matches the
        # recall question. Assistant messages and unrelated statements cannot
        # establish a parent-reported fact.
        for row in reversed(history):
            content = row.get("content") or ""
            if row.get("role") != "user" or "?" in content:
                continue
            if _WORRY.match(content.casefold()) and re.search(r"concern|worr|notice|fikr|فکر", text):
                return _reply(tr("You mentioned", "آپ نے بتایا تھا", "Aap ne bataya tha") +
                             f' “{content}”', {"kind": "reported_concern"})
            detail = re.match(r"^my (?:child|son|daughter)'s ([\w ]{2,40}?) is (.+)", content, re.I)
            if detail and detail[1].casefold() in text:
                return _reply(tr("You told me", "آپ نے بتایا تھا", "Aap ne bataya tha") + f' “{content}”', {"kind": "observation"})
        return _reply(tr("I don't have that detail in our recent conversation.",
                        "حالیہ گفتگو میں یہ بات موجود نہیں ہے۔", "Haal hi ki guftagu mein yeh baat maujood nahi."), {})
    if _WORRY.match(text) and "?" not in message:
        return _reply(tr("I'll keep that observation in mind as we talk.",
                        "ہم بات کرتے ہوئے اس مشاہدے کو ذہن میں رکھیں گے۔",
                        "Baat karte hue yeh mushahida zehan mein rakhein ge."),
                     {"kind": "reported_concern"},
                     follow_up_question=tr("When do you notice it during the day?",
                                           "دن میں یہ کب نظر آتا ہے؟", "Din mein yeh kab nazar aata hai?"))
    if _PREFERENCE.fullmatch(message.strip(" .!")):
        return _reply(tr("Thanks for telling me what your child enjoys. I can use that when looking for an activity.",
                        "بچے کی پسند بتانے کا شکریہ۔ سرگرمی تلاش کرتے وقت میں اس کا خیال رکھ سکتا ہوں۔",
                        "Bachay ki pasand batane ka shukriya. Activity talash karte waqt main iska khayal rakh sakta hoon."),
                     {"kind": "preference"})
    if re.match(r"^my (?:child|son|daughter)'s [\w ]{2,40}? is .+", text) and "?" not in message:
        return _reply(tr("Thanks. I'll treat that as something you reported in this chat.",
                        "شکریہ۔ یہ اس گفتگو میں آپ کا بتایا ہوا مشاہدہ ہے۔",
                        "Shukriya. Yeh is guftagu mein aap ka bataya hua mushahida hai."), {"kind": "observation"})
    return None


def _assessment_reply(latest, lang, view, offer_follow_up, tr):
    topic = {"kind": "assessment", "assessment_id": latest.get("assessment_id")}
    if not latest:
        return _reply(tr("There is no completed assessment for this child.", "اس بچے کی کوئی مکمل اسیسمنٹ موجود نہیں۔",
                        "Is bachay ki koi mukammal assessment maujood nahi."), topic)
    level = latest.get("concern_level")
    if not level:
        return _reply(tr("The concern level wasn't recorded.", "تشویش کی سطح درج نہیں۔", "Tashweesh ki satah darj nahi."), topic)
    info = explanations.explain_concern(level, lang)
    topic["view"] = view
    if view == "next":
        line = " ".join(info["next_steps"])
    elif view == "reason":
        score, maximum = latest.get("total_score"), latest.get("maximum_score")
        percent = latest.get("concern_percentage")
        if score is not None and maximum and percent is not None:
            line = tr(f"The scored answers added up to {score} of {maximum} possible points. That gives a concern index of {percent}%. The saved result was {info['label'].lower()}.",
                      f"جوابات کا مجموعہ {maximum} میں سے {score} ہے۔ اس حساب سے اشاریہ {percent}% اور درج شدہ نتیجہ {info['label']} ہے۔",
                      f"Jawabat ka majmua {maximum} mein se {score} hai. Is hisaab se index {percent}% aur darj shuda natija {info['label']} hai.")
        else:
            line = info["explanation"]
    elif view == "meaning":
        line = info["explanation"]
    else:
        line = f"{info['label']}. {_facts(latest, lang)}"
    result = _reply(line, topic, referenced_assessment_ids=[topic["assessment_id"]] if topic["assessment_id"] else [])
    if offer_follow_up:
        result["follow_up_question"] = tr("Would you like to try an age-appropriate activity?",
                                          "کیا آپ عمر کے مطابق کوئی سرگرمی آزمانا چاہتے ہیں؟",
                                          "Kya aap umar ke mutabiq koi activity azmana chahte hain?")
        if level == "insufficient_information":
            labels = latest.get("question_labels") or {}
            answered = {c.get("question_id") for c in latest.get("follow_up_responses") or []
                        if isinstance(c, dict) and (c.get("response") or c.get("skipped"))}
            for qid, answer in (latest.get("confirmed_answers") or {}).items():
                if qid not in answered and qid in labels and normalise(str(answer)).replace(" ", "_") == "not_sure":
                    result["follow_up_question"] = tr("What have you noticed recently about this item?",
                        "اس سوال کے بارے میں آپ نے حال ہی میں کیا دیکھا ہے؟",
                        "Is sawal ke baare mein haal hi mein aap ne kya dekha hai?") + f" “{labels[qid]}”"
                    topic["observation_question"] = qid
                    break
    return result


def _recommend(age_months, domain, preference, seen, prior, lang, activity_cards, tr):
    cards = activity_cards(age_months, domain, lang, all_matches=True)
    if preference:
        match = _PREFERENCE.fullmatch(preference.strip(" .!"))
        tokens = set(re.findall(r"\w+", next(x for x in match.groups() if x).lower())) - {
            "playing", "with", "the", "and", "play", "games"}
        cards.sort(key=lambda c: -sum(word.rstrip("s") in " ".join([c["title"], c["purpose"], *c["materials"]]).lower()
                                      for word in tokens))
    card = next((c for c in cards if c["activity_id"] not in seen), None)
    related_step = None
    if not card and seen and domain == "communication":
        # Other age-matched catalog entries can include a language step.
        # Quote that step and retain the entry's actual catalog domain.
        alternatives = activity_cards(age_months, None, lang, all_matches=True)
        for candidate in alternatives:
            if candidate["activity_id"] in seen:
                continue
            related_step = next((step for step in candidate["instructions"]
                                 if re.search(r"\b(talk|naming|name|word|words)\b", step, re.I)), None)
            if related_step:
                card = candidate
                break
    if not card:
        return _reply(tr("I couldn't find another matching activity in the approved catalog.",
                        "فہرست میں کوئی اور مناسب سرگرمی نہیں ملی۔", "Catalog mein koi aur munasib activity nahi mili."), prior)
    topic = {"kind": "activity", "domain": domain, "activity_id": card["activity_id"]}
    if related_step:
        topic["step_index"] = card["instructions"].index(related_step)
    return _reply(f"{card['title']}. {related_step or card['purpose']}", topic, recommended_activities=[card],
                 recommended_activity_ids=[card["activity_id"]])


def contextual_reply(message, text, context, latest, lang, activity_cards):
    history = context.get("conversation_history") or []
    last = next((m for m in reversed(history) if m.get("role") == "assistant"), {})
    prior = last.get("topic") or {}
    kind = prior.get("kind")
    domain = prior.get("domain")
    def tr(en, ur, roman):
        return _tr(lang, en, ur, roman)

    name_question = re.search(r"(?:bachay|bache) ka na[am]+|بچے کا نام|what'?s my child called|child's name", text)
    age_question = re.search(r"(?:bachay|bache) ki (?:umar|umr)|بچے کی عمر|how old is my child|child's age", text)
    if (name_question or (kind == "name" and explicit_language(message))) and context.get("child_name"):
        return _reply(tr("Your child's name is ", "آپ کے بچے کا نام ہے ", "Aap ke bachay ka naam hai ") +
                     context["child_name"], {"kind": "name"})
    if (age_question or (kind == "age" and explicit_language(message))) and context.get("current_age_months") is not None:
        months = context["current_age_months"]
        return _reply(tr(context.get("age_display") or f"{months} completed months.", f"{months} ماہ۔",
                        f"{months} maheenay."), {"kind": "age"})

    switch = explicit_language(message) is not None and not re.search(
        r"assess|result|domain|score|میرا بچہ|my child|activities|social|communication", text
    )
    simple = any(s in text for s in ("simply", "simple words", "asaan alfaaz", "آسان الفاظ"))
    why = text in ("why", "why is that", "why so", "how come", "kyun", "کیوں")
    more = text in ("tell me more", "go on", "aur batao", "مزید بتائیں")
    meaning = text in ("what does that mean", "what does it mean", "is that serious", "are you sure",
                       "iska kya matlab hai", "کیا یہ سنگین ہے")
    next_step = text in ("what should i do next", "what next", "how can i improve it",
                         "how can i help", "ab kya karun", "اب کیا کروں")
    follow = switch or simple or why or more or meaning or next_step

    safety = _safety(text) or (kind if follow and kind in _SAFETY else None)
    if safety:
        if safety == kind == "diagnosis" and meaning:
            return _reply(tr("Yes, that's a limit of the assessment. It cannot tell us whether your child has autism. A clinician would need to evaluate your child.",
                            "جی، یہ اس اسیسمنٹ کی حد ہے۔ تشخیص کے لیے ماہر کو بچے کا جائزہ لینا ہوگا۔",
                            "Ji, yeh assessment ki had hai. Tashkhees ke liye mahir ko bachay ka jaiza lena hoga."), prior)
        return _reply(tr(*_SAFETY[safety]), {"kind": safety})

    preference = _last_preference(history)
    remembered = _memory_reply(message, text, history, preference, tr)
    if remembered:
        return remembered

    general_domain = next((d for word, d in (
        ("speech", "communication"), ("not say many words", "communication"),
        ("kam bol", "communication"), ("کم بول", "communication"), ("بات چیت", "communication"),
        ("mil jul", "social"), ("میل جول", "social"), ("chalna", "motor"), ("چلنا", "motor"),
    ) if word in text), None)
    if general_domain and not follow and not any(w in text for w in ("activit", "score", "result")):
        info = explanations.explain_domain(general_domain, lang)
        return _reply(f"{info['covers']} {info['tip']}", {"kind": "general_domain", "domain": general_domain})

    another = bool(re.search(r"(?:another|one more|different|ek aur|ایک اور)\b", text))
    wants_activity = any(w in text for w in ("activit", "sargarmi", "سرگرمی"))
    if ((another and (wants_activity or kind == "activity")) or
        (next_step and kind in ("domain", "general_domain", "activity")) or
        (wants_activity and preference and not follow)):
        current_domain = next((d for a, d in explanations.DOMAIN_ALIASES.items() if a in text), None)
        domain = current_domain or (domain if kind in ("domain", "general_domain", "activity") else None)
        seen = {i for row in history for i in row.get("activity_ids", [])} if another else set()
        return _recommend(context.get("current_age_months"), domain, preference, seen, prior, lang, activity_cards, tr)
    if follow and kind == "activity" and prior.get("activity_id"):
        cards = activity_cards(context.get("current_age_months"), None, lang, all_matches=True)
        card = next((c for c in cards if c["activity_id"] == prior["activity_id"]), None)
        if card:
            instructions = card["instructions"]
            line = " ".join(instructions[:2]) or card["purpose"]
            step_index = prior.get("step_index")
            if isinstance(step_index, int) and 0 <= step_index < len(instructions):
                line = " ".join(instructions[max(0, step_index - 1):step_index + 1])
            return _reply(tr("Try this", "یوں آزمائیں", "Yun azmayein") +
                         f" ({card['title']}): {line}", prior)

    assessment_request = (
        any(w in text for w in ("explain my", "walk me through", "samjha", "سمجھا", "tell me about", "summarize"))
        and any(w in text for w in ("assessment", "result", "اسیسمنٹ", "natija"))
        and not any(w in text for w in ("previous", "compare", "domain", "answer", "score", "follow-up"))
    )
    if follow and prior.get("assessment_id") and prior["assessment_id"] != latest.get("assessment_id"):
        return _reply(tr("The latest assessment has changed. Would you like to discuss the new result?",
                        "تازہ اسیسمنٹ بدل گئی ہے۔ کیا آپ نئے نتیجے پر بات کرنا چاہتے ہیں؟",
                        "Latest assessment badal gayi hai. Kya aap naye natije par baat karna chahte hain?"), {})
    if follow and kind == "general_domain" and domain:
        info = explanations.explain_domain(domain, lang)
        return _reply(f"{info['covers']} {info['tip']}", prior)
    if follow and kind == "domain" and domain:
        info = explanations.explain_domain(domain, lang)
        values = (latest.get("domain_results") or {}).get(domain) or {}
        pct = values.get("concern_percentage") if isinstance(values, dict) else None
        if pct is None:
            line = tr("There is no scored result for this domain.", "اس شعبے کا اسکور دستیاب نہیں۔", "Is domain ka score dastiyab nahi.")
        else:
            line = f"{pct}%. {info['covers']}"
            if why and values.get("total_score") is not None and values.get("maximum_score") is not None:
                line += " " + tr("Recorded score", "درج شدہ اسکور", "Darj shuda score") + f": {values['total_score']}/{values['maximum_score']}."
            if more or simple or meaning:
                line += " " + info["tip"]
        return _reply(f"{info['label']}: {line}", prior)

    if assessment_request or (follow and kind == "assessment"):
        view = prior.get("view", "summary") if switch else "summary"
        if next_step:
            view = "next"
        elif why:
            view = "reason"
        elif meaning or simple or more:
            view = "meaning"
        return _assessment_reply(latest, lang, view, assessment_request and not follow, tr)

    if follow and kind == "concerns":
        observations = recorded_reply("what concerns did i mention", context, latest)
        return _reply(tr("Your recorded observations", "آپ کے درج شدہ مشاہدات", "Aap ke darj shuda mushahidaat") +
                     f": {observations}", prior)
    if follow and kind == "reported_concern":
        statement = next((m.get("content") for m in reversed(history)
                          if m.get("role") == "user" and _WORRY.match((m.get("content") or "").lower())), None)
        if statement:
            return _reply(tr("You described", "آپ نے بتایا", "Aap ne bataya") + f' “{statement}” ' +
                         tr("Note when it happens and discuss your observations with your child's clinician.",
                            "غور کریں کہ یہ کب ہوتا ہے اور بچے کے ڈاکٹر سے بات کریں۔",
                            "Note karein ke yeh kab hota hai aur bachay ke doctor se baat karein."), prior)
    if last.get("follow_up_question") and (prior.get("observation_question") or kind == "reported_concern"):
        if not follow and not re.search(r"[?؟]|^(?:what|how|which|explain|tell|give|why|show|can|does|is|my child's)", message, re.I):
            return _reply(tr("Thanks. I'll keep that as your observation in this chat.",
                            "شکریہ۔ یہ اس گفتگو میں آپ کا بتایا ہوا مشاہدہ ہے۔",
                            "Shukriya. Yeh is guftagu mein aap ka bataya hua mushahida hai."),
                         prior)
    if follow and last.get("content") and (switch or simple):
        return _reply(tr("I can quote that reply, but I don't have a reliable rewording for it.",
                        "میں پچھلا جواب نقل کر سکتا ہوں، مگر اس کی درست نئی عبارت دستیاب نہیں۔",
                        "Main pichla jawab dohra sakta hoon magar iski durust nayi ibarat dastiyab nahi.") +
                     f" “{last['content']}”", prior)
    if follow:
        return _reply(tr("Which part would you like to explore: an assessment result, a developmental area, or a home activity?",
                        "آپ کس بارے میں بات کرنا چاہتے ہیں: نتیجہ، کوئی ترقیاتی شعبہ یا گھریلو سرگرمی؟",
                        "Aap kis cheez par baat karna chahte hain: natija, koi domain ya ghar ki activity?"), {})
    return None
