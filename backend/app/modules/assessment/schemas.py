
from datetime import date
from typing import Literal
from pydantic import BaseModel, ConfigDict, Field, model_validator


AnswerValue = Literal[
    "usually",
    "sometimes",
    "rarely",
    "not_sure"
]

FollowUpResponseValue = Literal[
    "observed_consistently",
    "observed_occasionally",
    "not_observed",
    "still_unsure",
]


class FollowUpClarification(BaseModel):
    """One clarification for a Not Sure answer. Never used as a score."""

    question_id: str = Field(
        description="Original eligible question that was answered Not Sure."
    )
    follow_up_id: str = Field(
        description="Stable predefined follow-up ID returned by the API."
    )
    response: FollowUpResponseValue | None = Field(
        default=None,
        description="Predefined clarification response, or null when skipped.",
    )
    skipped: bool = Field(
        default=False,
        description="True when the parent chose to skip the clarification.",
    )

    @model_validator(mode="after")
    def validate_resolution(self):
        if self.skipped and self.response is not None:
            raise ValueError(
                "A skipped follow-up must not include a response."
            )
        if not self.skipped and self.response is None:
            raise ValueError(
                "A follow-up response is required unless it is skipped."
            )
        return self


class FollowUpReviewRequest(BaseModel):
    child_id: str = Field(
        description="Child whose stored date of birth determines eligibility."
    )
    answers: dict[str, AnswerValue] = Field(
        default_factory=dict,
        description=(
            "Current draft answers. Partial answer sets are allowed; unknown "
            "or age-ineligible question IDs are rejected."
        ),
    )


class FollowUpQuestion(BaseModel):
    follow_up_id: str
    question_id: str
    question_text: str | None = None
    domain: str | None = None
    age_group: str | None = None
    trigger: dict
    prompt: str
    response_options: list[dict]
    allows_skip: bool
    requires_explicit_final_answer: bool
    scoring_impact: str
    priority: int


class FollowUpReviewResult(BaseModel):
    child_id: str
    age: dict
    assessment_available: bool
    assessment_unavailable_reason: str | None = None
    guidance: dict | None = None
    age_group: str | None = None
    eligible_developmental_questions: int = 0
    counted_answers: int = 0
    response_coverage_percentage: float = 0.0
    information_status: str
    requires_more_information: bool = False
    unresolved_question_ids: list[str] = Field(default_factory=list)
    follow_ups: list[FollowUpQuestion] = Field(default_factory=list)
    total_follow_ups: int = 0
    max_follow_ups_per_question: int = 1
    proactive_clarifications: list[dict] = Field(default_factory=list)
    domain_coverage: dict = Field(default_factory=dict)
    warnings: list[str] = Field(default_factory=list)


class DraftCreateRequest(BaseModel):
    child_id: str = Field(
        description="Child whose stored date of birth determines eligibility."
    )
    answers: dict[str, AnswerValue] = Field(
        default_factory=dict,
        description="Partial original answers. Unknown or ineligible IDs are rejected.",
    )
    confirmed_answers: dict[str, AnswerValue] | None = Field(
        default=None,
        description="Explicit answers confirmed so far; must be a subset of answers.",
    )
    clarifications: list[FollowUpClarification] = Field(default_factory=list)
    current_question_id: str | None = Field(
        default=None,
        description="Eligible question where the parent stopped answering.",
    )


class DraftUpdateRequest(BaseModel):
    answers: dict[str, AnswerValue] = Field(
        default_factory=dict,
        description="Partial original answers for this draft.",
    )
    confirmed_answers: dict[str, AnswerValue] | None = None
    clarifications: list[FollowUpClarification] = Field(default_factory=list)
    current_question_id: str | None = None


class DraftResult(BaseModel):
    """Documented shape of a saved draft row. No concern result is produced."""

    model_config = ConfigDict(extra="allow")

    id: str
    child_id: str
    parent_id: str | None = None
    status: str
    original_answers: dict = Field(default_factory=dict)
    confirmed_answers: dict = Field(default_factory=dict)
    follow_up_responses: list[dict] = Field(default_factory=list)
    current_question_id: str | None = None
    progress: dict = Field(default_factory=dict)
    age_group: str
    total_months: int | None = None
    questionnaire_fingerprint: str
    questionnaire_question_ids: list[str] = Field(default_factory=list)
    created_at: str | None = None
    updated_at: str | None = None
    completed_at: str | None = None
    completed_assessment_id: str | None = None
    discarded_at: str | None = None


