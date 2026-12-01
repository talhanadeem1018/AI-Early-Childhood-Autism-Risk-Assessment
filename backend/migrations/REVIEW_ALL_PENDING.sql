-- =====================================================================
-- GrowSteps Module 1 - COMPLETE REVIEW BUNDLE OF PENDING MIGRATIONS
-- STATUS: NOT EXECUTED. For review only. Run files individually, in the
-- order documented in EXECUTION_ORDER.md.
-- =====================================================================

-- #####################################################################
-- FILE: 20261128_age_60_boundary.sql
-- #####################################################################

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


-- #####################################################################
-- FILE: 20261128_assessment_drafts.sql
-- #####################################################################

-- GrowSteps - Module 1, Batch 3 (corrected)
-- Assessment drafts, resume support and idempotent final submission.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- Corrected in this revision
--   1. Authenticated DELETE is revoked: discard is a soft status update only.
--   2. completed_assessment_id ON DELETE SET NULL no longer conflicts with the
--      completed-draft constraint. A completed draft may keep completed_at
--      with a null assessment ID after the assessment is deleted.
--   3. Parent/child ownership is enforced with a deferred composite foreign
--      key plus validation triggers for linked drafts and assessments.
--   4. Completed/discarded drafts are immutable for authenticated writes, and
--      only active -> active/completed/discarded transitions are legal.
--   5. assessment_history.draft_id is uniquely indexed so concurrent retries
--      cannot create duplicate history rows.
--   6. submissions without draft_id remain valid; their idempotency is not
--      database-enforced (documented limitation).
--   7. Draft submission checks the questionnaire fingerprint before scoring.
--
-- Safety
--   * No existing assessment_history row is updated or deleted.
--   * assessment_history.draft_id is nullable, so historical rows stay valid.
--   * The unique index on draft_id is partial and does not affect legacy rows.
--   * Deferred NO ACTION lets child/account cascade deletes settle first.
--   * Run inside a transaction and inspect verification output first.
--
-- Rollback (only if required):
--   begin;
--   drop trigger if exists assessment_history_enforce_ownership
--       on public.assessment_history;
--   drop function if exists public.enforce_assessment_history_ownership();
--   drop trigger if exists assessment_drafts_enforce_write
--       on public.assessment_drafts;
--   drop function if exists public.enforce_assessment_draft_write();
--   drop index if exists public.assessment_history_draft_id_key;
--   alter table public.assessment_history drop column if exists draft_id;
--   drop table if exists public.assessment_drafts;
--   drop function if exists public.set_assessment_drafts_updated_at();
--   commit;

begin;

-- ---------------------------------------------------------------------------
-- 1. Draft table
-- ---------------------------------------------------------------------------
create table if not exists public.assessment_drafts (
    id uuid primary key default gen_random_uuid(),
    child_id uuid not null
        references public.children(id) on delete cascade,
    parent_id uuid not null
        references auth.users(id) on delete cascade,
    status text not null default 'active',

    original_answers jsonb not null default '{}'::jsonb,
    confirmed_answers jsonb not null default '{}'::jsonb,
    follow_up_responses jsonb not null default '[]'::jsonb,

    current_question_id text,
    progress jsonb not null default '{}'::jsonb,

    age_group text not null,
    total_months integer,
    questionnaire_fingerprint text not null,
    questionnaire_question_ids jsonb not null default '[]'::jsonb,

    -- If the linked assessment is deleted, only this column is nulled.
    -- completed_at remains, which is a legitimate completed-but-unlinked
    -- draft. The application returns a conflict if it cannot find it.
    completed_assessment_id uuid
        references public.assessment_history(id) on delete set null,

    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    completed_at timestamptz,
    discarded_at timestamptz,

    constraint assessment_drafts_status_check
        check (status in ('active', 'completed', 'discarded')),

    constraint assessment_drafts_total_months_check
        check (total_months is null or total_months between 0 and 60),

    constraint assessment_drafts_fingerprint_length_check
        check (length(questionnaire_fingerprint) between 16 and 128),

    constraint assessment_drafts_original_answers_object_check
        check (jsonb_typeof(original_answers) = 'object'),

    constraint assessment_drafts_confirmed_answers_object_check
        check (jsonb_typeof(confirmed_answers) = 'object'),

    constraint assessment_drafts_follow_ups_array_check
        check (jsonb_typeof(follow_up_responses) = 'array'),

    constraint assessment_drafts_progress_object_check
        check (jsonb_typeof(progress) = 'object'),

    constraint assessment_drafts_question_ids_array_check
        check (jsonb_typeof(questionnaire_question_ids) = 'array'),

    -- completed_assessment_id may be null after an ON DELETE SET NULL.
    constraint assessment_drafts_completed_consistency_check
        check (status <> 'completed' or completed_at is not null),

    constraint assessment_drafts_discarded_consistency_check
        check (
            (status = 'discarded' and discarded_at is not null)
            or status <> 'discarded'
        ),

    -- Composite target for assessment_history draft ownership.
    constraint assessment_drafts_id_child_parent_key
        unique (id, child_id, parent_id)
);

comment on table public.assessment_drafts is
    'In-progress Module 1 assessments. Drafts are never scored and never '
    'replace assessment_history rows.';

-- Correct the earlier draft constraint if that version was applied. The
-- completed assessment ID may become null through ON DELETE SET NULL while
-- completed_at remains for audit.
alter table public.assessment_drafts
    drop constraint if exists assessment_drafts_completed_consistency_check;

alter table public.assessment_drafts
    add constraint assessment_drafts_completed_consistency_check
    check (status <> 'completed' or completed_at is not null);

comment on column public.assessment_drafts.questionnaire_fingerprint is
    'SHA-256 of the eligible questionnaire structure at save time.';

comment on column public.assessment_drafts.completed_assessment_id is
    'Assessment created by final submission. Nullable after the assessment '
    'row is deleted; completed_at remains for audit.';

-- Only one active draft per child. Soft discard changes status, so discarded
-- and completed drafts do not block a new active draft.
create unique index if not exists assessment_drafts_one_active_per_child
    on public.assessment_drafts (child_id)
    where status = 'active';

create index if not exists assessment_drafts_parent_id_idx
    on public.assessment_drafts (parent_id);

create index if not exists assessment_drafts_child_id_idx
    on public.assessment_drafts (child_id);

create index if not exists assessment_drafts_status_idx
    on public.assessment_drafts (status);

create index if not exists assessment_drafts_completed_assessment_id_idx
    on public.assessment_drafts (completed_assessment_id);

-- ---------------------------------------------------------------------------
-- 2. updated_at trigger
-- ---------------------------------------------------------------------------
create or replace function public.set_assessment_drafts_updated_at()
returns trigger
language plpgsql
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists assessment_drafts_set_updated_at
    on public.assessment_drafts;

create trigger assessment_drafts_set_updated_at
    before update on public.assessment_drafts
    for each row
    execute function public.set_assessment_drafts_updated_at();

