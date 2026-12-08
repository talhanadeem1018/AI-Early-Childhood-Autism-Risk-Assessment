"""Navigation help grounded in the current Flutter screens."""

import re

from app.modules.chatbot.explanations import _pick
from app.modules.chatbot.parent_guidance import practical_request

_NAVIGATION = re.compile(
    r"\b(?:where|how do i|how can i|how to|which screen|can the app|where can i)\b"
    r"|kahan|kaise|kaisay|کہاں|کیسے"
)

_FEATURES = (
    (r"\b(?:pdf|report)\b|رپورٹ", {
        "en": "Open a completed assessment result and select Official PDF Report. GrowSteps chat cannot open or share the PDF for you.",
        "ur": "مکمل اسیسمنٹ کا نتیجہ کھولیں اور Official PDF Report منتخب کریں۔ GrowSteps چیٹ آپ کے لیے پی ڈی ایف کھول یا شیئر نہیں کر سکتی۔",
        "roman_ur": "Mukammal assessment ka natija kholein aur Official PDF Report select karein. GrowSteps chat aap ke liye PDF khol ya share nahi kar sakti.",
    }),
    (r"\b(?:switch|change|select)\b.*\b(?:child|profile)\b|bach.*badal|بچہ.*بدل|بچے.*منتخب", {
        "en": "In Settings, tap Switch Child and select a profile. Open GrowSteps for that profile to continue its separate chat.",
        "ur": "Settings میں Switch Child دبائیں اور بچے کا پروفائل منتخب کریں۔ اس بچے کی الگ گفتگو کے لیے GrowSteps کھولیں۔",
        "roman_ur": "Settings mein Switch Child dabayein aur profile select karein. Us bachay ki alag chat ke liye GrowSteps kholein.",
    }),
    (r"\b(?:assessment|questionnaire|draft)\b|اسیسمنٹ|سوالنامہ", {
        "en": "Select the child and open the assessment from the dashboard. You can resume an active draft there or complete the questionnaire to see a screening result.",
        "ur": "بچہ منتخب کریں اور ڈیش بورڈ سے اسیسمنٹ کھولیں۔ وہاں جاری ڈرافٹ دوبارہ کھولیں یا اسکریننگ کا نتیجہ دیکھنے کے لیے سوالنامہ مکمل کریں۔",
        "roman_ur": "Bacha select karein aur dashboard se assessment kholein. Wahan active draft resume karein ya screening ka natija dekhne ke liye questionnaire mukammal karein.",
    }),
)


def app_navigation_reply(text, language):
    if practical_request(text) or not _NAVIGATION.search(text):
        return None
    for pattern, replies in _FEATURES:
        if re.search(pattern, text):
            return _pick(replies, language)
    if re.search(r"\b(?:app|growsteps|screen|button|menu|settings)\b|ایپ|سکرین", text):
        return _pick({
            "en": "I can guide you to assessment drafts and results, PDF reports, or the Switch Child control. Which would help?",
            "ur": "میں اسیسمنٹ کے ڈرافٹ اور نتائج، پی ڈی ایف رپورٹ یا Switch Child کے بارے میں بتا سکتا ہوں۔ آپ کو کس چیز میں مدد چاہیے؟",
            "roman_ur": "Main assessment draft aur natije, PDF report ya Switch Child ke baare mein bata sakta hoon. Kis cheez mein madad chahiye?",
        }, language)
    return None
