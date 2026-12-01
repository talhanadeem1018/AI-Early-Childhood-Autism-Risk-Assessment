from datetime import datetime, timezone
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient
from pypdf import PdfReader

from app.main import app
from app.modules.reports import service, storage
from app.modules.reports.exceptions import (
    ReportFileMissingError,
    ReportGenerationError,
    ReportNotFoundError,
    ReportNotReadyError,
    ReportStorageError,
)
from app.modules.reports.pdf import DOMAIN_LABELS, build_report_pdf


ASSESSMENT_ID = "aaaaaaaa-1111-4111-8111-111111111111"
CHILD_ID = "cccccccc-2222-4222-8222-222222222222"
PARENT_ID = "pppppppp-3333-4333-8333-333333333333"
OTHER_PARENT_ID = "qqqqqqqq-4444-4444-8444-444444444444"
REPORT_ID = "rrrrrrrr-5555-4555-8555-555555555555"

TOKENS = {
    "token-a": PARENT_ID,
    "token-b": OTHER_PARENT_ID,
}


def assessment_row(**overrides):
    row = {
        "id": ASSESSMENT_ID,
        "child_id": CHILD_ID,
        "parent_id": PARENT_ID,
        "created_at": "2026-10-05T09:30:00+00:00",
        "age_years": 1,
        "age_months": 6,
        "total_months": 18,
        "age_group": "12-23 months",
        "answers": {
            "C1": "usually",
            "C2": "sometimes",
            "C3": "rarely",
            "C12": "not_sure",
        },
        "concern_level": "moderate",
        "concern_percentage": 33.33,
        "total_score": 4,
        "maximum_score": 12,
        "counted_answers": 6,
        "not_sure_answers": 1,
        "domains": {
            "communication": {"concern_percentage": 0.0, "counted_questions": 2},
        },
        "main_domains": {
            "communication": {
                "concern_percentage": 0.0,
                "counted_questions": 2,
                "status": "available",
            },
            "social": {
                "concern_percentage": 33.33,
                "counted_questions": 2,
                "status": "available",
            },
            "cognitive": {
                "concern_percentage": None,
                "counted_questions": 0,
                "status": "insufficient_information",
            },
            "motor": {
                "concern_percentage": 50.0,
                "counted_questions": 2,
                "status": "available",
            },
            "behavioral": {
                "concern_percentage": None,
                "counted_questions": 0,
                "status": "insufficient_information",
            },
        },
        "parent_concerns": [
            {"question_id": "C12", "answer": "sometimes"},
        ],
        "disclaimer": "This assessment is not a diagnostic tool.",
        "guidance": {
            "title": "Moderate Developmental Concern",
            "explanation": "Some developmental concerns were identified.",
            "recommendations": [
                "Discuss the assessment results with a pediatrician.",
            ],
            "domain_guidance": [
                {
                    "domain": "motor",
                    "status": "available",
                    "recommendations": [
                        "Provide safe, supervised movement opportunities.",
                    ],
                }
            ],
            "age_guidance": {
                "age_group": "12-23 months",
                "activities": {
                    "motor": "Provide safe floor play.",
                },
            },
            "disclaimer": "This is not medical advice.",
        },
        "assessment_metadata": {
            "eligible_developmental_questions": 8,
            "response_coverage_percentage": 75.0,
            "information_status": "sufficient",
            "domain_coverage": {
                "communication": {
                    "eligible_questions": 2,
                    "counted_answers": 2,
                    "status": "available",
                },
                "social": {
                    "eligible_questions": 2,
                    "counted_answers": 2,
                    "status": "available",
                },
                "cognitive": {
                    "eligible_questions": 2,
                    "counted_answers": 0,
                    "status": "no_scored_answers",
                },
                "motor": {
                    "eligible_questions": 2,
                    "counted_answers": 2,
                    "status": "available",
                },
                "behavioral": {
                    "eligible_questions": 0,
                    "counted_answers": 0,
                    "status": "no_eligible_questions",
                },
            },
            "warnings": ["Some answers were marked Not Sure."],
            "clarifications": [
                {
                    "question_id": "C2",
                    "follow_up_id": "fu-C2-not-sure",
                    "response": "observed_occasionally",
                    "skipped": False,
                }
            ],
        },
    }
    row.update(overrides)
    return row


