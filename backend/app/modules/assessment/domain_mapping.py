DOMAIN_GROUPS = {
    "communication": {
        "A4", "A5", "A6", "A7",
        "B1", "B5", "B6", "B7",
        "C1", "C7", "C8",
        "D1", "D2", "D3",
        "E1", "E2", "E3", "E4",
    },
    "social": {
        "A1", "A2", "A8",
        "B2", "B3", "B4", "B8", "B10",
        "C2", "C3", "C4", "C5", "C6",
        "D4", "D5", "D6", "D7",
        "E5", "E6",
    },
    "cognitive": {
        "A3", "B9", "C9",
        "D8", "D10", "E7",
    },
    "motor": {
        "A10", "A11", "B11",
        "C11", "D11", "E10", "E11",
    },
    "behavioral": {
        "A9", "C10", "D9", "E8", "E9",
    },
}

PARENT_CONCERN_IDS = {
    "A12", "B12", "C12", "D12", "E12",
}

QUESTION_DOMAIN_MAP = {
    question_id: domain
    for domain, question_ids in DOMAIN_GROUPS.items()
    for question_id in question_ids
}


def get_main_domain(question_id: str) -> str:

    if question_id in PARENT_CONCERN_IDS:
        return "parent_concern"

    if question_id not in QUESTION_DOMAIN_MAP:
        raise ValueError(
            f"Unknown question ID: {question_id}"
        )

    return QUESTION_DOMAIN_MAP[question_id]
