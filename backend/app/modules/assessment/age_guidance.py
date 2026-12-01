from typing import Any

from app.modules.assessment.age_groups import get_age_group


AGE_GUIDANCE = {
    "0-5 months": {
        "communication": "Talk softly and respond to your baby's sounds.",
        "social": "Smile and interact face-to-face with your baby.",
        "cognitive": "Offer safe, age-appropriate visual stimulation.",
        "motor": "Encourage supervised tummy time while awake.",
        "behavioral": "Respond calmly to your baby's comfort needs.",
    },
    "6-11 months": {
        "communication": "Repeat your baby's sounds and name familiar objects.",
        "social": "Play peek-a-boo and simple interactive games.",
        "cognitive": "Encourage exploration using safe, age-appropriate toys.",
        "motor": "Provide supervised floor play and movement opportunities.",
        "behavioral": "Maintain consistent feeding and sleeping routines.",
    },
    "12-23 months": {
        "communication": "Name familiar objects and encourage simple gestures and words.",
        "social": "Encourage simple turn-taking games with familiar people.",
        "cognitive": "Explore picture books and simple cause-and-effect toys.",
        "motor": "Provide safe, supervised opportunities for movement.",
        "behavioral": "Use predictable routines and calm responses.",
    },
    "24-35 months": {
        "communication": "Encourage simple conversations during daily activities.",
        "social": "Practice sharing and taking turns during play.",
        "cognitive": "Introduce simple matching and sorting activities.",
        "motor": "Encourage supervised walking, dancing and ball play.",
        "behavioral": "Help your child express feelings using simple words.",
    },
    "36-60 months": {
        "communication": "Read short stories and encourage your child to describe events.",
        "social": "Encourage cooperative play with other children.",
        "cognitive": "Introduce simple puzzles and imaginative play.",
        "motor": "Encourage drawing and supervised physical play.",
        "behavioral": "Practice naming emotions and following simple routines.",
    },
}


def generate_age_guidance(
    total_months: int,
) -> dict[str, Any]:

    age_group = get_age_group(total_months)

    return {
        "age_group": age_group["label"],
        "total_months": total_months,
        "activities": AGE_GUIDANCE[age_group["label"]].copy(),
        "disclaimer": (
            "These are general developmental support activities, "
            "not individualized medical treatment."
        ),
    }
