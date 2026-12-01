"""Language handling for the Module 1 chatbot.

The chatbot must answer in the language the parent used: English, Urdu
(Arabic script) or Roman Urdu (Urdu written with Latin letters). Detection is
deliberately deterministic and offline - no model call is needed to decide the
reply language, so the behaviour is testable and free.
"""

from __future__ import annotations

import re
from typing import Final

ENGLISH: Final[str] = "en"
URDU: Final[str] = "ur"
ROMAN_URDU: Final[str] = "roman_ur"

SUPPORTED_LANGUAGES: Final[tuple[str, ...]] = (ENGLISH, URDU, ROMAN_URDU)

# Arabic/Urdu script block.
_URDU_SCRIPT = re.compile(r"[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]")

# Words that are distinctive of Roman Urdu and rarely appear in English.
_ROMAN_URDU_MARKERS: Final[frozenset[str]] = frozenset(
    {
        "aap",
        "ap",
        "aapka",
        "aapki",
        "apna",
        "bacha",
        "bachay",
        "bachche",
        "bacche",
        "bache",
        "kya",
        "kyaa",
        "kia",
        "kaise",
        "kaisay",
        "kaisi",
        "kyun",
        "kyu",
        "kab",
        "kahan",
        "hai",
        "hain",
        "he",
        "nahi",
        "nahin",
        "hai.",
        "krna",
        "karna",
        "kro",
        "karo",
        "batao",
        "bataye",
        "bata",
        "mujhe",
        "mujhay",
        "mera",
        "meri",
        "hamara",
        "uska",
        "uski",
        "acha",
        "achha",
        "theek",
        "thik",
        "bohat",
        "bohot",
        "zada",
        "zyada",
        "madad",
        "samajh",
        "report",
        "natija",
        "natija",
        "natije",
        "hawala",
        "tashweesh",
        "pareshani",
        "khilona",
        "khail",
        "sargarmi",
        "batana",
        "chahta",
        "chahti",
        "sakta",
        "sakti",
        "hoga",
        "hogi",
        "hota",
        "hoti",
        "wala",
        "wali",
    }
)

_WORD = re.compile(r"[a-z']+")


def normalise_language(value: str | None) -> str:
    """Map any accepted language spelling onto a supported code."""

    if not value:
        return ENGLISH

    cleaned = value.strip().lower().replace("-", "_").replace(" ", "_")

    if cleaned in ("ur", "urdu", "ur_pk", "urpk"):
        return URDU
    if cleaned in (
        "roman_ur",
        "roman_urdu",
        "roman",
        "urdu_roman",
        "hinglish",
        "ur_latn",
    ):
        return ROMAN_URDU
    return ENGLISH


def detect_language(text: str | None) -> str:
    """Return ``en``, ``ur`` or ``roman_ur`` for the supplied message."""

    if not text or not text.strip():
        return ENGLISH

    if _URDU_SCRIPT.search(text):
        return URDU

    lowered = text.lower()
    words = set(_WORD.findall(lowered))

    if words & _ROMAN_URDU_MARKERS:
        return ROMAN_URDU

    return ENGLISH


def is_rtl(language: str) -> bool:
    """True when the reply must be rendered right-to-left."""

    return normalise_language(language) == URDU
