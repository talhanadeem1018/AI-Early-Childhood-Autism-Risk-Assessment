"""Parent/guardian profile storage.

Profile information (full name, optional phone, and caregiver relationship)
belongs to the authenticated account. Full name is also kept in the Supabase
auth user metadata so it survives even before the ``parent_profiles``
migration is applied. Profile pictures are stored on-device only.
"""

from __future__ import annotations

from typing import Any

from app.modules.children.service import get_parent_supabase_client

_COLUMNS = (
    "id, email, full_name, phone, relationship, relationship_other, "
    "created_at, updated_at"
)


def _empty_profile(parent_id: str, email: str, full_name: str | None) -> dict[str, Any]:
    return {
        "id": parent_id,
        "email": email,
        "full_name": full_name,
        "phone": None,
        "relationship": None,
        "relationship_other": None,
        "created_at": None,
        "updated_at": None,
    }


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

    # First profile read after registering: create the row from auth metadata.
    row = {"id": parent_id, "email": email, "full_name": metadata_name}
    try:
        created = client.table("parent_profiles").insert(row).execute()
        if created.data:
            return created.data[0]
    except Exception:
        # The migration may not be applied yet. Fall back to the auth metadata
        # rather than inventing profile values.
        pass

    return _empty_profile(parent_id, email, metadata_name)


def update_parent_profile(
    access_token: str,
    parent_id: str,
    email: str,
    changes: dict[str, Any],
) -> dict[str, Any]:
    client = get_parent_supabase_client(access_token)

    if not changes:
        return get_parent_profile(access_token, parent_id, email)

    row = {**changes, "id": parent_id, "email": email}
    resp = (
        client.table("parent_profiles")
        .upsert(row, on_conflict="id")
        .execute()
    )
    if not resp.data:
        raise RuntimeError("Parent profile could not be saved.")
    return resp.data[0]
