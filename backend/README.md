# GrowSteps Backend - Module 1: Developmental & Early Autism Risk Assessment

FastAPI + Pydantic + Supabase/PostgreSQL backend for Module 1. The backend
stores parent accounts, child profiles and assessment history in Supabase and
performs all rule-based scoring server-side.

> Not a medical diagnosis. This is a prototype developmental-monitoring tool;
> it cannot confirm or rule out autism.

## Run and test

```bash
cd backend
python -m venv .venv
# Windows: .venv\Scripts\activate   macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload
pytest -q
```

Swagger UI: http://127.0.0.1:8000/docs

## Approved age scope

Completed ages from **0 through 60 months inclusive** are supported.

| Age group | Minimum | Maximum |
|---|---:|---:|
| 0-5 months | 0 | 5 |
| 6-11 months | 6 | 11 |
| 12-23 months | 12 | 23 |
| 24-35 months | 24 | 35 |
| 36-60 months | 36 | 60 |

Age groups are defined once in
`app/modules/assessment/age_groups.py`. Future dates of birth, negative ages
and ages above 60 completed months are rejected.

## Endpoints

All assessment endpoints are under `/api/v1/assessment`. Authentication uses
the parent's Supabase bearer token. Reads use that JWT so existing Row Level
Security and parent ownership rules apply. Completed assessment history,
trusted draft completion and report metadata/Storage writes use the
server-only service-role client after the parent and child ownership have been
verified; clients cannot write those records directly.

| Method | Path | Purpose |
|---|---|---|
| POST | `/calculate-age?date_of_birth=YYYY-MM-DD` | Completed age and age group (0-60 months) |
| GET | `/questionnaire/{child_id}` | Eligible questionnaire for the child's stored DOB |
| POST | `/follow-ups` | Follow-up questions and proactive clarification rules for draft answers |
| POST | `/submit` | Validate, score, save and return an assessment |
| POST | `/drafts` | Create an incomplete assessment draft |
| GET | `/drafts/{child_id}` | Retrieve the active draft with resume analysis |
| PUT | `/drafts/{draft_id}` | Update an active draft |
| DELETE | `/drafts/{draft_id}` | Discard an active draft |
| GET | `/details/{assessment_id}` | One completed assessment with stored metadata |
| GET | `/history/{child_id}` | Saved assessments, newest first |
| POST | `/reports/{assessment_id}/generate` | Generate or reuse a private PDF report |
| GET | `/reports/{assessment_id}` | Stored report metadata, or `not_generated` |
| GET | `/reports/{report_id}/download` | Short-lived signed download URL |
| GET | `/auth/me` | Verify the authenticated parent |
| GET | `/children/` | List the authenticated parent's children |

### Questionnaire eligibility

A question is included when it is active and all configured bounds allow the
child's completed age:

- `min_age_months` is null or `<= total_months`
- `max_age_months` is null or `>= total_months`
- `display_from_months` is null or `<= total_months`
- null min/max/display values mean "no restriction"

Question order follows `sort_order`. The questionnaire has a dynamic number of
questions; exactly 12 is not assumed. Retrieval and submission use the same
eligibility helper.

### Newborn and unavailable assessment

The live questionnaire has no eligible developmental questions at 0 and 1
completed months. For those ages the questionnaire response is structured as
unavailable rather than inventing questions:

- `assessment_available`: `false`
- `assessment_unavailable_reason`: states that scored assessment becomes
  available at 2 months
- `guidance`: general age-appropriate developmental guidance (title
  `Scored Assessment Not Available`, plus 0-5 month activities)

Ages 2 through 60 months return `assessment_available: true`. Submitting a
scored assessment when no developmental question is eligible is rejected with
HTTP 422 and the same 2-month explanation. Child profiles and age calculation
still support the full 0-60 month scope.

