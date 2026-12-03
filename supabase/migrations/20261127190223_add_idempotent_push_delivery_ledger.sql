
create table if not exists public.push_notification_deliveries (
  notification_id uuid not null references public.notifications(id) on delete cascade,
  device_token_id uuid not null references public.device_tokens(id) on delete cascade,
  status text not null default 'processing' check (status in ('processing','sent','failed')),
  attempts integer not null default 1 check (attempts > 0),
  claimed_at timestamptz not null default now(),
  sent_at timestamptz,
  last_error text,
  primary key (notification_id, device_token_id)
);

alter table public.push_notification_deliveries enable row level security;
revoke all on public.push_notification_deliveries from anon, authenticated;
grant all on public.push_notification_deliveries to service_role;

create or replace function public.claim_push_notification_delivery(
  p_notification_id uuid,
  p_device_token_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_claimed boolean := false;
begin
  insert into public.push_notification_deliveries
    (notification_id, device_token_id, status, attempts, claimed_at, sent_at, last_error)
  values
    (p_notification_id, p_device_token_id, 'processing', 1, now(), null, null)
  on conflict (notification_id, device_token_id)
  do update set
    status = 'processing',
    attempts = public.push_notification_deliveries.attempts + 1,
    claimed_at = now(),
    sent_at = null,
    last_error = null
  where public.push_notification_deliveries.status = 'failed'
     or (
       public.push_notification_deliveries.status = 'processing'
       and public.push_notification_deliveries.claimed_at < now() - interval '5 minutes'
     )
  returning true into v_claimed;

  return coalesce(v_claimed, false);
end;
$function$;

create or replace function public.finish_push_notification_delivery(
  p_notification_id uuid,
  p_device_token_id uuid,
  p_success boolean,
  p_error text default null
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
begin
  update public.push_notification_deliveries
  set status = case when p_success then 'sent' else 'failed' end,
      sent_at = case when p_success then now() else null end,
      last_error = case when p_success then null else left(coalesce(p_error, 'Unknown FCM error'), 500) end
  where notification_id = p_notification_id
    and device_token_id = p_device_token_id
    and status = 'processing';
end;
$function$;

revoke all on function public.claim_push_notification_delivery(uuid, uuid) from public, anon, authenticated;
revoke all on function public.finish_push_notification_delivery(uuid, uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.claim_push_notification_delivery(uuid, uuid) to service_role;
grant execute on function public.finish_push_notification_delivery(uuid, uuid, boolean, text) to service_role;
