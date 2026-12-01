from datetime import date

import pytest
from pydantic import ValidationError

from app.modules.assessment import service
from app.modules.assessment.age_calculator import add_months
from app.modules.assessment.drafts import (
    AssessmentNotFoundError,
    DraftConflictError,
    DraftNotFoundError,
    DraftOutdatedError,
)
from app.modules.assessment.schemas import DraftCreateRequest


QUESTIONS = [
    {
        "id": "C1",
        "question_type": "developmental",
        "domain": "communication",
        "text": "Communication item",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 1,
    },
    {
        "id": "C2",
        "question_type": "developmental",
        "domain": "social",
        "text": "Social item 1",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 2,
    },
    {
        "id": "C3",
        "question_type": "developmental",
        "domain": "social",
        "text": "Social item 2",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 3,
    },
    {
        "id": "C4",
        "question_type": "developmental",
        "domain": "cognitive",
        "text": "Cognitive item",
        "is_active": True,
        "min_age_months": 24,
        "max_age_months": 35,
        "display_from_months": None,
        "sort_order": 4,
    },
    {
        "id": "C12",
        "question_type": "parent_concern",
        "domain": "parent_concern",
        "text": "Parent concern",
        "is_active": True,
        "min_age_months": 12,
        "max_age_months": 23,
        "display_from_months": None,
        "sort_order": 5,
    },
]

OPTIONS = [
    {"id": "o_usually", "option_value": "usually", "is_active": True},
    {"id": "o_sometimes", "option_value": "sometimes", "is_active": True},
    {"id": "o_rarely", "option_value": "rarely", "is_active": True},
    {"id": "o_not_sure", "option_value": "not_sure", "is_active": True},
]

RULES = [
    {
        "question_id": question_id,
        "answer_option_id": option_id,
        "score": score,
        "is_counted": is_counted,
    }
    for question_id in ("C1", "C2", "C3")
    for option_id, score, is_counted in (
        ("o_usually", 0, True),
        ("o_sometimes", 1, True),
        ("o_rarely", 2, True),
        ("o_not_sure", 0, False),
    )
]

TOKENS = {
    "token-a": "parent-a",
    "token-b": "parent-b",
}


class FakeDB:
    def __init__(self, dob):
        self.tables = {
            "children": [
                {
                    "id": "child-1",
                    "parent_id": "parent-a",
                    "date_of_birth": dob.isoformat(),
                }
            ],
            "assessment_questions": [dict(item) for item in QUESTIONS],
            "assessment_answer_options": [dict(item) for item in OPTIONS],
            "assessment_question_scoring": [dict(item) for item in RULES],
            "assessment_drafts": [],
            "assessment_history": [],
        }
        self.counters = {
            "assessment_drafts": 0,
            "assessment_history": 0,
        }
        self.clock = 0

    def now(self):
        self.clock += 1
        return f"2026-11-28T10:00:{self.clock:02d}+00:00"

    def next_id(self, table):
        self.counters[table] += 1
        return f"{table}-{self.counters[table]}"

    def client(self, token):
        return FakeClient(self, TOKENS[token])


class FakeClient:
    def __init__(self, db, parent_id):
        self.db = db
        self.parent_id = parent_id

    def table(self, name):
        return FakeQuery(self.db, name, self.parent_id)


class FakeQuery:
    def __init__(self, db, table_name, parent_id):
        self.db = db
        self.table_name = table_name
        self.parent_id = parent_id
        self.filters = []
        self.ordering = None
        self.limit_value = None
        self.insert_data = None
        self.update_data = None

    def select(self, *args, **kwargs):
        return self

    def insert(self, data):
        self.insert_data = dict(data)
        return self

    def update(self, data):
        self.update_data = dict(data)
        return self

    def eq(self, column, value):
        self.filters.append((column, value))
        return self

    def in_(self, column, values):
        self.filters.append((column, set(values)))
        return self

    def order(self, column, desc=False):
        self.ordering = (column, desc)
        return self

    def limit(self, count):
        self.limit_value = count
        return self

    def _matches(self, row):
        for column, value in self.filters:
            actual = row.get(column)
            if isinstance(value, set):
                if actual not in value:
                    return False
            elif actual != value:
                return False
        return True

    def execute(self):
        rows = self.db.tables.setdefault(self.table_name, [])

        if self.insert_data is not None:
            row = dict(self.insert_data)
            row.setdefault("id", self.db.next_id(self.table_name))
            row.setdefault("created_at", self.db.now())
            rows.append(row)
            return type("Result", (), {"data": [row]})()

        visible = rows
        if self.table_name in {"assessment_drafts", "assessment_history"}:
            visible = [
                row for row in rows
                if row.get("parent_id") == self.parent_id
            ]

        matching = [row for row in visible if self._matches(row)]

        if self.update_data is not None:
            for row in matching:
                row.update(self.update_data)
            return type("Result", (), {"data": matching})()

        if self.ordering is not None:
            column, desc = self.ordering
            matching.sort(
                key=lambda row: (row.get(column) is None, row.get(column)),
                reverse=desc,
            )

        if self.limit_value is not None:
            matching = matching[: self.limit_value]

        return type("Result", (), {"data": matching})()


