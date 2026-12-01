import logging

from fastapi import APIRouter, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials

from app.modules.auth.dependencies import get_current_parent, security
from app.modules.profile.schemas import ParentProfileUpdate
from app.modules.profile.service import get_parent_profile, update_parent_profile

router = APIRouter(prefix="/profile", tags=["Parent Profile"])


def _metadata(parent) -> dict:
    return dict(getattr(parent, "user_metadata", None) or {})


@router.get(
    "",
    summary="Get the parent profile",
    description=(
        "Returns the signed-in parent's profile information: full name, "
        "optional phone, and caregiver relationship."
    ),
)
async def read_profile(
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        profile = get_parent_profile(
            access_token=credentials.credentials,
            parent_id=str(parent.id),
            email=parent.email or "",
            metadata=_metadata(parent),
        )
        return {
            "success": True,
            "message": "Parent profile retrieved successfully.",
            "data": profile,
        }

    except HTTPException:
        raise

    except Exception:
        logging.exception("Parent profile read failed")
        raise HTTPException(
            status_code=500,
            detail="Unable to retrieve the parent profile.",
        )


@router.put(
    "",
    summary="Update the parent profile",
    description=(
        "Updates full name, optional phone, and caregiver relationship "
        "for the signed-in parent."
    ),
)
async def edit_profile(
    request: ParentProfileUpdate,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        changes = request.model_dump(mode="json", exclude_unset=True)
        profile = update_parent_profile(
            access_token=credentials.credentials,
            parent_id=str(parent.id),
            email=parent.email or "",
            changes=changes,
        )
        return {
            "success": True,
            "message": "Parent profile updated successfully.",
            "data": profile,
        }

    except HTTPException:
        raise

    except Exception:
        logging.exception("Parent profile update failed")
        raise HTTPException(
            status_code=500,
            detail="Unable to update the parent profile.",
        )