If the child's age changes between retrieval and submission, submission
recalculates age from the stored DOB. Answers for questions that are no longer
eligible are rejected with HTTP 422 and the parent is asked to reload the
questionnaire. Stale answers are never mixed into a score.

### Submission request

```json
{
  "child_id": "child-uuid",
  "answers": {
    "C1": "usually",
    "C2": "sometimes",
    "C9": "rarely",
    "C12": "not_sure"
  }
}
```

Allowed answer values: `usually | sometimes | rarely | not_sure`.

Every eligible question must be answered exactly once. Unknown question IDs,
questions from another age group, not-yet-eligible questions, missing answers
and invalid answer values are rejected.

### Follow-up and proactive clarification

`POST /follow-ups` accepts a partial draft (`child_id`, `answers`) and returns
structured clarification questions. At most one follow-up is generated per
eligible developmental question answered `not_sure`; it is linked by
`question_id` and a stable `follow_up_id` (`fu-<question_id>-not-sure`).
Follow-ups are predefined, neutral prompts with fixed response options, an
age-appropriate phrase, a trigger reason, `allows_skip: true` and
`scoring_impact: "none"`. No external model is used.

Proactive rules are transparent and structural:

- every developmental answer is `not_sure`
- the approved 3-answer / 50% coverage policy is not met
- a domain has no scored answer yet (these questions are prioritized)

No cross-domain contradiction rules are defined, because different
developmental abilities are not mutually exclusive. A follow-up never
generates another follow-up, never increases the scoring denominator and
never converts a clarification into a score.

Submission accepts optional `clarifications` and `confirmed_answers`. Each
clarification references an original `not_sure` developmental question, uses
the returned `follow_up_id`, and either records one predefined response or
sets `skipped: true`; duplicates are rejected. Only explicitly confirmed
eligible answers are scored. The original answers, confirmed answers,
clarifications and any structural confirmation patterns are stored in
`assessment_history.assessment_metadata`, while the existing `answers` column
stores the confirmed final answers. This requires no new database column
beyond the already-proposed `assessment_metadata` migration.

### Drafts, resume and assessment details

Drafts allow partial answers (`POST /drafts`). Saving a draft never scores it
and never inserts into `assessment_history`. At most one active draft is
allowed per child (application check plus a partial unique database index).
The server stores original answers, confirmed answers, follow-up responses,
current question, progress, age group, questionnaire fingerprint, question ID
snapshot and timestamps.

`GET /drafts/{child_id}` recalculates the child's age and questionnaire. Its
`resume.resume_status` is `current`, `needs_review` or `restart_required`.
Answers that are no longer eligible, follow-up responses that no longer apply,
and added/removed question IDs are returned separately; they are never
silently discarded or merged. `PUT` returns 409 with the same analysis when
the age group or questionnaire changed, and final submission of an outdated
draft returns 409 instead of bypassing current eligibility. The parent can
discard the outdated draft (`DELETE`) and start again.

`DELETE /drafts/{draft_id}` is a soft discard: it updates `status` to
`discarded` and sets `discarded_at`. Authenticated clients have no database
DELETE grant or DELETE policy on drafts.

`POST /submit` accepts an optional `draft_id`. On success the history row is
written first, then the draft is marked `completed` with its assessment ID.
Retrying the same draft is idempotent: the stored assessment is returned and
no duplicate history row is created. `assessment_history.draft_id` is unique
when present, and a concurrent unique-key violation is recovered by returning
the winning assessment instead of raising a database error. A submission that
omits `draft_id` remains supported but has no idempotency key, so retries can
create another history row.

Database ownership is enforced by RLS and by a deferred composite foreign key
from `assessment_history (draft_id, child_id, parent_id)` to drafts, plus
write-guard triggers. Completed and discarded drafts are immutable to
authenticated writes; only active drafts can be updated. If an assessment row
is deleted, `completed_assessment_id` becomes null while `completed_at` stays,
so the constraint no longer conflicts with `ON DELETE SET NULL`. Child and
account cascades settle under the deferred constraint.

