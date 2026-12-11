-- Conversation image messages and user blocking.
--
-- Applied to TEST first. PROD application needs the owner's explicit
-- approval; until then the client catches the missing column/bucket/
-- table and tells the user image sending / blocking is not available
-- yet, while text chat and reporting (existing submit_user_report RPC)
-- keep working.
--
-- Image objects live in the private message-images bucket under
-- <conversation_id>/<sender_id>/<file>, readable only by the two
-- conversation participants through signed URLs.

alter table public.messages
  add column if not exists image_storage_path text
    check (image_storage_path is null
           or char_length(image_storage_path) between 1 and 500);
alter table public.messages alter column body set default '';
alter table public.messages drop constraint if exists messages_body_or_image;
alter table public.messages add constraint messages_body_or_image
  check (char_length(trim(body)) > 0 or image_storage_path is not null);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('message-images', 'message-images', false, 10485760,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Conversation participants can read message images"
  on storage.objects;
create policy "Conversation participants can read message images"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'message-images'
    and exists (
      select 1 from public.conversations c
      where c.id::text = (storage.foldername(name))[1]
        and ((select auth.uid()) = c.buyer_id
             or (select auth.uid()) = c.seller_id)
    )
  );

drop policy if exists "Conversation participants can upload message images"
  on storage.objects;
create policy "Conversation participants can upload message images"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'message-images'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and exists (
      select 1 from public.conversations c
      where c.id::text = (storage.foldername(name))[1]
        and ((select auth.uid()) = c.buyer_id
             or (select auth.uid()) = c.seller_id)
    )
  );

drop policy if exists "Senders can delete their own message images"
  on storage.objects;
create policy "Senders can delete their own message images"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'message-images'
    and (storage.foldername(name))[2] = (select auth.uid())::text
  );

-- Blocking: a member can block another member; the trigger stops new
-- messages in either direction between the pair. Existing history stays.
create table if not exists public.user_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
alter table public.user_blocks enable row level security;
drop policy if exists "Users manage their own blocks" on public.user_blocks;
create policy "Users manage their own blocks"
  on public.user_blocks for all to authenticated
  using ((select auth.uid()) = blocker_id)
  with check ((select auth.uid()) = blocker_id);
revoke all on public.user_blocks from public, anon;
grant select, insert, delete on public.user_blocks to authenticated;

create or replace function public.enforce_message_block()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_other uuid;
begin
  select case when c.buyer_id = new.sender_id then c.seller_id
              else c.buyer_id end
    into v_other
  from public.conversations c
  where c.id = new.conversation_id;
  if v_other is not null and exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = new.sender_id and b.blocked_id = v_other)
       or (b.blocker_id = v_other and b.blocked_id = new.sender_id)
  ) then
    raise exception 'user_blocked' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function public.enforce_message_block() from public, anon, authenticated;

drop trigger if exists messages_block_guard on public.messages;
create trigger messages_block_guard
  before insert on public.messages
  for each row execute function public.enforce_message_block();
