
do $$
declare
  v_headers jsonb;
  v_apikey text;
begin
  select (regexp_match(pg_get_triggerdef(t.oid), $re$'POST', '(.*)', '\{\}'$re$))[1]::jsonb
    into v_headers
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relname = 'notifications'
    and t.tgname = 'push_notifications_insert'
    and not t.tgisinternal;

  if v_headers is null or not (v_headers ? 'apikey') then
    raise exception 'Could not safely extract the existing webhook API key';
  end if;

  v_apikey := v_headers ->> 'apikey';
  if v_apikey is null or length(v_apikey) < 20 then
    raise exception 'Existing webhook API key is missing or invalid';
  end if;

  if not exists (select 1 from vault.decrypted_secrets where name = 'kenza_push_webhook_apikey') then
    perform vault.create_secret(v_apikey, 'kenza_push_webhook_apikey', 'API key used only by the notifications push trigger');
  end if;
end
$$;

create or replace function public.dispatch_kenza_push_notification()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, vault, net
as $function$
declare
  v_apikey text;
begin
  select decrypted_secret into v_apikey
  from vault.decrypted_secrets
  where name = 'kenza_push_webhook_apikey'
  limit 1;

  if v_apikey is null then
    raise exception 'Kenza push webhook credential is not configured in Vault';
  end if;

  perform net.http_post(
    url := 'https://mxdcfewkajwvtwtjoeia.supabase.co/functions/v1/send-push-notification',
    body := jsonb_build_object('type', 'INSERT', 'table', 'notifications', 'schema', 'public', 'record', to_jsonb(NEW), 'old_record', null),
    headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', v_apikey),
    timeout_milliseconds := 10000
  );
  return NEW;
end;
$function$;

revoke all on function public.dispatch_kenza_push_notification() from public, anon, authenticated;
drop trigger if exists push_notifications_insert on public.notifications;
create trigger push_notifications_insert
after insert on public.notifications
for each row execute function public.dispatch_kenza_push_notification();
