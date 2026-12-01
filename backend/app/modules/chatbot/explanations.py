"""Deterministic Module 1 explanations.

All wording the chatbot can show a parent without an AI model lives here. The
content mirrors the rules already enforced by
``app.modules.assessment.guidance`` and makes no clinical claim: a concern level
is a monitoring signal, never a diagnosis.

Three languages are supported: English (``en``), Urdu script (``ur``) and Roman
Urdu (``roman_ur``).
"""

from __future__ import annotations

from typing import Any, Final

from app.modules.chatbot.language import ENGLISH, ROMAN_URDU, URDU, normalise_language

# ---------------------------------------------------------------------------
# Shared notices
# ---------------------------------------------------------------------------

_DISCLAIMER: Final[dict[str, str]] = {
    ENGLISH: (
        "This is a non-diagnostic developmental monitoring tool. It cannot "
        "confirm or rule out autism or any other condition. Only a qualified "
        "professional can make a clinical diagnosis."
    ),
    URDU: (
        "\u06cc\u06c1 \u0627\u06cc\u06a9 \u063a\u06cc\u0631 \u062a\u0634\u062e\u06cc\u0635\u06cc "
        "\u0646\u0634\u0648\u0646\u0645\u0627 \u0646\u06af\u0631\u0627\u0646\u06cc \u0627\u0648\u0632\u0627\u0631 "
        "\u06c1\u06d2\u06d4 \u06cc\u06c1 \u0627\u0648\u0679\u0632\u0645 \u06cc\u0627 \u06a9\u0633\u06cc "
        "\u062f\u06cc\u06af\u0631 \u0639\u0627\u0631\u0636\u06d2 \u06a9\u06cc \u062a\u0635\u062f\u06cc\u0642 "
        "\u06cc\u0627 \u0631\u062f \u0646\u06c1\u06cc\u06ba \u06a9\u0631 \u0633\u06a9\u062a\u0627\u06d4 "
        "\u0637\u0628\u06cc \u062a\u0634\u062e\u06cc\u0635 \u0635\u0631\u0641 \u0627\u06c1\u0644 "
        "\u062f\u0631\u062c\u0627\u0628\u0646\u062f\u06c1 \u0645\u0627\u06c1\u0631 \u06c1\u06cc "
        "\u06a9\u0631 \u0633\u06a9\u062a\u0627 \u06c1\u06d2\u06d4"
    ),
    ROMAN_URDU: (
        "Yeh ek non-diagnostic developmental monitoring tool hai. Yeh autism ya "
        "kisi aur condition ki tasdeeq ya rad nahi kar sakta. Clinical diagnosis "
        "sirf qualified professional hi kar sakta hai."
    ),
}

_SAFETY: Final[dict[str, str]] = {
    ENGLISH: (
        "If you are worried about your child's development, or if your child "
        "loses skills they once had, please speak to a pediatrician or a "
        "developmental specialist. Seek urgent help if there is any loss of "
        "speech, hearing, or movement."
    ),
    URDU: (
        "\u0627\u06af\u0631 \u0622\u067e \u06a9\u0648 \u0628\u0686\u06d2 \u06a9\u06cc "
        "\u0646\u0634\u0648\u0646\u0645\u0627 \u06a9\u06d2 \u0628\u0627\u0631\u06d2 \u0645\u06cc\u06ba "
        "\u0641\u06a9\u0631 \u06c1\u06d2\u060c \u06cc\u0627 \u0628\u0686\u06c1 \u067e\u06c1\u0644\u06d2 "
        "\u0633\u06d2 \u0645\u0648\u062c\u0648\u062f \u0645\u06c1\u0627\u0631\u062a\u06cc\u06ba "
        "\u06a9\u06be\u0648 \u0631\u06c1\u0627 \u06c1\u06d2\u060c \u062a\u0648 \u0628\u0631\u0627\u06c1 "
        "\u06a9\u0631\u0645 \u0637\u0628\u06cc \u0645\u0627\u06c1\u0631 \u0633\u06d2 \u0631\u0627\u0628\u0637\u06c1 "
        "\u06a9\u0631\u06cc\u06ba\u06d4 \u06af\u0641\u062a\u06af\u0648\u060c \u0633\u0646\u0646\u06d2 \u06cc\u0627 "
        "\u0686\u0644\u0646\u06d2 \u06a9\u06cc \u0635\u0644\u0627\u062d\u06cc\u062a \u0645\u06cc\u06ba "
        "\u06a9\u0648\u0626\u06cc \u0628\u06be\u06cc \u06a9\u0645\u06cc \u06c1\u0648 \u062a\u0648 \u0641\u0648\u0631\u06cc "
        "\u0637\u0628\u06cc \u0645\u062f\u062f \u0644\u06cc\u06ba\u06d4"
    ),
    ROMAN_URDU: (
        "Agar aap ko bachay ki development ke baare mein fikar hai, ya bachay "
        "ne pehle ki koi skill kho di hai, to pediatrician ya developmental "
        "specialist se baat karein. Bolne, sunne ya chalne ki salahiyat mein "
        "koi kami ho to foran medical help lein."
    ),
}
# ---------------------------------------------------------------------------
# Concern levels
# ---------------------------------------------------------------------------