def setup(monkeypatch, months=18):
    db = FakeDB(add_months(date.today(), -months))

    def lookup(token, child_id):
        for child in db.tables["children"]:
            if child["id"] == child_id and child["parent_id"] == TOKENS[token]:
                return child
        raise ValueError(
            "Child not found or you do not have permission to access this child."
        )

    monkeypatch.setattr(service, "get_parent_supabase_client", db.client)
    # History is now written with the server-only client after ownership is
    # verified. The fake service client is not scoped to a single parent.
    monkeypatch.setattr(
        service,
        "get_service_supabase_client",
        lambda: FakeClient(db, None),
    )
    monkeypatch.setattr(service, "get_child_for_assessment", lookup)

    return db


def draft_answers():
    return {"C1": "usually", "C2": "not_sure"}


def draft_clarifications():
    return [
        {
            "question_id": "C2",
            "follow_up_id": "fu-C2-not-sure",
            "response": "observed_occasionally",
            "skipped": False,
        }
    ]


def create_draft(db):
    return service.create_assessment_draft(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=draft_answers(),
        current_question_id="C2",
        clarifications=draft_clarifications(),
    )


def complete_answers():
    return {
        "C1": "usually",
        "C2": "not_sure",
        "C3": "usually",
        "C12": "not_sure",
    }


def test_create_incomplete_draft_without_scoring(monkeypatch):
    db = setup(monkeypatch)

    draft = create_draft(db)

    assert draft["status"] == "active"
    assert draft["child_id"] == "child-1"
    assert draft["parent_id"] == "parent-a"
    assert draft["original_answers"] == draft_answers()
    assert draft["follow_up_responses"] == draft_clarifications()
    assert draft["current_question_id"] == "C2"
    assert draft["age_group"] == "12-23 months"
    assert draft["questionnaire_fingerprint"]
    assert draft["progress"] == {
        "answered_questions": 2,
        "total_questions": 4,
        "percentage": 50.0,
        "remaining_question_ids": ["C3", "C12"],
        "not_sure_question_ids": ["C2"],
        "is_complete": False,
    }
    assert "concern_level" not in draft
    assert "concern_percentage" not in draft
    assert db.tables["assessment_history"] == []


