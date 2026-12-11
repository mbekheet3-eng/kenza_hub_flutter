-- Draft/review explanation support: rejection reason on the product and
-- in-app notifications when a listing is published or rejected.
-- Applied to TEST first; PROD needs the owner's explicit approval.
-- Client shows the generic draft explanation until this lands.

alter table public.products
  add column if not exists review_rejection_reason text;

-- Widen the notifications type check for product review events.
do $$
declare
  v_name text;
  v_def text;
begin
  select conname, pg_get_constraintdef(oid)
    into v_name, v_def
    from pg_constraint
   where conrelid = 'public.notifications'::regclass
     and contype = 'c'
     and pg_get_constraintdef(oid) like '%new_message%';
  if v_name is not null and v_def not like '%product_published%' then
    execute format('alter table public.notifications drop constraint %I', v_name);
    alter table public.notifications
      add constraint notifications_type_check check (type in (
        'new_message','new_offer','offer_accepted','offer_rejected',
        'new_order','order_accepted','order_rejected','order_updated',
        'order_reminder','order_expired','order_delivered','order_completed',
        'bundle_order_reminder','product_published','product_rejected',
        'new_product_from_seller'
      ));
  end if;
end $$;

create or replace function public.notify_product_review_outcome()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status = 'draft' and new.status = 'published' then
    insert into public.notifications (user_id, type, title, body, data, event_key)
    values (
      new.owner_id,
      'product_published',
      'تم نشر إعلانك',
      'إعلانك «' || new.title || '» اتنشر وبقى ظاهر للمشترين.',
      jsonb_build_object('product_id', new.id),
      'product:' || new.id::text || ':published:' ||
        extract(epoch from clock_timestamp())::bigint::text
    )
    on conflict (event_key) do nothing;
  elsif new.review_rejection_reason is not null
        and new.review_rejection_reason is distinct from old.review_rejection_reason
        and new.status = 'draft' then
    insert into public.notifications (user_id, type, title, body, data, event_key)
    values (
      new.owner_id,
      'product_rejected',
      'إعلانك محتاج تعديل قبل النشر',
      'إعلانك «' || new.title || '» لم يُنشر. السبب: ' ||
        new.review_rejection_reason,
      jsonb_build_object('product_id', new.id),
      'product:' || new.id::text || ':rejected:' ||
        extract(epoch from clock_timestamp())::bigint::text
    )
    on conflict (event_key) do nothing;
  end if;
  return new;
end;
$$;

revoke all on function public.notify_product_review_outcome()
  from public, anon, authenticated;

drop trigger if exists trg_notify_product_review_outcome on public.products;
create trigger trg_notify_product_review_outcome
  after update of status, review_rejection_reason on public.products
  for each row execute function public.notify_product_review_outcome();
