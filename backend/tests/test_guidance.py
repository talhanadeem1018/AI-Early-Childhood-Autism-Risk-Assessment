from app.modules.assessment.age_guidance import generate_age_guidance
from app.modules.assessment.guidance import (
    generate_assessment_guidance,
    generate_domain_guidance,
    generate_unavailable_assessment_guidance,
)


def base_result(**overrides):
    result = {
        "concern_level": "low",
        "not_sure_answers": 0,
        "counted_answers": 5,
        "warnings": [],
        "age": {"total_months": 20},
        "main_domains": {
            "communication": {
                "concern_percentage": 10.0,
                "counted_questions": 2,
            },
            "social": {
                "concern_percentage": None,
                "counted_questions": 0,
            },
            "cognitive": {
                "concern_percentage": 30.0,
                "counted_questions": 1,
            },
            "motor": {
                "concern_percentage": None,
                "counted_questions": 0,
            },
            "behavioral": {
                "concern_percentage": 50.0,
                "counted_questions": 1,
            },
        },
    }
    result.update(overrides)
    return result


def test_existing_concern_level_guidance():
    assert generate_assessment_guidance(base_result())["title"] == (
        "Low Developmental Concern"
    )
    assert generate_assessment_guidance(
        base_result(concern_level="moderate")
    )["title"] == "Moderate Developmental Concern"
    assert generate_assessment_guidance(
        base_result(concern_level="high")
    )["title"] == "High Developmental Concern"


def test_insufficient_information_guidance_does_not_crash():
    guidance = generate_assessment_guidance(
        base_result(
            concern_level="insufficient_information",
            counted_answers=0,
            not_sure_answers=6,
            warnings=["No developmental answers could be scored."],
        )
    )

    assert guidance["title"] == "Insufficient Information for Assessment"
    assert "not a low-concern result" in guidance["explanation"]
    assert guidance["warnings"] == ["No developmental answers could be scored."]
    assert guidance["disclaimer"]


def test_age_specific_guidance_at_60_months():
    result = base_result(age={"total_months": 60})

    guidance = generate_assessment_guidance(result)

    assert guidance["age_guidance"]["age_group"] == "36-60 months"
    assert guidance["age_guidance"]["total_months"] == 60


def test_unavailable_assessment_guidance_is_general_and_non_diagnostic():
    guidance = generate_unavailable_assessment_guidance(1)

    assert guidance["title"] == "Scored Assessment Not Available"
    assert "2 months" in guidance["explanation"]
    assert "not a low-concern result" in guidance["explanation"]
    assert guidance["recommendations"]
    assert guidance["age_guidance"]["age_group"] == "0-5 months"
    assert guidance["age_guidance"]["total_months"] == 1
    assert "not a medical diagnosis" in guidance["disclaimer"]


def test_domain_guidance_handles_missing_domain_information():
    guidance = generate_domain_guidance(
        {
            "communication": {
                "concern_percentage": 20.0,
                "counted_questions": 2,
            },
            "social": {
                "concern_percentage": None,
                "counted_questions": 0,
            },
        }
    )

    by_domain = {item["domain"]: item for item in guidance}

    assert by_domain["communication"]["status"] == "available"
    assert by_domain["social"]["status"] == "insufficient_information"
    assert by_domain["motor"]["status"] == "insufficient_information"


def test_guidance_for_age_60_activities():
    guidance = generate_age_guidance(60)
    assert guidance["age_group"] == "36-60 months"
    assert "cognitive" in guidance["activities"]
