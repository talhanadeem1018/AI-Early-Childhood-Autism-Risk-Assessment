"""Project a real child's turn onto a bounded, server-owned vocabulary."""

import re
import unicodedata

from app.modules.chatbot.explanations import canonical_domain

_TERM = re.compile(r"[^\W\d_]+")
_LINK_OR_ADDRESS = re.compile(r"\S*(?:@|://|www\.|\d)\S*", re.I)
_NEGATION = re.compile(r"\b(?:can't|won't)\b|(?<=\w)n't\b")
_NEGATION_EXPANSIONS = {"can't": "can not", "won't": "will not", "n't": " not"}
_WORDS = frozenset("""
 i my we our a an the this that it they he she his her them for with to and or but
 is are was were be do does did can could would should will have has had of in at
 on off away out inside up down from by as if when where why what which who how
 because while until instead not no yes only more less
 expect expected expecting help helps support supports encourage encourages
 compared based improves building build practice practise respond reacting
 meltdown meltdowns coping comfort reminder reminders leaving leave stopping
 switch switching gets getting feels feeling makes
 sometimes usually often always never still already since again before after
 during every all some little very much many few today yesterday morning evening
 help support practice try teach learn learning improve encourage understand tell
 say says said saying speak speaks speaking words word language talking talk
 sounds babble babbling repeat repeats repeating communication point points
 pointing gesture gestures ask asks answer responds respond response follow
 follows following directions listen listening hear hearing understand understands
 look looks looking eye contact smile smiles smiling laugh laughs play playing plays
 like likes liked enjoy enjoys enjoyed prefer prefers favourite favorite fun
 playful toy toys blocks book books reading read picture pictures song songs music
 game games turn turns taking sharing share pretend imitation imitate copies copy
 child children baby toddler preschool preschooler development developmental
 milestone milestones growth age young routine routines home room outside
 parent caregiver family siblings friend friends others people together alone
 social interaction attention focus cognitive motor movement behavior behaviour
 walk walks walking run running crawl crawling sit sitting stands stand standing
 jump jumping climb climbing reach reaching hold holding hands fingers draw drawing
 stack stacking match matching sorting count counting colors colours puzzle puzzles
 feeding eating food drinking sleep sleeping nap bedtime bath dressing diaper
 upset frustrated difficult difficulty cries cry crying calm tantrum tantrums
 sensitive sensitivity loud noise noisy quiet transitions transition change changes
 new busy crowded overwhelm overwhelmed comfort comfortable tired hungry
 lost losing stopped stop starts started used able cannot cant doesnt dont isn't
 nervous worried worry concern concerns noticed observation observations watch
 daily meals dinner breakfast playground playtime activities activity ideas
 example examples steps next easy simple different another short longer shorter
 minutes time screen screens tv tablet phone video videos limit limits tracking
 assessment screening domain result results skills skill progress development
 hello hi hey salam salaam assalam alaikum alaykum thanks thank please okay ok sure maybe same earlier answer question
 sitting crawling walking running jumping mouthing sensory sounds textures texture
 samajh samajhta samajhti bol bolta bolti bolna alfaaz lafz ishara ishare awaaz
 baat cheet bachay bacha bache bachcha bachche ka ki ke ko mein main par se aur
 lekin ya hai hain tha thi ho hota hoti nahi nahin haan han ji theek thik kab
 kaise kaisay kya kia kyun kyu kahan kitna kitni mera meri mere apna apni us
 uska uski mujhe mujhay aap ap hum kam zyada ziyada bohat bohot kuch pehle
 baad phir dobara aksar kabhi roz rozana ghar khel khail khelta khelti khilona
 khilonay sargarmi sargarmiyan madad bata batao bataye batayen kar kare karein
 karna karta karti sakta sakti chalta chalti chalna chal chalne beth baith
 baithna daurna rona rota roti hans muskurata dekh dekhta dekhti sun sunta
 sunti mil jul bari bariyan nashonuma tawajjo fikr pareshan mushkil asaan
 pasand na ne liye waqt din raat subah soti sona khana khata khati pani
 bachcha agar jab tak aur bhi ab yeh woh wo humesha koshish aadat aadatein
 awaz bolne khelne sone khane karta kartay rehta rehti ziddi gussa shor
 بچے بچہ بچوں میرا میری میرے ہمارا ہمارے وہ یہ اس ان میں پر سے کا کی کے کو
 ہے ہیں ہوں تھا تھی اور یا لیکن نہیں نہ ہاں جی کیا کب کیوں کیسے کہاں کتنی
 کتنا اکثر کبھی روز روزانہ پہلے بعد پھر دوبارہ ساتھ اکیلا گھر باہر مدد
 نشوونما بات چیت الفاظ لفظ بول بولنا بولتا بولتی بولنے کم زیادہ تھوڑا بہت
 آواز آوازیں اشارہ اشارے سمجھ سمجھتا سمجھتی دیکھ دیکھتا دیکھتی سن سنتا سنتی
 توجہ کھیل کھیلنا کھیلتا کھیلتی کھلونا کھلونے باری سرگرمی سرگرمیاں حرکت چل
 چلنا چلتا چلتی چلنے دوڑنا دوڑتا بیٹھنا بیٹھتا بیٹھتی رینگنا چھلانگ کھڑا
 کھڑی پکڑ پکڑنا ہاتھ انگلی کتاب تصویر پڑھنا رنگ گانا موسیقی نیند سونا سوتا
 سوتی کھانا کھاتا کھاتی پینا پانی کھانے صبح شام رات کھانوں وقت شور خاموش
 جلدی دیر ڈر پریشان پریشانی فکر مشکل آسان پسند عادت معمول کوشش مشاہدہ
 بتائیں بتاؤ بتا کر کرنا کرتا کرتی کریں کریں گے سکتی سکتا مجھے آپ ہم اگر
 جب کبھی ساتھ رونا روتا روتی مسکرانا ہنستا ہنستی غصہ دوست سانجھا بانٹنا
 سننا دیکھنا اسیسمنٹ نتیجہ نتائج ترقی سکرین اسکرین شکریہ ٹھیک اچھا سلام السلام علیکم
""".split())