`GET /details/{assessment_id}` returns the assessment ID, child, date, age at
assessment, original/confirmed answers, follow-up responses, concern result,
domain results, coverage, information status, guidance, age activities,
parent concerns and disclaimer. Historical rows without metadata return
`metadata_available: false`; unknown original answers, clarifications and
coverage are `null`, never fabricated.

### Scoring and reliability

- Each counted answer contributes configured concern points (normally 0/1/2).
- Normal and reverse scoring remain database-defined.
- `not_sure` (`is_counted = false`) answers are excluded from both the score
  and the denominator.
- Parent-concern questions are returned separately and never affect the
  developmental score.
- Maximum score per question is derived from its configured counted rules.
- The prototype thresholds are unchanged: `< 20%` low, `20% to < 40%` moderate,
  `>= 40%` high. These are not clinically validated.
- Domain percentages are calculated from raw domain scores, never by averaging
  percentages.

The approved reliability policy requires **both** a minimum of 3 scored
developmental answers **and** at least 50% response coverage before a concern
level is assigned. `not_sure` answers do not count toward either condition.
When either condition is not met, the response uses:

- `status`: `insufficient_information`
- `information_status`: `insufficient_information`
- `concern_level`: `insufficient_information`
- `concern_percentage`: `null`

No Low/Moderate/High classification is assigned. Guidance switches to safe,
non-diagnostic insufficient-information guidance. These reliability values
are provisional software safeguards, not clinically validated thresholds.

Additional response fields: `eligible_developmental_questions`,
`response_coverage_percentage`, `domain_coverage`, `warnings` and
`information_status`. These fields, plus the follow-up audit trail
(`original_answers`, `confirmed_answers`, `clarifications`,
`response_patterns`), are stored in `assessment_history.assessment_metadata`
(JSONB) and returned by the history endpoint. Historical rows created before
that column existed keep `assessment_metadata` as `null`; no metadata is
fabricated for them.

The policy is configured through `ASSESSMENT_MIN_SCORED_ANSWERS` (default
`3`) and `ASSESSMENT_MIN_RESPONSE_COVERAGE_PERCENTAGE` (default `50.0`).
Changing either value requires project approval.

## Database migration

`backend/migrations/20261128_age_60_boundary.sql` is written against the
verified live schema. Group E questions already have bounds 36/60, so the
migration only relabels Group E to `36-60 months`. It also makes
`assessment_history.concern_percentage` nullable, allows
`insufficient_information` in `assessment_history_concern_level_check`, and
adds a nullable `assessment_metadata` JSONB column. It is **not executed** by
the application and must be reviewed and approved first.

`backend/migrations/20261128_assessment_drafts.sql` proposes the
`assessment_drafts` table, its constraints and partial unique active-draft
index, RLS enabled with parent-and-child ownership policies, authenticated
grants, an `updated_at` trigger, and a nullable unique
`assessment_history.draft_id` idempotency key. It is also **not executed**
and must be reviewed and approved first. Until it is applied, draft endpoints
and draft-linked submissions cannot work against the live database.

`backend/migrations/20261128_assessment_reports.sql` (Batch 4) proposes the
`assessment_reports` table, its ownership trigger, read-only RLS, explicit
Data API grants, the trusted `create_assessment_report` RPC, the Storage
cleanup queue, the private `assessment-reports` bucket and its SELECT-only
Storage policy. It is **not executed**. See the Batch 4 section below.

`backend/migrations/20261128_assessment_history_trusted_writes.sql` (Batch 4
security correction) is applied after the draft migration. It revokes anon and
authenticated write/TRUNCATE privileges on `assessment_history`, removes the
parent INSERT policy and any other anon/authenticated policy, recreates one
READ policy with parent-and-child ownership checks, and adds a role guard that
only lets `service_role`, `postgres` or `supabase_admin` insert or update
history rows. It also pins search paths and audits existing rows without
modifying them. It is **not executed**.