-- ---------------------------------------------------------------------------
-- 3. Draft write guard
--    * new drafts must be active with empty completion fields
--    * parent/child ownership must match
--    * only valid status transitions are allowed
--    * completed/discarded drafts are immutable
--    * completed_assessment_id must point to this draft's own assessment
-- ---------------------------------------------------------------------------
create or replace function public.enforce_assessment_draft_write()
returns trigger
language plpgsql
as $$
declare
    v_child_parent uuid;
    v_assessment record;
begin
    if tg_op = 'INSERT' then
        if new.status <> 'active' then
            raise exception 'A new assessment draft must start as active';
        end if;

        if new.completed_at is not null
           or new.completed_assessment_id is not null
           or new.discarded_at is not null then
            raise exception 'A new assessment draft cannot be completed or discarded';
        end if;
    else
        if new.id is distinct from old.id
           or new.child_id is distinct from old.child_id
           or new.parent_id is distinct from old.parent_id
           or new.created_at is distinct from old.created_at then
            raise exception 'Draft identity, child, parent and created_at are immutable';
        end if;

        if old.status = 'completed' then
            -- Only the FK's ON DELETE SET NULL may change the assessment ID.
            if (to_jsonb(new) - 'completed_assessment_id' - 'updated_at')
               is distinct from
               (to_jsonb(old) - 'completed_assessment_id' - 'updated_at') then
                raise exception 'Completed assessment drafts are immutable';
            end if;

            if new.completed_assessment_id is not null then
                raise exception 'A completed draft assessment link cannot be changed';
            end if;

            return new;
        end if;

        if old.status = 'discarded' then
            if (to_jsonb(new) - 'updated_at')
               is distinct from
               (to_jsonb(old) - 'updated_at') then
                raise exception 'Discarded assessment drafts are immutable';
            end if;

            return new;
        end if;

        if old.status <> 'active' then
            raise exception 'Invalid assessment draft status transition';
        end if;

        if new.status not in ('active', 'completed', 'discarded') then
            raise exception 'Active drafts may only remain active, complete or be discarded';
        end if;

        if new.status = 'completed' then
            if new.completed_at is null or new.completed_assessment_id is null then
                raise exception 'A completed draft requires completed_at and completed_assessment_id';
            end if;
        elsif new.completed_at is not null
              or new.completed_assessment_id is not null then
            raise exception 'Only a completed draft may have completion fields';
        end if;

        if new.status = 'discarded' then
            if new.discarded_at is null then
                raise exception 'A discarded draft requires discarded_at';
            end if;
        elsif new.discarded_at is not null then
            raise exception 'Only a discarded draft may have discarded_at';
        end if;
    end if;

    select parent_id into v_child_parent
    from public.children
    where id = new.child_id;

    if not found or v_child_parent is distinct from new.parent_id then
        raise exception 'Draft child does not belong to the draft parent';
    end if;

    if new.completed_assessment_id is not null then
        select child_id, parent_id, draft_id into v_assessment
        from public.assessment_history
        where id = new.completed_assessment_id;

        if not found then
            raise exception 'Linked assessment does not exist';
        end if;

        if v_assessment.child_id is distinct from new.child_id
           or v_assessment.parent_id is distinct from new.parent_id
           or v_assessment.draft_id is distinct from new.id then
            raise exception 'Linked assessment must belong to the same child, parent and draft';
        end if;
    end if;

    return new;
end;
$$;

drop trigger if exists assessment_drafts_enforce_write
    on public.assessment_drafts;

create trigger assessment_drafts_enforce_write
    before insert or update on public.assessment_drafts
    for each row
    execute function public.enforce_assessment_draft_write();

-- ---------------------------------------------------------------------------
-- 4. Row Level Security and authenticated-role grants
--    DELETE is intentionally not granted: discard is a soft update.
-- ---------------------------------------------------------------------------
alter table public.assessment_drafts enable row level security;

revoke all on table public.assessment_drafts from anon, authenticated;
grant select, insert, update
    on table public.assessment_drafts to authenticated;

drop policy if exists "Parents can read own assessment drafts"
    on public.assessment_drafts;

create policy "Parents can read own assessment drafts"
    on public.assessment_drafts
    for select
    to authenticated
    using (
        parent_id = (select auth.uid())
        and exists (
            select 1
            from public.children c
            where c.id = assessment_drafts.child_id
              and c.parent_id = (select auth.uid())
        )
    );

drop policy if exists "Parents can create own assessment drafts"
    on public.assessment_drafts;

create policy "Parents can create own assessment drafts"
    on public.assessment_drafts
    for insert
    to authenticated
    with check (
        status = 'active'
        and parent_id = (select auth.uid())
        and exists (
            select 1
            from public.children c
            where c.id = assessment_drafts.child_id
              and c.parent_id = (select auth.uid())
        )
    );

-- Only active drafts can be updated through the Data API. The write guard
-- above restricts transitions and content; this policy prevents direct edits
-- to completed or discarded drafts even before the trigger runs.
drop policy if exists "Parents can update own assessment drafts"
    on public.assessment_drafts;

create policy "Parents can update own assessment drafts"
    on public.assessment_drafts
    for update
    to authenticated
    using (
        status = 'active'
        and parent_id = (select auth.uid())
        and exists (
            select 1
            from public.children c
            where c.id = assessment_drafts.child_id
              and c.parent_id = (select auth.uid())
        )
    )
    with check (
        status in ('active', 'completed', 'discarded')
        and parent_id = (select auth.uid())
        and exists (
            select 1
            from public.children c
            where c.id = assessment_drafts.child_id
              and c.parent_id = (select auth.uid())
        )
    );

-- Remove the DELETE policy from the earlier draft, if it was applied.
drop policy if exists "Parents can delete own assessment drafts"
    on public.assessment_drafts;

-- No DELETE policy and no DELETE grant: drafts are discarded via status.

-- ---------------------------------------------------------------------------
-- 5. Idempotent final submission and assessment ownership
-- ---------------------------------------------------------------------------
alter table public.assessment_history
    add column if not exists draft_id uuid;

comment on column public.assessment_history.draft_id is
    'Draft completed by this assessment. Unique when present so retries '
    'cannot insert duplicate history rows. Null for historical rows and '
    'submissions that did not start from a draft.';

-- Composite FK enforces child and parent equality between history and draft.
-- NO ACTION is deferred so child/account cascade deletes can remove both rows
-- in the same transaction without ordering failures.
alter table public.assessment_history
    drop constraint if exists assessment_history_draft_ownership_fkey;

alter table public.assessment_history
    add constraint assessment_history_draft_ownership_fkey
    foreign key (draft_id, child_id, parent_id)
    references public.assessment_drafts (id, child_id, parent_id)
    on delete no action
    deferrable initially deferred;

create unique index if not exists assessment_history_draft_id_key
    on public.assessment_history (draft_id)
    where draft_id is not null;