def child_row(**overrides):
    row = {
        "id": CHILD_ID,
        "parent_id": PARENT_ID,
        "child_name": "Synthetic Child",
        "date_of_birth": "2024-04-01",
        "gender": "female",
    }
    row.update(overrides)
    return row


def pdf_text(content: bytes) -> str:
    import io

    reader = PdfReader(io.BytesIO(content))
    return "\n".join(page.extract_text() or "" for page in reader.pages)


def pdf_pages(content: bytes) -> int:
    import io

    return len(PdfReader(io.BytesIO(content)).pages)


# ---------------------------------------------------------------------------
# Direct PDF rendering
# ---------------------------------------------------------------------------


def test_pdf_contains_required_sections_and_valid_structure():
    content = build_report_pdf(
        assessment_row(),
        child_row(),
        REPORT_ID,
        datetime(2026, 11, 28, 10, 0, tzinfo=timezone.utc),
    )

    assert content.startswith(b"%PDF")
    assert len(content) > 2000

    text = pdf_text(content)
    for expected in (
        "GrowSteps",
        "Developmental Assessment Report",
        "Report ID",
        "Assessment ID",
        "Child Information",
        "Synthetic Child",
        "Age at assessment (stored)",
        "18 completed months",
        "Overall Assessment Result",
        "Moderate concern",
        "33.3%",
        "not the probability of autism",
        "Domain-Wise Results",
        "Communication development",
        "Social interaction",
        "Cognitive development",
        "Motor development",
        "Behavioral indicators",
        "Assessment Response Coverage",
        "Parent-Reported Concerns",
        "Personalized Recommendations",
        "Medical Disclaimer",
        "not a diagnostic tool",
        "Page 1 of",
    ):
        assert expected in text

    # Question wording is not stored; the saved identifier and value are shown.
    assert "C12" in text
    assert "Sometimes" in text


@pytest.mark.parametrize(
    ("level", "label"),
    [
        ("low", "Low concern"),
        ("moderate", "Moderate concern"),
        ("high", "High concern"),
        ("insufficient_information", "Insufficient information"),
    ],
)
def test_pdf_supports_each_concern_level(level, label):
    percentage = None if level == "insufficient_information" else 45.0
    content = build_report_pdf(
        assessment_row(
            concern_level=level,
            concern_percentage=percentage,
            guidance=None,
        ),
        child_row(),
        REPORT_ID,
    )

    text = pdf_text(content)
    assert label in text
    if percentage is None:
        assert "Not available" in text
        assert "not a low-concern result" in text
    else:
        assert "45.0%" in text


def test_pdf_distinguishes_zero_concern_from_missing_information():
    row = assessment_row(
        main_domains={
            "communication": {
                "concern_percentage": 0.0,
                "counted_questions": 2,
            },
            "social": {
                "concern_percentage": None,
                "counted_questions": 0,
            },
        },
        assessment_metadata={
            "eligible_developmental_questions": 4,
            "response_coverage_percentage": 50.0,
            "information_status": "sufficient",
            "domain_coverage": {},
            "warnings": [],
        },
    )

    text = pdf_text(build_report_pdf(row, child_row(), REPORT_ID))

    assert "0.0%" in text
    assert "Not available" in text
    for label in DOMAIN_LABELS.values():
        assert label in text


def test_legacy_report_does_not_fabricate_missing_metadata():
    row = assessment_row(
        age_years=None,
        age_months=None,
        total_months=None,
        age_group=None,
        main_domains=None,
        domains=None,
        parent_concerns=None,
        guidance=None,
        disclaimer=None,
        assessment_metadata=None,
    )

    text = pdf_text(build_report_pdf(row, child_row(), REPORT_ID))

    assert "Not recorded" in text
    assert "Detailed reliability metadata was not stored" in text
    assert "No personalized guidance was stored" in text
    assert "No parent-reported concerns were saved" in text
    assert "not a diagnostic" in text
    assert "does not determine whether a child has autism" in text
    # No historical original answers are invented.
    assert "C1" not in text


def test_long_content_paginates_and_keeps_disclaimer():
    row = assessment_row(
        guidance={
            "title": "High Developmental Concern",
            "explanation": "Long synthetic explanation. " * 20,
            "recommendations": [
                f"Recommendation {index}: " + "Long guidance text " * 15
                for index in range(40)
            ],
            "domain_guidance": [],
            "age_guidance": {
                "age_group": "12-23 months",
                "activities": {
                    "motor": "Very long activity description " * 20,
                },
            },
            "disclaimer": "Saved disclaimer.",
        }
    )
    child = child_row(child_name="A very long synthetic child name " * 8)

    content = build_report_pdf(row, child, REPORT_ID)

    assert content.startswith(b"%PDF")
    assert pdf_pages(content) >= 2
    text = pdf_text(content)
    assert "Recommendation 39" in text
    assert "Medical Disclaimer" in text