## Batch 4: PDF reports and private Storage

### PDF generation architecture

```
POST /assessment/reports/{assessment_id}/generate
        |
        v
parent-JWT DB read (RLS)
  assessment_history row + child profile + existing report metadata
        |
        v
ReportLab renders in memory from STORED values only
  (no questionnaire lookup, no re-scoring, no draft scoring)
        |
        v
service-role Storage upload
  assessment-reports/<parent>/<child>/<assessment>/<report>.pdf
        |
        v
service-role RPC create_assessment_report(...)
  SECURITY INVOKER, executable by service_role only, validates supplied
  parent/child/assessment ownership, derives the trusted path and inserts
  metadata (anon and authenticated cannot call it)
        |
        v
200 with ready metadata (or reuse the winning ready report)
```

Key properties:

- Only completed `assessment_history` rows can be reported. Drafts are
  rejected with 404 because they have no assessment row.
- The current questionnaire, thresholds and scoring rules are never used to
  rebuild a historical result.
- PDF generation is synchronous and in memory. No permanent local PDF file is
  written.
- A report is returned as successful only after the PDF is stored and its
  metadata row exists.
- An insufficient-information result and legacy rows without
  `assessment_metadata` are supported. Missing historical values are shown as
  `Not recorded` / `Not available`, never reconstructed.
- Report architecture is English-only in Batch 4. Text labels, font constants
  and section builders are isolated in `app/modules/reports/pdf.py`; Batch 5
  can add an Urdu font and RTL paragraph styles without changing the data
  model.

### New dependencies

| Package | Version | Purpose |
|---|---:|---|
| `reportlab` | `4.4.4` | A4 PDF rendering, tables, pagination and page numbers |
| `pypdf` | `6.4.0` | Test-only PDF structure and text extraction |

`supabase==2.34.1` and `pydantic-settings==2.16.3` were already imported by the
application and are now pinned in `requirements.txt` as well.

### Report API

All routes are under `/api/v1/assessment` and require a parent bearer token.
`language` is `en` and `format_version` is `1.0` in Batch 4. Other values are
rejected with 422.

#### Generate or reuse

```http
POST /api/v1/assessment/reports/{assessment_id}/generate?language=en&format_version=1.0
Authorization: Bearer <parent access token>
```

No request body is accepted. The assessment ID is the only object selector;
storage paths cannot be supplied by the client.

Example response (new report):

```json
{
  "success": true,
  "message": "Assessment report generated successfully.",
  "data": {
    "reused": false,
    "report": {
      "id": "9e8d7c6b-5a49-4382-8170-6f5e4d3c2b1a",
      "assessment_id": "7f4c1a20-9d7e-4c4b-9a51-2f0f5a8c1b01",
      "child_id": "3b9d2e10-6a1f-4c2d-8e77-1a2b3c4d5e6f",
      "parent_id": "0a1b2c3d-4e5f-4061-8273-849506172839",
      "bucket": "assessment-reports",
      "object_path": "0a1b.../3b9d.../7f4c.../9e8d....pdf",
      "file_name": "GrowSteps_Assessment_Report_9e8d7c6b.pdf",
      "file_size": 6758,
      "content_type": "application/pdf",
      "language": "en",
      "format_version": "1.0",
      "status": "ready",
      "failure_reason": null,
      "generated_at": "2026-11-28T10:00:00+00:00",
      "created_at": "2026-11-28T10:00:00+00:00"
    }
  }
}
```

Repeating the same request for the same assessment, language and version
returns the existing ready report with `reused: true`; the PDF is not generated
or uploaded again.

#### Report metadata

```http
GET /api/v1/assessment/reports/{assessment_id}?language=en&format_version=1.0
```

Before generation:

```json
{
  "success": true,
  "message": "Assessment report metadata retrieved successfully.",
  "data": {
    "assessment_id": "7f4c1a20-9d7e-4c4b-9a51-2f0f5a8c1b01",
    "status": "not_generated",
    "report": null
  }
}
```