def test_update_draft_and_restore_follow_up_responses(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    updated = service.update_assessment_draft(
        access_token="token-a",
        draft_id=draft["id"],
        answers={**draft_answers(), "C3": "sometimes"},
        current_question_id="C12",
        clarifications=draft_clarifications(),
    )

    assert updated["original_answers"]["C3"] == "sometimes"
    assert updated["current_question_id"] == "C12"
    assert updated["progress"]["answered_questions"] == 3

    resumed = service.get_active_assessment_draft("token-a", "child-1")

    assert resumed["resume"]["resume_status"] == "current"
    assert resumed["resume"]["valid_follow_up_responses"] == draft_clarifications()
    assert resumed["resume"]["current_question_id"] == "C12"
    assert resumed["draft"]["id"] == draft["id"]


def test_duplicate_active_draft_is_prevented(monkeypatch):
    db = setup(monkeypatch)
    create_draft(db)

    with pytest.raises(DraftConflictError, match="already exists"):
        create_draft(db)

    assert len(db.tables["assessment_drafts"]) == 1


def test_invalid_and_age_ineligible_answers_are_rejected(monkeypatch):
    db = setup(monkeypatch)

    with pytest.raises(ValueError, match="unknown or age-ineligible"):
        service.create_assessment_draft(
            access_token="token-a",
            parent_id="parent-a",
            child_id="child-1",
            answers={"C4": "usually"},
        )

    with pytest.raises(ValueError, match="invalid values"):
        service.create_assessment_draft(
            access_token="token-a",
            parent_id="parent-a",
            child_id="child-1",
            answers={"C1": "maybe"},
        )


def test_resume_detects_age_group_change_without_discarding_answers(monkeypatch):
    db = setup(monkeypatch)
    create_draft(db)

    db.tables["children"][0]["date_of_birth"] = add_months(
        date.today(), -24
    ).isoformat()

    with pytest.raises(DraftOutdatedError) as error:
        service.update_assessment_draft(
            access_token="token-a",
            draft_id=db.tables["assessment_drafts"][0]["id"],
            answers={"C4": "usually"},
        )

    assert error.value.details["age_group_changed"] is True
    assert error.value.details["valid_answers"] == {}
    assert error.value.details["invalid_answers"] == draft_answers()

    resumed = service.get_active_assessment_draft("token-a", "child-1")

    assert resumed["resume"]["resume_status"] == "restart_required"
    assert resumed["resume"]["requires_restart"] is True
    assert resumed["resume"]["invalid_answers"] == draft_answers()
    assert resumed["resume"]["current_question_id"] is None
    assert resumed["draft"]["original_answers"] == draft_answers()


def test_resume_detects_questionnaire_change_and_keeps_valid_answers(monkeypatch):
    db = setup(monkeypatch)
    create_draft(db)

    db.tables["assessment_questions"][0]["sort_order"] = 99

    resumed = service.get_active_assessment_draft("token-a", "child-1")

    assert resumed["resume"]["questionnaire_changed"] is True
    assert resumed["resume"]["age_group_changed"] is False
    assert resumed["resume"]["resume_status"] == "needs_review"
    assert resumed["resume"]["valid_answers"] == draft_answers()
    assert resumed["warnings"]


def test_discard_draft(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    discarded = service.discard_assessment_draft("token-a", draft["id"])

    assert discarded["status"] == "discarded"
    assert discarded["discarded_at"]

    with pytest.raises(DraftNotFoundError):
        service.get_active_assessment_draft("token-a", "child-1")


def test_successful_submission_completes_draft_and_is_idempotent(monkeypatch):
    db = setup(monkeypatch)
    draft = service.create_assessment_draft(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
    )

    submission = service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        confirmed_answers={
            "C1": "usually",
            "C2": "sometimes",
            "C3": "usually",
            "C12": "not_sure",
        },
        draft_id=draft["id"],
    )

    result = submission["result"]
    assert submission["duplicate_submission"] is False
    assert result["assessment_id"]
    assert result["draft_completed"] is True
    assert result["counted_answers"] == 3

    stored_draft = db.tables["assessment_drafts"][0]
    assert stored_draft["status"] == "completed"
    assert stored_draft["completed_assessment_id"] == result["assessment_id"]
    assert stored_draft["completed_at"]
    assert len(db.tables["assessment_history"]) == 1
    assert db.tables["assessment_history"][0]["draft_id"] == draft["id"]
    assert db.tables["assessment_history"][0]["answers"]["C2"] == "sometimes"

    retry = service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        confirmed_answers={
            "C1": "usually",
            "C2": "sometimes",
            "C3": "usually",
            "C12": "not_sure",
        },
        draft_id=draft["id"],
    )

    assert retry["duplicate_submission"] is True
    assert retry["assessment"]["assessment_id"] == result["assessment_id"]
    assert len(db.tables["assessment_history"]) == 1


def test_submission_never_inserts_history_with_the_parent_jwt(monkeypatch):
    db = setup(monkeypatch)

    class ForbiddenHistoryInsertQuery:
        def __init__(self, inner):
            self.inner = inner

        def insert(self, data):  # pragma: no cover - must never run
            raise AssertionError(
                "The parent JWT must not insert assessment_history"
            )

        def __getattr__(self, name):
            return getattr(self.inner, name)

    class ParentReadOnlyProxy:
        def __init__(self, inner):
            self.inner = inner

        def table(self, name):
            query = self.inner.table(name)
            if name == "assessment_history":
                return ForbiddenHistoryInsertQuery(query)
            return query

    monkeypatch.setattr(
        service,
        "get_parent_supabase_client",
        lambda token: ParentReadOnlyProxy(db.client(token)),
    )

    draft = create_draft(db)

    submission = service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        confirmed_answers={
            "C1": "usually",
            "C2": "sometimes",
            "C3": "usually",
            "C12": "not_sure",
        },
        draft_id=draft["id"],
    )

    assert submission["duplicate_submission"] is False
    assert db.tables["assessment_drafts"][0]["status"] == "completed"
    assert db.tables["assessment_drafts"][0]["completed_assessment_id"] == (
        submission["result"]["assessment_id"]
    )
    assert len(db.tables["assessment_history"]) == 1

    retry = service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        draft_id=draft["id"],
    )

    assert retry["duplicate_submission"] is True
    assert len(db.tables["assessment_history"]) == 1


