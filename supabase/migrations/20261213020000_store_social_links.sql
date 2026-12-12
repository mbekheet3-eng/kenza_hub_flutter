alter table public.stores
  add column if not exists facebook_url text,
  add column if not exists instagram_url text;

alter table public.stores drop constraint if exists stores_facebook_url_check;
alter table public.stores add constraint stores_facebook_url_check
  check (facebook_url is null or facebook_url ~ '^https://([a-z0-9-]+\.)?(facebook\.com|fb\.com)/.+');

alter table public.stores drop constraint if exists stores_instagram_url_check;
alter table public.stores add constraint stores_instagram_url_check
  check (instagram_url is null or instagram_url ~ '^https://([a-z0-9-]+\.)?instagram\.com/.+');
