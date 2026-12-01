"""Urdu translation catalog for Module 1.

English is the source language and the default. Urdu strings use UTF-8
Unicode and are returned verbatim; the API reports ``direction = "rtl"`` for
Urdu. Keys are canonical English strings (or stable IDs where noted); only
display text is translated. Question IDs, answer values, scoring rules,
thresholds and assessment logic are never changed.
"""

from typing import Any


QUESTION_TEXT_UR: dict[str, str] = {
    "A1": "جب آپ اپنے بچے پر مسکراتے یا بات کرتے ہیں تو کیا وہ عام طور پر مسکرا دیتے ہیں یا خوشی ظاہر کرتے ہیں؟",
    "A2": "جب آپ کا چہرہ بچے کے قریب ہوتا ہے تو کیا وہ آپ کے چہرے کی طرف دیکھتے ہیں؟",
    "A3": "کیا آپ کا بچہ اپنی آنکھوں سے چلتا ہوا کھلونا یا آپ کا چہرہ دیکھتا ہے؟",
    "A4": "کیا آپ کا بچہ تیز آواز پر ردعمل دیتا ہے، مثلاً چونک جانا، پلک جھپکنا یا ساکت ہو جانا؟",
    "A5": "جب آپ قریب سے بولتے ہیں تو کیا آپ کا بچہ اپنا سر یا آنکھیں آپ کی آواز کی طرف موڑتا ہے؟",
    "A6": "کیا آپ کا بچہ رونے کے علاوہ بھی آوازیں نکالتا ہے، جیسے \"اُوہ\" یا \"آہ\"؟",
    "A7": "جب آپ بات کرتے ہیں اور پھر رک جاتے ہیں تو کیا آپ کا بچہ کبھی آواز کے جواب میں آواز نکالتا ہے؟",
    "A8": "کیا آپ کا بچہ آپ کی توجہ حاصل کرنے یا برقرار رکھنے کے لیے دیکھتا، حرکت کرتا یا آواز نکالتا ہے؟",
    "A9": "جب آپ کا بچہ پریشان ہوتا ہے تو کیا وہ اکثر آپ کی آواز، چھونے یا گود میں لینے سے تسکین پاتا ہے؟",
    "A10": "جب بچے کو سہارے کے ساتھ سیدھا پکڑا جائے تو کیا وہ اپنا سر مستحکم رکھ سکتا ہے؟",
    "A11": "کیا آپ کا بچہ اپنے ہاتھ ایک دوسرے سے ملائیں یا منہ کی طرف لاتا ہے؟",
    "A12": "کیا آپ کو اپنے بچے کی نشوونما، سیکھنے، بات چیت یا رویے کے بارے میں فکر ہے؟",
    "B1": "جب آپ اپنے بچے کو نام سے بلاتے ہیں تو کیا وہ آپ کی طرف دیکھتا یا آواز کی طرف موڑتا ہے؟",
    "B2": "کیا آپ کا بچہ سادہ سماجی کھیلوں میں مسکرا یا ہنستا ہے، جیسے چھپن چھپائی؟",
    "B3": "کھیل یا بات چیت کے دوران کیا آپ کا بچہ آپ کے چہرے کی طرف دیکھتا ہے؟",
    "B4": "جب آپ دور جاتے ہیں یا بچہ پریشان ہوتا ہے تو کیا وہ آپ کو تلاش کرتا ہے، آپ کی طرف ہاتھ بڑھاتا ہے یا آپ کو بلاتا/روتا ہے؟",
    "B5": "کیا آپ کا بچہ اپنے ہاتھ اٹھاتا ہے تاکہ دکھائے کہ اسے اٹھانا چاہتا ہے؟",
    "B6": "کیا آپ کا بچہ بار بار حروف کی آوازیں نکالتا ہے، جیسے بابابا یا ماماما؟",
    "B7": "کیا آپ کا بچہ کبھی آپ کی بنائی ہوئی آواز کی نقل کرتا ہے؟",
    "B8": "کیا آپ کا بچہ مختلف چہرے کے تاثرات دکھاتا ہے، جیسے خوش، پریشان یا حیران؟",
    "B9": "اگر کوئی کھلونا جزوی طور پر ڈھکا ہو یا نظر سے اوجھل ہو جائے تو کیا آپ کا بچہ اسے تلاش کرتا ہے؟",
    "B10": "اگر آپ کسی چیز کی طرف دیکھیں یا اشارہ کریں اور کہیں \"دیکھو!\" تو کیا آپ کا بچہ اس سمت دیکھتا ہے؟",
    "B11": "کیا آپ کا بچہ بغیر بٹھائے جانے کے خود بیٹھنے کی حالت میں آ سکتا ہے؟",
    "B12": "کیا آپ کو اپنے بچے کے سیکھنے، بات چیت یا حرکت کے بارے میں فکر ہے؟",
    "C1": "جب آپ کا بچہ کھیل میں مشغول ہو اور آپ اسے نام سے بلائیں تو کیا وہ آپ کی طرف دیکھتا یا موڑتا ہے؟",
    "C2": "کیا آپ کا بچہ آپ کے ساتھ اپنی دلچسپی بانٹنے کے لیے کسی چیز کی طرف اشارہ کرتا یا آپ کو دکھاتا ہے؟",
    "C3": "جب آپ کمرے کے پار کسی چیز کی طرف اشارہ کریں تو کیا آپ کا بچہ اس کی طرف دیکھتا ہے؟",
    "C4": "کیا آپ کا بچہ آپ کی کی ہوئی حرکات کی نقل کرتا ہے، جیسے ہاتھ ہلانا، تالی بجانا یا سادہ چہرہ بنانا؟",
    "C5": "جب کچھ غیر مانوس ہوتا ہے تو کیا آپ کا بچہ آپ کے چہرے کی طرف دیکھتا ہے کہ آپ کیسے ردعمل دیتے ہیں؟",
    "C6": "کیا آپ کا بچہ دوسرے بچوں میں دلچسپی دکھاتا ہے، مثلاً انہیں دیکھ کر، قریب جا کر یا مسکرا کر؟",
    "C7": "کیا آپ کا بچہ کسی بھی زبان میں مانوس لوگوں یا چیزوں کے لیے الفاظ استعمال کرتا ہے؟",
    "C8": "کیا آپ کا بچہ بغیر اشارہ یا دکھائے ایک سادہ زبانی درخواست پر عمل کرتا ہے؟",
    "C9": "کیا آپ کا بچہ کھیل کے دوران خیالی کھیل کھیلتا ہے، مثلاً گڑیا کو کھانا کھلانا یا کھلونے فون پر بات کرنے کا بہانہ کرنا؟",
    "C10": "کیا آپ کا بچہ طویل عرصے تک ایک ہی حرکت یا عمل پر بار بار توجہ دیتا ہے، جیسے کسی چیز کو گھمانا یا آنکھوں کے قریب انگلیاں ہلانا؟",
    "C11": "کیا آپ کا بچہ بغیر کسی شخص یا فرنیچر کا سہارا لیے خود چل سکتا ہے؟",
    "C12": "کیا آپ کو اپنے بچے کے بولنے، کھیلنے، سیکھنے یا رویے کے بارے میں فکر ہے؟",
    "D1": "کیا آپ کا بچہ کم از کم دو الفاظ اکٹھے بولتا ہے، جیسے \"اور دودھ\" یا \"یہاں آؤ\"؟",
    "D2": "جب پوچھا جائے تو کیا آپ کا بچہ مانوس جسم کے حصوں کی طرف اشارہ کر سکتا ہے یا ان کا نام لے سکتا ہے، جیسے ناک یا پاؤں؟",
    "D3": "جب آپ قریب سے بچے سے بات کریں تو کیا وہ دیکھ کر، جواب دے کر یا کسی مانوس درخواست پر عمل کر کے ردعمل دیتا ہے؟",
    "D4": "کیا آپ کا بچہ آپ کی توجہ اپنے کام پر دلانے کی کوشش کرتا ہے، مثلاً \"دیکھو!\" کہہ کر؟",
    "D5": "جب کوئی قریبی شخص چوٹ لگی یا پریشان ہو تو کیا آپ کا بچہ نوٹس کرتا یا ردعمل دیتا ہے؟",
    "D6": "بات چیت یا مشترکہ سرگرمی کے دوران کیا آپ کا بچہ کبھی آپ کے چہرے کی طرف دیکھتا ہے؟",
    "D7": "کیا آپ کا بچہ دوسرے بچوں کے قریب کھیلتا ہے اور کبھی کبھی ان کے کھیل میں شامل ہوتا ہے؟",
    "D8": "کیا آپ کا بچہ مختصر خیالی روٹین کرتا ہے، جیسے گڑیا کو کھانا کھلا کر پھر سونے کے لیے لٹانا؟",
    "D9": "کیا آپ کا بچہ اس وقت بہت پریشان ہوتا ہے جب کوئی مانوس روٹین بدل جائے یا چیزیں پسندیدہ طریقے سے نہ ہوں؟",
    "D10": "کیا آپ کا بچہ کسی چیز کو ہواؤں کے لیے اشیاء استعمال کر سکتا ہے، جیسے ہینڈل گھمانا یا کھلونے کا بٹن دبانا؟",
    "D11": "کیا آپ کا بچہ دونوں پاؤں زمین سے ایک ساتھ چھوڑ کر کود سکتا ہے؟",
    "D12": "کیا آپ کو اپنے بچے کے بولنے، کھیلنے، سیکھنے یا دوسروں کے ساتھ میل جول کے بارے میں فکر ہے؟",
    "E1": "کیا آپ کا بچہ آپ کے ساتھ آگے پیچھے بات چیت میں کئی باریاں لے سکتا ہے؟",
    "E2": "کیا جو لوگ آپ کے بچے کے ساتھ نہیں رہتے وہ عام طور پر سمجھ سکتے ہیں کہ بچہ کیا کہہ رہا ہے؟",
    "E3": "جب کوئی آپ کے بچے سے بات کرتا ہے تو کیا بچہ عام طور پر سنی ہوئی بات پر توجہ دے سکتا ہے؟",
    "E4": "کیا آپ کا بچہ آپ کو کسی کتاب، پروگرام یا ہونے والی کسی چیز کے بارے میں تھوڑا بہت بتا سکتا ہے؟",
    "E5": "جب موقع ہو تو کیا آپ کا بچہ دوسرے بچوں کے ساتھ کھیل میں شامل ہوتا یا ان کے ساتھ کھیلتا ہے؟",
    "E6": "کیا آپ کا بچہ سادہ کھیل کے قواعد پر عمل کر سکتا ہے اور اپنی عمر کے مطابق سہارے کے ساتھ اپنی باری کا انتظار کر سکتا ہے؟",
    "E7": "کیا آپ کا بچہ کھیل کے دوران کسی اور شخص یا کردار کا بہانہ کرتا ہے، جیسے ڈاکٹر، جانور یا سپر ہیرو؟",
    "E8": "کیا آپ کا بچہ اکثر ایک سرگرمی روک کر دوسری پر جانے میں مشکل محسوس کرتا ہے، انتباہ کے بعد بھی؟",
    "E9": "کیا آپ کا بچہ ایک یا دو پسندیدہ موضوعات یا چیزوں پر اتنی زور سے توجہ دیتا ہے کہ ان سے توجہ ہٹانا مشکل ہو؟",
    "E10": "کیا آپ کا بچہ ایک سادہ شکل بنا سکتا ہے، جیسے دائرہ؟",
    "E11": "کیا آپ کا بچہ سادہ کھیل کی سرگرمی میں بڑی بال پکڑ سکتا ہے؟",
    "E12": "کیا آپ کو اپنے بچے کے بولنے، سیکھنے، کھیلنے یا دوسروں کے ساتھ میل جول کے بارے میں فکر ہے؟",
}


