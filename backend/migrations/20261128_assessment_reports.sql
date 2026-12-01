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

REVOKE ALL ON TABLE public.assessment_reports
FROM PUBLIC;

REVOKE ALL ON TABLE public.assessment_report_cleanup_jobs
FROM PUBLIC;

REVOKE TRUNCATE, REFERENCES, TRIGGER
ON TABLE public.assessment_reports,
public.assessment_report_cleanup_jobs
FROM service_role;

commit;
