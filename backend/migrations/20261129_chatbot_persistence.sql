-- GrowSteps - Module 1, Batch 6
-- Chatbot conversation and message persistence.
--
-- STATUS: NOT EXECUTED. Review and approve before running against Supabase.
--
-- Security model (see Supabase "Securing your data" / "Row Level Security"):
--   * Grants decide whether a role can touch a table at all; RLS decides which
--     rows. Both are set here, in the same migration.
--   * anon and authenticated receive NO INSERT/UPDATE/DELETE/TRUNCATE on either
--     table. Parents only get SELECT, and RLS restricts that to their own rows.
--   * All writes (user + assistant messages, conversations, summaries) are made
--     by the backend using the service_role key, which bypasses RLS.
--   * A composite foreign key guarantees a conversation's (parent_id, child_id)
--     pair is a real child owned by that parent.
--   * A validation trigger guarantees any referenced assessment belongs to the
--     same child AND parent as the conversation.
--   * A partial unique index makes (conversation_id, request_id, role) unique so
--     concurrent requests and retries after partial failure cannot duplicate a
--     user or assistant message.
--   * A partial unique index allows exactly one assessment_summary per
--     assessment, and a CHECK forces summaries to be assistant messages with a
--     non-null assessment reference.
--   * An AFTER trigger refreshes chatbot_conversations.updated_at whenever a
--     message is stored.

begin;

-- ---------------------------------------------------------------------------
-- 0. Child ownership prerequisite
-- ---------------------------------------------------------------------------
-- The composite foreign key below references children(parent_id, id), which
-- requires a unique constraint on that pair. It is additive and non-destructive.
create unique index if not exists idx_children_parent_id_id
    on public.children (parent_id, id);

-- ---------------------------------------------------------------------------
-- 1. Chatbot Conversations
-- ---------------------------------------------------------------------------
create table if not exists public.chatbot_conversations (
    id uuid primary key default gen_random_uuid(),
    parent_id uuid not null references auth.users(id) on delete cascade,
    child_id uuid not null references public.children(id) on delete cascade,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique(child_id) -- One conversation per child
);

-- Enforce parent-child ownership at the database level: the (parent_id, child_id)
-- pair must be an existing child owned by that parent.
alter table public.chatbot_conversations
    drop constraint if exists chatbot_conversations_parent_child_fk;
alter table public.chatbot_conversations
    add constraint chatbot_conversations_parent_child_fk
    foreign key (parent_id, child_id)
    references public.children (parent_id, id)
    on delete cascade;

alter table public.chatbot_conversations enable row level security;

