"""Versioned opt-in for external chatbot processing."""

from datetime import datetime
import logging

from app.modules.children.service import get_parent_supabase_client

logger = logging.getLogger(__name__)

GEMINI_CONSENT_VERSION = "1.0"
GEMINI_CONSENT_NOTICE = (
    "Optional: allow GrowSteps to send a reduced version of your developmental "
    "question and recent conversation, a broad age band, and developmental "
    "topics to Google Gemini. Names, records, exact scores, and original "
    "messages stay in GrowSteps. You can turn this off at any time."
)
GEMINI_CONSENT_NOTICE_UR = (
    "اختیاری: GrowSteps کو اجازت دیں کہ وہ نشوونما سے متعلق آپ کے سوال اور حالیہ گفتگو "
    "کا محدود متن، عمر کا عمومی گروپ اور نشوونما کے موضوعات Google Gemini کو بھیجے۔ "
    "نام، ریکارڈ، اصل اسکور اور اصل پیغامات GrowSteps میں رہتے ہیں۔ آپ کسی بھی وقت اجازت واپس لے سکتے ہیں۔"
)


def read_gemini_consent(client, parent_id):
    result = (
        client.table("parent_consents")
        .select("general_consent,accepted_at,withdrawn_at,gemini_consent_at,gemini_consent_version")
        .eq("parent_id", parent_id)
        .limit(1)
        .execute()
    )
    return result.data[0] if result.data else {}


def general_consent_active(row):
    return (
        row.get("general_consent") is True
        and bool(row.get("accepted_at"))
        and row.get("withdrawn_at") is None
    )


def gemini_consent_active(row):
    if not general_consent_active(row) or row.get("gemini_consent_version") != GEMINI_CONSENT_VERSION:
        return False
    try:
        accepted = datetime.fromisoformat(row["accepted_at"])
        opted_in = datetime.fromisoformat(row["gemini_consent_at"])
        return opted_in >= accepted
    except (KeyError, TypeError, ValueError):
        return False


def has_gemini_consent(access_token, parent_id):
    try:
        client = get_parent_supabase_client(access_token)
        return gemini_consent_active(read_gemini_consent(client, parent_id))
    except Exception:
        # A missing migration or unavailable consent store must fail closed.
        logger.warning("Gemini consent lookup failed")
        return False