_WORDS = _WORDS.union("""
aslam asslam assalam alikum alaikum alaikumm
walikum walaikum waleikum aoa
hal haal kese kaisy kesay kesa kesi
ha hn hy h hun
mujy muje mujhy apko apka apki
btao btay btain bataen
kr kro krna krta krti krdo
smj smjh samjh samjhao
ni nai nhi
ashary ishary isharay
acha achha achi
shukria shukriya
pls plz
""".split())

_DOMAINS = ("communication", "social", "cognitive", "motor", "behavioral")
_AGE_BANDS = ((11, "infant"), (35, "toddler"), (60, "preschool"))


def project_text(text, child_name=None, limit=100):
    if not isinstance(text, str):
        return ""
    name_words = set(_TERM.findall(_normalise(child_name or "")))
    normalized = _NEGATION.sub(lambda match: _NEGATION_EXPANSIONS[match[0]], _normalise(text))
    words = _TERM.findall(_LINK_OR_ADDRESS.sub(" ", normalized))
    return " ".join([word for word in words if word in _WORDS and word not in name_words][:limit])


def _normalise(text):
    normalized = unicodedata.normalize("NFKC", text).casefold().replace("’", "'")
    return "".join(char for char in normalized if not unicodedata.combining(char))


def build_external_context(context, catalog):
    age = context.get("current_age_months")
    age_band = next(
        (label for maximum, label in _AGE_BANDS if type(age) is int and 0 <= age <= maximum),
        None,
    )
    assessment = context.get("latest_assessment") or {}
    domains = assessment.get("domain_results") or {}
    focus_domains = {
        canonical_domain(domain)
        for domain, result in domains.items()
        if isinstance(domain, str) and isinstance(result, dict) and
        type(result.get("concern_percentage")) in (int, float) and result["concern_percentage"] > 0
    } if isinstance(domains, dict) else set()
    history = []
    for row in context["conversation_history"][-6:]:
        role = row.get("role")
        if role not in ("user", "assistant"):
            continue
        # Historical user turns may predate this consent. Reuse only their
        # developmental vocabulary, and only the last few conversation turns.
        content = project_text(row.get("content"), context.get("child_name"), limit=45)
        if content:
            history.append({"role": role, "content": content})
    return {
        "age_band": age_band,
        "focus_domains": [domain for domain in _DOMAINS if domain in focus_domains],
        "conversation_history": history,
        "pending_follow_up": project_text(context.get("pending_follow_up"), context.get("child_name"), limit=30),
        "activity_catalog": catalog,
    }