-- Parents may only read their own conversations. No INSERT/UPDATE/DELETE policy
-- exists for authenticated/anon, and no such grant is given either.
drop policy if exists "Parents read own chatbot conversations" on public.chatbot_conversations;
create policy "Parents read own chatbot conversations"
    on public.chatbot_conversations for select
    to authenticated
    using (parent_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- 2. Chatbot Messages
-- ---------------------------------------------------------------------------
create table if not exists public.chatbot_messages (
    id uuid primary key default gen_random_uuid(),
    conversation_id uuid not null references public.chatbot_conversations(id) on delete cascade,
    role text not null check (role in ('user', 'assistant')),
    message_type text not null check (
        message_type in (
            'text',
            'assessment_summary',
            'assistant_reply',
            'follow_up_question',
            'activity_recommendation'
        )
    ),
    content text not null,
    language text not null default 'en',
    assessment_id uuid references public.assessment_history(id) on delete cascade,
    metadata jsonb default '{}'::jsonb,
    request_id uuid, -- For conversation-scoped idempotency
    status text not null default 'sent' check (status in ('sent', 'error', 'pending')),
    created_at timestamptz not null default now(),
    -- A summary must be an assistant message that references an assessment.
    constraint chatbot_messages_summary_requires_assistant_and_assessment
        check (
            message_type <> 'assessment_summary'
            or (role = 'assistant' and assessment_id is not null)
        )
);

-- Exactly one automatic assessment summary per assessment.
create unique index if not exists idx_chatbot_messages_assessment_summary
    on public.chatbot_messages (assessment_id)
    where (message_type = 'assessment_summary');

-- Conversation-scoped request idempotency: one user message and one assistant
-- message per request_id. Prevents duplicate user/assistant messages on retries
-- and concurrent requests, including after a partial (user-only) failure.
drop index if exists idx_chatbot_messages_request_id;
create unique index if not exists idx_chatbot_messages_request_idempotency
    on public.chatbot_messages (conversation_id, request_id, role)
    where (request_id is not null);

alter table public.chatbot_messages enable row level security;

-- Parents may only read messages in conversations they own.
drop policy if exists "Parents read own chatbot messages" on public.chatbot_messages;
create policy "Parents read own chatbot messages"
    on public.chatbot_messages for select
    to authenticated
    using (
        exists (
            select 1 from public.chatbot_conversations
            where id = chatbot_messages.conversation_id
            and parent_id = (select auth.uid())
        )
    );

-- ---------------------------------------------------------------------------
-- 3. Indexes
-- ---------------------------------------------------------------------------
create index if not exists idx_chatbot_messages_conversation_id
    on public.chatbot_messages(conversation_id);
create index if not exists idx_chatbot_conversations_parent_id
    on public.chatbot_conversations(parent_id);
create index if not exists idx_chatbot_conversations_child_id
    on public.chatbot_conversations(child_id);

-- ---------------------------------------------------------------------------
-- 4. Assessment-reference validation (same child AND parent as conversation)
-- ---------------------------------------------------------------------------
create or replace function public.chatbot_messages_validate_assessment()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    v_conv_child uuid;
    v_conv_parent uuid;
    v_asmt_child uuid;
    v_asmt_parent uuid;
begin
    if new.assessment_id is null then
        return new;
    end if;

    select child_id, parent_id
        into v_conv_child, v_conv_parent
        from public.chatbot_conversations
        where id = new.conversation_id;

    if v_conv_child is null then
        raise exception 'Chatbot conversation not found for message.';
    end if;

    select child_id, parent_id
        into v_asmt_child, v_asmt_parent
        from public.assessment_history
        where id = new.assessment_id;

    if v_asmt_child is null then
        raise exception 'Referenced assessment not found.';
    end if;

    if v_asmt_child <> v_conv_child or v_asmt_parent <> v_conv_parent then
        raise exception
            'Referenced assessment must belong to the same child and parent as the conversation.';
    end if;

    return new;
end;
$$;

drop trigger if exists chatbot_messages_validate_assessment on public.chatbot_messages;
create trigger chatbot_messages_validate_assessment
    before insert or update on public.chatbot_messages
    for each row
    execute function public.chatbot_messages_validate_assessment();

-- ---------------------------------------------------------------------------
-- 5. updated_at maintenance
-- ---------------------------------------------------------------------------
create or replace function public.set_chatbot_conversations_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists chatbot_conversations_set_updated_at
    on public.chatbot_conversations;
create trigger chatbot_conversations_set_updated_at
    before update on public.chatbot_conversations
    for each row
    execute function public.set_chatbot_conversations_updated_at();

-- Refresh the conversation's updated_at whenever a message is stored.
create or replace function public.chatbot_touch_conversation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    update public.chatbot_conversations
        set updated_at = now()
        where id = new.conversation_id;
    return new;
end;
$$;

drop trigger if exists chatbot_messages_touch_conversation on public.chatbot_messages;
create trigger chatbot_messages_touch_conversation
    after insert or update on public.chatbot_messages
    for each row
    execute function public.chatbot_touch_conversation();

-- ---------------------------------------------------------------------------
-- 6. Least-privilege grants
-- ---------------------------------------------------------------------------
-- Remove every privilege (including default Supabase grants) from client roles
-- and PUBLIC. Parents get read-only SELECT, protected by RLS. All writes go
-- through the service_role (backend), which retains full access.
revoke all on public.chatbot_conversations from public;
revoke all on public.chatbot_conversations from anon;
revoke all on public.chatbot_conversations from authenticated;

revoke all on public.chatbot_messages from public;
revoke all on public.chatbot_messages from anon;
revoke all on public.chatbot_messages from authenticated;

grant select on public.chatbot_conversations to authenticated;
grant select on public.chatbot_messages to authenticated;

grant all on public.chatbot_conversations to service_role;
grant all on public.chatbot_messages to service_role;

commit;