CONCERN_EXPLANATIONS: Final[dict[str, dict[str, dict[str, Any]]]] = {
    "low": {
        "en": {
            "label": "Low concern",
            "explanation": (
                "Under the current Module 1 scoring rules, the answers you gave "
                "showed fewer developmental concerns than the moderate and high "
                "thresholds."
            ),
            "next_steps": [
                "Keep doing everyday talking, playing and reading together.",
                "Re-assess at the next age band so changes are picked up early.",
                "Raise any specific worry with your pediatrician at the next visit.",
            ],
        },
        "ur": {
            "label": "کم تشویش",
            "explanation": (
                "موجودہ اسکورنگ قواعد کے مطابق آپ کے جوابات میں معتدل اور زیادہ "
                "تشویش کی حد سے کم نشانات ظاہر ہوئے ہیں۔"
            ),
            "next_steps": [
                "روزمرہ بات چیت، کھیل اور کتابیں پڑھنا جاری رکھیں۔",
                "اگلی عمر کے مرحلے پر دوبارہ اسیسمنٹ کریں تاکہ تبدیلیاں بروقت معلوم ہوں۔",
                "اگلی ملاقات پر اپنی کوئی بھی مخصوص تشویش طبیب کو بتائیں۔",
            ],
        },
        "roman_ur": {
            "label": "Kam tashweesh",
            "explanation": (
                "Mojooda Module 1 scoring rules ke mutabiq aap ke jawabon mein "
                "moderate aur high threshold se kam developmental concerns "
                "dikhe hain."
            ),
            "next_steps": [
                "Roz ki baat cheet, khel aur kitabein parhna jari rakhein.",
                "Agli age band par dobara assessment karein taake tabdeeliyan waqt par pata chalein.",
                "Agli visit par apni koi khaas fikar pediatrician ko batayein.",
            ],
        },
    },
    "moderate": {
        "en": {
            "label": "Moderate concern",
            "explanation": (
                "Under the current Module 1 scoring rules, the answers you gave "
                "showed some developmental concerns. This is a signal to look "
                "closer, not a diagnosis."
            ),
            "next_steps": [
                "Note which skills your child finds difficult during daily routines.",
                "Try the age-appropriate home activities suggested in this chat.",
                "Book a developmental review with your pediatrician.",
            ],
        },
        "ur": {
            "label": "معتدل تشویش",
            "explanation": (
                "موجودہ اسکورنگ قواعد کے مطابق آپ کے جوابات میں کچھ ترقیاتی "
                "تشویشات ظاہر ہوئی ہیں۔ یہ مزید توجہ کی علامت ہے، تشخیص نہیں۔"
            ),
            "next_steps": [
                "روزمرہ معمولات میں نوٹ کریں کہ بچے کو کون سی مہارتیں مشکل لگتی ہیں۔",
                "اسی چیٹ میں دی گئی عمر کے مطابق گھریلو سرگرمیاں آزمائیں۔",
                "طبیب کے ساتھ ترقیاتی جائزے کی ملاقات طے کریں۔",
            ],
        },
        "roman_ur": {
            "label": "Moderate tashweesh",
            "explanation": (
                "Mojooda Module 1 scoring rules ke mutabiq aap ke jawabon mein "
                "kuch developmental concerns nazar aaye hain. Yeh zyada tawajjo "
                "ka ishara hai, diagnosis nahi."
            ),
            "next_steps": [
                "Roz ke routines mein note karein ke bachay ko kaun si skills mushkil lagti hain.",
                "Isi chat mein di gayi age ke mutabiq ghar ki activities try karein.",
                "Pediatrician ke saath developmental review ki appointment lein.",
            ],
        },
    },
    "high": {
        "en": {
            "label": "High concern",
            "explanation": (
                "Under the current Module 1 scoring rules, the answers you gave "
                "showed more developmental concerns than the low and moderate "
                "thresholds. This means a professional review is recommended "
                "promptly; it is still not a diagnosis."
            ),
            "next_steps": [
                "Arrange a professional developmental evaluation without delay.",
                "Bring your assessment history and this summary to the appointment.",
                "Keep up warm, playful daily interaction while you wait.",
            ],
        },
        "ur": {
            "label": "زیادہ تشویش",
            "explanation": (
                "موجودہ اسکورنگ قواعد کے مطابق آپ کے جوابات میں کم اور معتدل حد سے "
                "زیادہ ترقیاتی تشویشات ظاہر ہوئی ہیں۔ اس کا مطلب ہے کہ جلد "
                "ماہرین کا جائزہ تجویز کیا جاتا ہے؛ یہ اب بھی تشخیص نہیں ہے۔"
            ),
            "next_steps": [
                "بغیر تاخیر ماہرین سے ترقیاتی جائزہ کروائیں۔",
                "ملاقات پر اپنی اسیسمنٹ کی تاریخ اور یہ خلاصہ ساتھ لے کر جائیں۔",
                "انتظار کے دوران روزانہ پیار بھرا کھیل اور بات چیت جاری رکھیں۔",
            ],
        },
        "roman_ur": {
            "label": "Zyada tashweesh",
            "explanation": (
                "Mojooda Module 1 scoring rules ke mutabiq aap ke jawabon mein low "
                "aur moderate threshold se zyada developmental concerns nazar "
                "aaye hain. Iska matlab hai ke professional review jaldi "
                "recommend kiya jata hai; yeh ab bhi diagnosis nahi hai."
            ),
            "next_steps": [
                "Bila taakhir professionals se developmental evaluation karwayein.",
                "Appointment par apni assessment history aur yeh summary saath lein.",
                "Intezar ke doran rozana pyar bhara khel aur baat cheet jari rakhein.",
            ],
        },
    },
    "insufficient_information": {
        "en": {
            "label": "Insufficient information",
            "explanation": (
                "Not enough answers could be scored to produce a concern level. "
                "This is not a low-concern result - it means the available "
                "information is incomplete."
            ),
            "next_steps": [
                "Answer Usually, Sometimes or Rarely instead of Not Sure where you can.",
                "Observe your child across daily routines and note recurring patterns.",
                "Discuss any persistent concern with your pediatrician.",
            ],
        },
        "ur": {
            "label": "ناکافی معلومات",
            "explanation": (
                "تشویش کی سطح معلوم کرنے کے لیے کافی جوابات اسکور نہیں ہو سکے۔ "
                "یہ کم تشویش کا نتیجہ نہیں ہے - مطلب یہ ہے کہ دستیاب معلومات "
                "ادھوری ہیں۔"
            ),
            "next_steps": [
                "جہاں ممکن ہو \"پتہ نہیں\" کی بجائے عموماً، کبھی کبھی یا شاذ و نادر منتخب کریں۔",
                "روزمرہ معمولات میں بچے کا مشاہدہ کریں اور بار بار دہرانے والے نمونے نوٹ کریں۔",
                "کسی بھی مستقل تشویش پر طبیب سے بات کریں۔",
            ],
        },
        "roman_ur": {
            "label": "Nakafi maloomat",
            "explanation": (
                "Concern level nikalne ke liye kafi jawabat score nahi ho sake. "
                "Yeh low concern ka natija nahi hai - matlab yeh hai ke "
                "dastyab maloomat adhoori hain."
            ),
            "next_steps": [
                "Jahan mumkin ho 'Not Sure' ki bajaye Usually, Sometimes ya Rarely select karein.",
                "Roz ke routines mein bachay ka mushahida karein aur baar baar repeat hone wale patterns note karein.",
                "Kisi bhi mustaqil tashweesh par pediatrician se baat karein.",
            ],
        },
    },
}
# ---------------------------------------------------------------------------
# Developmental domains
# ---------------------------------------------------------------------------

