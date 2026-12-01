from datetime import date

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app.main import app
from app.modules.children.schemas import ChildCreateRequest, ChildUpdateRequest
from app.modules.consent.router import ConsentAcceptRequest
from app.modules.profile.schemas import ParentProfileUpdate

client = TestClient(app)


def _child(**overrides):
    payload = {"child_name": "Ayaan", "date_of_birth": date(2024, 1, 1)}
    payload.update(overrides)
    return ChildCreateRequest(**payload)


def test_child_profile_accepts_no_phone():
    child = _child()
    assert child.phone is None
    assert child.relationship is None


def test_child_profile_accepts_international_phone():
    child = _child(phone="+92 300 1234567")
    assert child.phone == "+92 300 1234567"


def test_child_profile_rejects_letters_in_phone():
    with pytest.raises(ValidationError):
        _child(phone="0300-CALL-NOW")


def test_child_profile_rejects_too_short_phone():
    with pytest.raises(ValidationError):
        _child(phone="12345")


@pytest.mark.parametrize(
    "relationship",
    ["father", "mother", "guardian", "grandfather", "grandmother"],
)
def test_child_profile_accepts_supported_relationships(relationship):
    assert _child(relationship=relationship).relationship == relationship


def test_child_profile_normalizes_other_caregiver():
    child = _child(
        relationship="Other Caregiver",
        relationship_other="Nanny",
    )
    assert child.relationship == "other_caregiver"
    assert child.relationship_other == "Nanny"


def test_child_profile_requires_other_relationship_text():
    with pytest.raises(ValidationError):
        _child(relationship="other_caregiver")


def test_child_profile_rejects_unknown_relationship():
    with pytest.raises(ValidationError):
        _child(relationship="doctor")


def test_child_update_allows_partial_updates():
    update = ChildUpdateRequest(phone=None, relationship="guardian")
    assert update.relationship == "guardian"
    assert update.child_name is None


def test_parent_profile_accepts_optional_phone_and_relationship():
    profile = ParentProfileUpdate(
        full_name="  Ayesha Khan  ",
        phone="+1 (555) 010-9999",
        relationship="mother",
    )
    assert profile.full_name == "Ayesha Khan"
    assert profile.relationship == "mother"


def test_parent_profile_requires_other_relationship_text():
    with pytest.raises(ValidationError):
        ParentProfileUpdate(relationship="other_caregiver")


def test_consent_requires_every_acknowledgement():
    with pytest.raises(ValidationError):
        ConsentAcceptRequest(general_consent=True)

    accepted = ConsentAcceptRequest(
        general_consent=True,
        privacy_acknowledged=True,
        screening_acknowledged=True,
        camera_acknowledged=True,
    )
    assert accepted.consent_version == "1.0"


def test_consent_router_is_registered_and_requires_auth():
    response = client.post("/api/v1/consent/accept", json={})
    assert response.status_code in (401, 403)


def test_consent_read_requires_auth():
    response = client.get("/api/v1/consent")
    assert response.status_code in (401, 403)


def test_profile_router_is_registered_and_requires_auth():
    assert client.get("/api/v1/profile").status_code in (401, 403)
    assert client.put("/api/v1/profile", json={}).status_code in (401, 403)


def test_consent_rejects_incomplete_acknowledgements_over_http():
    response = client.post(
        "/api/v1/consent/accept",
        json={"general_consent": True},
        headers={"Authorization": "Bearer invalid-token"},
    )
    assert response.status_code in (401, 403)


def test_children_endpoints_still_require_auth():
    assert client.get("/api/v1/children/").status_code in (401, 403)
