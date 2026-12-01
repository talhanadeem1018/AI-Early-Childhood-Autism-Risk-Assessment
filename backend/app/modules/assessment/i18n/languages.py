"""Language registry and metadata for Module 1."""

from typing import Any

DEFAULT_LANGUAGE = "en"

LANGUAGE_METADATA: dict[str, dict[str, Any]] = {
    "en": {
        "code": "en",
        "name": "English",
        "native_name": "English",
        "direction": "ltr",
        "rtl": False,
    },
    "ur": {
        "code": "ur",
        "name": "Urdu",
        "native_name": "اردو",
        "direction": "rtl",
        "rtl": True,
    },
}

SUPPORTED_LANGUAGES = tuple(LANGUAGE_METADATA.keys())


def is_supported_language(language: str | None) -> bool:
    if language is None:
        return False
    return str(language).lower() in LANGUAGE_METADATA


def normalize_language(language: str | None) -> str:
    if language is None or str(language).strip() == "":
        return DEFAULT_LANGUAGE
    code = str(language).strip().lower()
    if code not in LANGUAGE_METADATA:
        raise ValueError(
            f"Unsupported language '{language}'. Supported languages: "
            f"{', '.join(SUPPORTED_LANGUAGES)}."
        )
    return code


def language_metadata(language: str | None) -> dict[str, Any]:
    code = normalize_language(language)
    return dict(LANGUAGE_METADATA[code])


def is_rtl(language: str | None) -> bool:
    return bool(language_metadata(language)["rtl"])