def test_submission_recovers_history_inserted_before_draft_completion(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    db.tables["assessment_history"].append(
        {
            "id": "assessment-recovered",
            "child_id": "child-1",
            "parent_id": "parent-a",
            "draft_id": draft["id"],
            "created_at": "2026-11-28T09:00:00+00:00",
            "age_years": 1,
            "age_months": 6,
            "total_months": 18,
            "age_group": "12-23 months",
            "answers": complete_answers(),
            "concern_level": "low",
            "concern_percentage": 10.0,
            "domains": {},
            "main_domains": {},
            "parent_concerns": [],
            "disclaimer": "Not a diagnosis.",
            "guidance": {},
            "assessment_metadata": None,
        }
    )

    recovered = service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        draft_id=draft["id"],
    )

    assert recovered["duplicate_submission"] is True
    assert recovered["assessment"]["assessment_id"] == "assessment-recovered"
    assert db.tables["assessment_drafts"][0]["status"] == "completed"
    assert len(db.tables["assessment_history"]) == 1


def test_outdated_draft_cannot_bypass_submission_eligibility(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    db.tables["assessment_questions"][0]["sort_order"] = 99

    with pytest.raises(DraftOutdatedError, match="outdated"):
        service.submit_child_assessment(
            access_token="token-a",
            parent_id="parent-a",
            child_id="child-1",
            answers=complete_answers(),
            clarifications=draft_clarifications(),
            confirmed_answers={
                "C1": "usually",
                "C2": "sometimes",
                "C3": "usually",
                "C12": "not_sure",
            },
            draft_id=draft["id"],
        )

    assert db.tables["assessment_history"] == []
    assert db.tables["assessment_drafts"][0]["status"] == "active"


def test_completed_draft_cannot_be_updated_or_discarded(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        confirmed_answers={
            "C1": "usually",
            "C2": "sometimes",
            "C3": "usually",
            "C12": "not_sure",
        },
        draft_id=draft["id"],
    )

    with pytest.raises(DraftConflictError, match="active"):
        service.update_assessment_draft(
            access_token="token-a",
            draft_id=draft["id"],
            answers=complete_answers(),
        )

    with pytest.raises(DraftConflictError, match="active"):
        service.discard_assessment_draft("token-a", draft["id"])


def test_concurrent_duplicate_key_retry_returns_stored_assessment(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    db.tables["assessment_history"].append(
        {
            "id": "assessment-concurrent",
            "child_id": "child-1",
            "parent_id": "parent-a",
            "draft_id": draft["id"],
            "created_at": "2026-11-28T10:30:00+00:00",
            "age_years": 1,
            "age_months": 6,
            "total_months": 18,
            "age_group": "12-23 months",
            "answers": complete_answers(),
            "concern_level": "low",
            "concern_percentage": 10.0,
            "domains": {},
            "main_domains": {},
            "parent_concerns": [],
            "disclaimer": "Not a diagnosis.",
            "guidance": {},
            "assessment_metadata": None,
        }
    )

    real_history_for_draft = service._history_for_draft
    calls = {"count": 0}

    def miss_precheck_then_find(client, draft_id):
        calls["count"] += 1
        if calls["count"] == 1:
            return None
        return real_history_for_draft(client, draft_id)

    class DuplicateHistoryError(Exception):
        code = "23505"

    def duplicate_insert(*args, **kwargs):
        raise DuplicateHistoryError(
            'duplicate key value violates unique constraint "assessment_history_draft_id_key"'
        )

    monkeypatch.setattr(service, "_history_for_draft", miss_precheck_then_find)
    monkeypatch.setattr(service, "save_assessment_history", duplicate_insert)

    retry = service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        confirmed_answers={
            "C1": "usually",
            "C2": "sometimes",
            "C3": "usually",
            "C12": "not_sure",
        },
        draft_id=draft["id"],
    )

    assert retry["duplicate_submission"] is True
    assert retry["assessment"]["assessment_id"] == "assessment-concurrent"
    assert db.tables["assessment_drafts"][0]["status"] == "completed"
    assert len(db.tables["assessment_history"]) == 1


def test_individual_assessment_details(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    submission = service.submit_child_assessment(
        access_token="token-a",
        parent_id="parent-a",
        child_id="child-1",
        answers=complete_answers(),
        clarifications=draft_clarifications(),
        confirmed_answers={
            "C1": "usually",
            "C2": "sometimes",
            "C3": "usually",
            "C12": "not_sure",
        },
        draft_id=draft["id"],
    )

    details = service.get_assessment_details(
        "token-a",
        submission["result"]["assessment_id"],
    )

    assert details["assessment_id"] == submission["result"]["assessment_id"]
    assert details["child_id"] == "child-1"
    assert details["assessment_date"]
    assert details["age_at_assessment"]["total_months"] == 18
    assert details["original_answers"]["C2"] == "not_sure"
    assert details["confirmed_answers"]["C2"] == "sometimes"
    assert details["follow_up_responses"] == draft_clarifications()
    assert details["concern"]["level"] in {"low", "moderate", "high"}
    assert set(details["domain_results"]) == {
        "communication",
        "social",
        "cognitive",
        "motor",
        "behavioral",
    }
    assert details["response_coverage_percentage"] == 100.0
    assert details["information_status"] == "sufficient"
    assert details["guidance"]
    assert details["age_based_activities"]["age_group"] == "12-23 months"
    assert details["parent_concerns"]
    assert details["medical_disclaimer"]
    assert details["metadata_available"] is True


def test_historical_details_without_metadata_do_not_fabricate(monkeypatch):
    db = setup(monkeypatch)

    db.tables["assessment_history"].append(
        {
            "id": "legacy-1",
            "child_id": "child-1",
            "parent_id": "parent-a",
            "created_at": "2026-01-01T00:00:00+00:00",
            "age_years": 1,
            "age_months": 0,
            "total_months": 12,
            "age_group": "12-23 months",
            "answers": {"C1": "usually", "C2": "sometimes", "C3": "usually"},
            "concern_level": "low",
            "concern_percentage": 10.0,
            "domains": {"communication": {"concern_percentage": 0.0}},
            "main_domains": {"communication": {"concern_percentage": 0.0}},
            "parent_concerns": [],
            "disclaimer": "Not a diagnosis.",
            "guidance": {"age_guidance": {"age_group": "12-23 months"}},
        }
    )

    details = service.get_assessment_details("token-a", "legacy-1")

    assert details["metadata_available"] is False
    assert details["original_answers"] is None
    assert details["follow_up_responses"] is None
    assert details["response_coverage_percentage"] is None
    assert details["information_status"] is None
    assert details["confirmed_answers"] == {
        "C1": "usually",
        "C2": "sometimes",
        "C3": "usually",
    }
    assert details["concern"]["level"] == "low"
    assert details["domain_results"]


def test_cross_parent_access_is_denied(monkeypatch):
    db = setup(monkeypatch)
    draft = create_draft(db)

    with pytest.raises(DraftNotFoundError):
        service.get_active_assessment_draft("token-b", "child-1")

    with pytest.raises(DraftNotFoundError):
        service.discard_assessment_draft("token-b", draft["id"])

    with pytest.raises(ValueError, match="not found"):
        service.create_assessment_draft(
            access_token="token-b",
            parent_id="parent-b",
            child_id="child-1",
            answers={"C1": "usually"},
        )

    db.tables["assessment_history"].append(
        {
            "id": "assessment-a",
            "child_id": "child-1",
            "parent_id": "parent-a",
            "answers": {},
            "concern_level": "low",
            "concern_percentage": 0,
        }
    )

    with pytest.raises(AssessmentNotFoundError):
        service.get_assessment_details("token-b", "assessment-a")


def test_draft_schema_rejects_invalid_answer_values():
    with pytest.raises(ValidationError):
        DraftCreateRequest(child_id="child-1", answers={"C1": "maybe"})
