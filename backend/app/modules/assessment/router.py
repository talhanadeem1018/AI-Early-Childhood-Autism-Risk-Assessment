
from datetime import date

from fastapi import APIRouter, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials

from app.modules.assessment.age_calculator import calculate_child_age
from app.modules.assessment.drafts import (
    AssessmentNotFoundError,
    DraftConflictError,
    DraftNotFoundError,
    DraftOutdatedError,
)
from app.modules.assessment.schemas import (
    AssessmentSubmission,
    DraftCreateRequest,
    DraftUpdateRequest,
    FollowUpReviewRequest,
)
from app.modules.assessment.service import (
    get_child_questionnaire,
    get_follow_up_review,
    submit_child_assessment,
    get_assessment_history,
    create_assessment_draft,
    update_assessment_draft,
    get_active_assessment_draft,
    discard_assessment_draft,
    get_assessment_details,
)
from app.modules.assessment.i18n.languages import normalize_language
from app.modules.assessment.i18n.localize import (
    localize_assessment_details,
    localize_assessment_result,
    localize_history_row,
)
from app.modules.auth.dependencies import get_current_parent, security
from app.supabase_client import ServiceRoleNotConfiguredError


router = APIRouter(
    prefix="/assessment",
    tags=["Assessment"]
)


@router.post(
    "/calculate-age",
    summary="Calculate completed age in months",
    description=(
        "Returns completed age and the approved age group. Supported range: "
        "0 through 60 completed months inclusive. Future dates of birth are "
        "rejected with 422."
    ),
)
async def calculate_age(date_of_birth: date):
    try:
        result = calculate_child_age(date_of_birth)

        return {
            "success": True,
            "message": "Child age calculated successfully.",
            "data": result
        }

    except ValueError as error:
        raise HTTPException(
            status_code=422,
            detail=str(error)
        )


@router.get(
    "/questionnaire/{child_id}",
    summary="Get the eligible questionnaire for a child",
    description=(
        "Questions are selected from the child's stored date of birth using "
        "active status, min/max age bounds and display_from_months. The "
        "number of questions is dynamic; exactly 12 is not assumed. "
        "assessment_available is false when no developmental question is "
        "eligible; ages 0-1 months receive general age-appropriate guidance, "
        "and scored assessment becomes available at 2 months."
    ),
)
async def get_questionnaire(
    child_id: str,
    language: str = "en",
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        result = get_child_questionnaire(
            access_token=credentials.credentials,
            child_id=child_id,
            language=language,
        )

        return {
            "success": True,
            "message": "Questionnaire retrieved successfully.",
            "data": result,
        }

    except ValueError as error:
        raise HTTPException(
            status_code=422,
            detail=str(error)
        )

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to retrieve questionnaire."
        )



@router.post(
    "/follow-ups",
    summary="Get clarification follow-ups for draft answers",
    description=(
        "Returns at most one predefined follow-up per eligible question "
        "answered Not Sure, linked to the original question ID, plus "
        "transparent proactive clarification rules based on unresolved "
        "answers and scoring coverage. Follow-ups are clarification only: "
        "they never change a score, increase the denominator or require the "
        "parent to change an answer. Ages 0-1 months return the structured "
        "assessment-unavailable response."
    ),
)
async def follow_up_review(
    request: FollowUpReviewRequest,
    language: str = "en",
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        result = get_follow_up_review(
            access_token=credentials.credentials,
            child_id=request.child_id,
            answers=request.answers,
            language=language,
        )

        return {
            "success": True,
            "message": "Follow-up review generated successfully.",
            "data": result,
        }

    except ValueError as error:
        raise HTTPException(
            status_code=422,
            detail=str(error)
        )

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to generate follow-up review."
        )


