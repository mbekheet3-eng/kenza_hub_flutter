-- TEST-only push dispatch safety:
-- Never send test notifications to the production Edge Function.
-- If this test project has no webhook secret, preserve the in-app row and skip
-- external push delivery instead of failing the notification insert.
create or replace function public.dispatch_kenza_push_notification()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'vault', 'net'
as $function$
declare
  v_apikey text;
begin
  select decrypted_secret into v_apikey
  from vault.decrypted_secrets
  where name = 'kenza_push_webhook_apikey'
  limit 1;

  if v_apikey is null then
    raise warning 'TEST push webhook credential is not configured; skipping external push delivery';
    return NEW;
  end if;

  perform net.http_post(
    url := 'https://zmsqdmctgmquxfnyzzvl.supabase.co/functions/v1/send-push-notification',
    body := jsonb_build_object(
      'type', 'INSERT',
      'table', 'notifications',
      'schema', 'public',
      'record', to_jsonb(NEW),
      'old_record', null
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', v_apikey
    ),
    timeout_milliseconds := 10000
  );
  return NEW;
end;
$function$;
