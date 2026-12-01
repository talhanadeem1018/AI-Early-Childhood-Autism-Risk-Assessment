from datetime import date, timedelta

from fastapi.testclient import TestClient

from app.main import app
from app.modules.assessment.age_calculator import add_months

client = TestClient(app)


def test_health():
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_root():
    assert client.get("/").status_code == 200


def _calculate_age(date_of_birth):
    return client.post(
        "/api/v1/assessment/calculate-age",
        params={"date_of_birth": date_of_birth.isoformat()},
    )


def test_calculate_age_zero_months():
    response = _calculate_age(date.today())
    assert response.status_code == 200
    assert response.json()["data"]["total_months"] == 0
    assert response.json()["data"]["age_group"] == "0-5 months"


def test_calculate_age_60_months():
    response = _calculate_age(add_months(date.today(), -60))
    assert response.status_code == 200
    assert response.json()["data"]["total_months"] == 60
    assert response.json()["data"]["age_group"] == "36-60 months"


def test_calculate_age_61_months_is_rejected():
    response = _calculate_age(add_months(date.today(), -61))
    assert response.status_code == 422


def test_calculate_age_future_date_is_rejected():
    response = _calculate_age(date.today() + timedelta(days=1))
    assert response.status_code == 422


def test_calculate_age_invalid_date_is_rejected():
    response = client.post(
        "/api/v1/assessment/calculate-age",
        params={"date_of_birth": "not-a-date"},
    )
    assert response.status_code == 422


def test_assessment_endpoints_require_authentication():
    assert client.get(
        "/api/v1/assessment/questionnaire/child-1"
    ).status_code in (401, 403)
    assert client.get(
        "/api/v1/assessment/history/child-1"
    ).status_code in (401, 403)
    assert client.post(
        "/api/v1/assessment/submit",
        json={"child_id": "child-1", "answers": {}},
    ).status_code in (401, 403)
    assert client.post(
        "/api/v1/assessment/follow-ups",
        json={"child_id": "child-1", "answers": {}},
    ).status_code in (401, 403)
    assert client.post(
        "/api/v1/assessment/drafts",
        json={"child_id": "child-1", "answers": {}},
    ).status_code in (401, 403)
    assert client.get(
        "/api/v1/assessment/drafts/child-1"
    ).status_code in (401, 403)
    assert client.put(
        "/api/v1/assessment/drafts/draft-1",
        json={"answers": {}},
    ).status_code in (401, 403)
    assert client.delete(
        "/api/v1/assessment/drafts/draft-1"
    ).status_code in (401, 403)
    assert client.get(
        "/api/v1/assessment/details/assessment-1"
    ).status_code in (401, 403)
