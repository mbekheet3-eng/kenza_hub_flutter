-- Reconstructed source for the already-recorded MAIN migration version
-- 20261130001627_restrict_message_updates_to_read_at.
-- The original SQL source was not present in the repository. This migration
-- reproduces the verified live privilege state: authenticated users may update
-- only messages.read_at; service_role retains its backend table privileges.
revoke update on table public.messages from public, anon, authenticated;
grant update (read_at) on table public.messages to authenticated;

do $$
begin
  if has_table_privilege('authenticated', 'public.messages', 'UPDATE')
     or not has_column_privilege('authenticated', 'public.messages', 'read_at', 'UPDATE')
     or has_column_privilege('authenticated', 'public.messages', 'body', 'UPDATE')
     or has_column_privilege('authenticated', 'public.messages', 'sender_id', 'UPDATE') then
    raise exception 'messages update privileges do not match read_at-only policy';
  end if;
end;
$$;
