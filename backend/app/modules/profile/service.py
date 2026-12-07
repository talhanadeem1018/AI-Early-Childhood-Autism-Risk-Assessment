"""Parent/guardian profile storage.

Profile information and predefined avatar selections are stored
permanently in Supabase for the authenticated parent.
"""

from __future__ import annotations

from typing import Any

from app.modules.children.service import get_parent_supabase_client


_COLUMNS = (
    "id, email, full_name, phone, relationship, relationship_other, "
    "avatar_id, created_at, updated_at"
)


def get_parent_profile(
    access_token: str,
    parent_id: str,
    email: str,
    metadata: dict[str, Any] | None = None,
) -> dict[str, Any]:

    client = get_parent_supabase_client(access_token)

    metadata = metadata or {}
    metadata_name = (metadata.get("full_name") or "").strip() or None

    resp = (
        client.table("parent_profiles")
        .select(_COLUMNS)
        .eq("id", parent_id)
        .limit(1)
        .execute()
    )

    if resp.data:
        return resp.data[0]

    # Create profile for a newly registered parent.
    row = {
        "id": parent_id,
        "email": email,
        "full_name": metadata_name,
        "avatar_id": "bear",
    }

    created = (
        client.table("parent_profiles")
        .upsert(
            row,
            on_conflict="id",
            ignore_duplicates=True,
        )
        .execute()
    )

    if created.data:
        return created.data[0]

    # Retrieve profile if another request already created it.
    existing = (
        client.table("parent_profiles")
        .select(_COLUMNS)
        .eq("id", parent_id)
        .limit(1)
        .execute()
    )

    if existing.data:
        return existing.data[0]

    raise RuntimeError("Parent profile could not be retrieved.")


def update_parent_profile(
    access_token: str,
    parent_id: str,
    email: str,
    changes: dict[str, Any],
) -> dict[str, Any]:

    client = get_parent_supabase_client(access_token)

    if not changes:
        return get_parent_profile(
            access_token,
            parent_id,
            email,
        )

    # Update only the fields provided by the request.
    row = {
        **changes,
        "email": email,
    }

    resp = (
        client.table("parent_profiles")
        .update(row)
        .eq("id", parent_id)
        .execute()
    )

    if not resp.data:
        raise RuntimeError("Parent profile could not be saved.")

    return resp.data[0]