"""Security-regression tests for the Batch 4 hardening work.

These tests use mocked database and Storage clients. They prove the Python
write path and the migration's intent, not live PostgreSQL or Storage
behaviour. Live RLS/Storage verification remains a manual staging step.
"""

from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.modules.assessment import service
from app.modules.reports import cleanup, storage
from app.supabase_client import (
    ServiceRoleNotConfiguredError,
    get_service_supabase_client,
)


MIGRATIONS = Path(__file__).resolve().parents[1] / "migrations"
HISTORY_MIGRATION = (
    MIGRATIONS / "20261128_assessment_history_trusted_writes.sql"
)
REPORT_MIGRATION = MIGRATIONS / "20261128_assessment_reports.sql"

PARENT_ID = "parent-a"
OTHER_PARENT_ID = "parent-b"
CHILD_ID = "child-1"
ASSESSMENT_ID = "assessment-1"


def normalised_sql(path: Path) -> str:
    return " ".join(path.read_text(encoding="utf-8").lower().split())


def assessment_result() -> dict:
    return {
        "age": {
            "age_years": 1,
            "age_months": 6,
            "total_months": 18,
            "age_group": "12-23 months",
        },
        "concern_level": "low",
        "concern_percentage": 10.0,
        "total_score": 1,
        "maximum_score": 4,
        "counted_answers": 3,
        "not_sure_answers": 0,
        "domains": {},
        "main_domains": {},
        "parent_concerns": [],
        "disclaimer": "Not a diagnosis.",
        "guidance": {},
        "eligible_developmental_questions": 3,
        "response_coverage_percentage": 100.0,
        "information_status": "sufficient",
        "domain_coverage": {},
        "warnings": [],
        "original_answers": {},
        "confirmed_answers": {"C1": "usually"},
        "clarifications": [],
        "response_patterns": [],
    }


class RecordingQuery:
    def __init__(self, db, table_name):
        self.db = db
        self.table_name = table_name
        self.filters = []
        self.insert_data = None
        self.limit_value = None

    def select(self, *args, **kwargs):
        return self

    def eq(self, column, value):
        self.filters.append((column, value))
        return self

    def in_(self, column, values):
        self.filters.append((column, set(values)))
        return self

    def limit(self, count):
        self.limit_value = count
        return self

    def insert(self, data):
        self.insert_data = dict(data)
        return self

    def execute(self):
        if self.insert_data is not None:
            self.db.inserts.append((self.table_name, dict(self.insert_data)))
            row = dict(self.insert_data)
            row.setdefault("id", self.db.next_id(self.table_name))
            return SimpleNamespace(data=[row])

        rows = [
            row for row in self.db.tables.get(self.table_name, [])
            if all(
                row.get(column) in value
                if isinstance(value, set)
                else row.get(column) == value
                for column, value in self.filters
            )
        ]

        if self.limit_value is not None:
            rows = rows[: self.limit_value]

        return SimpleNamespace(data=rows)


class RecordingClient:
    def __init__(self, db):
        self.db = db

    def table(self, name):
        return RecordingQuery(self.db, name)


class FakeDB:
    def __init__(self, children):
        self.tables = {
            "children": list(children),
            "assessment_history": [],
            "assessment_drafts": [],
        }
        self.inserts = []
        self.counters = {}

    def next_id(self, table):
        self.counters[table] = self.counters.get(table, 0) + 1
        return f"{table}-{self.counters[table]}"

    def client(self, token):
        return RecordingClient(self)

    def service_client(self):
        return RecordingClient(self)


def install_submission(monkeypatch, children):
    db = FakeDB(children)

    monkeypatch.setattr(service, "get_parent_supabase_client", db.client)
    monkeypatch.setattr(
        service,
        "get_service_supabase_client",
        db.service_client,
    )
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {"id": child_id, "date_of_birth": "2025-01-01"},
    )
    monkeypatch.setattr(
        service,
        "calculate_child_assessment",
        lambda **kwargs: assessment_result(),
    )

    return db