After generation, `status` is `ready` (or `failed` for invalidated metadata)
and `report` is the stored row above.

#### Secure download

```http
GET /api/v1/assessment/reports/{report_id}/download
Authorization: Bearer <parent access token>
```

```json
{
  "success": true,
  "message": "Secure report download link created.",
  "data": {
    "report_id": "9e8d7c6b-5a49-4382-8170-6f5e4d3c2b1a",
    "assessment_id": "7f4c1a20-9d7e-4c4b-9a51-2f0f5a8c1b01",
    "child_id": "3b9d2e10-6a1f-4c2d-8e77-1a2b3c4d5e6f",
    "file_name": "GrowSteps_Assessment_Report_9e8d7c6b.pdf",
    "content_type": "application/pdf",
    "file_size": 6758,
    "language": "en",
    "format_version": "1.0",
    "download_url": "https://<project>.supabase.co/storage/v1/object/sign/assessment-reports/...",
    "expires_in": 300,
    "expires_at": "2026-11-28T10:05:00+00:00"
  }
}
```

The backend verifies report, assessment and child ownership before creating
the signed URL. The URL is a bearer credential: anyone who receives it can use
it until it expires. It is not individually revocable; deleting the object or
rotating the Storage signing key is the only immediate revocation. The default
lifetime is 300 seconds. Expired links must be requested again; they are never
returned from a cache.

#### Error behaviour

| Status | Meaning |
|---:|---|
| 401/403 | Missing or invalid parent JWT |
| 404 | Assessment, child, report or Storage object not found/owned |
| 409 | Report not ready, or a concurrent generation race needs a retry |
| 422 | Unsupported language/format version |
| 502 | Storage upload, download URL or cleanup failure |
| 503 | Server-side report Storage credential is not configured |
| 500 | PDF rendering or metadata persistence failure |

### Report content

The A4 report contains:

1. **Header** - GrowSteps, report title, report ID, assessment ID,
   generation date, completion date, language/format version.
2. **Child information** - current name, date of birth and gender, clearly
   labelled as current profile values; stored age at assessment and stored age
   group, clearly labelled as historical. Current age is never substituted for
   assessment age.
3. **Overall result** - concern level as text (not colour alone), concern
   percentage when available, score/maximum, information status, saved or
   standard interpretation, and an explicit note that the percentage is not
   the probability of autism.
4. **Five domains** - communication, social interaction, cognitive, motor and
   behavioral indicators with concern percentage, scored/eligible response
   counts and information availability. `0.0%` is distinct from `Not
   available`.
5. **Coverage** - eligible questions, scored responses, Not Sure responses,
   coverage percentage and saved reliability warnings. Legacy rows show `Not
   recorded`.
6. **Parent-reported concerns** - saved concern question IDs and answers plus
   clarification summaries. Historical question wording is not stored, so it
   is never reconstructed.
7. **Personalized recommendations** - saved overall guidance, domain
   guidance, age-specific activities and professional consultation guidance.
   No new medical advice is added.
8. **Medical disclaimer** - GrowSteps supports monitoring and early
   identification; it is not a diagnostic tool and does not determine whether
   a child has autism.

Long names and recommendations wrap through Paragraph table cells. Dynamic
text is XML-escaped. Missing values render as `Not available` or `Not
recorded`. Tables repeat their headers and page footers show `Page X of Y`.
A synthetic sample is at
`backend/samples/sample_assessment_report.pdf`.

### Required environment variables

```env
SUPABASE_URL=https://<project>.supabase.co
SUPABASE_KEY=<publishable/anon key used by existing endpoints>

# Server-only. Never put this in Flutter, logs, responses or source control.
SUPABASE_SERVICE_ROLE_KEY=<service role key>

REPORT_STORAGE_BUCKET=assessment-reports
REPORT_SIGNED_URL_EXPIRY_SECONDS=300
REPORT_MAX_FILE_SIZE_BYTES=15728640
REPORT_FORMAT_VERSION=1.0
```