def test_special_characters_are_escaped_without_rendering_errors():
    row = assessment_row(parent_concerns=[{"question_id": "C<12>", "answer": "usually"}])
    child = child_row(child_name='Synthetic <b>Child</b> & "Co"')

    content = build_report_pdf(row, child, REPORT_ID)
    text = pdf_text(content)

    assert "Synthetic <b>Child</b> &" in text
    assert "C<12>" in text


def test_invalid_language_is_rejected_by_pdf_builder():
    with pytest.raises(ValueError, match="English"):
        build_report_pdf(assessment_row(), child_row(), REPORT_ID, language="ur")


# ---------------------------------------------------------------------------
# Mocked database and Storage
# ---------------------------------------------------------------------------


class FakeDB:
    def __init__(self):
        self.tables = {
            "children": [child_row()],
            "assessment_history": [assessment_row()],
            "assessment_reports": [],
            "assessment_report_cleanup_jobs": [],
        }
        self.rpc_error = None
        self.clock = 0

    def client(self, token):
        parent_id = TOKENS[token]
        return FakeClient(self, parent_id)

    def service_client(self):
        return FakeClient(self, None, service=True)


class FakeClient:
    def __init__(self, db, parent_id, service=False):
        self.db = db
        self.parent_id = parent_id
        self.service = service

    def table(self, name):
        return FakeQuery(self.db, name, self.parent_id, self.service)

    def rpc(self, name, params):
        assert name == "create_assessment_report"
        return FakeRPC(self.db, params)


class FakeQuery:
    def __init__(self, db, table_name, parent_id, service=False):
        self.db = db
        self.table_name = table_name
        self.parent_id = parent_id
        self.service = service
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

    def is_(self, column, value):
        self.filters.append((column, value))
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
            if self.table_name != "assessment_report_cleanup_jobs":
                row.setdefault("id", f"{self.table_name}-{len(rows) + 1}")
            row.setdefault("created_at", "2026-11-28T10:00:00+00:00")
            rows.append(row)
            return SimpleNamespace(data=[row])

        visible = rows
        if not self.service and self.table_name in {
            "children",
            "assessment_history",
            "assessment_reports",
        }:
            visible = [
                row for row in rows
                if row.get("parent_id") == self.parent_id
            ]

        matching = [row for row in visible if self._matches(row)]

        if self.update_data is not None:
            for row in matching:
                row.update(self.update_data)
            return SimpleNamespace(data=matching)

        if self.ordering is not None:
            column, desc = self.ordering
            matching.sort(
                key=lambda row: (row.get(column) is None, row.get(column)),
                reverse=desc,
            )

        if self.limit_value is not None:
            matching = matching[: self.limit_value]

        return SimpleNamespace(data=matching)


class DuplicateReportError(Exception):
    code = "23505"


class FakeRPC:
    def __init__(self, db, params):
        self.db = db
        self.params = params

    def execute(self):
        if self.db.rpc_error is not None:
            raise self.db.rpc_error

        params = self.params
        parent_id = params["p_parent_id"]
        assessment = next(
            (
                row
                for row in self.db.tables["assessment_history"]
                if row["id"] == params["p_assessment_id"]
                and row["parent_id"] == parent_id
            ),
            None,
        )
        if assessment is None:
            raise PermissionError("Assessment not found or not owned.")

        duplicate = any(
            row.get("status") == "ready"
            and row.get("assessment_id") == params["p_assessment_id"]
            and row.get("language") == params["p_language"]
            and row.get("format_version") == params["p_format_version"]
            for row in self.db.tables["assessment_reports"]
        )
        if duplicate:
            raise DuplicateReportError(
                'duplicate key value violates unique constraint '
                '"assessment_reports_one_ready_report"'
            )

        report_id = params["p_report_id"]
        child_id = assessment["child_id"]
        row = {
            "id": report_id,
            "assessment_id": params["p_assessment_id"],
            "child_id": child_id,
            "parent_id": parent_id,
            "bucket": "assessment-reports",
            "object_path": (
                f"{parent_id}/{child_id}/"
                f"{params['p_assessment_id']}/{report_id}.pdf"
            ),
            "file_name": params["p_file_name"],
            "file_size": params["p_file_size"],
            "content_type": "application/pdf",
            "language": params["p_language"],
            "format_version": params["p_format_version"],
            "status": "ready",
            "failure_reason": None,
            "generated_at": "2026-11-28T10:00:00+00:00",
            "created_at": "2026-11-28T10:00:00+00:00",
        }
        self.db.tables["assessment_reports"].append(row)
        return SimpleNamespace(data=[row])


