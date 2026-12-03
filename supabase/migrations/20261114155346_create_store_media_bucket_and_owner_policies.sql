
insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'store-media',
  'store-media',
  true,
  10485760,
  array['image/jpeg', 'image/png', 'image/webp']::text[]
);

create policy "Store owners can upload their store media"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);

create policy "Store owners can view their store media metadata"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);

create policy "Store owners can update their store media"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
)
with check (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);

create policy "Store owners can delete their store media"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);
