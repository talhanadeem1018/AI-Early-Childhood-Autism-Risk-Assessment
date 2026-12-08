# GrowSteps — Module 1 pending migrations

All five files below still carry `STATUS: NOT EXECUTED`. **Nothing in this
folder has been run against the live Supabase project.** Do not assume an
earlier batch was applied; run the preflight queries first.

## Files

| # | File | Lines | Creates / changes | Requires |
|---|------|-------|-------------------|----------|
| 1 | `20261128_age_60_boundary.sql` | 180 | `assessment_questions` Group E label `36-59` → `36-60` (5 rows, no bounds change); makes `assessment_history.concern_percentage` nullable; widens concern-level check to include `insufficient_information`; adds `assessment_history.assessment_metadata jsonb` | `assessment_questions`, `assessment_history` (existing) |
| 2 | `20261128_assessment_drafts.sql` | 510 | `assessment_drafts` table + RLS; `assessment_history.draft_id`; composite deferred FK `(draft_id, child_id, parent_id)`; unique partial index on `draft_id`; `enforce_assessment_history_ownership()` trigger | `children`, `assessment_history`, `auth.users` |
| 3 | `20261128_assessment_history_trusted_writes.sql` | 250 | Removes all parent INSERT/UPDATE/DELETE grants & policies on `assessment_history`; single owner SELECT policy; `guard_assessment_history_write()` trigger (service_role/postgres/supabase_admin only); pins search_path on the Batch 3 ownership trigger | **File 2 must be applied first** |
| 4 | `20261128_assessment_reports.sql` | 754 | `assessment_reports` + `assessment_report_cleanup_jobs`; `create_assessment_report()` service-role RPC; private `assessment-reports` bucket; read-only Storage permissive policy + restrictive policies for anon/authenticated | `children`, `assessment_history` (file 1 recommended so `insufficient_information` rows can be reported) |
| 5 | `20261129_profile_consent_and_avatars.sql` | 285 | `children.relationship / relationship_other / phone / avatar_path`; `parent_profiles`; `parent_consents`; private `child-avatars` / `parent-avatars` buckets with owner-folder Storage policies | `children`, `auth.users` |

## Exact execution order

Run each file **separately**, inside its own transaction, and commit only after
its verification queries look correct:

1. `20261128_age_60_boundary.sql`
2. `20261128_assessment_drafts.sql`
3. `20261128_assessment_history_trusted_writes.sql`
4. `20261128_assessment_reports.sql`
5. `20261129_profile_consent_and_avatars.sql`

Order is not interchangeable for 2 → 3: file 3 pins the search path of the
ownership trigger that file 2 creates. Running 3 before 2 fails, and re-running
2 afterwards would recreate the trigger function **without** the pinned search
path.

Files 4 and 5 are independent of each other; 5 can run before 4 if preferred.
File 5 is independent of 1–3.

Apply `20261208_chatbot_gemini_consent.sql` after file 5 to enable the optional
Gemini consent control. Existing accounts have no opt-in. The chatbot processes
turns locally if the new consent fields cannot be read.

## Dependencies and conflicts reviewed

- **2 → 3 (hard dependency, documented in file 3).**
- **1 before 4 (soft).** File 4's report table references `assessment_history`
  rows; without file 1, `insufficient_information` results cannot be stored, so
  reports could not be generated for them.
- **2 → 4 (soft).** Reports reference `assessment_history` and `children`; the
  RPC runs as `service_role`, so the trusted-writes guard does not block it.
- **Storage policies do not conflict.** File 4 creates *restrictive* policies on
  `storage.objects` for `assessment-reports`; their condition is
  `bucket_id <> 'assessment-reports' OR ...`, so avatar buckets still pass.
  File 5 adds *permissive* owner-folder policies for `child-avatars` /
  `parent-avatars`; permissive policies are ORed, restrictive ones ANDed.
- **No table is created twice.** Tables use `create table if not exists`;
  indexes use `if not exists`; constraints/policies are dropped-if-exists
  before re-creation.
