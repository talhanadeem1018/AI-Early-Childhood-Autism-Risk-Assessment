from typing import Any

from app.modules.assessment.age_guidance import generate_age_guidance
from app.modules.assessment.age_groups import SCORED_ASSESSMENT_MIN_MONTHS


def generate_assessment_guidance(
    result: dict[str, Any],
) -> dict[str, Any]:

    concern_level = result["concern_level"]
    not_sure_answers = result["not_sure_answers"]

    guidance_rules = {
        "low": {
            "title": "Low Developmental Concern",
            "explanation": (
                "The scored responses indicate fewer developmental "
                "concerns under the current assessment rules."
            ),
            "recommendations": [
                "Continue regular developmental monitoring.",
                "Encourage age-appropriate play and interaction.",
                "Discuss any developmental concerns with a pediatrician.",
            ],
        },
        "moderate": {
            "title": "Moderate Developmental Concern",
            "explanation": (
                "The scored responses indicate some developmental "
                "concerns that may require further attention."
            ),
            "recommendations": [
                "Observe the child's developmental progress.",
                "Encourage age-appropriate learning activities.",
                "Discuss the assessment results with a pediatrician.",
            ],
        },
        "high": {
            "title": "High Developmental Concern",
            "explanation": (
                "The scored responses indicate more developmental "
                "concerns under the current assessment rules."
            ),
            "recommendations": [
                "Arrange a professional developmental evaluation.",
                "Share the assessment results with a pediatrician.",
                "Continue supportive, age-appropriate interaction.",
            ],
        },
        "insufficient_information": {
            "title": "Insufficient Information for Assessment",
            "explanation": (
                "Not enough developmental answers could be scored to "
                "produce a concern level. This is not a low-concern result; "
                "it means the available information is incomplete."
            ),
            "recommendations": [
                "Answer the developmental questions with Usually, Sometimes, "
                "or Rarely when possible, rather than Not Sure.",
                "Observe the child across daily routines and note any "
                "recurring concerns.",
                "Discuss any persistent concerns with a pediatrician.",
            ],
        },
    }

    if concern_level not in guidance_rules:
        raise ValueError("Invalid concern level.")

    guidance = guidance_rules[concern_level]

    warnings = list(result.get("warnings") or [])

    if not warnings:
        if not_sure_answers > 0:
            warnings.append(
                "Some answers were marked Not Sure. "
                "The result may not fully reflect the child's development."
            )

        if result.get("counted_answers") == 1:
            warnings.append(
                "Only one developmental answer was scored. "
                "There is insufficient information for a reliable "
                "interpretation."
            )

    return {
        "title": guidance["title"],
        "explanation": guidance["explanation"],
        "recommendations": guidance["recommendations"],
        "warnings": warnings,
        "age_guidance": (
            generate_age_guidance(result["age"]["total_months"])
            if result.get("age") is not None
            else None
        ),
        "domain_guidance": generate_domain_guidance(result.get("main_domains", {})),
        "disclaimer": (
            "This guidance is based on an unvalidated developmental "
            "monitoring assessment. It is not a medical diagnosis "
            "and cannot confirm or rule out autism."
        ),
    }


def generate_unavailable_assessment_guidance(
    total_months: int,
) -> dict[str, Any]:
    """General developmental guidance when no scored assessment is possible."""

    return {
        "title": "Scored Assessment Not Available",
        "explanation": (
            "A scored developmental assessment cannot be completed at this "
            "age because no developmental questionnaire questions are "
            "eligible. Scored assessment becomes available at "
            f"{SCORED_ASSESSMENT_MIN_MONTHS} months of age. This is not a "
            "low-concern result."
        ),
        "recommendations": [
            "Talk, sing and respond to your baby's sounds and expressions.",
            "Provide supervised tummy time while your baby is awake.",
            "Respond calmly and consistently to feeding and comfort needs.",
            "Attend routine well-baby check-ups and discuss any concerns.",
        ],
        "warnings": [],
        "age_guidance": generate_age_guidance(total_months),
        "domain_guidance": [],
        "disclaimer": (
            "This is general developmental guidance, not a medical "
            "diagnosis or a scored assessment result."
        ),
    }


def generate_domain_guidance(
    domains: dict[str, Any],
) -> list[dict[str, Any]]:

    domain_rules = {
        "communication": [
            "Talk to your child during daily routines.",
            "Encourage age-appropriate sounds, gestures and communication.",
        ],
        "social": [
            "Encourage interactive play with familiar people.",
            "Practice age-appropriate turn-taking activities.",
        ],
        "cognitive": [
            "Encourage age-appropriate learning through play.",
            "Provide safe opportunities for exploration.",
        ],
        "motor": [
            "Encourage safe, age-appropriate physical activities.",
            "Provide supervised opportunities to practice movement.",
        ],
        "behavioral": [
            "Maintain predictable daily routines.",
            "Observe and record recurring behavioral concerns.",
        ],
    }

    recommendations = []

    for domain, activities in domain_rules.items():

        data = domains.get(domain, {})
        percentage = data.get("concern_percentage")
        counted = data.get("counted_questions", 0)

        if counted == 0 or percentage is None:
            recommendations.append({
                "domain": domain,
                "concern_percentage": None,
                "status": "insufficient_information",
                "recommendations": [
                    "More observations are needed for this domain."
                ],
            })
            continue

        recommendations.append({
            "domain": domain,
            "concern_percentage": percentage,
            "status": "available",
            "recommendations": activities,
        })

    recommendations.sort(
        key=lambda item: (
            item["concern_percentage"]
            if item["concern_percentage"] is not None
            else -1
        ),
        reverse=True,
    )

    return recommendations



