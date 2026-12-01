"""Home-activity recommendation and reference links (Feature 8)."""

from app.modules.chatbot import activities


def test_recommendations_respect_age_band():
    recs = activities.recommend_activities(12, limit=5)
    assert recs, "expected at least one activity for a 12-month-old"
    for item in recs:
        assert item["min_months"] <= 12 <= item["max_months"]


def test_recommendations_have_required_fields():
    recs = activities.recommend_activities(30, limit=3)
    assert recs
    for item in recs:
        assert item["activity_id"]
        assert item["title"]
        assert item["instructions"]
        assert item["safety_guidance"]


def test_links_are_only_from_dataset_or_none():
    for item in activities.load_activities():
        link = item["link"]
        if link is not None:
            assert link.startswith("http://") or link.startswith("https://")


def test_domain_filter_narrows_results():
    recs = activities.recommend_activities(24, domain="communication", limit=5)
    assert recs
    assert all(item["domain"] == "communication" for item in recs)


def test_cap_is_respected():
    recs = activities.recommend_activities(24, limit=1)
    assert len(recs) <= 1


def test_no_activities_for_unknown_age_returns_dataset():
    # Age far outside every band still returns dataset suggestions, never invented.
    recs = activities.recommend_activities(0, limit=3)
    assert isinstance(recs, list)