- **`assessment_history` write path.** After file 3, direct parent writes are
  impossible; submission uses the backend service-role client
  (`app/modules/assessment/service.py` → `get_service_supabase_client()`), and
  `SUPABASE_SERVICE_ROLE_KEY` must be set on the server only.
- **Drafts stay parent-writable** through their own RLS policies; file 3 does
  not touch `assessment_drafts` grants.

## Security notes

1. File 3 removes fabricated-history insertion, the highest-risk finding.
   Parents keep read-only access to their own children's rows.
2. File 4 makes the report bucket private and blocks anon/authenticated
   uploads, replacements and deletes even if a broad legacy Storage policy
   exists.
3. File 5 makes avatar buckets private, limits them to 5 MB of
   JPEG/PNG/WebP, and restricts every object operation to the caller's own
   `auth.uid()` folder. Flutter uploads to `<uid>/<child>.jpg`; the backend
   stores only the object path, never a public URL.
4. `parent_profiles` / `parent_consents`: RLS lets a parent read, insert and
   update only their own row; `anon` is revoked entirely and DELETE is not
   granted. Consent rows are versioned; the backend rejects partial
   acknowledgements.
5. New trigger functions pin an empty `search_path`.
6. File 5 keeps existing rows untouched: new columns are nullable and new CHECK
   constraints are `NOT VALID` (apply to new writes only). Review the live rows
   and run `ALTER TABLE ... VALIDATE CONSTRAINT` only after confirming values.

## Preflight (run before any migration)

```sql
-- Which batches are already present?
select table_name from information_schema.tables
where table_schema = 'public'
  and table_name in ('assessment_drafts','assessment_reports','parent_profiles','parent_consents');

select column_name from information_schema.columns
where table_schema = 'public' and table_name = 'assessment_history'
  and column_name in ('draft_id','assessment_metadata');

select id, public, file_size_limit, allowed_mime_types
from storage.buckets
where id in ('assessment-reports','child-avatars','parent-avatars');

-- Questionnaire must remain exactly 60 active rows across 5 groups.
select age_group, count(*) from public.assessment_questions
where is_active = true group by age_group order by age_group;

-- Ownership inconsistencies block the Batch 3 trigger.
select count(*) from public.assessment_history h
join public.children c on c.id = h.child_id
where c.parent_id is distinct from h.parent_id;
```

## Post-migration verification (key checks)

```sql
-- 1. History is read-only for parents.
select has_table_privilege('authenticated','public.assessment_history','INSERT') as can_insert,
       has_table_privilege('authenticated','public.assessment_history','SELECT') as can_select;

-- 2. Exactly one history SELECT policy.
select policyname, cmd from pg_policies
where schemaname='public' and tablename='assessment_history';

-- 3. Triggers on history.
select tgname from pg_trigger
where tgrelid='public.assessment_history'::regclass and not tgisinternal;

-- 4. Buckets are private and limited.
select id, public, file_size_limit, allowed_mime_types from storage.buckets
where id in ('assessment-reports','child-avatars','parent-avatars');

-- 5. Questionnaire untouched: 60 rows, 12 per group.
select age_group, count(*) from public.assessment_questions
where is_active = true group by age_group order by age_group;

-- 6. New profile columns.
select column_name, is_nullable from information_schema.columns
where table_schema='public' and table_name='children'
  and column_name in ('relationship','relationship_other','phone','avatar_path');
```

## Known limitations

- Submissions without a `draft_id` are not database-idempotent (documented in
  file 2); the backend additionally serialises in-flight submissions per child.
- Fabricated rows that predate file 3 cannot be detected with certainty; the
  audit queries only report structural inconsistencies.
- Storage policy statements assume the SQL editor role may manage
  `storage.objects` policies (standard on Supabase projects).

## Environment variables the backend needs after migration

```
SUPABASE_URL=...
SUPABASE_KEY=...                     # anon/publishable key only
SUPABASE_SERVICE_ROLE_KEY=...        # server only, never in Flutter
REPORT_STORAGE_BUCKET=assessment-reports
CORS_ALLOW_ORIGINS=https://your-app.example   # "*" for local dev only
```