class FakeStorage:
    def __init__(self):
        self.files = {}
        self.upload_calls = []
        self.delete_calls = []
        self.queued = []
        self.upload_error = None
        self.download_error = None
        self.download_calls = []
        self.invalidations = []

    def object_exists(self, object_path):
        return object_path in self.files

    def upload_pdf(self, object_path, content):
        self.upload_calls.append(object_path)
        if self.upload_error is not None:
            raise ReportStorageError("Synthetic upload failure.") from self.upload_error
        self.files[object_path] = content

    def delete_pdf(self, object_path):
        self.delete_calls.append(object_path)
        self.files.pop(object_path, None)

    def create_signed_download_url(self, access_token, object_path, expires_in):
        self.download_calls.append(object_path)
        if self.download_error is not None:
            raise self.download_error
        if object_path not in self.files:
            raise ReportFileMissingError(
                "The stored report file is no longer available."
            )
        return (
            "https://example.supabase.co/storage/v1/object/sign/"
            f"assessment-reports/{object_path}?token=synthetic-{len(self.download_calls)}"
        )

    def invalidate_report_record(self, report_id, object_path, reason):
        self.invalidations.append((report_id, object_path, reason))
        for row in self.db.tables["assessment_reports"]:
            if row["id"] == report_id and row["status"] == "ready":
                row["status"] = "failed"
                row["failure_reason"] = reason
        self.queued.append(object_path)

    def delete_or_queue(self, object_path, reason):
        try:
            self.delete_pdf(object_path)
        except Exception:
            self.queued.append(object_path)


def setup(monkeypatch):
    db = FakeDB()
    fake_storage = FakeStorage()
    fake_storage.db = db

    monkeypatch.setattr(service, "get_parent_supabase_client", db.client)
    monkeypatch.setattr(storage, "get_service_client", db.service_client)
    monkeypatch.setattr(service.time, "sleep", lambda _seconds: None)

    for name in (
        "object_exists",
        "upload_pdf",
        "delete_pdf",
        "create_signed_download_url",
        "invalidate_report_record",
        "delete_or_queue",
    ):
        monkeypatch.setattr(
            storage,
            name,
            getattr(fake_storage, name),
        )

    return db, fake_storage


def generate(db, fake_storage, token="token-a"):
    return service.generate_assessment_report(
        access_token=token,
        parent_id=TOKENS[token],
        assessment_id=ASSESSMENT_ID,
    )


# ---------------------------------------------------------------------------
# Generation, metadata, reuse and concurrency
# ---------------------------------------------------------------------------