create index if not exists assessment_history_child_id_idx
    on public.assessment_history (child_id);

create index if not exists assessment_history_parent_id_idx
    on public.assessment_history (parent_id);

-- Verify child ownership for every history row, and draft ownership when a
-- history row is linked to a draft. The composite FK is the second layer.
create or replace function public.enforce_assessment_history_ownership()
returns trigger
language plpgsql
as $$
declare
    v_child_parent uuid;
begin
    select parent_id into v_child_parent
    from public.children
    where id = new.child_id;

    if not found or v_child_parent is distinct from new.parent_id then
        raise exception 'Assessment child does not belong to the assessment parent';
    end if;

    if new.draft_id is not null then
        perform 1
        from public.assessment_drafts d
        where d.id = new.draft_id
          and d.child_id = new.child_id
          and d.parent_id = new.parent_id;

        if not found then
            raise exception 'Linked draft must belong to the same child and parent';
        end if;
    end if;

    return new;
end;
$$;

drop trigger if exists assessment_history_enforce_ownership
    on public.assessment_history;

create trigger assessment_history_enforce_ownership
    before insert or update on public.assessment_history
    for each row
    execute function public.enforce_assessment_history_ownership();

-- Existing assessment_history RLS is intentionally left unchanged. The
-- trigger above now enforces child/parent consistency for new and updated rows.

-- ---------------------------------------------------------------------------
-- 6. Verification
-- ---------------------------------------------------------------------------
select column_name, data_type, is_nullable
from information_schema.columns
where table_schema = 'public'
  and table_name = 'assessment_drafts'
order by ordinal_position;

select indexname, indexdef
from pg_indexes
where schemaname = 'public'
  and tablename in ('assessment_drafts', 'assessment_history')
order by tablename, indexname;

select relrowsecurity
from pg_class
where oid = 'public.assessment_drafts'::regclass;

select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename = 'assessment_drafts'
order by policyname;

select table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name = 'assessment_drafts'
  and grantee = 'authenticated'
order by privilege_type;

select count(*) as active_duplicate_groups
from (
    select child_id
    from public.assessment_drafts
    where status = 'active'
    group by child_id
    having count(*) > 1
) duplicates;

-- Must be zero before relying on the new ownership trigger.
select count(*) as history_child_parent_mismatches
from public.assessment_history h
join public.children c on c.id = h.child_id
where c.parent_id is distinct from h.parent_id;

select conname, condeferrable, condeferred, confdeltype
from pg_constraint
where conrelid = 'public.assessment_history'::regclass
  and conname = 'assessment_history_draft_ownership_fkey';

commit;


-- #####################################################################
-- FILE: 20261128_assessment_history_trusted_writes.sql
-- #####################################################################

-- GrowSteps - Module 1, Batch 4 security correction
-- assessment_history is read-only for parents; only the trusted backend writes.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- Why this migration exists
--   The live project grants SELECT, INSERT, UPDATE, DELETE, TRUNCATE,
--   REFERENCES and TRIGGER on public.assessment_history to anon and
--   authenticated, and an authenticated INSERT policy lets a parent insert
--   history rows for their own children. A parent who calls the Data API
--   directly could therefore fabricate a completed assessment and bypass the
--   FastAPI scoring engine. A PDF report generated from such a row would
--   faithfully reproduce fabricated values.
--
-- What this migration changes
--   1. Revokes every anon privilege on assessment_history, including TRUNCATE.
--   2. Revokes every authenticated privilege except SELECT and recreates one
--      canonical SELECT policy that requires both parent_id = auth.uid() and
--      child ownership through public.children.
--   3. Removes every pre-existing anon/authenticated/public policy on the
--      table (INSERT/UPDATE/DELETE and any broader SELECT policy), so no
--      earlier policy can still authorise a direct write.
--   4. Adds a trigger that rejects INSERT or UPDATE unless the effective role
--      is service_role, postgres or supabase_admin. This is defence in depth
--      against a future accidental grant: the backend now writes history with
--      the service-role client after verifying the authenticated parent.
--   5. Pins the search path on the ownership trigger from the Batch 3
--      migration (that migration is a prerequisite).
--
-- What this migration deliberately does NOT do
--   * It never updates or deletes an existing assessment_history row.
--   * It does not recalculate, rewrite or "repair" existing values.
--   * It does not touch draft endpoints: parents still create, update and
--     complete their own drafts through the existing Batch 3 policies.
--   * Existing rows that were already fabricated cannot be detected with
--     certainty. The audit queries at the end only report structural
--     inconsistencies (a missing child, or a parent that does not own the
--     child) and must be reviewed manually before deleting anything.
--
-- Prerequisites
--   20261128_assessment_drafts.sql must already be applied because this
--   migration pins the search path of its ownership trigger.
--
-- Rollback (only if required, and only in staging):
--   begin;
--   drop trigger if exists assessment_history_trusted_writes
--       on public.assessment_history;
--   drop function if exists public.guard_assessment_history_write();
--   drop policy if exists "Parents can read own assessment history"
--       on public.assessment_history;
--   -- Do not restore the old INSERT/UPDATE/DELETE policies or grants.
--   -- Prior direct-client history writes were the vulnerability.
--   commit;
--
-- Run this inside a transaction and inspect the verification output.

begin;

-- ---------------------------------------------------------------------------
-- 0. Preflight audit (read-only). Run these results before the grants change.
-- ---------------------------------------------------------------------------
select grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name = 'assessment_history'
  and grantee in ('anon', 'authenticated', 'service_role')
order by grantee, privilege_type;

select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename = 'assessment_history'
order by cmd, policyname;

-- Structural audit only. These rows are NOT modified or deleted.
select count(*) as history_rows_without_matching_child
from public.assessment_history h
left join public.children c on c.id = h.child_id
where c.id is null;

select count(*) as history_rows_with_child_parent_mismatch
from public.assessment_history h
join public.children c on c.id = h.child_id
where c.parent_id is distinct from h.parent_id;

-- ---------------------------------------------------------------------------
-- 1. Remove all parent-facing policies on assessment_history
--    Dropping every anon/authenticated/public policy is intentional: an older
--    broad SELECT policy must not remain ORed with the canonical policy.
-- ---------------------------------------------------------------------------
do $$
declare
    policy_row record;
begin
    for policy_row in
        select policyname
        from pg_policies
        where schemaname = 'public'
          and tablename = 'assessment_history'
          and roles && array['anon', 'authenticated', 'public']::name[]
    loop
        execute format(
            'drop policy %I on public.assessment_history',
            policy_row.policyname
        );
    end loop;
end;
$$;

-- Also drop known historical policy names in case a policy targets a custom
-- role that the loop above intentionally left alone.
drop policy if exists "Parents can insert own assessment history"
    on public.assessment_history;
drop policy if exists "Parents can update own assessment history"
    on public.assessment_history;