# ---------------------------------------------------------------------------
# Trusted assessment_history writes
# ---------------------------------------------------------------------------


def test_trusted_backend_submission_writes_with_service_client(monkeypatch):
    db = install_submission(
        monkeypatch,
        [{"id": CHILD_ID, "parent_id": PARENT_ID}],
    )

    submission = service.submit_child_assessment(
        access_token="parent-token",
        parent_id=PARENT_ID,
        child_id=CHILD_ID,
        answers={"C1": "usually"},
    )

    assert submission["duplicate_submission"] is False
    assert submission["result"]["assessment_id"] == "assessment_history-1"

    history_inserts = [
        payload for table, payload in db.inserts
        if table == "assessment_history"
    ]
    assert len(history_inserts) == 1
    assert history_inserts[0]["parent_id"] == PARENT_ID
    assert history_inserts[0]["child_id"] == CHILD_ID
    # The scoring result is persisted as calculated; it is never re-scored.
    assert history_inserts[0]["concern_level"] == "low"


def test_history_write_is_denied_when_jwt_cannot_read_child(monkeypatch):
    db = install_submission(monkeypatch, [])

    def deny(token, child_id):
        raise ValueError(
            "Child not found or you do not have permission to access this child."
        )

    monkeypatch.setattr(service, "get_child_for_assessment", deny)

    with pytest.raises(ValueError, match="not found"):
        service.submit_child_assessment(
            access_token="parent-token",
            parent_id=PARENT_ID,
            child_id=CHILD_ID,
            answers={"C1": "usually"},
        )

    assert db.inserts == []


def test_history_write_is_denied_when_stored_parent_does_not_match(monkeypatch):
    db = install_submission(
        monkeypatch,
        [{"id": CHILD_ID, "parent_id": OTHER_PARENT_ID}],
    )

    with pytest.raises(ValueError, match="not found"):
        service.save_assessment_history(
            access_token="parent-token",
            parent_id=PARENT_ID,
            child_id=CHILD_ID,
            answers={"C1": "usually"},
            result=assessment_result(),
        )

    assert db.inserts == []


def test_trusted_write_fails_closed_without_service_role_key(monkeypatch):
    monkeypatch.setattr(settings, "SUPABASE_SERVICE_ROLE_KEY", None)

    with pytest.raises(ServiceRoleNotConfiguredError):
        get_service_supabase_client()

    db = FakeDB([{"id": CHILD_ID, "parent_id": PARENT_ID}])
    monkeypatch.setattr(service, "get_parent_supabase_client", db.client)
    monkeypatch.setattr(
        service,
        "get_child_for_assessment",
        lambda token, child_id: {"id": child_id},
    )

    with pytest.raises(ServiceRoleNotConfiguredError):
        service.save_assessment_history(
            access_token="parent-token",
            parent_id=PARENT_ID,
            child_id=CHILD_ID,
            answers={"C1": "usually"},
            result=assessment_result(),
        )

    assert db.inserts == []


# ---------------------------------------------------------------------------
# Migration policy assertions (static, not live database verification)
# ---------------------------------------------------------------------------


def test_history_migration_removes_parent_write_and_truncate_privileges():
    sql = normalised_sql(HISTORY_MIGRATION)

    assert (
        "revoke all on table public.assessment_history from authenticated;"
        in sql
    )
    assert "revoke all on table public.assessment_history from anon;" in sql
    assert (
        "grant select on table public.assessment_history to authenticated;"
        in sql
    )
    assert "revoke truncate, references, trigger" in sql
    assert "grant insert on table public.assessment_history" not in sql
    assert "grant update on table public.assessment_history" not in sql
    assert "grant delete on table public.assessment_history" not in sql
    assert "grant all on table public.assessment_history" not in sql