`SUPABASE_SERVICE_ROLE_KEY` is optional at process start but assessment
submission and report generation return 503 until it is configured. It is used
for trusted `assessment_history` inserts, private-bucket uploads, compensating
deletes, stale metadata invalidation, cleanup and the
`create_assessment_report` RPC. The RPC is SECURITY INVOKER and executable by
`service_role` only, so an authenticated or anonymous client cannot fabricate
report metadata; it still checks that the supplied parent owns the child and
assessment. All reads continue to use the parent JWT and RLS.

### Storage bucket and policies

The migration creates a private bucket:

| Setting | Value |
|---|---|
| Bucket | `assessment-reports` |
| Public | `false` |
| File size limit | 15 MB (15728640 bytes) |
| Allowed MIME type | `application/pdf` |
| Object path | `<parent_id>/<child_id>/<assessment_id>/<report_id>.pdf` |

Security model:

- Authenticated parents have **SELECT only** on `storage.objects` for objects
  under their own parent/child/assessment path, and only while matching
  `assessment_reports` metadata is `ready`.
- There is no authenticated INSERT, UPDATE or DELETE permissive policy. A
  parent cannot upload, replace or delete an official report directly through
  Storage.
- Restrictive SELECT/INSERT/UPDATE/DELETE policies are also added, so an
  existing broad permissive Storage policy cannot reopen report-file writes or
  cross-parent reads.
- The backend uploads with the service-role key and never returns or logs it.
- Restrictive policies now cover **both `anon` and `authenticated`**, so a
  pre-existing broad policy cannot grant signed-out or signed-in clients read,
  upload, replace or delete access to report files.
- `assessment_reports` has RLS read-only for authenticated; all writes go
  through the `create_assessment_report` **SECURITY INVOKER** RPC, which only
  `service_role` may execute. It runs with the calling role's privileges, not
  the function owner's, and pins `search_path = ''`.
- The RPC ignores caller-supplied paths, checks assessment and child
  ownership, and derives the bucket, path, file name validity, content type
  and `ready` status itself. Authenticated clients have no table INSERT grant,
  so they cannot fabricate a ready report directly.
- The only SECURITY DEFINER function added is the `AFTER DELETE` cleanup
  hand-off. It copies a server-derived bucket/path into the queue, has an
  empty search path and no direct EXECUTE grant.
- No permanent public URL exists for the bucket.

### Applying the migration

Do not run this against the live project until it has been reviewed and tested
in staging. Prerequisites are the Batch 1 age-boundary migration and the Batch
3 draft migration.

```bash
# Review, then apply in a staging project only.
psql "$STAGING_DATABASE_URL" \
  -f backend/migrations/20261128_assessment_reports.sql
```

New public tables need explicit grants after Supabase's Data API change to
opt-in exposure; the migration grants `SELECT` to `authenticated` and only the
service-role access it needs. It does not change existing `children` or
`assessment_drafts` policies.

The security correction is a separate transaction and must run **after** the
draft migration and **before** the new backend is deployed, because submission
now writes history with the service-role client:

```bash
psql "$STAGING_DATABASE_URL" \
  -f backend/migrations/20261128_assessment_history_trusted_writes.sql
```

Inspect its preflight audit output before the grants change. The structural
counts are informational; existing rows are never modified.

After applying, inspect the verification output at the end of the migration.
The final counts for ready reports without history, ownership mismatches and
unprocessed cleanup jobs must all be zero.

### Failure recovery

