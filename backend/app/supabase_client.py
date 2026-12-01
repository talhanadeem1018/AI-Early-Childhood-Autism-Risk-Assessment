
from supabase import Client, create_client

from app.config import settings


supabase: Client = create_client(
    settings.SUPABASE_URL,
    settings.SUPABASE_KEY
)


class ServiceRoleNotConfiguredError(RuntimeError):
    """The server-only Supabase credential is not configured."""


def get_service_supabase_client() -> Client:
    """Return the server-only Supabase client used for trusted writes.

    The service-role key bypasses RLS, so every caller must have already
    established the authenticated parent and verified that the child and
    assessment belong to that parent. The key is never returned to a client.
    """

    if not settings.SUPABASE_SERVICE_ROLE_KEY:
        raise ServiceRoleNotConfiguredError(
            "Trusted writes are not configured on the server. "
            "SUPABASE_SERVICE_ROLE_KEY is required."
        )

    return create_client(
        settings.SUPABASE_URL,
        settings.SUPABASE_SERVICE_ROLE_KEY,
    )
