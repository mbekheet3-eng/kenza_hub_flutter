
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  type text not null check (type in ('new_message','new_offer','offer_accepted','offer_rejected','new_order','order_accepted','order_rejected','order_updated')),
  title text not null,
  body text not null,
  data jsonb not null default '{}'::jsonb,
  event_key text not null unique,
  is_read boolean not null default false,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists notifications_user_created_idx
  on public.notifications (user_id, created_at desc);
create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, created_at desc) where is_read = false;

alter table public.notifications enable row level security;
drop policy if exists "Users can read own notifications" on public.notifications;
create policy "Users can read own notifications" on public.notifications
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Users can update own notification read state" on public.notifications;
create policy "Users can update own notification read state" on public.notifications
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
revoke all on public.notifications from anon, public;
grant select on public.notifications to authenticated;
grant update (is_read, read_at) on public.notifications to authenticated;

create table if not exists public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  token text not null unique,
  platform text not null check (platform in ('android','ios')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index if not exists device_tokens_user_active_idx
  on public.device_tokens (user_id) where is_active = true;
alter table public.device_tokens enable row level security;
drop policy if exists "Users manage own device tokens" on public.device_tokens;
create policy "Users manage own device tokens" on public.device_tokens
  for all to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
revoke all on public.device_tokens from anon, public;
grant select, insert, update, delete on public.device_tokens to authenticated;

create or replace function public.create_user_notification(
  p_user_id uuid,
  p_type text,
  p_title text,
  p_body text,
  p_data jsonb,
  p_event_key text
) returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications(user_id, type, title, body, data, event_key)
  values (p_user_id, p_type, p_title, p_body, coalesce(p_data, '{}'::jsonb), p_event_key)
  on conflict (event_key) do nothing;
$$;
revoke all on function public.create_user_notification(uuid,text,text,text,jsonb,text) from public, anon, authenticated;

create or replace function public.notify_new_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_recipient uuid;
  v_product_id uuid;
begin
  select case when c.buyer_id = new.sender_id then c.seller_id else c.buyer_id end,
         c.product_id
    into v_recipient, v_product_id
  from public.conversations c
  where c.id = new.conversation_id
    and (c.buyer_id = new.sender_id or c.seller_id = new.sender_id);

  if v_recipient is not null then
    perform public.create_user_notification(
      v_recipient, 'new_message', 'رسالة جديدة',
      'لديك رسالة جديدة بخصوص أحد المنتجات',
      jsonb_build_object('conversation_id', new.conversation_id, 'product_id', v_product_id),
      'message:' || new.id::text
    );
  end if;
  return new;
end;
$$;
revoke all on function public.notify_new_message() from public, anon, authenticated;
drop trigger if exists trg_notify_new_message on public.messages;
create trigger trg_notify_new_message after insert on public.messages
for each row execute function public.notify_new_message();

create or replace function public.notify_offer_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_title text;
  v_body text;
  v_recipient uuid;
begin
  if tg_op = 'INSERT' then
    v_type := 'new_offer'; v_title := 'عرض سعر جديد';
    v_body := 'وصلك عرض سعر جديد على أحد منتجاتك';
    v_recipient := new.seller_id;
  elsif new.status is distinct from old.status then
    if new.status = 'accepted' then
      v_type := 'offer_accepted'; v_title := 'تم قبول العرض'; v_body := 'تم قبول عرض السعر الذي قدمته';
    elsif new.status = 'rejected' then
      v_type := 'offer_rejected'; v_title := 'تم رفض العرض'; v_body := 'لم يتم قبول عرض السعر';
    else
      return new;
    end if;
    v_recipient := new.buyer_id;
  else
    return new;
  end if;
  perform public.create_user_notification(
    v_recipient, v_type, v_title, v_body,
    jsonb_build_object('offer_id', new.id, 'product_id', new.product_id),
    'offer:' || new.id::text || ':' || coalesce(new.status, 'created') || ':' || tg_op
  );
  return new;
end;
$$;
revoke all on function public.notify_offer_activity() from public, anon, authenticated;
drop trigger if exists trg_notify_offer_activity on public.product_offers;
create trigger trg_notify_offer_activity after insert or update of status on public.product_offers
for each row execute function public.notify_offer_activity();

create or replace function public.notify_order_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_title text;
  v_body text;
  v_recipient uuid;
begin
  if tg_op = 'INSERT' then
    v_type := 'new_order'; v_title := 'طلب شراء جديد';
    v_body := 'لديك طلب شراء جديد لأحد منتجاتك';
    v_recipient := new.seller_id;
  elsif new.status is distinct from old.status then
    if new.status = 'accepted' then
      v_type := 'order_accepted'; v_title := 'تم قبول طلب الشراء'; v_body := 'وافق البائع على طلب الشراء';
      v_recipient := new.buyer_id;
    elsif new.status = 'rejected' then
      v_type := 'order_rejected'; v_title := 'تم رفض طلب الشراء'; v_body := 'لم يوافق البائع على طلب الشراء';
      v_recipient := new.buyer_id;
    else
      v_type := 'order_updated'; v_title := 'تحديث طلب الشراء'; v_body := 'تم تحديث حالة طلب الشراء';
      v_recipient := case when new.status in ('cancelled') then new.seller_id else new.buyer_id end;
    end if;
  else
    return new;
  end if;
  perform public.create_user_notification(
    v_recipient, v_type, v_title, v_body,
    jsonb_build_object('order_id', new.id, 'product_id', new.product_id),
    'order:' || new.id::text || ':' || coalesce(new.status, 'created') || ':' || tg_op
  );
  return new;
end;
$$;
revoke all on function public.notify_order_activity() from public, anon, authenticated;
drop trigger if exists trg_notify_order_activity on public.product_orders;
create trigger trg_notify_order_activity after insert or update of status on public.product_orders
for each row execute function public.notify_order_activity();

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;