@router.post(
    "/submit",
    summary="Score and save an assessment",
    description=(
        "Answers must match the currently eligible question set exactly. "
        "Not Sure answers are excluded from the denominator. A concern level "
        "requires at least 3 scored answers and at least 50% response "
        "coverage; otherwise status and concern_level are "
        "insufficient_information and concern_percentage is null. "
        "Optional clarifications and confirmed_answers preserve the original "
        "response separately; only confirmed eligible answers are scored. "
        "Submission is rejected when no developmental question is eligible "
        "(scored assessment becomes available at 2 months)."
    ),
)
async def submit_assessment(
    request: AssessmentSubmission,
    language: str = "en",
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        submission = submit_child_assessment(
            access_token=credentials.credentials,
            parent_id=str(parent.id),
            child_id=request.child_id,
            answers=request.answers,
            clarifications=[
                item.model_dump() for item in request.clarifications
            ],
            confirmed_answers=request.confirmed_answers,
            draft_id=request.draft_id,
        )

        lang = normalize_language(language)

        if submission["duplicate_submission"]:
            return {
                "success": True,
                "message": "Assessment was already submitted for this draft.",
                "data": localize_assessment_details(submission["assessment"], lang),
                "duplicate_submission": True,
            }

        result = submission["result"]

        # Feature 3: automatically generate and persist a child-specific chatbot
        # summary for the completed assessment. Best-effort only: a chatbot
        # failure must never fail the assessment submission.
        assessment_id = result.get("assessment_id")
        if assessment_id:
            from app.modules.chatbot.service import create_assessment_summary_safe

            create_assessment_summary_safe(
                access_token=credentials.credentials,
                parent_id=str(parent.id),
                child_id=request.child_id,
                assessment_id=str(assessment_id),
                language=lang,
            )

        return {
            "success": True,
            "message": "Assessment calculated and saved successfully.",
            "data": localize_assessment_result(result, lang),
        }

    except DraftOutdatedError as error:
        raise HTTPException(
            status_code=409,
            detail={
                "message": str(error),
                "resume": error.details,
            },
        )

    except DraftConflictError as error:
        raise HTTPException(status_code=409, detail=str(error))

    except (DraftNotFoundError, AssessmentNotFoundError) as error:
        raise HTTPException(status_code=404, detail=str(error))

    except ServiceRoleNotConfiguredError:
        raise HTTPException(
            status_code=503,
            detail=(
                "Assessment submission is temporarily unavailable because "
                "trusted writes are not configured on the server."
            ),
        )

    except ValueError as error:
        raise HTTPException(
            status_code=422,
            detail=str(error)
        )

    except Exception as error:
        print("Assessment submission error:", str(error))
        raise HTTPException(
            status_code=500,
            detail="Unable to calculate and save assessment."
        )

@router.post(
    "/drafts",
    summary="Create an incomplete assessment draft",
    description=(
        "Saves partial original answers, explicit confirmations, follow-up "
        "responses, the current question and server-computed progress. Never "
        "scores or creates assessment history. Rejects a second active draft "
        "for the same child (409)."
    ),
)
async def create_draft(
    request: DraftCreateRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        draft = create_assessment_draft(
            access_token=credentials.credentials,
            parent_id=str(parent.id),
            child_id=request.child_id,
            answers=request.answers,
            confirmed_answers=request.confirmed_answers,
            clarifications=[
                item.model_dump() for item in request.clarifications
            ],
            current_question_id=request.current_question_id,
        )

        return {
            "success": True,
            "message": "Assessment draft saved successfully.",
            "data": draft,
        }

    except DraftConflictError as error:
        raise HTTPException(status_code=409, detail=str(error))

    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to save assessment draft.",
        )


@router.get(
    "/drafts/{child_id}",
    summary="Retrieve and resume the active draft",
    description=(
        "Returns the active draft, refreshed age data and a resume analysis. "
        "Answers that are no longer eligible are returned separately and are "
        "never silently merged or discarded. resume_status is current, "
        "needs_review or restart_required."
    ),
)
async def resume_draft(
    child_id: str,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        result = get_active_assessment_draft(
            access_token=credentials.credentials,
            child_id=child_id,
        )

        return {
            "success": True,
            "message": "Assessment draft retrieved successfully.",
            "data": result,
        }

    except DraftNotFoundError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to retrieve assessment draft.",
        )


@router.put(
    "/drafts/{draft_id}",
    summary="Update an active draft",
    description=(
        "Updates partial answers and progress. Returns 409 with a resume "
        "analysis when the child's age group or eligible questionnaire "
        "changed, so the parent must review or restart the draft."
    ),
)
async def update_draft(
    draft_id: str,
    request: DraftUpdateRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        draft = update_assessment_draft(
            access_token=credentials.credentials,
            draft_id=draft_id,
            answers=request.answers,
            confirmed_answers=request.confirmed_answers,
            clarifications=[
                item.model_dump() for item in request.clarifications
            ],
            current_question_id=request.current_question_id,
        )

        return {
            "success": True,
            "message": "Assessment draft updated successfully.",
            "data": draft,
        }

    except DraftOutdatedError as error:
        raise HTTPException(
            status_code=409,
            detail={
                "message": str(error),
                "resume": error.details,
            },
        )

    except DraftNotFoundError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except DraftConflictError as error:
        raise HTTPException(status_code=409, detail=str(error))

    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to update assessment draft.",
        )


@router.delete(
    "/drafts/{draft_id}",
    summary="Discard an active draft",
    description=(
        "Marks the parent's own active draft as discarded. Historical "
        "assessment records are untouched."
    ),
)
async def delete_draft(
    draft_id: str,
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        draft = discard_assessment_draft(
            access_token=credentials.credentials,
            draft_id=draft_id,
        )

        return {
            "success": True,
            "message": "Assessment draft discarded successfully.",
            "data": draft,
        }

    except DraftNotFoundError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except DraftConflictError as error:
        raise HTTPException(status_code=409, detail=str(error))

    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to discard assessment draft.",
        )


@router.get(
    "/details/{assessment_id}",
    summary="Get one completed assessment",
    description=(
        "Returns the stored assessment with original and confirmed answers, "
        "follow-up responses, concern result, five domain results, coverage, "
        "guidance, activities and parent concerns. Missing historical "
        "metadata is returned as null, never fabricated."
    ),
)
async def assessment_details(
    assessment_id: str,
    language: str = "en",
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        details = get_assessment_details(
            access_token=credentials.credentials,
            assessment_id=assessment_id,
        )

        lang = normalize_language(language)

        return {
            "success": True,
            "message": "Assessment retrieved successfully.",
            "data": localize_assessment_details(details, lang),
        }

    except AssessmentNotFoundError as error:
        raise HTTPException(status_code=404, detail=str(error))

    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error))

    except Exception:
        raise HTTPException(
            status_code=500,
            detail="Unable to retrieve assessment details.",
        )


@router.get(
    "/history/{child_id}",
    summary="Get saved assessments for a child",
    description="Returns existing assessment_history rows newest first.",
)
async def assessment_history(
    child_id: str,
    language: str = "en",
    credentials: HTTPAuthorizationCredentials = Depends(security),
    parent=Depends(get_current_parent),
):
    try:
        rows = get_assessment_history(
            access_token=credentials.credentials,
            child_id=child_id,
        )

        lang = normalize_language(language)
        history = [localize_history_row(row, lang) for row in rows]

        return {
            "success": True,
            "message": "Assessment history retrieved successfully.",
            "data": history,
        }

    except ValueError as error:
        raise HTTPException(
            status_code=422,
            detail=str(error)
        )

    except Exception as error:
        print("Assessment history error:", str(error))
        raise HTTPException(
            status_code=500,
            detail="Unable to retrieve assessment history."
        )