drop policy if exists "Parents can delete own assessment history"
    on public.assessment_history;
drop policy if exists "Enable insert for authenticated users only"
    on public.assessment_history;
drop policy if exists "Enable read access for all users"
    on public.assessment_history;

-- ---------------------------------------------------------------------------
-- 2. Least-privilege grants
--    Parent JWT database access is read-only from now on. The backend writes
--    completed assessments through the service-role client only.
-- ---------------------------------------------------------------------------
alter table public.assessment_history enable row level security;

revoke all on table public.assessment_history from public;
revoke all on table public.assessment_history from anon;
revoke all on table public.assessment_history from authenticated;

grant select on table public.assessment_history to authenticated;

-- The server role keeps the access needed by the application and by routine
-- maintenance, but not the DDL-adjacent privileges.
grant select, insert, update, delete
    on table public.assessment_history to service_role;

revoke truncate, references, trigger
    on table public.assessment_history from anon;
revoke truncate, references, trigger
    on table public.assessment_history from authenticated;
revoke truncate, references, trigger
    on table public.assessment_history from service_role;

-- ---------------------------------------------------------------------------
-- 3. Canonical read policy: own rows and own children only
-- ---------------------------------------------------------------------------
create policy "Parents can read own assessment history"
    on public.assessment_history
    for select
    to authenticated
    using (
        parent_id = (select auth.uid())
        and exists (
            select 1
            from public.children c
            where c.id = assessment_history.child_id
              and c.parent_id = (select auth.uid())
        )
    );

-- ---------------------------------------------------------------------------
-- 4. Write guard: trusted server roles only
--    A grant is the first barrier; this trigger is the second. It makes an
--    accidental future GRANT INSERT to authenticated fail closed instead of
--    silently reopening fabricated-assessment writes. It only inspects the
--    effective role and returns the row unchanged.
-- ---------------------------------------------------------------------------
create or replace function public.guard_assessment_history_write()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
    if current_user not in ('service_role', 'postgres', 'supabase_admin') then
        raise exception
            'assessment_history is written only by the trusted backend'
            using errcode = '42501';
    end if;

    return new;
end;
$$;

drop trigger if exists assessment_history_trusted_writes
    on public.assessment_history;

create trigger assessment_history_trusted_writes
    before insert or update on public.assessment_history
    for each row
    execute function public.guard_assessment_history_write();

revoke all on function public.guard_assessment_history_write()
    from public, anon, authenticated;

-- Pin the Batch 3 ownership trigger's search path. The function already uses
-- schema-qualified relations, so an empty search path is safe.
alter function public.enforce_assessment_history_ownership()
    set search_path = '';

revoke all on function public.enforce_assessment_history_ownership()
    from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Verification
-- ---------------------------------------------------------------------------
-- Expected: authenticated = SELECT only; anon has no rows; service_role has
-- SELECT/INSERT/UPDATE/DELETE and no TRUNCATE/REFERENCES/TRIGGER.
select grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name = 'assessment_history'
  and grantee in ('anon', 'authenticated', 'service_role')
order by grantee, privilege_type;

-- Expected: exactly one SELECT policy, for authenticated.
select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename = 'assessment_history'
order by cmd, policyname;

-- Expected: the guard trigger and the Batch 3 ownership trigger are both
-- present and the functions have a pinned empty search_path.
select t.tgname,
       p.proname,
       p.prosecdef as security_definer,
       p.proconfig as function_settings
from pg_trigger t
join pg_proc p on p.oid = t.tgfoid
where t.tgrelid = 'public.assessment_history'::regclass
  and not t.tgisinternal
order by t.tgname;

select has_table_privilege('anon', 'public.assessment_history', 'INSERT')
       as anon_can_insert,
       has_table_privilege('anon', 'public.assessment_history', 'TRUNCATE')
       as anon_can_truncate,
       has_table_privilege('authenticated', 'public.assessment_history', 'INSERT')
       as authenticated_can_insert,
       has_table_privilege('authenticated', 'public.assessment_history', 'TRUNCATE')
       as authenticated_can_truncate,
       has_table_privilege('authenticated', 'public.assessment_history', 'SELECT')
       as authenticated_can_select;

commit;


-- #####################################################################
-- FILE: 20261128_assessment_reports.sql
-- #####################################################################

-- GrowSteps - Module 1, Batch 4
-- Assessment report metadata, private Storage access and cleanup hand-off.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- What this migration adds
--   1. public.assessment_reports metadata with ownership constraints and a
--      partial unique index that prevents duplicate ready reports for the
--      same assessment, language and format version.
--   2. A SECURITY INVOKER RPC that is the only metadata write path. It is
--      executable by service_role only, so it runs with the caller's
--      service-role privileges and never with the function owner's. It
--      derives the trusted bucket/object path from the parent, child,
--      assessment and a server-generated report ID, and re-checks ownership
--      inside the database.
--   3. RLS read-only access for authenticated parents. Authenticated clients
--      receive no INSERT/UPDATE/DELETE grant or policy on the table.
--   4. A private Storage bucket and a SELECT-only permissive Storage policy.
--      There is deliberately no anon/authenticated INSERT/UPDATE/DELETE
--      permissive policy, and restrictive policies cover both roles, so
--      neither signed-out nor signed-in clients can upload, replace or
--      delete official reports even if a broad legacy policy exists. The
--      backend uses its server-only service-role key for those operations.
--   5. A durable cleanup queue populated by an AFTER DELETE trigger. Deleting
--      a database row does not delete a Storage object; the worker removes
--      queued objects later.
--
-- Safety
--   * No existing assessment_history or child row is updated or deleted.
--   * The new table references assessment_history/children with cascades only.
--   * The partial unique index applies only to status = 'ready'.
--   * Bucket creation uses ON CONFLICT DO UPDATE and is still only a proposal.
--   * Run this inside a transaction and inspect the verification output.
--
-- Rollback (only if required):
--   begin;
--   drop trigger if exists assessment_reports_queue_cleanup
--       on public.assessment_reports;
--   drop function if exists public.queue_assessment_report_cleanup();
--   drop trigger if exists assessment_reports_enforce_write
--       on public.assessment_reports;
--   drop function if exists public.enforce_assessment_report_write();
--   drop function if exists public.create_assessment_report(
--       uuid, uuid, uuid, text, bigint, text, text
--   );
--   drop table if exists public.assessment_report_cleanup_jobs;
--   drop table if exists public.assessment_reports;
--   commit;
--
-- Do NOT delete rows from storage.objects directly. The Storage schema is
-- owned by Supabase, and bypassing the Storage API leaves the object store
-- and its metadata out of sync. To empty the bucket, use the Storage API:
--
--   # Dry run first: lists objects with no matching report metadata row.
--   cd backend
--   python -m app.modules.reports.cleanup --orphans
--   # Then delete reviewed orphans through the Storage API.
--   python -m app.modules.reports.cleanup --orphans --delete
--   # Finally remove the bucket itself through the Storage API/dashboard.
--
-- WARNING: deleting files cannot be undone. Export any required reports
-- first. Never run the rollback in production without approval.