def test_successful_generation_persists_metadata_and_pdf(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    result = generate(db, fake_storage)

    assert result["reused"] is False
    report = result["report"]
    assert report["assessment_id"] == ASSESSMENT_ID
    assert report["child_id"] == CHILD_ID
    assert report["parent_id"] == PARENT_ID
    assert report["bucket"] == "assessment-reports"
    assert report["content_type"] == "application/pdf"
    assert report["language"] == "en"
    assert report["format_version"] == "1.0"
    assert report["status"] == "ready"
    assert report["file_size"] > 2000
    assert report["object_path"] == (
        f"{PARENT_ID}/{CHILD_ID}/{ASSESSMENT_ID}/{report['id']}.pdf"
    )
    assert report["file_name"].startswith("GrowSteps_Assessment_Report_")

    assert len(db.tables["assessment_reports"]) == 1
    assert report["object_path"] in fake_storage.files
    assert fake_storage.files[report["object_path"]].startswith(b"%PDF")
    assert len(fake_storage.upload_calls) == 1

    text = pdf_text(fake_storage.files[report["object_path"]])
    assert "Synthetic Child" in text
    assert "Moderate concern" in text
    assert "Discuss the assessment results with a pediatrician." in text


def test_existing_ready_report_is_reused_without_duplicate_upload(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    first = generate(db, fake_storage)
    second = generate(db, fake_storage)

    assert first["reused"] is False
    assert second["reused"] is True
    assert second["report"]["id"] == first["report"]["id"]
    assert len(db.tables["assessment_reports"]) == 1
    assert len(fake_storage.upload_calls) == 1


def test_report_metadata_endpoint_shape(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    before = service.get_assessment_report("token-a", PARENT_ID, ASSESSMENT_ID)
    assert before == {
        "assessment_id": ASSESSMENT_ID,
        "status": "not_generated",
        "report": None,
    }

    generated = generate(db, fake_storage)
    after = service.get_assessment_report("token-a", PARENT_ID, ASSESSMENT_ID)

    assert after["status"] == "ready"
    assert after["report"]["id"] == generated["report"]["id"]


def test_concurrent_generation_deletes_losing_file_and_returns_winner(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    winner = {
        "id": REPORT_ID,
        "assessment_id": ASSESSMENT_ID,
        "child_id": CHILD_ID,
        "parent_id": PARENT_ID,
        "bucket": "assessment-reports",
        "object_path": f"{PARENT_ID}/{CHILD_ID}/{ASSESSMENT_ID}/{REPORT_ID}.pdf",
        "file_name": f"GrowSteps_Assessment_Report_{REPORT_ID[:8]}.pdf",
        "file_size": 100,
        "content_type": "application/pdf",
        "language": "en",
        "format_version": "1.0",
        "status": "ready",
        "failure_reason": None,
        "generated_at": "2026-11-28T09:59:00+00:00",
        "created_at": "2026-11-28T09:59:00+00:00",
    }
    db.tables["assessment_reports"].append(winner)
    fake_storage.files[winner["object_path"]] = b"%PDF-winner"

    real_lookup = service._fetch_report_by_assessment
    calls = {"count": 0}

    def miss_initial_precheck(client, assessment_id, language, format_version, statuses=None):
        calls["count"] += 1
        if calls["count"] == 1:
            return None
        return real_lookup(
            client,
            assessment_id,
            language,
            format_version,
            statuses=statuses,
        )

    monkeypatch.setattr(
        service,
        "_fetch_report_by_assessment",
        miss_initial_precheck,
    )

    result = generate(db, fake_storage)

    assert result["reused"] is True
    assert result["report"]["id"] == REPORT_ID
    assert len(fake_storage.upload_calls) == 1
    lost_path = fake_storage.upload_calls[0]
    assert lost_path != winner["object_path"]
    assert lost_path in fake_storage.delete_calls
    assert lost_path not in fake_storage.files
    assert len(db.tables["assessment_reports"]) == 1


# ---------------------------------------------------------------------------
# Failure handling
# ---------------------------------------------------------------------------


def test_storage_upload_failure_creates_no_metadata(monkeypatch):
    db, fake_storage = setup(monkeypatch)
    fake_storage.upload_error = RuntimeError("synthetic storage outage")

    with pytest.raises(ReportStorageError):
        generate(db, fake_storage)

    assert db.tables["assessment_reports"] == []
    assert db.tables["assessment_report_cleanup_jobs"] == []


def test_database_insert_failure_removes_uploaded_object(monkeypatch):
    db, fake_storage = setup(monkeypatch)
    db.rpc_error = RuntimeError("synthetic database outage")

    with pytest.raises(ReportGenerationError):
        generate(db, fake_storage)

    assert db.tables["assessment_reports"] == []
    assert len(fake_storage.upload_calls) == 1
    assert fake_storage.upload_calls[0] in fake_storage.delete_calls
    assert fake_storage.files == {}


def test_missing_storage_object_invalidates_and_regenerates(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    first = generate(db, fake_storage)
    first_path = first["report"]["object_path"]
    del fake_storage.files[first_path]

    second = generate(db, fake_storage)

    assert second["reused"] is False
    assert second["report"]["id"] != first["report"]["id"]
    assert fake_storage.invalidations
    assert fake_storage.invalidations[0][0] == first["report"]["id"]
    assert first_path in fake_storage.queued

    statuses = {row["id"]: row["status"] for row in db.tables["assessment_reports"]}
    assert statuses[first["report"]["id"]] == "failed"
    assert statuses[second["report"]["id"]] == "ready"
    assert len(db.tables["assessment_reports"]) == 2


def test_unauthorized_generation_and_download_are_denied(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    with pytest.raises(ReportNotFoundError):
        service.generate_assessment_report(
            access_token="token-b",
            parent_id=OTHER_PARENT_ID,
            assessment_id=ASSESSMENT_ID,
        )

    generated = generate(db, fake_storage)

    with pytest.raises(ReportNotFoundError):
        service.get_report_download(
            "token-b",
            OTHER_PARENT_ID,
            generated["report"]["id"],
        )

    with pytest.raises(ReportNotFoundError):
        service.generate_assessment_report(
            access_token="token-a",
            parent_id=PARENT_ID,
            assessment_id="missing-assessment",
        )


def test_incomplete_or_missing_assessment_is_rejected(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    db.tables["assessment_drafts"] = [
        {
            "id": "draft-1",
            "child_id": CHILD_ID,
            "parent_id": PARENT_ID,
            "status": "active",
        }
    ]

    with pytest.raises(ReportNotFoundError):
        service.generate_assessment_report(
            access_token="token-a",
            parent_id=PARENT_ID,
            assessment_id="draft-1",
        )

    assert db.tables["assessment_reports"] == []


# ---------------------------------------------------------------------------
# Download authorisation and expiry metadata
# ---------------------------------------------------------------------------


def test_secure_download_returns_short_lived_url(monkeypatch):
    db, fake_storage = setup(monkeypatch)
    generated = generate(db, fake_storage)

    download = service.get_report_download(
        "token-a",
        PARENT_ID,
        generated["report"]["id"],
    )

    assert download["report_id"] == generated["report"]["id"]
    assert download["assessment_id"] == ASSESSMENT_ID
    assert download["child_id"] == CHILD_ID
    assert download["expires_in"] == 300
    assert download["expires_at"]
    assert generated["report"]["object_path"] in download["download_url"]
    assert "token=synthetic" in download["download_url"]


def test_expired_url_is_replaced_by_a_fresh_link(monkeypatch):
    db, fake_storage = setup(monkeypatch)
    generated = generate(db, fake_storage)

    first = service.get_report_download(
        "token-a", PARENT_ID, generated["report"]["id"]
    )
    second = service.get_report_download(
        "token-a", PARENT_ID, generated["report"]["id"]
    )

    # A signed URL is never cached. Once the old link expires, the client asks
    # again and receives a fresh URL and a fresh expiry timestamp.
    assert first["download_url"] != second["download_url"]
    assert first["expires_in"] == second["expires_in"] == 300
    assert second["expires_at"] >= first["expires_at"]


def test_signed_url_failure_is_reported_as_storage_error(monkeypatch):
    db, fake_storage = setup(monkeypatch)
    generated = generate(db, fake_storage)
    fake_storage.download_error = ReportStorageError(
        "Synthetic signing failure."
    )

    with pytest.raises(ReportStorageError):
        service.get_report_download(
            "token-a", PARENT_ID, generated["report"]["id"]
        )


def test_missing_file_and_failed_report_are_handled(monkeypatch):
    db, fake_storage = setup(monkeypatch)
    generated = generate(db, fake_storage)
    report = generated["report"]

    del fake_storage.files[report["object_path"]]

    with pytest.raises(ReportFileMissingError):
        service.get_report_download("token-a", PARENT_ID, report["id"])

    db.tables["assessment_reports"][0]["status"] = "failed"

    with pytest.raises(ReportNotReadyError):
        service.get_report_download("token-a", PARENT_ID, report["id"])


def test_unsupported_language_and_version_are_rejected(monkeypatch):
    db, fake_storage = setup(monkeypatch)

    with pytest.raises(ValueError, match="English"):
        service.generate_assessment_report(
            "token-a",
            PARENT_ID,
            ASSESSMENT_ID,
            language="ur",
        )

    with pytest.raises(ValueError, match="format version"):
        service.generate_assessment_report(
            "token-a",
            PARENT_ID,
            ASSESSMENT_ID,
            format_version="2.0",
        )


# ---------------------------------------------------------------------------
# API authentication
# ---------------------------------------------------------------------------


def test_report_endpoints_require_authentication():
    client = TestClient(app)

    assert client.post(
        f"/api/v1/assessment/reports/{ASSESSMENT_ID}/generate"
    ).status_code in (401, 403)
    assert client.get(
        f"/api/v1/assessment/reports/{ASSESSMENT_ID}"
    ).status_code in (401, 403)
    assert client.get(
        f"/api/v1/assessment/reports/{REPORT_ID}/download"
    ).status_code in (401, 403)
