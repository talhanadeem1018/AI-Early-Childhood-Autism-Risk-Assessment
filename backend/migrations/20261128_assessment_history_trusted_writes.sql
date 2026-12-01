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
