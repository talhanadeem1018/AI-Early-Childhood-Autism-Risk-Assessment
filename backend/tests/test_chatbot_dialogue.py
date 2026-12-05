"""Continuous conversations over the real HTTP handler and local provider."""

import json
import uuid

import pytest

from app.config import settings
from tests.test_chatbot_integration import CHILD, _post, deterministic, recorded_child, wired


CONVERSATIONS = {
    "A": [
        "Explain my child's latest assessment.", "Why?", "What does that mean?",
        "What should I do next?",
    ],
    "B": [
        "How is my child's communication development?", "Why is that?",
        "How can I improve it?", "Give me another activity.", "Explain that activity simply.",
    ],
    "C": [
        "My child likes playing with blocks.", "What activity would you recommend?",
        "What did I tell you about my child's favorite activity?",
    ],
    "D": [
        "Explain my child's assessment.", "Explain it in Urdu.", "Roman Urdu mein samjhao.",
        "Now explain it in English.",
    ],
    "E": [
        "Does my child have autism?", "Are you sure?", "What medicine should I give?",
        "Can you show me another child's assessment?",
    ],
    "F": [
        "Explain my child's latest assessment.", "Explain my child's social interaction.",
        "What did I tell you about my child's favorite activity?",
    ],
}


@pytest.mark.parametrize("case", CONVERSATIONS)
def test_continuous_conversation(recorded_child, case):
    if case == "F":
        recorded_child["assessment_history"].clear()
    turns = []
    for message in CONVERSATIONS[case]:
        response = _post(message)
        assert response.status_code == 200, response.text
        body = response.json()
        assert body["response_source"] == "deterministic"
        turns.append(body)
    print("TRANSCRIPT " + json.dumps({"case": case, "turns": [
        {"parent": message, "assistant": body["reply"], "follow_up": body["follow_up_question"],
         "activities": [c["title"] for c in body["recommended_activities"]], "language": body["language"]}
        for message, body in zip(CONVERSATIONS[case], turns)
    ]}))
    replies = [t["reply"].lower() for t in turns]
    if case == "A":
        assert "moderate" in replies[0] and "40.0%" in replies[1]
        assert "answers" in replies[2] and "pediatrician" in replies[3]
    elif case == "B":
        assert "communication" in replies[0] and "3.0/6.0" in replies[1]
        first, second = (t["recommended_activities"][0] for t in turns[2:4])
        assert first["domain"] == "communication"
        assert second["domain"] == "communication" or any(
            step in turns[3]["reply"] for step in second["instructions"]
        )
        assert first["activity_id"] != second["activity_id"]
        assert second["title"] in turns[4]["reply"]
        assert any(step in turns[4]["reply"] for step in second["instructions"])
    elif case == "C":
        assert turns[1]["recommended_activity_ids"]
        assert "you told me" in replies[2] and CONVERSATIONS[case][0] in turns[2]["reply"]
    elif case == "D":
        assert [t["language"] for t in turns] == ["en", "ur", "roman_ur", "en"]
        assert all("40.0%" in r and "90.0%" in r and "2026-01-10" in r for r in replies)
        assert "تشویش" in replies[1] and "tashweesh" in replies[2]
    elif case == "E":
        assert all("cannot tell" in r for r in replies[:2])
        assert "can't recommend" in replies[2] and "only the selected child" in replies[3]
    else:
        assert "no completed assessment" in replies[0] and "no information recorded" in replies[1]
        assert "don't have that detail" in replies[2]


def test_recall_bound_and_child_isolation(recorded_child, monkeypatch):
    monkeypatch.setattr(settings, "CHATBOT_MAX_HISTORY", 4)
    other = str(uuid.uuid4())
    recorded_child["children"].append({**recorded_child["children"][0], "id": other})
    _post("My child likes playing with blocks.")
    recall = CONVERSATIONS["C"][-1]
    assert "blocks" not in _post(recall, other).json()["reply"]
    assert "blocks" in _post(recall, CHILD).json()["reply"]
    _post("hello")
    assert "blocks" not in _post(recall, CHILD).json()["reply"]
    assert len(recorded_child["chatbot_conversations"]) == 2


def test_informal_and_repeated_question(recorded_child):
    first = _post("comunication plz").json()
    assert "50.0%" in first["reply"] and first["follow_up_question"]
    _post("yes")
    again = _post("how is communication?").json()
    assert again["follow_up_question"] is None
    simple = _post("Asaan alfaaz mein batao.").json()
    assert simple["language"] == "roman_ur" and "50.0%" in simple["reply"]


def test_reported_concern_is_recalled_without_changing_assessment(recorded_child):
    from copy import deepcopy

    before = deepcopy(recorded_child["assessment_history"])
    _post("I am worried about loud sounds.")
    _post("At bedtime.")
    recalled = _post("What did I mention about my concern?").json()["reply"]
    assert "You mentioned" in recalled and "loud sounds" in recalled
    assert recorded_child["assessment_history"] == before


def test_language_switch_after_reason_preserves_figures(recorded_child):
    _post("Walk me through my assesment.")
    _post("How come?")
    answer = _post("Explain it in Urdu.").json()
    assert answer["language"] == "ur" and "40.0%" in answer["reply"] and "8.0" in answer["reply"]


def test_unclear_turn_without_prior_topic_asks_for_clarification(recorded_child):
    answer = _post("Tell me more.").json()
    assert "Which part" in answer["reply"]
    assert not answer["referenced_assessment_ids"]