begin;

-- ---------------------------------------------------------------------------
-- 1. Report metadata
-- ---------------------------------------------------------------------------
create table if not exists public.assessment_reports (
    id uuid primary key default gen_random_uuid(),
    assessment_id uuid not null
        references public.assessment_history(id) on delete cascade,
    child_id uuid not null
        references public.children(id) on delete cascade,
    parent_id uuid not null
        references auth.users(id) on delete cascade,

    bucket text not null default 'assessment-reports',
    object_path text not null,
    file_name text not null,
    file_size bigint not null,
    content_type text not null default 'application/pdf',

    language text not null default 'en',
    format_version text not null default '1.0',
    status text not null default 'ready',
    failure_reason text,

    generated_at timestamptz not null default now(),
    created_at timestamptz not null default now(),

    constraint assessment_reports_status_check
        check (status in ('ready', 'failed')),

    constraint assessment_reports_bucket_check
        check (bucket = 'assessment-reports'),

    constraint assessment_reports_content_type_check
        check (content_type = 'application/pdf'),

    constraint assessment_reports_file_size_check
        check (file_size between 1 and 15728640),

    constraint assessment_reports_language_check
        check (language ~ '^[a-z]{2}(-[A-Z]{2})?$'),

    constraint assessment_reports_format_version_check
        check (length(format_version) between 1 and 20),

    constraint assessment_reports_file_name_check
        check (
            length(file_name) between 1 and 200
            and position('/' in file_name) = 0
            and position(chr(92) in file_name) = 0
        ),

    constraint assessment_reports_object_path_check
        check (
            length(object_path) between 20 and 500
            and position('..' in object_path) = 0
            and left(object_path, 1) <> '/'
        ),

    constraint assessment_reports_ready_reason_check
        check (
            (status = 'ready' and failure_reason is null)
            or status = 'failed'
        ),

    constraint assessment_reports_object_path_key unique (object_path)
);

comment on table public.assessment_reports is
    'Metadata for PDF reports generated from completed assessment_history '
    'rows. Storage objects are private and are never publicly addressable.';

comment on column public.assessment_reports.object_path is
    'Trusted path <parent>/<child>/<assessment>/<report>.pdf. Authenticated '
    'clients cannot supply or modify this value.';

comment on column public.assessment_reports.status is
    'ready = downloadable official report; failed = invalidated metadata '
    'whose Storage object is queued for cleanup.';

-- Only one ready report per assessment, language and format version. Failed
-- rows are excluded so a stale row can be invalidated and regenerated.
create unique index if not exists assessment_reports_one_ready_report
    on public.assessment_reports (assessment_id, language, format_version)
    where status = 'ready';

create index if not exists assessment_reports_parent_id_idx
    on public.assessment_reports (parent_id);

create index if not exists assessment_reports_child_id_idx
    on public.assessment_reports (child_id);

create index if not exists assessment_reports_assessment_id_idx
    on public.assessment_reports (assessment_id);

create index if not exists assessment_reports_status_idx
    on public.assessment_reports (status);

-- ---------------------------------------------------------------------------
-- 2. Write guard
--    * inserted rows must be ready and fully owned
--    * object paths are derived from IDs, never client-supplied
--    * updates are limited to ready -> failed invalidation
-- ---------------------------------------------------------------------------
create or replace function public.enforce_assessment_report_write()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
    v_child_parent uuid;
    v_assessment record;
    v_expected_path text;
begin
    if tg_op = 'UPDATE' then
        if new.id is distinct from old.id
           or new.assessment_id is distinct from old.assessment_id
           or new.child_id is distinct from old.child_id
           or new.parent_id is distinct from old.parent_id
           or new.bucket is distinct from old.bucket
           or new.object_path is distinct from old.object_path
           or new.file_name is distinct from old.file_name
           or new.file_size is distinct from old.file_size
           or new.content_type is distinct from old.content_type
           or new.language is distinct from old.language
           or new.format_version is distinct from old.format_version
           or new.generated_at is distinct from old.generated_at
           or new.created_at is distinct from old.created_at then
            raise exception 'Report identity and stored file metadata are immutable';
        end if;

        if old.status = 'failed' and new.status <> 'failed' then
            raise exception 'A failed report cannot become ready again';
        end if;

        if old.status = 'ready' and new.status not in ('ready', 'failed') then
            raise exception 'A ready report may only remain ready or be marked failed';
        end if;

        if new.status = 'ready' and new.failure_reason is not null then
            raise exception 'A ready report cannot have a failure reason';
        end if;

        return new;
    end if;

    if new.status <> 'ready' then
        raise exception 'New report metadata must be ready';
    end if;

    select parent_id into v_child_parent
    from public.children
    where id = new.child_id;

    if not found or v_child_parent is distinct from new.parent_id then
        raise exception 'Report child does not belong to the report parent';
    end if;

    select child_id, parent_id into v_assessment
    from public.assessment_history
    where id = new.assessment_id;

    if not found
       or v_assessment.child_id is distinct from new.child_id
       or v_assessment.parent_id is distinct from new.parent_id then
        raise exception 'Report assessment does not belong to the same child and parent';
    end if;

    if new.bucket <> 'assessment-reports' then
        raise exception 'Report bucket is not the trusted private bucket';
    end if;

    if new.content_type <> 'application/pdf' then
        raise exception 'Report content type must be application/pdf';
    end if;

    v_expected_path :=
        new.parent_id::text || '/' ||
        new.child_id::text || '/' ||
        new.assessment_id::text || '/' ||
        new.id::text || '.pdf';

    if new.object_path is distinct from v_expected_path then
        raise exception 'Report object path must be derived from its identifiers';
    end if;

    return new;
end;
$$;

drop trigger if exists assessment_reports_enforce_write
    on public.assessment_reports;

create trigger assessment_reports_enforce_write
    before insert or update on public.assessment_reports
    for each row
    execute function public.enforce_assessment_report_write();

-- ---------------------------------------------------------------------------
-- 3. Read-only RLS and explicit Data API grants
--    Authenticated clients have no write grant and no write policy.
-- ---------------------------------------------------------------------------
alter table public.assessment_reports enable row level security;

revoke all on table public.assessment_reports from anon, authenticated;
grant select on table public.assessment_reports to authenticated;

-- Service role bypasses RLS but still needs table privileges. It is used only
-- for server-side invalidation and cleanup metadata.
grant select, insert, update, delete
    on table public.assessment_reports to service_role;

drop policy if exists "Parents can read own assessment reports"
    on public.assessment_reports;

