from typing import Any

from app.modules.assessment.domain_mapping import DOMAIN_GROUPS


def aggregate_domain_scores(
    detailed_scores: dict[str, Any],
) -> dict[str, Any]:

    totals = {
        domain: {
            "score": 0,
            "maximum_score": 0,
            "counted_questions": 0,
        }
        for domain in DOMAIN_GROUPS
    }

    for domain, values in detailed_scores.items():

        if domain not in totals:
            raise ValueError(
                f"Unknown main domain: {domain}"
            )

        totals[domain]["score"] += values["score"]
        totals[domain]["maximum_score"] += values["maximum_score"]
        totals[domain]["counted_questions"] += values["counted_questions"]

    results = {}

    for domain, values in totals.items():

        maximum = values["maximum_score"]

        percentage = (
            round(values["score"] / maximum * 100, 2)
            if maximum > 0
            else None
        )

        results[domain] = {
            "concern_percentage": percentage,
            "counted_questions": values["counted_questions"],
            "total_score": values["score"],
            "maximum_score": maximum,
            "status": (
                "available"
                if maximum > 0
                else "insufficient_information"
            ),
        }

    return results
