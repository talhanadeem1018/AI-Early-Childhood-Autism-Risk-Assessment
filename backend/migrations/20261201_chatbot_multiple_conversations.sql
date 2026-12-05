-- GrowSteps - Module 1, Task 3
-- Multiple conversations per child.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- Context
--   20261129_chatbot_persistence.sql created public.chatbot_conversations with
--   an inline `unique(child_id)` (constraint name
--   chatbot_conversations_child_id_key), which allows exactly one conversation
--   per child. This migration removes only that uniqueness so a child may have
--   several conversations, and adds a human-readable title.
--
-- Non-destructive / expand-contract (see Supabase "Row Level Security" and
-- "Database Migrations"; Postgres has no ADD CONSTRAINT IF NOT EXISTS):
--   * The unique constraint is dropped with DROP CONSTRAINT IF EXISTS inside a
--     DO block that also handles the inline-generated name.
--   * `title` is added as a NULLABLE column (fast, no table rewrite), then
--     backfilled for existing rows. It is intentionally left nullable so old
--     rows and any not-yet-deployed backend keep working.
--   * No table, column, row, foreign key, trigger, grant or RLS policy is
--     deleted. The composite ownership FK, the assessment-validation trigger,
--     the updated_at triggers, the partial unique indexes and the read-only
--     parent SELECT policies from the previous migration are all preserved.
--   * A new index supports listing a child's conversations newest-first.
--
-- The service_role continues to perform every write; parents keep SELECT only.

begin;

-- ---------------------------------------------------------------------------
-- 1. Allow more than one conversation per child
-- ---------------------------------------------------------------------------
-- Drop the inline unique(child_id) constraint created by the previous
-- migration. IF EXISTS keeps this re-runnable; the DO block also covers the
-- auto-generated name so a partially applied earlier attempt cannot block it.
do $$
begin
    alter table public.chatbot_conversations
        drop constraint if exists chatbot_conversations_child_id_key;

    if exists (
        select 1
        from pg_constraint
        where conrelid = 'public.chatbot_conversations'::regclass
          and contype = 'u'
          and pg_get_constraintdef(oid) like '%(child_id)%'
    ) then
        alter table public.chatbot_conversations
            drop constraint chatbot_conversations_child_id_key;
    end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Conversation title (nullable, backfilled)
-- ---------------------------------------------------------------------------
alter table public.chatbot_conversations
    add column if not exists title text;

-- Backfill only rows that have no title yet. Existing conversations keep their
-- id, timestamps, parent/child ownership and messages.
update public.chatbot_conversations
    set title = 'Chat ' || to_char(created_at, 'DD Mon YYYY')
    where title is null or btrim(title) = '';

-- ---------------------------------------------------------------------------
-- 3. Listing index (newest conversation first per child)
-- ---------------------------------------------------------------------------
create index if not exists idx_chatbot_conversations_child_updated
    on public.chatbot_conversations (child_id, updated_at desc);

-- ---------------------------------------------------------------------------
-- 4. Preserved objects (verification only - nothing is recreated here)
-- ---------------------------------------------------------------------------
-- public.chatbot_conversations:
--   * chatbot_conversations_parent_child_fk (parent_id, child_id) ->
--     children(parent_id, id) ON DELETE CASCADE
--   * RLS enabled; policy "Parents read own chatbot conversations" (SELECT only)
--   * grants: authenticated SELECT, service_role ALL, anon/PUBLIC none
--   * trigger chatbot_conversations_set_updated_at (BEFORE UPDATE)
-- public.chatbot_messages:
--   * conversation_id FK ON DELETE CASCADE, assessment FK, role/type/status
--     CHECKs, summary CHECK, partial unique indexes (assessment summary,
--     conversation_id + request_id + role), validation + touch triggers,
--     RLS policy "Parents read own chatbot messages", same grants.
-- These are untouched by this file.

commit;

-- ---------------------------------------------------------------------------
-- Post-migration verification (run manually; do not run automatically)
-- ---------------------------------------------------------------------------
-- -- 1. Uniqueness on child_id is gone; title exists.
-- select conname, pg_get_constraintdef(oid)
-- from pg_constraint
-- where conrelid = 'public.chatbot_conversations'::regclass and contype = 'u';
--
-- select column_name, is_nullable from information_schema.columns
-- where table_schema = 'public' and table_name = 'chatbot_conversations'
--   and column_name in ('title', 'child_id', 'parent_id');
--
-- -- 2. Existing conversations and messages are intact.
-- select count(*) as conversations from public.chatbot_conversations;
-- select count(*) as messages from public.chatbot_messages;
--
-- -- 3. Ownership FK, triggers and policies unchanged.
-- select conname from pg_constraint
-- where conrelid = 'public.chatbot_conversations'::regclass and contype = 'f';
-- select tgname from pg_trigger
-- where tgrelid = 'public.chatbot_conversations'::regclass and not tgisinternal;
-- select policyname, cmd from pg_policies
-- where schemaname = 'public' and tablename = 'chatbot_conversations';
--
-- -- 4. Parents still read-only.
-- select has_table_privilege('authenticated','public.chatbot_conversations','INSERT') as can_insert,
--        has_table_privilege('authenticated','public.chatbot_conversations','SELECT') as can_select;