-- The read policy is permissive for authenticated parents only.
create policy "Parents can read own assessment reports"
    on public.assessment_reports
    for select
    to authenticated
    using (
        parent_id = (select auth.uid())
        and exists (
            select 1
            from public.children c
            where c.id = assessment_reports.child_id
              and c.parent_id = (select auth.uid())
        )
        and exists (
            select 1
            from public.assessment_history h
            where h.id = assessment_reports.assessment_id
              and h.child_id = assessment_reports.child_id
              and h.parent_id = (select auth.uid())
        )
    );

-- The RPC is SECURITY INVOKER and therefore inserts with the calling role's
-- privileges. This explicit policy makes the trusted write independent of the
-- BYPASSRLS attribute on service_role; the role is still the only grantee.
create policy "Service role writes assessment reports"
    on public.assessment_reports
    for insert
    to service_role
    with check (true);

-- ---------------------------------------------------------------------------
-- 4. Trusted metadata insert RPC
--    SECURITY INVOKER, executable by service_role only. Authenticated clients
--    cannot call this function, and they have no INSERT grant on the table, so
--    they cannot fabricate official report metadata even if the function were
--    accidentally granted. The caller supplies no bucket, path, file name or
--    status; those are derived here after checking the supplied parent owns
--    both the assessment and child. An empty search path forces every object
--    reference to be schema-qualified and prevents search-path hijacking.
-- ---------------------------------------------------------------------------
create or replace function public.create_assessment_report(
    p_parent_id uuid,
    p_report_id uuid,
    p_assessment_id uuid,
    p_file_name text,
    p_file_size bigint,
    p_language text default 'en',
    p_format_version text default '1.0'
)
returns setof public.assessment_reports
language plpgsql
security invoker
set search_path = ''
as $$
declare
    v_uid uuid := p_parent_id;
    v_child_id uuid;
    v_child_parent uuid;
    v_object_path text;
begin
    if v_uid is null then
        raise exception 'A parent identifier is required'
            using errcode = '42501';
    end if;

    if p_report_id is null or p_assessment_id is null then
        raise exception 'Report and assessment identifiers are required'
            using errcode = '22023';
    end if;

    if p_file_size is null or p_file_size < 1 or p_file_size > 15728640 then
        raise exception 'Report file size is outside the permitted range'
            using errcode = '22023';
    end if;

    if p_language is distinct from 'en' then
        raise exception 'Only English report metadata is supported in Batch 4'
            using errcode = '22023';
    end if;

    if p_format_version is null
       or length(p_format_version) not between 1 and 20 then
        raise exception 'Invalid report format version'
            using errcode = '22023';
    end if;

    if p_file_name is null
       or length(p_file_name) not between 1 and 200
       or position('/' in p_file_name) > 0
       or position(chr(92) in p_file_name) > 0 then
        raise exception 'Invalid report file name'
            using errcode = '22023';
    end if;

    select h.child_id, h.parent_id
      into v_child_id, v_child_parent
    from public.assessment_history h
    where h.id = p_assessment_id;

    if not found or v_child_parent is distinct from v_uid then
        raise exception 'Assessment not found or not owned by the caller'
            using errcode = '42501';
    end if;

    select c.parent_id into v_child_parent
    from public.children c
    where c.id = v_child_id;

    if not found or v_child_parent is distinct from v_uid then
        raise exception 'Child not found or not owned by the caller'
            using errcode = '42501';
    end if;

    v_object_path :=
        v_uid::text || '/' ||
        v_child_id::text || '/' ||
        p_assessment_id::text || '/' ||
        p_report_id::text || '.pdf';

    return query
    insert into public.assessment_reports (
        id,
        assessment_id,
        child_id,
        parent_id,
        bucket,
        object_path,
        file_name,
        file_size,
        content_type,
        language,
        format_version,
        status
    )
    values (
        p_report_id,
        p_assessment_id,
        v_child_id,
        v_uid,
        'assessment-reports',
        v_object_path,
        p_file_name,
        p_file_size,
        'application/pdf',
        p_language,
        p_format_version,
        'ready'
    )
    returning *;
end;
$$;

revoke all on function public.create_assessment_report(
    uuid, uuid, uuid, text, bigint, text, text
) from public, anon, authenticated;

grant execute on function public.create_assessment_report(
    uuid, uuid, uuid, text, bigint, text, text
) to service_role;

-- ---------------------------------------------------------------------------
-- 5. Storage cleanup queue
--    Cascaded row deletion cannot call the Storage API. Queue the path so a
--    server-side worker can delete the object and avoid silent orphans.
-- ---------------------------------------------------------------------------
create table if not exists public.assessment_report_cleanup_jobs (
    id bigint generated always as identity primary key,
    bucket text not null,
    object_path text not null,
    reason text not null,
    created_at timestamptz not null default now(),
    processed_at timestamptz,
    attempt_count integer not null default 0,
    last_attempt_at timestamptz,
    last_error text,
    constraint assessment_report_cleanup_bucket_check
        check (bucket = 'assessment-reports'),
    constraint assessment_report_cleanup_attempts_check
        check (attempt_count >= 0)
);

-- Existing installations created before attempt tracking was added.
alter table public.assessment_report_cleanup_jobs
    add column if not exists attempt_count integer not null default 0;
alter table public.assessment_report_cleanup_jobs
    add column if not exists last_attempt_at timestamptz;

comment on table public.assessment_report_cleanup_jobs is
    'Durable hand-off from database report deletion to Storage cleanup. '
    'Run python -m app.modules.reports.cleanup with the service-role key.';

create unique index if not exists assessment_report_cleanup_pending_key
    on public.assessment_report_cleanup_jobs (bucket, object_path)
    where processed_at is null;

create index if not exists assessment_report_cleanup_unprocessed_idx
    on public.assessment_report_cleanup_jobs (created_at)
    where processed_at is null;

alter table public.assessment_report_cleanup_jobs enable row level security;

revoke all on table public.assessment_report_cleanup_jobs
    from anon, authenticated;
grant select, insert, update, delete
    on table public.assessment_report_cleanup_jobs to service_role;

-- SECURITY DEFINER is required here: an authenticated cascade delete has no
-- INSERT privilege on the queue and no policy, but the cleanup hand-off must
-- still be recorded. The body only copies the deleted row's bucket and path,
-- both of which are server-derived and constrained, and it cannot be called
-- directly: EXECUTE is revoked and the function returns a trigger.
create or replace function public.queue_assessment_report_cleanup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.assessment_report_cleanup_jobs (
        bucket,
        object_path,
        reason
    )
    values (
        old.bucket,
        old.object_path,
        'report_row_deleted'
    )
    on conflict (bucket, object_path) where processed_at is null
    do nothing;

    return old;
end;
$$;

drop trigger if exists assessment_reports_queue_cleanup
    on public.assessment_reports;

create trigger assessment_reports_queue_cleanup
    after delete on public.assessment_reports
    for each row
    execute function public.queue_assessment_report_cleanup();

revoke all on function public.queue_assessment_report_cleanup()
    from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Private Storage bucket and read-only Storage policy