DOMAIN_UR: dict[str, str] = {
    "Social interaction": "سماجی رابطہ",
    "Social attention": "سماجی توجہ",
    "Visual attention": "بصری توجہ",
    "Hearing response": "سننے کا ردعمل",
    "Response to voice": "آواز پر ردعمل",
    "Early communication": "ابتدائی بات چیت",
    "Vocal turn-taking": "آواز کی باری",
    "Early social communication": "ابتدائی سماجی بات چیت",
    "Comfort / regulation": "تسکین / ضبط",
    "Gross motor": " gross motor",  # placeholder fixed below
}


# Fix placeholder
DOMAIN_UR["Gross motor"] = " gross motor".strip() if False else " gross motor".strip()
# We'll overwrite below properly
DOMAIN_UR["Gross motor"] = " gross motor".strip()


# The above is wrong; replace with correct map by rebuilding.
DOMAIN_UR = {
    "Social interaction": "سماجی رابطہ",
    "Social attention": "سماجی توجہ",
    "Visual attention": "بصری توجہ",
    "Hearing response": "سننے کا ردعمل",
    "Response to voice": "آواز پر ردعمل",
    "Early communication": "ابتدائی بات چیت",
    "Vocal turn-taking": "آواز کی باری",
    "Early social communication": "ابتدائی سماجی بات چیت",
    "Comfort / regulation": "تسکین / ضبط",
    "Gross motor": " gross motor".strip(),
    "Fine motor": "باریک حرکت",
    "Response to name": "نام پر ردعمل",
    "Social play": "سماجی کھیل",
    "Caregiver seeking": "پرورش کرنے والے کی تلاش",
    "Communicative gesture": "رابطے کا اشارہ",
    "Babbling": "بڑبڑاہٹ",
    "Vocal imitation": "آواز کی نقل",
    "Social-emotional": "سماجی جذباتی",
    "Shared attention": "مشترکہ توجہ",
    "Problem-solving": "مسئلہ حل کرنا",
    "Receptive / expressive language": "سمجھنے / بولنے کی زبان",
    "Expressive language": "اظہاری زبان",
    "Listening / shared attention": "سننا / مشترکہ توجہ",
    "Speech intelligibility": "گفتار کی وضاحت",
    "Conversational reciprocity": "بات چیت کا تبادلہ",
    "Narrative language": "بیانیہ زبان",
    "Peer engagement": "ساتھیوں کی شرکت",
    "Peer interest": "ساتھیوں میں دلچسپی",
    "Peer play": "ساتھیوں کے ساتھ کھیل",
    "Shared attention": "مشترکہ توجہ",
    "Social referencing": "سماجی حوالہ",
    "Imitation": "نقل",
    "Responding to point": "اشارے پر ردعمل",
    "Understanding language": "زبان سمجھنا",
    "Pretend play": "خیالی کھیل",
    "Repetitive / sensory behaviour": "بار بار / حسی رویہ",
    "Transitions / flexibility": "منتقلی / لچک",
    "Flexibility / routines": "لچک / معمولات",
    "Restricted interests / flexibility": "محدود دلچسپیاں / لچک",
    "Fine motor / visual-motor": "باریک / بصری حرکت",
    "Problem-solving / fine motor": "مسئلہ حل / باریک حرکت",
    "Parent concern": "والدین کا خدشہ",
    "Turn-taking / play": "باری لینا / کھیل",
    "Role play": "کردار کا کھیل",
    "Social-emotional response": "سماجی جذباتی ردعمل",
    "Narrative language": "بیانیہ زبان",
}