| Failure | Behaviour |
|---|---|
| PDF rendering fails | No upload, no metadata; 500. Retry after fixing the record. |
| Storage upload fails | No metadata; 502. Retry is safe. |
| Metadata insert fails after upload | Backend deletes its own uploaded object, or queues it; 500. Retry is safe. |
| Concurrent generation | One ready row wins the partial unique index. Losers delete their own object and return the winner. |
| Ready metadata but missing object | Generation marks it `failed`, queues cleanup and creates a new report. Download returns 404 for the old report. |
| Object deleted after URL issued | The existing signed URL stops working; request a new link. |
| Child/assessment/account deleted | Report rows cascade. An `AFTER DELETE` trigger queues each Storage path. |
| Queued cleanup fails | `last_error` is recorded and the job remains unprocessed for the next run. |
| Signed URL expired | Request `/download` again; the backend never stores or caches URLs. |

Run the cleanup worker after deletions or from a scheduled job:

```bash
cd backend
python -m app.modules.reports.cleanup
```

It exits non-zero if any queued object could not be deleted. The worker needs
`SUPABASE_SERVICE_ROLE_KEY`.

Scheduling and retries:

- Run queued-job mode every 5-15 minutes with the service-role key set. It is
  idempotent and safe to overlap: each job targets an immutable per-report
  path, and re-deleting a missing object is treated as success.
- A failed job keeps `last_error`, increments `attempt_count` and records
  `last_attempt_at`. It stays unprocessed and is retried on later runs until
  `--max-attempts` (default 20) is reached. Inspect stalled jobs and delete
  manually only after review.
- Before deleting, the worker checks `assessment_reports.object_path`. A job
  whose path is still referenced by any metadata row is closed as
  `skipped: report metadata still references this path`; its file is never
  removed.
- Deletion always goes through the official Storage API. Never delete from
  `storage.objects` with SQL.

A process crash between a successful upload and the metadata RPC can leave an
orphan object because no report row existed to queue it. Review and remove
those through the Storage API:

```bash
# List orphan candidates only; deletes nothing.
python -m app.modules.reports.cleanup --orphans

# After reviewing the sample and the counts, delete through the Storage API.
python -m app.modules.reports.cleanup --orphans --delete \
  --min-age-minutes 60
```

The sweep only considers paths matching the exact four-UUID `.pdf` layout. It
never touches unknown bucket contents, files newer than `--min-age-minutes`
(default 60, which protects in-flight uploads), or paths referenced by any
metadata row. It is manual; it is not scheduled automatically.

### Assessment-history trust boundary (security correction)

Live inspection showed that `anon` and `authenticated` held SELECT, INSERT,
UPDATE, DELETE, TRUNCATE, REFERENCES and TRIGGER on `assessment_history`, and
an authenticated INSERT policy allowed parents to insert history for their own
children. That let a parent bypass FastAPI scoring and fabricate an assessment
which the PDF report would faithfully reproduce.

Corrected model:

```
parent bearer token
        |
        v
get_current_parent() verifies the JWT
        |
        v
parent-JWT read of children (RLS proves the token can see the child)
        |
        v
service-role read confirms children.parent_id == authenticated parent ID
        |
        v
score in the FastAPI process (unchanged rules and thresholds)
        |
        v
service-role INSERT into assessment_history
        |
        v
parent-JWT update of the draft to completed (existing Batch 3 policies)
```

`parent_id` always comes from the verified authentication context, never from
the request body. Both checks must pass before the privileged insert. If
`SUPABASE_SERVICE_ROLE_KEY` is missing, submission fails closed with 503.

Migration rules after `20261128_assessment_history_trusted_writes.sql`:

- `anon` has no privilege on `assessment_history`.
- `authenticated` has `SELECT` only, through one policy requiring
  `parent_id = auth.uid()` **and** child ownership.
- All previous anon/authenticated/public policies on the table are dropped, so
  no broad legacy policy remains ORed with the new one.
- `TRUNCATE`, `REFERENCES` and `TRIGGER` are revoked from anon, authenticated
  and service_role.
- A `BEFORE INSERT OR UPDATE` trigger rejects writes unless the effective role
  is `service_role`, `postgres` or `supabase_admin`.