--    Uploads, replacements and deletes are server-only. No authenticated
--    INSERT/UPDATE/DELETE policy is created here.
-- ---------------------------------------------------------------------------
insert into storage.buckets (
    id,
    name,
    public,
    file_size_limit,
    allowed_mime_types
)
values (
    'assessment-reports',
    'assessment-reports',
    false,
    15728640,
    array['application/pdf']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Parents can read own assessment report files"
    on storage.objects;

create policy "Parents can read own assessment report files"
    on storage.objects
    for select
    to authenticated
    using (
        bucket_id = 'assessment-reports'
        and (storage.foldername(name))[1] = (select auth.uid())::text
        and exists (
            select 1
            from public.children c
            where c.id::text = (storage.foldername(name))[2]
              and c.parent_id = (select auth.uid())
        )
        and exists (
            select 1
            from public.assessment_history h
            where h.id::text = (storage.foldername(name))[3]
              and h.child_id::text = (storage.foldername(name))[2]
              and h.parent_id = (select auth.uid())
        )
        and exists (
            select 1
            from public.assessment_reports r
            where r.bucket = storage.objects.bucket_id
              and r.object_path = storage.objects.name
              and r.status = 'ready'
              and r.parent_id = (select auth.uid())
        )
    );

-- Defence in depth: if the project already has a broad Storage policy for
-- authenticated users, these restrictive policies still stop report-file
-- reads outside the owner path and all client-side writes to this bucket.
-- Restrictive policies are ANDed with any permissive policy.
drop policy if exists "Restrict assessment report file reads"
    on storage.objects;

create policy "Restrict assessment report file reads"
    on storage.objects
    as restrictive
    for select
    to anon, authenticated
    using (
        bucket_id <> 'assessment-reports'
        or (
            (storage.foldername(name))[1] = (select auth.uid())::text
            and exists (
                select 1
                from public.children c
                where c.id::text = (storage.foldername(name))[2]
                  and c.parent_id = (select auth.uid())
            )
            and exists (
                select 1
                from public.assessment_history h
                where h.id::text = (storage.foldername(name))[3]
                  and h.child_id::text = (storage.foldername(name))[2]
                  and h.parent_id = (select auth.uid())
            )
            and exists (
                select 1
                from public.assessment_reports r
                where r.bucket = storage.objects.bucket_id
                  and r.object_path = storage.objects.name
                  and r.status = 'ready'
                  and r.parent_id = (select auth.uid())
            )
        )
    );

drop policy if exists "Restrict assessment report file inserts"
    on storage.objects;

-- Applies to signed-out clients too. Restrictive policies are ANDed with any
-- permissive policy, so a broad legacy policy cannot reopen this bucket.
create policy "Restrict assessment report file inserts"
    on storage.objects
    as restrictive
    for insert
    to anon, authenticated
    with check (bucket_id <> 'assessment-reports');

drop policy if exists "Restrict assessment report file updates"
    on storage.objects;

create policy "Restrict assessment report file updates"
    on storage.objects
    as restrictive
    for update
    to anon, authenticated
    using (bucket_id <> 'assessment-reports')
    with check (bucket_id <> 'assessment-reports');

drop policy if exists "Restrict assessment report file deletes"
    on storage.objects;

create policy "Restrict assessment report file deletes"
    on storage.objects
    as restrictive
    for delete
    to anon, authenticated
    using (bucket_id <> 'assessment-reports');

-- ---------------------------------------------------------------------------
-- 7. Verification
-- ---------------------------------------------------------------------------
select column_name, data_type, is_nullable
from information_schema.columns
where table_schema = 'public'
  and table_name = 'assessment_reports'
order by ordinal_position;

select indexname, indexdef
from pg_indexes
where schemaname = 'public'
  and tablename in (
      'assessment_reports',
      'assessment_report_cleanup_jobs'
  )
order by tablename, indexname;

select relrowsecurity
from pg_class
where oid = 'public.assessment_reports'::regclass;

select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename = 'assessment_reports'
order by policyname;

select table_name, privilege_type, grantee
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in (
      'assessment_reports',
      'assessment_report_cleanup_jobs'
  )
  and grantee in ('anon', 'authenticated', 'service_role')
order by table_name, grantee, privilege_type;

select id, name, public, file_size_limit, allowed_mime_types
from storage.buckets
where id = 'assessment-reports';

-- Expected: security_definer = false for the metadata RPC and the report
-- write guard; security_definer = true only for the cleanup hand-off trigger.
-- All three must pin an empty search_path.
select p.proname,
       p.prosecdef as security_definer,
       p.proconfig as function_settings
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in (
      'create_assessment_report',
      'enforce_assessment_report_write',
      'queue_assessment_report_cleanup'
  )
order by p.proname;

-- Expected: has_function_privilege is true for service_role only. Both
-- authenticated and anon must be false for the metadata RPC.
select has_function_privilege(
           'authenticated',
           'public.create_assessment_report(uuid, uuid, uuid, text, bigint, text, text)',
           'EXECUTE'
       ) as authenticated_can_create_report,
       has_function_privilege(
           'anon',
           'public.create_assessment_report(uuid, uuid, uuid, text, bigint, text, text)',
           'EXECUTE'
       ) as anon_can_create_report,
       has_function_privilege(
           'service_role',
           'public.create_assessment_report(uuid, uuid, uuid, text, bigint, text, text)',
           'EXECUTE'
       ) as service_role_can_create_report;

-- Expected: true and private. Never expose the bucket publicly.
select id, public, file_size_limit, allowed_mime_types
from storage.buckets
where id = 'assessment-reports';

-- Must be zero after applying; otherwise metadata and files disagree.
select count(*) as ready_reports_without_history
from public.assessment_reports r
left join public.assessment_history h on h.id = r.assessment_id
where h.id is null;

select count(*) as ownership_mismatches
from public.assessment_reports r
join public.children c on c.id = r.child_id
where c.parent_id is distinct from r.parent_id;

select count(*) as unprocessed_cleanup_jobs
from public.assessment_report_cleanup_jobs
where processed_at is null;

commit;


-- #####################################################################
-- FILE: 20261129_profile_consent_and_avatars.sql
-- #####################################################################

-- GrowSteps - Module 1, Batch 5
-- Parent profile, caregiver relationship/phone, consent records and private
-- avatar storage.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- What this migration adds (all additive and idempotent):
--   1. public.children.relationship / relationship_other / phone / avatar_path
--      so caregiver relationship and the child's private avatar reference are
--      stored in the database instead of only in the Flutter cache.
--   2. public.parent_profiles for the account profile (full name, optional
--      phone, caregiver relationship, avatar path). Email is mirrored from
--      auth.users for convenience.
--   3. public.parent_consents for versioned consent records, required by
--      POST /api/v1/consent/accept.
--   4. Private Storage buckets child-avatars and parent-avatars with
--      owner-folder access only. Object paths are "<auth.uid()>/<file>".
--
-- What this migration deliberately does NOT do
--   * No existing row is updated or deleted.
--   * No existing questionnaire, assessment, history or report table is touched.
--   * No anon/service-role credential is granted to authenticated clients.
--
-- Rollback (staging only, never with real data):
--   begin;
--   drop table if exists public.parent_consents;
--   drop table if exists public.parent_profiles;
--   alter table public.children
--       drop column if exists avatar_path,
--       drop column if exists phone,
--       drop column if exists relationship_other,
--       drop column if exists relationship;
--   commit;
--   (Buckets are left in place; remove them through the Storage API only.)

begin;

-- ---------------------------------------------------------------------------
-- 1. Child profile columns
-- ---------------------------------------------------------------------------
alter table public.children
    add column if not exists relationship text,
    add column if not exists relationship_other text,
    add column if not exists phone text,
    add column if not exists avatar_path text;

alter table public.children
    drop constraint if exists children_relationship_check;
alter table public.children
    add constraint children_relationship_check
    check (
        relationship is null
        or relationship in (
            'parent', 'father', 'mother', 'guardian',
            'grandfather', 'grandmother', 'other_caregiver'
        )
    ) not valid;

alter table public.children
    drop constraint if exists children_phone_length_check;
alter table public.children
    add constraint children_phone_length_check
    check (phone is null or char_length(phone) between 7 and 32) not valid;

comment on column public.children.relationship is
    'Caregiver relationship for this child; profile information, not a role.';
comment on column public.children.relationship_other is
    'Free-text relationship used when relationship = other_caregiver.';
comment on column public.children.avatar_path is
    'Object path inside the private child-avatars bucket; never a public URL.';

-- ---------------------------------------------------------------------------
-- 2. Parent account profile
-- ---------------------------------------------------------------------------
create table if not exists public.parent_profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    email text,
    full_name text,
    phone text,
    relationship text,
    relationship_other text,
    avatar_path text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

alter table public.parent_profiles
    drop constraint if exists parent_profiles_relationship_check;
alter table public.parent_profiles
    add constraint parent_profiles_relationship_check
    check (
        relationship is null
        or relationship in (
            'parent', 'father', 'mother', 'guardian',
            'grandfather', 'grandmother', 'other_caregiver'
        )
    ) not valid;

alter table public.parent_profiles enable row level security;

drop policy if exists "Parents read own profile" on public.parent_profiles;
create policy "Parents read own profile"
    on public.parent_profiles for select
    to authenticated
    using (id = auth.uid());

drop policy if exists "Parents insert own profile" on public.parent_profiles;
create policy "Parents insert own profile"
    on public.parent_profiles for insert
    to authenticated
    with check (id = auth.uid());

drop policy if exists "Parents update own profile" on public.parent_profiles;
create policy "Parents update own profile"
    on public.parent_profiles for update
    to authenticated
    using (id = auth.uid())
    with check (id = auth.uid());

revoke all on public.parent_profiles from anon;
revoke delete, truncate on public.parent_profiles from authenticated;
grant select, insert, update on public.parent_profiles to authenticated;

create or replace function public.set_parent_profiles_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists parent_profiles_set_updated_at
    on public.parent_profiles;
create trigger parent_profiles_set_updated_at
    before update on public.parent_profiles
    for each row
    execute function public.set_parent_profiles_updated_at();

-- ---------------------------------------------------------------------------
-- 3. Versioned consent records
-- ---------------------------------------------------------------------------
create table if not exists public.parent_consents (
    parent_id uuid primary key references auth.users(id) on delete cascade,
    consent_version text not null default '1.0',
    general_consent boolean not null default false,
    privacy_acknowledged boolean not null default false,
    screening_acknowledged boolean not null default false,
    camera_acknowledged boolean not null default false,
    accepted_at timestamptz,
    withdrawn_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

alter table public.parent_consents enable row level security;

drop policy if exists "Parents read own consent" on public.parent_consents;
create policy "Parents read own consent"
    on public.parent_consents for select
    to authenticated
    using (parent_id = auth.uid());

drop policy if exists "Parents record own consent" on public.parent_consents;
create policy "Parents record own consent"
    on public.parent_consents for insert
    to authenticated
    with check (parent_id = auth.uid());

drop policy if exists "Parents update own consent" on public.parent_consents;
create policy "Parents update own consent"
    on public.parent_consents for update
    to authenticated
    using (parent_id = auth.uid())
    with check (parent_id = auth.uid());

revoke all on public.parent_consents from anon;
revoke delete, truncate on public.parent_consents from authenticated;
grant select, insert, update on public.parent_consents to authenticated;

create or replace function public.set_parent_consents_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists parent_consents_set_updated_at
    on public.parent_consents;
create trigger parent_consents_set_updated_at
    before update on public.parent_consents
    for each row
    execute function public.set_parent_consents_updated_at();

-- ---------------------------------------------------------------------------
-- 4. Private avatar buckets
-- ---------------------------------------------------------------------------
insert into storage.buckets (
    id,
    name,
    public,
    file_size_limit,
    allowed_mime_types
)
values
    (
        'child-avatars', 'child-avatars', false, 5242880,
        array['image/jpeg', 'image/png', 'image/webp']
    ),
    (
        'parent-avatars', 'parent-avatars', false, 5242880,
        array['image/jpeg', 'image/png', 'image/webp']
    )
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- Owner-folder policies: the first path segment must equal auth.uid().
-- A parent can only touch files under their own user id.
drop policy if exists "Owners read own avatar objects" on storage.objects;
create policy "Owners read own avatar objects"
    on storage.objects for select
    to authenticated
    using (
        bucket_id in ('child-avatars', 'parent-avatars')
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "Owners upload own avatar objects" on storage.objects;
create policy "Owners upload own avatar objects"
    on storage.objects for insert
    to authenticated
    with check (
        bucket_id in ('child-avatars', 'parent-avatars')
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "Owners update own avatar objects" on storage.objects;
create policy "Owners update own avatar objects"
    on storage.objects for update
    to authenticated
    using (
        bucket_id in ('child-avatars', 'parent-avatars')
        and (storage.foldername(name))[1] = auth.uid()::text
    )
    with check (
        bucket_id in ('child-avatars', 'parent-avatars')
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "Owners delete own avatar objects" on storage.objects;
create policy "Owners delete own avatar objects"
    on storage.objects for delete
    to authenticated
    using (
        bucket_id in ('child-avatars', 'parent-avatars')
        and (storage.foldername(name))[1] = auth.uid()::text
    );

-- ---------------------------------------------------------------------------
-- 5. Verification output
-- ---------------------------------------------------------------------------
select column_name, data_type
from information_schema.columns
where table_schema = 'public'
  and table_name = 'children'
  and column_name in ('relationship', 'relationship_other', 'phone', 'avatar_path')
order by column_name;

select id, public from storage.buckets
where id in ('child-avatars', 'parent-avatars');

commit;

