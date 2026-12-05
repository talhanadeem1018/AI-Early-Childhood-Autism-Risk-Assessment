-- Metadata only. Expect both tables to exist, with RLS enabled and an
-- authenticated SELECT policy restricted to the owning parent.
-- Conversations must be unique on child_id, with a (parent_id, child_id) FK.
-- Messages must have valid unique indexes for one summary per assessment and
-- one row per (conversation_id, request_id, role) when request_id is present.
-- Inspect index predicates, policy expressions and any extra policies.
WITH targets(table_name) AS (
    VALUES ('chatbot_conversations'), ('chatbot_messages')
)
SELECT t.table_name,
       c.oid IS NOT NULL AS table_exists,
       c.relrowsecurity AS rls_enabled,
       c.relforcerowsecurity AS rls_forced,
       ARRAY(
           SELECT k.conname || ' = ' || pg_get_constraintdef(k.oid)
           FROM pg_constraint k
           WHERE k.conrelid = c.oid
           ORDER BY k.conname
       ) AS constraints,
       ARRAY(
           SELECT jsonb_build_object('definition', pg_get_indexdef(i.indexrelid),
                                     'valid', i.indisvalid, 'ready', i.indisready)
           FROM pg_index i
           WHERE i.indrelid = c.oid AND i.indisunique
           ORDER BY i.indexrelid::regclass::text
       ) AS unique_indexes,
       ARRAY(
           SELECT jsonb_build_object('name', p.policyname, 'command', p.cmd,
                                     'roles', p.roles, 'mode', p.permissive,
                                     'using', p.qual, 'with_check', p.with_check)
           FROM pg_policies p
           WHERE p.schemaname = 'public' AND p.tablename = t.table_name
           ORDER BY p.policyname
       ) AS policies,
       ARRAY(
           SELECT jsonb_build_object('definition', pg_get_triggerdef(g.oid),
                                     'enabled_mode', g.tgenabled)
           FROM pg_trigger g
           WHERE g.tgrelid = c.oid AND NOT g.tgisinternal
           ORDER BY g.tgname
       ) AS application_triggers
FROM targets t
LEFT JOIN pg_class c ON c.oid = to_regclass('public.' || t.table_name)
ORDER BY t.table_name;
