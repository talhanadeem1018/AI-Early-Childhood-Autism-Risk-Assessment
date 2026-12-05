
from fastapi import Depends, HTTPException
from httpx import TransportError
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from supabase_auth.errors import AuthRetryableError

from app.supabase_client import supabase


security = HTTPBearer()


def get_current_parent(
    credentials: HTTPAuthorizationCredentials = Depends(security)
):
    token = credentials.credentials

    try:
        response = supabase.auth.get_user(token)

        if response.user is None:
            raise HTTPException(
                status_code=401,
                detail="Invalid authentication token."
            )

        return response.user

    except HTTPException:
        raise

    except (AuthRetryableError, TransportError, ConnectionError):
        raise HTTPException(503, "Authentication is temporarily unavailable. Please retry.") from None

    except Exception:
        raise HTTPException(
            status_code=401,
            detail="Invalid or expired authentication token."
        )