def test_history_migration_replaces_policies_and_adds_role_guard():
    sql = normalised_sql(HISTORY_MIGRATION)

    assert "from pg_policies" in sql
    assert "drop policy %i on public.assessment_history" in sql
    assert (
        'create policy "parents can read own assessment history"' in sql
    )
    assert "for select to authenticated" in sql
    assert "c.parent_id = (select auth.uid())" in sql
    assert (
        "create or replace function public.guard_assessment_history_write()"
        in sql
    )
    assert "security invoker set search_path = ''" in sql
    assert "current_user not in ('service_role', 'postgres', 'supabase_admin')" in sql
    assert (
        "create trigger assessment_history_trusted_writes" in sql
    )
    # The migration audits existing rows but must not mutate them.
    assert "update public.assessment_history" not in sql
    assert "delete from public.assessment_history" not in sql


def test_report_migration_uses_invoker_rpc_and_server_only_execute():
    sql = normalised_sql(REPORT_MIGRATION)

    rpc_start = sql.index(
        "create or replace function public.create_assessment_report("
    )
    rpc = sql[rpc_start : sql.index("$$;", rpc_start)]

    assert "security invoker" in rpc
    assert "security definer" not in rpc
    assert "set search_path = ''" in rpc
    assert "revoke all on function public.create_assessment_report(" in sql
    assert "from public, anon, authenticated;" in sql
    assert "grant execute on function public.create_assessment_report(" in sql
    assert "to service_role;" in sql

    # The cleanup hand-off is the only intentionally definer function, and it
    # cannot be called directly.
    cleanup_start = sql.index(
        "create or replace function public.queue_assessment_report_cleanup()"
    )
    cleanup_function = sql[cleanup_start : sql.index("$$;", cleanup_start)]
    assert "security definer" in cleanup_function
    assert "set search_path = ''" in cleanup_function
    assert (
        "revoke all on function public.queue_assessment_report_cleanup()"
        in sql
    )


def test_report_migration_blocks_client_storage_writes_for_both_roles():
    sql = normalised_sql(REPORT_MIGRATION)

    assert "to anon, authenticated" in sql
    for policy_name in (
        "restrict assessment report file reads",
        "restrict assessment report file inserts",
        "restrict assessment report file updates",
        "restrict assessment report file deletes",
    ):
        assert f'create policy "{policy_name}"' in sql

    assert "with check (bucket_id <> 'assessment-reports')" in sql
    assert "using (bucket_id <> 'assessment-reports')" in sql

    # Report metadata cannot be fabricated directly by a client.
    assert "grant select on table public.assessment_reports to authenticated;" in sql
    assert (
        "grant select, insert, update, delete on table "
        "public.assessment_reports to service_role;"
    ) in sql
    assert "grant insert on table public.assessment_reports to authenticated" not in sql

    # Storage is never cleaned through direct SQL.
    assert "delete from storage.objects" not in sql


# ---------------------------------------------------------------------------
# Cleanup safety
# ---------------------------------------------------------------------------


class FakeJobsClient:
    def __init__(self, jobs):
        self.jobs = jobs
        self.updates = []

    def table(self, name):
        assert name == "assessment_report_cleanup_jobs"
        return FakeJobsQuery(self)


class FakeJobsQuery:
    def __init__(self, db):
        self.db = db
        self.filters = []
        self.update_data = None
        self.is_select = False

    def select(self, *args, **kwargs):
        self.is_select = True
        return self

    def is_(self, column, value):
        self.filters.append((column, value))
        return self

    def lt(self, column, value):
        self.filters.append((column, ("lt", value)))
        return self

    def order(self, *args, **kwargs):
        return self

    def limit(self, count):
        return self

    def update(self, data):
        self.update_data = dict(data)
        return self

    def eq(self, column, value):
        self.filters.append((column, value))
        return self

    def execute(self):
        if self.update_data is not None:
            matched = [
                job for job in self.db.jobs
                if all(
                    job.get(column) == value
                    for column, value in self.filters
                )
            ]
            for job in matched:
                job.update(self.update_data)
            self.db.updates.append((dict(self.update_data), matched))
            return SimpleNamespace(data=matched)

        return SimpleNamespace(data=list(self.db.jobs))


