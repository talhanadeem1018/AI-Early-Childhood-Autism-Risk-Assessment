-- Requires 20261129_profile_consent_and_avatars.sql.
-- Existing parents remain opted out. The table's parent-scoped RLS applies.
alter table public.parent_consents
    add column if not exists gemini_consent_at timestamptz,
    add column if not exists gemini_consent_version text;
