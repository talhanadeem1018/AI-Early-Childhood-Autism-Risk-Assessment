from app.supabase_client import supabase


def register_parent(email: str, password: str, full_name: str | None = None):
    payload: dict = {"email": email, "password": password}

    cleaned_name = (full_name or "").strip()
    if cleaned_name:
        # Stored in the auth user metadata so the name survives before/without
        # the parent_profiles migration.
        payload["options"] = {"data": {"full_name": cleaned_name}}

    response = supabase.auth.sign_up(payload)

    return response


def login_parent(email: str, password: str):
    response = supabase.auth.sign_in_with_password({
        "email": email,
        "password": password
    })

    return response