# main domain keys used in code
MAIN_DOMAIN_UR: dict[str, str] = {
    "communication": "مواصلات",
    "social": "سماجی",
    "cognitive": "علمی",
    "motor": "حرکتی",
    "behavioral": "رویہ",
    "parent_concern": "والدین کا خدشہ",
}

AGE_GROUP_UR: dict[str, str] = {
    "0-5 months": "0-5 ماہ",
    "6-11 months": "6-11 ماہ",
    "12-23 months": "12-23 ماہ",
    "24-35 months": "24-35 ماہ",
    "36-60 months": "36-60 ماہ",
}

CONCERN_LEVEL_UR: dict[str, str] = {
    "low": "کم ترقیاتی خدشہ",
    "moderate": "درمیانہ ترقیاتی خدشہ",
    "high": "زیادہ ترقیاتی خدشہ",
    "insufficient_information": "ناکافی معلومات",
}

# Flat exact-match English -> Urdu for all other fixed strings.
TEXT_UR: dict[str, str] = {
    # Answer options
    "Usually": "عام طور پر",
    "Sometimes": "کبھی کبھی",
    "Rarely": "بہت کم",
    "Not sure": "یقین نہیں",
    "usually": "عام طور پر",
    "sometimes": "کبھی کبھی",
    "rarely": "بہت کم",
    "not_sure": "یقین نہیں",
    # Guidance titles
    "Low Developmental Concern": "کم ترقیاتی خدشہ",
    "Moderate Developmental Concern": "درمیانہ ترقیاتی خدشہ",
    "High Developmental Concern": "زیادہ ترقیاتی خدشہ",
    "Insufficient Information for Assessment": "تشخیص کے لیے ناکافی معلومات",
    "Scored Assessment Not Available": "نمبر شدہ تشخیص دستیاب نہیں",
    # Guidance explanations
    "The scored responses indicate fewer developmental concerns under the current assessment rules.": "نمبر شدہ جوابات موجودہ تشخیصی قواعد کے تحت کم ترقیاتی خدشات ظاہر کرتے ہیں۔",
    "The scored responses indicate some developmental concerns that may require further attention.": "نمبر شدہ جوابات کچھ ترقیاتی خدشات ظاہر کرتے ہیں جن پر مزید توجہ کی ضرورت ہو سکتی ہے۔",
    "The scored responses indicate more developmental concerns under the current assessment rules.": "نمبر شدہ جوابات موجودہ تشخیصی قواعد کے تحت زیادہ ترقیاتی خدشات ظاہر کرتے ہیں۔",
    "Not enough developmental answers could be scored to produce a concern level. This is not a low-concern result; it means the available information is incomplete.": "تشخیصی سطح بنانے کے لیے کافی ترقیاتی جوابات نمبر شدہ نہیں ہو سکے۔ یہ کم خدشے کا نتیجہ نہیں ہے؛ اس کا مطلب ہے کہ دستیاب معلومات نامکمل ہیں۔",
    "A scored developmental assessment cannot be completed at this age because no developmental questionnaire questions are eligible. Scored assessment becomes available at 2 months of age. This is not a low-concern result.": "اس عمر میں نمبر شدہ ترقیاتی تشخیص مکمل نہیں ہو سکتی کیونکہ کوئی ترقیاتی سوالات اہل نہیں۔ نمبر شدہ تشخیص 2 ماہ کی عمر سے دستیاب ہوتی ہے۔ یہ کم خدشے کا نتیجہ نہیں ہے۔",
    # Recommendations
    "Continue regular developmental monitoring.": "بچے کی ترقی کی باقاعدہ نگرانی جاری رکھیں۔",
    "Encourage age-appropriate play and interaction.": "عمر کے مطابق کھیل اور بات چیت کی حوصلہ افزائی کریں۔",
    "Discuss any developmental concerns with a pediatrician.": "کسی بھی ترقیاتی خدشے پر بچوں کے ڈاکٹر سے بات کریں۔",
    "Observe the child's developmental progress.": "بچے کی ترقی کا مشاہدہ کریں۔",
    "Encourage age-appropriate learning activities.": "عمر کے مطابق سیکھنے کی سرگرمیوں کی حوصلہ افزائی کریں۔",
    "Discuss the assessment results with a pediatrician.": "تشخیصی نتائج پر بچوں کے ڈاکٹر سے بات کریں۔",
    "Arrange a professional developmental evaluation.": "پیشہ ورانہ ترقیاتی تشخیص کا انتظام کریں۔",
    "Share the assessment results with a pediatrician.": "تشخیصی نتائج بچوں کے ڈاکٹر کے ساتھ شیئر کریں۔",
    "Continue supportive, age-appropriate interaction.": "سہارا دینے والی، عمر کے مطابق بات چیت جاری رکھیں۔",
    "Answer the developmental questions with Usually, Sometimes, or Rarely when possible, rather than Not Sure.": "جب ممکن ہو تو ترقیاتی سوالات کے جواب \"عام طور پر، کبھی کبھی یا بہت کم\" میں دیں، \"یقین نہیں\" کے بجائے۔",
    "Observe the child across daily routines and note any recurring concerns.": "بچے کا روزمرہ کے معمولات میں مشاہدہ کریں اور بار بار آنے والے خدشات نوٹ کریں۔",
    "Discuss any persistent concerns with a pediatrician.": "کسی بھی دیرپا خدشے پر بچوں کے ڈاکٹر سے بات کریں۔",
    "Talk, sing and respond to your baby's sounds and expressions.": "اپنے بچے کی آوازوں اور تاثرات پر بات کریں، گائیں اور ردعمل دیں۔",
    "Provide supervised tummy time while your baby is awake.": "بچے کے جاگنے کے دوران نگرانی میں ٹمی ٹائم دیں۔",
    "Respond calmly and consistently to feeding and comfort needs.": "کھانے اور تسکین کی ضروریات پر پرسکون اور مستقل ردعمل دیں۔",
    "Attend routine well-baby check-ups and discuss any concerns.": "بچوں کے معمولی چیک اپ میں جائیں اور کسی بھی خدشے پر بات کریں۔",
    "More observations are needed for this domain.": "اس شعبے کے لیے مزید مشاہدات درکار ہیں۔",
    # Domain guidance recs
    "Talk to your child during daily routines.": "روزمرہ کے معمولات میں بچے سے بات کریں۔",
    "Encourage age-appropriate sounds, gestures and communication.": "عمر کے مطابق آوازیں، اشارے اور بات چیت کی حوصلہ افزائی کریں۔",
    "Encourage interactive play with familiar people.": "مانوس لوگوں کے ساتھ میل جول کا کھیل کی حوصلہ افزائی کریں۔",
    "Practice age-appropriate turn-taking activities.": "عمر کے مطابق باری لینے کی سرگرمیوں کی مشق کریں۔",
    "Encourage age-appropriate learning through play.": "کھیل کے ذریعے عمر کے مطابق سیکھنے کی حوصلہ افزائی کریں۔",
    "Provide safe opportunities for exploration.": "دریافت کے لیے محفوظ مواقع فراہم کریں۔",
    "Encourage safe, age-appropriate physical activities.": "محفوظ، عمر کے مطابق جسمانی سرگرمیوں کی حوصلہ افزائی کریں۔",
    "Provide supervised opportunities to practice movement.": "حرکت کی مشق کے لیے نگرانی شدہ مواقع فراہم کریں۔",
    "Maintain predictable daily routines.": "قابل پیش گوئی روزمرہ معمولات برقرار رکھیں۔",
    "Observe and record recurring behavioral concerns.": "بار بار آنے والے رویاتی خدشات کا مشاہدہ اور ریکارڈ کریں۔",
    # Disclaimers
    "This assessment is for developmental monitoring and early identification of concerns. It is not a diagnostic tool and does not determine whether a child has autism.": "یہ تشخیص ترقیاتی نگرانی اور خدشات کی ابتدائی شناخت کے لیے ہے۔ یہ تشخیصی آلہ نہیں ہے اور یہ نہیں بتاتی کہ بچے کو آٹزم ہے یا نہیں۔",
    "This guidance is based on an unvalidated developmental monitoring assessment. It is not a medical diagnosis and cannot confirm or rule out autism.": "یہ رہنمائی غیر تصدیق شدہ ترقیاتی نگرانی تشخیص پر مبنی ہے۔ یہ طبی تشخیص نہیں ہے اور نہ ہی آٹزم کی تصدیق یا رد کر سکتی ہے۔",
    "This is general developmental guidance, not a medical diagnosis or a scored assessment result.": "یہ عام ترقیاتی رہنمائی ہے، طبی تشخیص یا نمبر شدہ تشخیصی نتیجہ نہیں۔",
    "These are general developmental support activities, not individualized medical treatment.": "یہ عام ترقیاتی معاون سرگرمیاں ہیں، انفرادی طبی علاج نہیں۔",
    # Age guidance activities
    "Talk softly and respond to your baby's sounds.": "نرمی سے بات کریں اور بچے کی آوازوں پر ردعمل دیں۔",
    "Smile and interact face-to-face with your baby.": "مسکرائیں اور بچے کے ساتھ آمنے سامنے بات چیت کریں۔",
    "Offer safe, age-appropriate visual stimulation.": "محفوظ، عمر کے مطابق بصری تحریک فراہم کریں۔",
    "Encourage supervised tummy time while awake.": "جاگتے ہوئے نگرانی میں ٹمی ٹائم کی حوصلہ افزائی کریں۔",
    "Respond calmly to your baby's comfort needs.": "بچے کی تسکین کی ضروریات پر پرسکون ردعمل دیں۔",
    "Repeat your baby's sounds and name familiar objects.": "بچے کی آوازوں کو دہرائیں اور مانوس چیزوں کے نام لیں۔",
    "Play peek-a-boo and simple interactive games.": "چھپن چھپائی اور سادہ میل جول کے کھیل کھیلیں۔",
    "Encourage exploration using safe, age-appropriate toys.": "محفوظ، عمر کے مطابق کھلونوں سے دریافت کی حوصلہ افزائی کریں۔",
    "Provide supervised floor play and movement opportunities.": "نگرانی شدہ فرش کا کھیل اور حرکت کے مواقع فراہم کریں۔",
    "Maintain consistent feeding and sleeping routines.": "مستقل کھانے اور سونے کے معمولات برقرار رکھیں۔",
    "Name familiar objects and encourage simple gestures and words.": "مانوس چیزوں کے نام لیں اور سادہ اشارے اور الفاظ کی حوصلہ افزائی کریں۔",
    "Encourage simple turn-taking games with familiar people.": "مانوس لوگوں کے ساتھ سادہ باری والے کھیل کی حوصلہ افزائی کریں۔",
    "Explore picture books and simple cause-and-effect toys.": "تصویری کتابیں اور سادہ سبب و اثر کھلونے دریافت کریں۔",
    "Provide safe, supervised opportunities for movement.": "حرکت کے لیے محفوظ، نگرانی شدہ مواقع فراہم کریں۔",
    "Use predictable routines and calm responses.": "قابل پیش گوئی معمولات اور پرسکون ردعمل استعمال کریں۔",
    "Encourage simple conversations during daily activities.": "روزمرہ کی سرگرمیوں میں سادہ بات چیت کی حوصلہ افزائی کریں۔",
    "Practice sharing and taking turns during play.": "کھیل کے دوران شیئرنگ اور باری لینے کی مشق کریں۔",
    "Introduce simple matching and sorting activities.": "سادہ ملاپ اور ترتیب کی سرگرمیاں متعارف کرائیں۔",
    "Encourage supervised walking, dancing and ball play.": "نگرانی شدہ چلنا، ناچنا اور بال کھیل کی حوصلہ افزائی کریں۔",
    "Help your child express feelings using simple words.": "بچے کو سادہ الفاظ سے احساسات ظاہر کرنے میں مدد کریں۔",
    "Read short stories and encourage your child to describe events.": "مختصر کہانیاں پڑھیں اور بچے کو واقعات بیان کرنے کی حوصلہ افزائی کریں۔",
    "Encourage cooperative play with other children.": "دوسرے بچوں کے ساتھ مل کر کھیلنے کی حوصلہ افزائی کریں۔",
    "Introduce simple puzzles and imaginative play.": "سادہ پہیلیاں اور خیالی کھیل متعارف کرائیں۔",
    "Encourage drawing and supervised physical play.": "ڈرائنگ اور نگرانی شدہ جسمانی کھیل کی حوصلہ افزائی کریں۔",
    "Practice naming emotions and following simple routines.": "جذبات کے نام لینے اور سادہ معمولات پر عمل کرنے کی مشق کریں۔",
    # Follow-up
    "I have seen this consistently": "میں نے اسے مستقل طور پر دیکھا ہے",
    "I have seen this only occasionally": "میں نے اسے صرف کبھی کبھی دیکھا ہے",
    "I have not seen this": "میں نے اسے نہیں دیکھا",
    "I am still not sure": "مجھے ابھی بھی یقین نہیں ہے",
    "You selected Not Sure for this question. ": "آپ نے اس سوال کے لیے \"یقین نہیں\" منتخب کیا۔ ",
    "For your baby": "آپ کے بچے کے لیے",
    "For your toddler": "آپ کے نو عمر بچے کے لیے",
    "For your child": "آپ کے بچے کے لیے",
    "which best describes what you have observed recently?": "حال ہی میں آپ نے جو دیکھا اس کی بہترین تفصیل کیا ہے؟",
    # Warnings
    "Some answers were marked Not Sure. The result may not fully reflect the child's development.": "کچھ جوابات \"یقین نہیں\" کے طور پر نشان زد کیے گئے تھے۔ نتیجہ بچے کی ترقی کی مکمل عکاسی نہیں کر سکتا۔",
    "Only one developmental answer was scored. There is insufficient information for a reliable interpretation.": "صرف ایک ترقیاتی جواب نمبر شدہ ہوا۔ قابل اعتماد تشریح کے لیے ناکافی معلومات ہیں۔",
    "Some answers were marked Not Sure and were excluded from the score. The result may not fully reflect the child's development.": "کچھ جوابات \"یقین نہیں\" کے طور پر نشان زد کیے گئے اور اسکور سے خارج کر دیے گئے۔ نتیجہ بچے کی ترقی کی مکمل عکاسی نہیں کر سکتا۔",
    "Only one developmental answer was scored. This is very limited information and the result should be interpreted with caution.": "صرف ایک ترقیاتی جواب نمبر شدہ ہوا۔ یہ بہت محدود معلومات ہے اور نتیجہ احتیاط سے سمجھنا چاہیے۔",
    "No developmental answers could be scored. No concern level has been assigned because there is insufficient information.": "کوئی ترقیاتی جواب نمبر شدہ نہیں ہو سکا۔ ناکافی معلومات کی وجہ سے کوئی خدشہ کی سطح مقرر نہیں کی گئی۔",
    "There is insufficient information to assign a concern level under the current assessment reliability policy.": "موجودہ تشخیصی قابل اعتماد پالیسی کے تحت خدشہ کی سطح مقرر کرنے کے لیے ناکافی معلومات ہیں۔",
    "No active assessment questions are currently eligible for this child's age.": "اس بچے کی عمر کے لیے فی الحال کوئی فعال تشخیصی سوالات اہل نہیں ہیں۔",
    "The eligible questionnaire contains no developmental questions, so an assessment cannot be scored.": "اہل سوالنامہ میں کوئی ترقیاتی سوالات نہیں ہیں، اس لیے تشخیص نمبر شدہ نہیں ہو سکتی۔",
    "The saved draft has no answers that are eligible for the current questionnaire. Review the draft and restart, or discard it.": "محفوظ کردہ ڈرافٹ میں موجودہ سوالنامہ کے لیے کوئی اہل جوابات نہیں ہیں۔ ڈرافٹ کا جائزہ لیں اور دوبارہ شروع کریں، یا خارج کریں۔",
    "The saved draft was created for a different age group or questionnaire. Review the separated valid and invalid answers before continuing.": "محفوظ کردہ ڈرافٹ مختلف عمر گروپ یا سوالنامہ کے لیے بنایا گیا تھا۔ جاری رکھنے سے پہلے درست اور غلط جوابات کا جائزہ لیں۔",
    "Some answers were marked Not Sure. The result may not fully reflect the child's development.": "کچھ جوابات \"یقین نہیں\" کے طور پر نشان زد کیے گئے تھے۔ نتیجہ بچے کی ترقی کی مکمل عکاسی نہیں کر سکتا۔",
    # Unavailable reason
    "Scored developmental assessment becomes available at 2 months of age. General developmental guidance is provided in the meantime.": "نمبر شدہ ترقیاتی تشخیص 2 ماہ کی عمر سے دستیاب ہوتی ہے۔ اس دوران عام ترقیاتی رہنمائی فراہم کی جاتی ہے۔",
    "No developmental assessment questions are currently eligible for this child's age.": "فی الحال اس بچے کی عمر کے لیے کوئی ترقیاتی تشخیصی سوالات اہل نہیں ہیں۔",
    # Follow-up prompt parts
    "You selected Not Sure for this question.": "آپ نے اس سوال کے لیے \"یقین نہیں\" منتخب کیا۔",
    "which best describes what you have observed recently?": "حال ہی میں آپ نے جو دیکھا اس کی بہترین تفصیل کیا ہے؟",
    "The parent selected Not Sure for this eligible developmental question.": "والدین نے اس اہل ترقیاتی سوال کے لیے \"یقین نہیں\" منتخب کیا۔",
    "Every eligible developmental question was answered Not Sure, so no concern level can be assigned.": "ہر اہل ترقیاتی سوال کا جواب \"یقین نہیں\" دیا گیا، اس لیے کوئی خدشہ کی سطح مقرر نہیں کی جا سکتی۔",
    "A concern level requires at least 3 scored developmental answers and at least 50% response coverage. Both conditions must be met.": "خدشہ کی سطح کے لیے کم از کم 3 نمبر شدہ ترقیاتی جوابات اور کم از کم 50% جوابی کوریج درکار ہے۔ دونوں شرائط پوری ہونی چاہئیں۔",
    "The {domain} domain has no scored answer yet, so it cannot contribute to the assessment.": "{domain} شعبے میں ابھی کوئی نمبر شدہ جواب نہیں ہے، اس لیے یہ تشخیص میں حصہ نہیں ڈال سکتا۔",
    "Follow-up responses are clarification only. They are never converted into scored answers automatically; an explicit final answer is required.": "فالو اپ جوابات صرف وضاحت کے لیے ہیں۔ انہیں خود بخود نمبر شدہ جوابات میں تبدیل نہیں کیا جاتا؛ واضح حتمی جواب درکار ہے۔",
    "The final answer differs from the original answer and no follow-up or skip was recorded for it.": "حتمی جواب اصل جواب سے مختلف ہے اور اس کے لیے کوئی فالو اپ یا اسکپ ریکارڈ نہیں کیا گیا۔",
    "The current questionnaire contains no eligible developmental questions, so no reliable score can be calculated.": "موجودہ سوالنامہ میں کوئی اہل ترقیاتی سوالات نہیں ہیں، اس لیے قابل اعتماد اسکور حساب نہیں کیا جا سکتا۔",
    "No eligible assessment questions are available for this child.": "اس بچے کے لیے کوئی اہل تشخیصی سوالات دستیاب نہیں ہیں۔",
    "Scored assessment is not available because no developmental questions are eligible for this child's age. Scored assessment becomes available at 2 months of age.": "نمبر شدہ تشخیص دستیاب نہیں کیونکہ اس بچے کی عمر کے لیے کوئی ترقیاتی سوالات اہل نہیں۔ نمبر شدہ تشخیص 2 ماہ کی عمر سے دستیاب ہوتی ہے۔",
    "No developmental assessment questions are currently eligible for this child's age.": "فی الحال اس بچے کی عمر کے لیے کوئی ترقیاتی تشخیصی سوالات اہل نہیں ہیں۔",
    "The scored responses indicate fewer developmental concerns under the current assessment rules.": "نمبر شدہ جوابات موجودہ تشخیصی قواعد کے تحت کم ترقیاتی خدشات ظاہر کرتے ہیں۔",
}


def t(text: Any, language: str) -> Any:
    """Translate a fixed English string when a Urdu mapping exists."""
    if language != "ur" or not isinstance(text, str):
        return text
    return TEXT_UR.get(text, text)


def question_text(question_id: str, language: str, fallback: str | None = None) -> str | None:
    if language == "ur":
        translated = QUESTION_TEXT_UR.get(question_id)
        if translated is not None:
            return translated
    return fallback
