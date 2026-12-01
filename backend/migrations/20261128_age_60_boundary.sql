-- GrowSteps - Module 1
-- Batch 1 finalisation: 60-month boundary, insufficient-information storage
-- and persisted assessment metadata.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- Verified live schema assumptions (confirmed before writing this file):
--   * All 60 questionnaire rows exist.
--   * Group E already has min_age_months = 36 and max_age_months = 60.
--   * The Group E age_group label is still '36-59 months'.
--   * assessment_history.concern_percentage is NOT NULL.
--   * assessment_history_concern_level_check allows only low/moderate/high.
--   * assessment_history has no assessment_metadata column.
--
-- What this migration changes
--   1. Group E label only: '36-59 months' -> '36-60 months'.
--   2. assessment_history.concern_percentage becomes nullable.
--   3. assessment_history_concern_level_check also allows
--      'insufficient_information'.
--   4. Adds nullable assessment_history.assessment_metadata (JSONB).
--
-- What this migration deliberately does NOT change
--   * No question row is inserted, deleted or re-bounded (36/60 already set).
--   * No historical assessment_history row is rewritten or back-filled.
--   * Existing low/moderate/high rows stay valid and untouched.
--   * No numeric reliability threshold is enabled.
--   * No RLS policy is disabled or modified.
--
-- Safety notes
--   * Run inside a transaction; inspect the verification output first.
--   * The column addition uses IF NOT EXISTS; the constraint drop is
--     IF EXISTS, so re-running the file is safe.
--   * Back up assessment_history before executing (Supabase dashboard or
--     pg_dump). This file does not itself create a backup.

begin;

-- ---------------------------------------------------------------------------
-- 0. Pre-change verification
-- ---------------------------------------------------------------------------
select id, age_group, min_age_months, max_age_months, display_from_months
from public.assessment_questions
where min_age_months = 36
order by sort_order, id;

select count(*) as group_e_rows
from public.assessment_questions
where min_age_months = 36 and max_age_months = 60;

select is_nullable
from information_schema.columns
where table_schema = 'public'
  and table_name = 'assessment_history'
  and column_name = 'concern_percentage';

select pg_get_constraintdef(oid) as current_concern_level_check
from pg_constraint
where conrelid = 'public.assessment_history'::regclass
  and conname = 'assessment_history_concern_level_check';

-- ---------------------------------------------------------------------------
-- 1. Group E label only. Bounds are already 36/60 on the live database.
--    The extra bound predicates confine the update to the intended group.
-- ---------------------------------------------------------------------------
update public.assessment_questions
set age_group = '36-60 months'
where age_group = '36-59 months'
  and min_age_months = 36
  and max_age_months = 60;

-- ---------------------------------------------------------------------------
-- 2. Insufficient-information results have no concern percentage.
--    This widens the column; no existing value is rewritten.
-- ---------------------------------------------------------------------------
alter table public.assessment_history
    alter column concern_percentage drop not null;

-- ---------------------------------------------------------------------------
-- 3. Allow the fourth concern level.
--    Existing rows only hold low/moderate/high, so re-validation succeeds.
-- ---------------------------------------------------------------------------
alter table public.assessment_history
    drop constraint if exists assessment_history_concern_level_check;

alter table public.assessment_history
    add constraint assessment_history_concern_level_check
    check (
        concern_level in (
            'low',
            'moderate',
            'high',
            'insufficient_information'
        )
    );

-- ---------------------------------------------------------------------------
-- 4. Persisted assessment metadata. Nullable so historical rows keep NULL;
--    they are never back-filled or fabricated.
-- ---------------------------------------------------------------------------
alter table public.assessment_history
    add column if not exists assessment_metadata jsonb;

comment on column public.assessment_history.assessment_metadata is
    'Assessment reliability metadata stored as JSON: '
    'eligible_developmental_questions, response_coverage_percentage, '
    'information_status, domain_coverage, warnings. NULL for historical '
    'rows created before this column existed.';

-- ---------------------------------------------------------------------------
-- 5. Post-change verification
-- ---------------------------------------------------------------------------
select id, age_group, min_age_months, max_age_months
from public.assessment_questions
where min_age_months = 36
order by sort_order, id;

select count(*) as questions_still_labelled_36_59
from public.assessment_questions
where age_group = '36-59 months';

select is_nullable
from information_schema.columns
where table_schema = 'public'
  and table_name = 'assessment_history'
  and column_name = 'concern_percentage';

select pg_get_constraintdef(oid) as new_concern_level_check
from pg_constraint
where conrelid = 'public.assessment_history'::regclass
  and conname = 'assessment_history_concern_level_check';

select column_name, data_type, is_nullable
from information_schema.columns
where table_schema = 'public'
  and table_name = 'assessment_history'
  and column_name = 'assessment_metadata';

-- Historical rows must remain readable with NULL metadata.
select count(*) as rows_without_metadata
from public.assessment_history
where assessment_metadata is null;

commit;

-- ---------------------------------------------------------------------------
-- Rollback (only if required, and only after confirming nothing depends on
-- the new behaviour). Rollback does not delete or rewrite history rows.
-- ---------------------------------------------------------------------------
-- begin;
--
-- alter table public.assessment_history
--     drop column if exists assessment_metadata;
--
-- update public.assessment_history
-- set concern_level = 'high'
-- where concern_level = 'insufficient_information';
-- -- Only run the update above if you must restore the old constraint while
-- -- insufficient_information rows already exist. Otherwise it is unnecessary.
--
-- alter table public.assessment_history
--     drop constraint if exists assessment_history_concern_level_check;
--
-- alter table public.assessment_history
--     add constraint assessment_history_concern_level_check
--     check (concern_level in ('low', 'moderate', 'high'));
--
-- update public.assessment_history
-- set concern_percentage = 0
-- where concern_percentage is null;
--
-- alter table public.assessment_history
--     alter column concern_percentage set not null;
--
-- update public.assessment_questions
-- set age_group = '36-59 months'
-- where age_group = '36-60 months'
--   and min_age_months = 36
--   and max_age_months = 60;
--
-- commit;