def test_cleanup_never_deletes_a_report_still_referenced(monkeypatch):
    referenced = "p/c/a/referenced.pdf"
    orphan = "p/c/a/orphan.pdf"

    db = SimpleNamespace(
        jobs=[
            {
                "id": 1,
                "object_path": referenced,
                "attempt_count": 0,
            },
            {
                "id": 2,
                "object_path": orphan,
                "attempt_count": 0,
            },
        ],
        updates=[],
    )
    db_client = FakeJobsClient(db.jobs)

    deleted = []

    monkeypatch.setattr(storage, "get_service_client", lambda: db_client)
    monkeypatch.setattr(storage, "delete_pdf", deleted.append)
    monkeypatch.setattr(
        storage,
        "_metadata_paths",
        lambda client, paths: {referenced},
    )

    result = storage.process_cleanup_jobs()

    assert result == {
        "processed": 1,
        "skipped": 1,
        "failed": 0,
        "examined": 2,
    }
    assert deleted == [orphan]

    skipped_update = next(
        payload for payload, matched in db_client.updates
        if matched and matched[0]["id"] == 1
    )
    assert skipped_update["processed_at"] is not None
    assert "still references" in skipped_update["last_error"]


def test_orphan_sweep_only_deletes_old_unreferenced_report_paths(monkeypatch):
    now = datetime.now(timezone.utc)
    orphan = (
        "11111111-1111-4111-8111-111111111111/"
        "22222222-2222-4222-8222-222222222222/"
        "33333333-3333-4333-8333-333333333333/"
        "44444444-4444-4444-8444-444444444444.pdf"
    )
    referenced = orphan.replace("44444444", "55555555")
    recent = orphan.replace("11111111", "66666666")
    unknown = "notes/readme.pdf"

    objects = [
        {"name": orphan, "created_at": (now - timedelta(hours=2)).isoformat()},
        {
            "name": referenced,
            "created_at": (now - timedelta(hours=2)).isoformat(),
        },
        {
            "name": recent,
            "created_at": (now - timedelta(minutes=1)).isoformat(),
        },
        {"name": unknown, "created_at": (now - timedelta(days=1)).isoformat()},
    ]

    removed = []

    class FakeBucket:
        def remove(self, paths):
            removed.extend(paths)

    monkeypatch.setattr(storage, "get_service_client", lambda: object())
    monkeypatch.setattr(storage, "list_bucket_objects", lambda: objects)
    monkeypatch.setattr(
        storage,
        "_metadata_paths",
        lambda client, paths: {referenced},
    )
    monkeypatch.setattr(storage, "_service_bucket", lambda: FakeBucket())

    dry_run = storage.sweep_orphan_objects(dry_run=True)

    assert removed == []
    assert dry_run["orphans"] == 1
    assert dry_run["sample_orphans"] == [orphan]
    assert dry_run["too_new"] == 1
    assert dry_run["unknown_paths"] == 1

    applied = storage.sweep_orphan_objects(dry_run=False)

    assert removed == [orphan]
    assert applied["deleted"] == 1
    assert applied["failed"] == 0


def test_cleanup_cli_requires_explicit_delete_for_orphans(
    monkeypatch,
    capsys,
):
    with pytest.raises(SystemExit):
        cleanup.main(["--delete"])

    monkeypatch.setattr(storage, "get_service_client", lambda: object())
    monkeypatch.setattr(storage, "list_bucket_objects", lambda: [])

    cleanup.main(["--orphans"])
    captured = capsys.readouterr()
    assert '"dry_run": true' in captured.out


# ---------------------------------------------------------------------------
# Anonymous API access
# ---------------------------------------------------------------------------


def test_anonymous_report_routes_are_denied():
    client = TestClient(app)

    routes = [
        client.post(f"/api/v1/assessment/reports/{ASSESSMENT_ID}/generate"),
        client.get(f"/api/v1/assessment/reports/{ASSESSMENT_ID}"),
        client.get(f"/api/v1/assessment/reports/report-1/download"),
    ]

    for response in routes:
        assert response.status_code in (401, 403)