DOMAIN_EXPLANATIONS: Final[dict[str, dict[str, dict[str, str]]]] = {
    "communication": {
        "en": {
            "label": "Communication",
            "covers": (
                "Understanding language and expressing needs: sounds, gestures, "
                "pointing, words and sentences."
            ),
            "tip": "Narrate daily routines and pause to let your child respond.",
        },
        "ur": {
            "label": "ابلاغ (کمیونیکیشن)",
            "covers": (
                "زبان سمجھنا اور اپنی ضرورت بتانا: آوازیں، اشارے، انگلی سے "
                "اشارہ کرنا، الفاظ اور جملے۔"
            ),
            "tip": "روزمرہ کاموں کے دوران بچے سے بات کریں اور جواب دینے کا موقع دیں۔",
        },
        "roman_ur": {
            "label": "Communication",
            "covers": (
                "Zaban samajhna aur apni zaroorat batana: awazein, ishare, "
                "point karna, alfaz aur jumlay."
            ),
            "tip": "Roz ke kaam karte waqt bachay se baat karein aur jawab dene ka waqt dein.",
        },
    },
    "social": {
        "en": {
            "label": "Social interaction",
            "covers": (
                "Engaging with familiar people: eye contact, shared attention, "
                "turn-taking, imitation and showing interest in others."
            ),
            "tip": "Play simple turn-taking games such as peekaboo and rolling a ball.",
        },
        "ur": {
            "label": "سماجی میل جول",
            "covers": (
                "واقف لوگوں سے رابطہ: نظر ملانا، توجہ بانٹنا، باری باری کھیلنا، "
                "نقل کرنا اور دوسروں میں دلچسپی لینا۔"
            ),
            "tip": "باری باری کے سادہ کھیل کھیلیں، جیسے چھپکلی اور گیند پھیرنا۔",
        },
        "roman_ur": {
            "label": "Social interaction",
            "covers": (
                "Waqif logon se rabta: eye contact, tawajjo share karna, bari "
                "bari khelna, copy karna aur doosron mein dilchaspi."
            ),
            "tip": "Bari bari ke sada khel khelein, jaise peekaboo aur ball roll karna.",
        },
    },
    "cognitive": {
        "en": {
            "label": "Cognitive (learning and problem solving)",
            "covers": (
                "Exploring, understanding cause and effect, matching, sorting, "
                "and solving simple everyday problems."
            ),
            "tip": "Offer safe everyday objects to explore and describe what happens.",
        },
        "ur": {
            "label": "ذہنی نشوونما (سیکھنا اور مسئلہ حل کرنا)",
            "covers": (
                "دریافت کرنا، سبب اور نتیجہ سمجھنا، ملانا، چھانٹنا اور روزمرہ کے "
                "سادہ مسائل حل کرنا۔"
            ),
            "tip": "گھر کی محفوظ چیزیں دریافت کرنے دیں اور بتائیں کہ کیا ہو رہا ہے۔",
        },
        "roman_ur": {
            "label": "Cognitive (seekhna aur masla hal karna)",
            "covers": (
                "Discover karna, sabab aur natija samajhna, match karna, sort "
                "karna aur roz ke sada masail hal karna."
            ),
            "tip": "Ghar ki mehfooz cheezein discover karne dein aur batayein kya ho raha hai.",
        },
    },
    "motor": {
        "en": {
            "label": "Motor skills",
            "covers": (
                "Large movements such as sitting, crawling and walking, and "
                "small movements such as grasping, scribbling and self-feeding."
            ),
            "tip": "Provide supervised daily floor time and safe things to grasp.",
        },
        "ur": {
            "label": "حرکتی مہارتیں",
            "covers": (
                "بڑی حرکتیں جیسے بیٹھنا، رینگنا، چلنا، اور چھوٹی حرکتیں جیسے "
                "پکڑنا، لکھنا اور خود کھانا۔"
            ),
            "tip": "نگرانی میں روز فرش پر وقت دیں اور پکڑنے کے لیے محفوظ چیزیں دیں۔",
        },
        "roman_ur": {
            "label": "Motor skills",
            "covers": (
                "Bari harkatein jaise baithna, rengna, chalna, aur chhoti "
                "harkatein jaise pakarna, likhna aur khud khana."
            ),
            "tip": "Nigrani mein roz farsh par waqt dein aur pakarne ke liye mehfooz cheezein dein.",
        },
    },
    "behavioral": {
        "en": {
            "label": "Behaviour and regulation",
            "covers": (
                "Sleep, feeding, calming down, tolerating change and managing "
                "everyday frustration."
            ),
            "tip": "Keep routines predictable and respond calmly and consistently.",
        },
        "ur": {
            "label": "رویہ اور ضبط",
            "covers": (
                "نیند، خوراک، پرسکون ہونا، تبدیلی برداشت کرنا اور روزمرہ کی "
                "مایوسی سنبھالنا۔"
            ),
            "tip": "معمولات کو مستقل رکھیں اور پرسکون انداز میں یکساں ردعمل دیں۔",
        },
        "roman_ur": {
            "label": "Behaviour aur regulation",
            "covers": (
                "Neend, khurak, pursukoon hona, tabdeeli bardasht karna aur roz "
                "ki mayousi sambhalna."
            ),
            "tip": "Routines ko mustaqil rakhein aur pursukoon andaz mein ek jaisa jawab dein.",
        },
    },
}

