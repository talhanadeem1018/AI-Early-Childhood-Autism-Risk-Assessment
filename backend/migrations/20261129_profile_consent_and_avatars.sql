-- GrowSteps - Module 1, Batch 5
-- Parent profile, caregiver relationship/phone and versioned consent records.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- What this migration adds (all additive and idempotent):
--   1. public.children.relationship / relationship_other / phone so caregiver
--      relationship and an optional contact phone are stored in the database
--      instead of only in the Flutter cache.
--   2. public.parent_profiles for the account profile (full name, optional
--      phone, caregiver relationship). Email is mirrored from auth.users for
--      convenience.
--   3. public.parent_consents for versioned consent records, required by
--      POST /api/v1/consent/accept.
--
-- Profile pictures are intentionally NOT stored on the server. The Flutter app
-- keeps profile photos on the device only (local file path / in-memory bytes),
-- so this migration creates no avatar Storage bucket, no avatar Storage
-- policy and no avatar_path column. Do not re-add server-side photo storage
-- without a separate reviewed migration.
--
-- What this migration deliberately does NOT do
--   * No existing row is updated or deleted.
--   * No existing questionnaire, assessment, history or report table is touched.
--   * No anon/service-role credential is granted to authenticated clients.
--   * No Storage bucket or Storage policy is created for profile photos.
--
-- Rollback (staging only, never with real data):
--   begin;
--   drop table if exists public.parent_consents;
--   drop table if exists public.parent_profiles;
--   alter table public.children
--       drop column if exists phone,
--       drop column if exists relationship_other,
--       drop column if exists relationship;
--   commit;

begin;

-- ---------------------------------------------------------------------------
-- 1. Child profile columns
-- ---------------------------------------------------------------------------
alter table public.children
    add column if not exists relationship text,
    add column if not exists relationship_other text,
    add column if not exists phone text;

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
-- 4. Verification output
-- ---------------------------------------------------------------------------
select column_name, data_type
from information_schema.columns
where table_schema = 'public'
  and table_name = 'children'
  and column_name in ('relationship', 'relationship_other', 'phone')
order by column_name;

select id, public from storage.buckets
where id in ('assessment-reports');

commit;
