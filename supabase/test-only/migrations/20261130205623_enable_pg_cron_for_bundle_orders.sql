-- Enable Supabase Cron (pg_cron) for bundle-order lifecycle processing.
create extension if not exists pg_cron;