class AssessmentDetails(BaseModel):
    """Completed assessment detail. Legacy fields may be null."""

    assessment_id: str
    child_id: str
    assessment_date: str | None = None
    age_at_assessment: dict
    original_answers: dict | None = None
    confirmed_answers: dict | None = None
    follow_up_responses: list[dict] | None = None
    concern: dict
    domain_results: dict | None = None
    domains: dict | None = None
    response_coverage_percentage: float | None = None
    information_status: str | None = None
    domain_coverage: dict | None = None
    warnings: list[str] | None = None
    guidance: dict | None = None
    age_based_activities: dict | None = None
    parent_concerns: list[dict] | None = None
    medical_disclaimer: str | None = None
    metadata_available: bool = False


class AssessmentSubmission(BaseModel):
    child_id: str = Field(
        description="Child whose stored date of birth determines eligibility."
    )
    answers: dict[str, AnswerValue] = Field(
        ...,
        description=(
            "Original question ID mapped to the parent's selected answer. "
            "Every question in the eligible questionnaire must be answered "
            "exactly once; unknown, ineligible or missing question IDs are "
            "rejected."
        ),
    )
    clarifications: list[FollowUpClarification] = Field(
        default_factory=list,
        description=(
            "Optional follow-up clarifications or skips. Each must reference "
            "an eligible question originally answered Not Sure, use the "
            "returned follow_up_id, and appear at most once."
        ),
    )
    confirmed_answers: dict[str, AnswerValue] | None = Field(
        default=None,
        description=(
            "Explicit final answers used for scoring. When omitted, the "
            "original answers are confirmed as submitted. Clarification "
            "responses are never converted into answers automatically."
        ),
    )
    draft_id: str | None = Field(
        default=None,
        description=(
            "Optional active draft to complete. Reusing the same draft ID on "
            "a retry is idempotent and does not create duplicate history."
        ),
    )


class AssessmentResult(BaseModel):
    """Documented shape of POST /assessment/submit data.

    ``concern_level`` is one of low, moderate, high, or
    insufficient_information. ``concern_percentage`` is null only when the
    information status is insufficient_information.
    """

    child_id: str | None = None
    assessment_available: bool = True
    assessment_unavailable_reason: str | None = None
    status: str
    concern_level: str
    concern_percentage: float | None = None
    total_score: float
    maximum_score: float
    eligible_developmental_questions: int
    counted_answers: int
    not_sure_answers: int
    response_coverage_percentage: float
    information_status: str
    domain_coverage: dict
    warnings: list[str] = Field(default_factory=list)
    domains: dict
    main_domains: dict
    parent_concerns: list[dict]
    disclaimer: str
    age: dict | None = None
    guidance: dict | None = None
    original_answers: dict[str, str] | None = None
    confirmed_answers: dict[str, str] | None = None
    clarifications: list[dict] = Field(default_factory=list)
    response_patterns: list[dict] = Field(default_factory=list)
    assessment_id: str | None = None
    draft_id: str | None = None
    draft_completed: bool | None = None
    duplicate_submission: bool | None = None


class AssessmentMetadata(BaseModel):
    """Reliability metadata persisted in assessment_history.assessment_metadata.

    Stored as JSONB. Historical rows created before this column existed have
    NULL metadata and are returned unchanged.
    """

    eligible_developmental_questions: int
    response_coverage_percentage: float
    information_status: str
    domain_coverage: dict
    warnings: list[str] = Field(default_factory=list)
    original_answers: dict[str, str] | None = None
    confirmed_answers: dict[str, str] | None = None
    clarifications: list[dict] = Field(default_factory=list)
    response_patterns: list[dict] = Field(default_factory=list)
    draft_id: str | None = None


class AssessmentHistoryItem(BaseModel):
    """Documented shape of one GET /assessment/history item.

    Only the metadata field is typed; the remaining stored columns are
    returned as-is. Older rows keep ``assessment_metadata`` as None.
    """

    model_config = ConfigDict(extra="allow")

    id: str | None = None
    child_id: str | None = None
    assessment_metadata: AssessmentMetadata | None = None
