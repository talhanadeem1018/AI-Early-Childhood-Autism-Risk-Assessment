"""Single persistent conversation per authenticated child, using the real API and an in-memory store."""
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.main import app
from tests.test_chatbot_integration import CHILD, PARENT, deterministic, wired


@pytest.fixture
def sibling(deterministic):
    row = {**deterministic.tables["children"][0], "id": "sibling", "child_name": "Bilal"}
    deterministic.tables["children"].append(row)
    return row["id"]


def post(message, child=CHILD, **fields):
    return TestClient(app).post("/api/v1/chatbot/message", json={
        "message": message, "child_id": child, **fields,
    })


def history(child=CHILD, **params):
    return TestClient(app).get(f"/api/v1/chatbot/history/{child}", params=params)


def send(message, child=CHILD, **fields):
    response = post(message, child, **fields)
    assert response.status_code == 200, response.text
    return response.json()


def test_one_conversation_for_repeated_messages(deterministic):
    send("hello")
    send("hello again")
    conversation, = deterministic.tables["chatbot_conversations"]
    assert (conversation["child_id"], conversation["parent_id"]) == (CHILD, PARENT)
    messages = history().json()
    assert [m["role"] for m in messages] == ["user", "assistant", "user", "assistant"]
    assert {m["conversation_id"] for m in messages} == {conversation["id"]}


def test_history_is_chronological_and_paginated(deterministic):
    send("first message")
    send("second message")
    rows = history().json()
    assert [m["content"] for m in rows if m["role"] == "user"] == ["first message", "second message"]
    assert [m["created_at"] for m in rows] == sorted(m["created_at"] for m in rows)
    assert history(limit=2, offset=2).json() == rows[2:]


def test_memory_persists_across_clients_for_one_child(deterministic):
    send("My child likes playing with wooden trains.")
    recalled = send("What did I tell you about my child's favorite activity?")
    assert "wooden trains" in recalled["reply"].lower()
    assert len(history().json()) == 4


def test_switching_children_preserves_each_history(sibling):
    send("first message")
    saved = history().json()
    assert history(sibling).json() == []
    send("sibling message", sibling)
    assert history().json() == saved
    rows = history(sibling).json()
    assert len(rows) == 2 and rows[0]["content"] == "sibling message"
    assert rows[0]["conversation_id"] != saved[0]["conversation_id"]


def test_first_turn_has_persisted_assessment_context(deterministic):
    reply = send("Explain my child's latest assessment.")
    assert reply["child_name"] == "Ayesha"
    assert "moderate" in reply["reply"].lower() and "40" in reply["reply"]
    assert history().json()[1]["content"] == reply["reply"]


def test_existing_conversation_is_reused(deterministic):
    existing = str(uuid4())
    deterministic.tables["chatbot_conversations"].append({"id": existing, "child_id": CHILD, "parent_id": PARENT})
    send("hello")
    assert {m["conversation_id"] for m in history().json()} == {existing}
    assert len(deterministic.tables["chatbot_conversations"]) == 1


def test_existing_conversation_compatibility(deterministic):
    legacy = TestClient(app).post("/api/v1/chatbot/message", json={"message": "hi", "child_id": CHILD})
    assert legacy.status_code == 200, legacy.text
    response = history()
    assert response.status_code == 200
    assert len(response.json()) == 2


def test_foreign_parent_cannot_read_or_append(deterministic, sibling):
    send("private family turn", sibling)
    before = list(deterministic.tables["chatbot_messages"])
    deterministic.tables["children"][1]["parent_id"] = "other-parent"
    deterministic.tables["chatbot_conversations"][0]["parent_id"] = "other-parent"
    assert history(sibling).status_code == 403
    assert post("hello", sibling).status_code == 403
    assert deterministic.tables["chatbot_messages"] == before


def test_conversation_hint_cannot_redirect_a_child_request(deterministic, sibling):
    send("private sibling turn", sibling)
    sibling_history = history(sibling).json()
    hint = sibling_history[0]["conversation_id"]
    reply = send("hello", conversation_id=hint)
    assert reply["child_id"] == CHILD
    selected = history(conversation_id=hint).json()
    assert [m["content"] for m in selected if m["role"] == "user"] == ["hello"]
    assert all(m["conversation_id"] != hint for m in selected)
    assert history(sibling).json() == sibling_history


def test_memory_is_isolated_between_children(sibling):
    send("My child likes playing with wooden trains.")
    question = "What did I tell you about my child's favorite activity?"
    assert "wooden trains" not in send(question, sibling)["reply"].lower()
    assert "wooden trains" in send(question)["reply"].lower()


def test_request_ids_remain_scoped_when_routing_between_children(sibling):
    rid = str(uuid4())
    first = send("Ayesha's turn", request_id=rid)
    second = send("Bilal's turn", sibling, request_id=rid)
    assert (first["child_name"], second["child_name"]) == ("Ayesha", "Bilal")
    assert send("Ayesha's turn", request_id=rid) == first
    assert [m["content"] for m in history().json() if m["role"] == "user"] == ["Ayesha's turn"]
    assert [m["content"] for m in history(sibling).json() if m["role"] == "user"] == ["Bilal's turn"]
    assert len(history().json()) == len(history(sibling).json()) == 2
