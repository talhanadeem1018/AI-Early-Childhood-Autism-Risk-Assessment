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
