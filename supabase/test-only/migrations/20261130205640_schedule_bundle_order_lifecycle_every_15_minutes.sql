-- Run bundle reminders and expiry processing every 15 minutes.
-- Re-running this migration leaves exactly one job with the intended schedule.
do $schedule$
declare
  v_job record;
begin
  for v_job in
    select jobid
      from cron.job
     where jobname = 'process-pending-bundle-orders'
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;

  perform cron.schedule(
    'process-pending-bundle-orders',
    '*/15 * * * *',
    'select public.process_pending_bundle_orders();'
  );
end;
$schedule$;
