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
        "bolta",
        "bolti",
        "chalta",
        "khail",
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

_ROMAN_URDU_MARKERS = _ROMAN_URDU_MARKERS.union("""
aslam asslam assalam alikum alaikum alaykum
salam salaam walikum walaikum waleikum aoa
haal kese kaisy kesay kesa kesi
mujy muje mujhy apko apka apki
btao btay btain bataen
kardo krdo krna krta krti
smj smjh samjh samjhao
nai nhi ashary ishary isharay
shukria shukriya
""".split())

_WORD = re.compile(r"[a-z']+")

# Match requests ("in Urdu", "English mein"), not incidental language names.
_LANGUAGE_REQUEST = re.compile(
    r"(?:\b(?:in|into|to)\s+(roman\s+urdu|urdu|english)\b|"
    r"\b(roman\s+urdu|urdu|english)\s+(?:mein|main|me|please)\b|"
    r"(رومن اردو|اردو|انگریزی)\s+میں)", re.I
)


def explicit_language(text: str) -> str | None:
    match = _LANGUAGE_REQUEST.search(text)
    if match:
        target = next(group for group in match.groups() if group).lower()
        return {"رومن اردو": ROMAN_URDU, "اردو": URDU, "انگریزی": ENGLISH}.get(
            target, normalise_language(target)
        )
    return None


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

    requested = explicit_language(text)
    if requested:
        return requested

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