- The service-role insert still has the Batch 3 child/parent and draft
  ownership trigger behind it.

Existing rows are not modified or deleted. Historical rows that were already
fabricated cannot be identified with certainty. The migration's audit queries
report rows with a missing child or a child/parent mismatch for manual review;
no automatic repair is attempted. Reports generated from an existing
assessment continue to reproduce stored values, so an integrity review of
pre-correction rows is a manual operational task.

### Known limitations

- English only; no Urdu/RTL rendering until Batch 5.
- Signed URLs are bearer tokens with a 300-second default lifetime; they cannot
  be individually revoked before expiry.
- Report generation is synchronous and not queued.
- The cleanup worker is not scheduled by the application; run it manually or
  with an external cron. Queued jobs retry across runs, but nothing wakes the
  application to run them.
- A crash between upload and metadata insert can leave an orphan object. The
  safe manual sweep is available (`--orphans`), but it is not scheduled and
  performs a full bucket listing.
- Live RLS, function privileges and Storage policy behaviour are not proven by
  the mocked suite. The static SQL assertions in
  `tests/test_security_hardening.py` check the migration text only.
- Historical rows inserted before the correction may be fabricated or
  inconsistent. They are audited, not modified.
- Report deletion is not exposed by the API; cleanup follows database cascades.
- Legacy rows without `assessment_metadata` cannot show original answers,
  clarifications or coverage, and the PDF says so.
- The 15 MB limit is enforced in both the app and the database; changing one
  requires changing the other.
- All automated report tests use mocked database and Storage clients. No live
  database or Storage integration test has been run.
- This is not clinically validated.

### Manual integration testing checklist

1. Apply the migration in a staging project after review.
2. Set `SUPABASE_SERVICE_ROLE_KEY` and the report environment variables.
3. Submit a completed assessment for a test child, including an
   insufficient-information assessment and a legacy-style row. Confirm the
   history row is created and the draft completes.
4. With a parent token, call `POST /rest/v1/assessment_history` directly and
   confirm it is denied (no INSERT grant and no INSERT policy). Attempt
   `UPDATE`, `DELETE` and `TRUNCATE` with anon and authenticated; all must be
   denied. Confirm SELECT still returns only the parent's own rows.
5. Submit with `SUPABASE_SERVICE_ROLE_KEY` unset; expect 503 and no history
   row.
6. Call `POST /rest/v1/rpc/create_assessment_report` with a parent token;
   expect a permission error. Directly INSERT into `assessment_reports` as a
   parent; expect denial.
7. `POST /reports/{assessment_id}/generate`; expect 200, `reused: false` and a
   `ready` row whose `object_path` matches the four-ID layout.
8. Repeat the POST; expect `reused: true` and no second object.
9. `GET /reports/{assessment_id}`; expect `status: ready`.
10. `GET /reports/{report_id}/download`; open the URL and confirm the PDF text.
11. Repeat the download with another parent's token; expect 404.
12. Try direct authenticated **and anon** Storage upload, replace and delete
    to the bucket; all must be denied even if legacy broad policies exist.
13. Delete the Storage object manually, then generate again; expect the old
    metadata to become `failed` and a new `ready` report to be created.
14. Delete the child or assessment; confirm a cleanup job appears and run
    `python -m app.modules.reports.cleanup`. Confirm the referenced-path guard
    skips a job whose metadata still exists.
15. Upload a test orphan object manually, run
    `python -m app.modules.reports.cleanup --orphans`, confirm the dry run
    reports it and deletes nothing, then run `--delete` and confirm only that
    orphan is removed.
16. Confirm the bucket has no public URL access.
17. Run `cd backend && python -m pytest -q` and record the real count and any
    warning.

## Prototype notice

Question wording, scoring rules and concern thresholds are an original
prototype. Have them reviewed against validated tools (for example CDC
milestones or M-CHAT-R/F) by a supervisor or clinician before real-world use.
