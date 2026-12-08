"""Short, practical fallback replies for common developmental questions."""

import re

from app.modules.chatbot.explanations import _pick

_PRACTICAL_REQUEST = re.compile(
    r"\b(?:how (?:can|could|do|should) (?:i|we) (?:help|support|encourage|teach|"
    r"improve|handle|manage|play)|what (?:can|could|should) (?:i|we) (?:do|try)|"
    r"what (?:milestones|should i expect)|ideas for|tips for|help with|kaise (?:madad|khel)|"
    r"kaisay madad|kya kar(?:un|oon|en))\b|کیسے مدد|کیا کروں|کیا کریں"
)
_EXPLICIT_RESULT = re.compile(
    r"\b(?:scores?|percentages?|questionnaire|pdf|reports?|previous assessments?|"
    r"compare\b.*\b(?:assessments?|results?)|"
    r"natij\w*)\b|اسکور|سوالنامہ|نتیجہ|نتائج|رپورٹ"
)


def practical_request(text):
    return bool(_PRACTICAL_REQUEST.search(text) and not _EXPLICIT_RESULT.search(text))


_TIPS = (
    (r"\b(?:communication|speech|words?|talk\w*|speak\w*|bol\w*|alfaaz)\b|بات چیت|بول|الفاظ",
     "communication", {
         "en": ("Try naming what your child is looking at or holding, then pause and give them time to respond. A look, a point, or a sound is a good turn to build on.",
                "How does your child usually let you know what they want?"),
         "ur": ("بچہ جس چیز کو دیکھ رہا ہو یا ہاتھ میں پکڑے ہو، اس کا نام لیں۔ پھر رک کر اسے جواب دینے کا وقت دیں۔ وہ دیکھے، اشارہ کرے یا آواز نکالے تو اسی سے بات آگے بڑھائیں۔",
                "آپ کا بچہ عام طور پر کیسے بتاتا ہے کہ اسے کیا چاہیے؟"),
         "roman_ur": ("Bacha jis cheez ko dekh raha ho ya pakray hue ho, us ka naam bolein. Phir thora rukain. Woh dekhe, ishara kare ya awaaz nikale to usi se baat aage barhayein.",
                      "Aap ka bacha aam tor par kaise batata hai ke usay kya chahiye?"),
     }),
    (r"\b(?:sharing|share|taking turns|turn.taking|social|mil jul|baari|bari)\b|باری|میل جول",
     "social", {
         "en": ("Start with a toy your child already likes. Take one short turn, say “my turn,” then hand it back and say “your turn.” Keep it playful and stop if it gets frustrating.",
                "Which toy or game does your child enjoy playing with you?"),
         "ur": ("بچے کے پسندیدہ کھلونے سے شروع کریں۔ تھوڑی دیر کھیل کر کہیں «میری باری»، پھر کھلونا واپس دیتے ہوئے کہیں «آپ کی باری»۔ اگر بچہ اکتا جائے تو رک جائیں۔",
                "آپ کا بچہ آپ کے ساتھ کس کھلونے سے کھیلنا پسند کرتا ہے؟"),
         "roman_ur": ("Bachay ke pasandida khilonay se shuru karein. Thori dair khel kar bolein ‘meri baari’, phir khilona wapas de kar bolein ‘aap ki baari’. Agar bacha tang ho jaye to ruk jayein.",
                      "Aap ka bacha aap ke saath kis khilonay se khelna pasand karta hai?"),
     }),
    (r"\b(?:transitions?|bedtime|tantrums?|cries|crying|upset|screen time|gussa|shor|sona)\b|غصہ|رونا|سونا|شور",
     "behavioral", {
         "en": ("Changes can be hard for both of you. Give a short heads-up, then tell your child what comes next. Use the same simple words each time and stay close while they settle.",
                "Which part is usually hardest: stopping, waiting, or starting the next thing?"),
         "ur": ("کام بدلنا آپ دونوں کے لیے مشکل ہو سکتا ہے۔ بچے کو تھوڑا پہلے بتا دیں کہ اب کیا ہوگا۔ ہر بار وہی آسان الفاظ کہیں اور بچے کے پرسکون ہونے تک پاس رہیں۔",
                "بچے کو زیادہ مشکل کب ہوتی ہے: رکنے، انتظار کرنے یا نیا کام شروع کرنے میں؟"),
         "roman_ur": ("Kaam badalna aap dono ke liye mushkil ho sakta hai. Bachay ko thora pehle bata dein ke ab kya hoga. Har baar wohi asaan alfaaz bolein aur jab tak bacha shaant ho, paas rahain.",
                      "Mushkil kab hoti hai: rukne mein, intezar karne mein, ya agla kaam shuru karne mein?"),
     }),
)


def everyday_guidance(text, language):
    for pattern, domain, translations in _TIPS:
        if re.search(pattern, text):
            reply, question = _pick(translations, language)
            return {"reply": reply, "follow_up_question": question,
                    "_topic": {"kind": "guidance", "domain": domain}}
    return None