# Order used when every domain has to be listed.
DOMAIN_ORDER: Final[tuple[str, ...]] = (
    "communication",
    "social",
    "cognitive",
    "motor",
    "behavioral",
)

# Human-readable domain names as they appear in stored assessment results.
DOMAIN_ALIASES: Final[dict[str, str]] = {
    "communication": "communication",
    "social": "social",
    "social_interaction": "social",
    "social interaction": "social",
    "cognitive": "cognitive",
    "motor": "motor",
    "motor_skills": "motor",
    "fine_motor": "motor",
    "gross_motor": "motor",
    "behavioral": "behavioral",
    "behavioural": "behavioral",
    "behavior": "behavioral",
    "behaviour": "behavioral",
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _pick(table: dict[str, Any], language: str) -> dict[str, Any]:
    """Return the entry for ``language`` with English as the fallback."""

    code = normalise_language(language)
    if code in table:
        return table[code]
    return table[ENGLISH]


def disclaimer(language: str) -> str:
    return _pick(_DISCLAIMER, language)


def safety_notice(language: str) -> str:
    return _pick(_SAFETY, language)


def explain_concern(level: str | None, language: str) -> dict[str, Any]:
    """Explain a concern level in the requested language."""

    key = (level or "").strip().lower()
    if key not in CONCERN_EXPLANATIONS:
        key = "insufficient_information"
    entry = _pick(CONCERN_EXPLANATIONS[key], language)
    return {
        "level": key,
        "label": entry["label"],
        "explanation": entry["explanation"],
        "next_steps": list(entry["next_steps"]),
    }


def canonical_domain(name: str | None) -> str | None:
    if not name:
        return None
    return DOMAIN_ALIASES.get(name.strip().lower())


def explain_domain(name: str, language: str) -> dict[str, str] | None:
    """Explain one developmental domain, or None when the name is unknown."""

    key = canonical_domain(name)
    if key is None:
        return None
    entry = _pick(DOMAIN_EXPLANATIONS[key], language)
    return {
        "domain": key,
        "label": entry["label"],
        "covers": entry["covers"],
        "tip": entry["tip"],
    }


def explain_all_domains(language: str) -> list[dict[str, str]]:
    return [
        explain_domain(domain, language)  # type: ignore[misc]
        for domain in DOMAIN_ORDER
    ]
