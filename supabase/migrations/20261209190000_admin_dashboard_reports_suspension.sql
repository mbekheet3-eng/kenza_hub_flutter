-- Admin dashboard basics (owner request 2026-12-09): the admin account
-- could only review Pro Seller and gender-change requests. There was no
-- server-side way for an admin to see users/products/orders/claims, no
-- report (بلاغ) intake at all, and no admin suspension (حظر) distinct
-- from a member's own account freeze.
--
-- Everything here is additive. Admin reads/writes go through
-- security-definer RPCs that re-check is_kenza_admin() server-side and
-- write an audit row; no broad RLS grants are added on member tables,
-- and no address/phone/email columns are exposed to the dashboard.

-- ---------------------------------------------------------------------
-- Admin suspension state (distinct from self-freeze: a suspended member
-- cannot undo it from the app).
-- ---------------------------------------------------------------------
alter table public.profiles
  add column if not exists suspended_at timestamptz,
  add column if not exists suspension_reason text;

alter table public.profiles
  drop constraint if exists profiles_account_status_check;
alter table public.profiles
  add constraint profiles_account_status_check
  check (account_status = any (array[
    'active'::text, 'frozen'::text, 'suspended'::text,
    'deletion_requested'::text, 'deleted'::text
  ]));

-- ---------------------------------------------------------------------
-- Audit log for admin actions.
-- ---------------------------------------------------------------------
create table if not exists public.admin_actions (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null,
  action text not null,
  target_type text not null,
  target_id text,
  reason text,
  created_at timestamptz not null default now()
);
alter table public.admin_actions enable row level security;
drop policy if exists "Admins read admin actions" on public.admin_actions;
create policy "Admins read admin actions"
  on public.admin_actions for select to authenticated
  using (public.is_kenza_admin());
revoke all on public.admin_actions from public, anon, authenticated;
grant select on public.admin_actions to authenticated;

create or replace function public.log_admin_action(
  p_action text, p_target_type text, p_target_id text, p_reason text
) returns void
language sql security definer set search_path = ''
as $$
  insert into public.admin_actions (admin_id, action, target_type, target_id, reason)
  values ((select auth.uid()), p_action, p_target_type, p_target_id,
          nullif(trim(coalesce(p_reason, '')), ''));
$$;
revoke all on function public.log_admin_action(text, text, text, text)
  from public, anon, authenticated;

create or replace function public.require_kenza_admin()
returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if (select auth.uid()) is null or not public.is_kenza_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
end;
$$;
revoke all on function public.require_kenza_admin()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- User reports (بلاغات). Members submit through an RPC; only the
-- reporter and admins can read a report; admins review through an RPC.
-- ---------------------------------------------------------------------
create table if not exists public.user_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reported_user_id uuid references public.profiles(id) on delete set null,
  product_id uuid references public.products(id) on delete set null,
  reason text not null check (reason = any (array[
    'scam'::text, 'wrong_description'::text, 'prohibited_item'::text,
    'harassment'::text, 'other'::text
  ])),
  details text check (details is null or char_length(details) <= 2000),
  status text not null default 'open' check (status = any (array[
    'open'::text, 'under_review'::text, 'resolved'::text, 'rejected'::text
  ])),
  resolution_note text,
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists user_reports_status_created_idx
  on public.user_reports (status, created_at desc);
alter table public.user_reports enable row level security;
drop policy if exists "Reporter and admins read reports" on public.user_reports;
create policy "Reporter and admins read reports"
  on public.user_reports for select to authenticated
  using (reporter_id = (select auth.uid()) or public.is_kenza_admin());
revoke all on public.user_reports from public, anon, authenticated;
grant select on public.user_reports to authenticated;

create or replace function public.submit_user_report(
  p_product_id uuid, p_reason text, p_details text default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_reporter uuid := (select auth.uid());
  v_owner uuid;
  v_id uuid;
begin
  if v_reporter is null then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if not public.is_active_member_profile(v_reporter) then
    raise exception 'account_not_active' using errcode = '42501';
  end if;
  select owner_id into v_owner from public.products where id = p_product_id;
  if v_owner is null then
    raise exception 'product_not_found' using errcode = 'P0002';
  end if;
  if v_owner = v_reporter then
    raise exception 'cannot_report_own_product' using errcode = '23514';
  end if;
  if exists (
    select 1 from public.user_reports
    where reporter_id = v_reporter and product_id = p_product_id
      and status in ('open', 'under_review')
  ) then
    raise exception 'report_already_open' using errcode = '23505';
  end if;
  insert into public.user_reports
    (reporter_id, reported_user_id, product_id, reason, details)
  values (v_reporter, v_owner, p_product_id, p_reason,
          nullif(trim(coalesce(p_details, '')), ''))
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.submit_user_report(uuid, text, text)
  from public, anon;
grant execute on function public.submit_user_report(uuid, text, text)
  to authenticated;

-- ---------------------------------------------------------------------
-- Dashboard reads (admin only, no contact/address columns).
-- ---------------------------------------------------------------------
create or replace function public.admin_dashboard_overview()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  return jsonb_build_object(
    'users', (select count(*) from public.profiles),
    'suspended_users', (select count(*) from public.profiles
                        where account_status = 'suspended'),
    'published_products', (select count(*) from public.products
                           where status = 'published'),
    'open_reports', (select count(*) from public.user_reports
                     where status in ('open', 'under_review')),
    'open_claims', (select count(*) from public.buyer_protection_claims
                    where status in ('open', 'under_review')),
    'orders_needing_review', (select count(*) from public.product_orders
                              where admin_review_required),
    'pending_pro_seller_requests', (select count(*) from public.pro_seller_requests
                                    where status = 'pending'),
    'pending_gender_requests', (select count(*) from public.gender_change_requests
                                where status = 'pending'),
    'pending_deletion_requests', (select count(*) from public.account_deletion_requests
                                  where status in ('pending', 'processing')),
    'settlements_on_hold', (select count(*) from public.seller_settlements
                            where status = 'on_hold'),
    'settlements_eligible', (select count(*) from public.seller_settlements
                             where status = 'eligible')
  );
end;
$$;
revoke all on function public.admin_dashboard_overview() from public, anon;
grant execute on function public.admin_dashboard_overview() to authenticated;

create or replace function public.admin_list_users(
  p_search text default null, p_limit integer default 50
) returns table (
  id uuid, display_name text, account_status text, created_at timestamptz,
  product_count bigint, is_admin boolean
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  return query
  select p.id, p.display_name, p.account_status, p.created_at,
         (select count(*) from public.products pr where pr.owner_id = p.id),
         exists (select 1 from public.admin_accounts a
                 where a.user_id = p.id and a.is_active)
  from public.profiles p
  where nullif(trim(coalesce(p_search, '')), '') is null
     or p.display_name ilike '%' || trim(p_search) || '%'
  order by p.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;
revoke all on function public.admin_list_users(text, integer) from public, anon;
grant execute on function public.admin_list_users(text, integer) to authenticated;

create or replace function public.admin_list_products(
  p_search text default null, p_limit integer default 50
) returns table (
  id uuid, title text, price numeric, status text, owner_name text,
  created_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  return query
  select pr.id, pr.title, pr.price, pr.status, p.display_name, pr.created_at
  from public.products pr
  left join public.profiles p on p.id = pr.owner_id
  where nullif(trim(coalesce(p_search, '')), '') is null
     or pr.title ilike '%' || trim(p_search) || '%'
  order by pr.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;
revoke all on function public.admin_list_products(text, integer) from public, anon;
grant execute on function public.admin_list_products(text, integer) to authenticated;

create or replace function public.admin_list_orders(
  p_only_review boolean default false, p_limit integer default 50
) returns table (
  id uuid, product_title text, buyer_name text, seller_name text,
  agreed_price numeric, status text, payment_status text,
  protection_status text, admin_review_required boolean,
  admin_review_reason text, created_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  return query
  select o.id, pr.title, b.display_name, s.display_name, o.agreed_price,
         o.status, o.payment_status, o.protection_status,
         o.admin_review_required, o.admin_review_reason, o.created_at
  from public.product_orders o
  left join public.products pr on pr.id = o.product_id
  left join public.profiles b on b.id = o.buyer_id
  left join public.profiles s on s.id = o.seller_id
  where not coalesce(p_only_review, false) or o.admin_review_required
  order by o.admin_review_required desc, o.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;
revoke all on function public.admin_list_orders(boolean, integer) from public, anon;
grant execute on function public.admin_list_orders(boolean, integer) to authenticated;

create or replace function public.admin_list_claims(
  p_limit integer default 50
) returns table (
  id uuid, reason text, description text, status text, buyer_name text,
  seller_name text, product_title text, created_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  return query
  select c.id, c.reason, c.description, c.status, b.display_name,
         s.display_name, pr.title, c.created_at
  from public.buyer_protection_claims c
  join public.product_orders o on o.id = c.order_id
  left join public.products pr on pr.id = o.product_id
  left join public.profiles b on b.id = c.buyer_id
  left join public.profiles s on s.id = c.seller_id
  order by (c.status in ('open', 'under_review')) desc, c.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;
revoke all on function public.admin_list_claims(integer) from public, anon;
grant execute on function public.admin_list_claims(integer) to authenticated;

create or replace function public.admin_list_reports(
  p_limit integer default 50
) returns table (
  id uuid, reason text, details text, status text, reporter_name text,
  reported_name text, product_title text, created_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  return query
  select r.id, r.reason, r.details, r.status, rp.display_name,
         dp.display_name, pr.title, r.created_at
  from public.user_reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.profiles dp on dp.id = r.reported_user_id
  left join public.products pr on pr.id = r.product_id
  order by (r.status in ('open', 'under_review')) desc, r.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;
revoke all on function public.admin_list_reports(integer) from public, anon;
grant execute on function public.admin_list_reports(integer) to authenticated;

create or replace function public.admin_list_deletion_requests(
  p_limit integer default 50
) returns table (
  id uuid, display_name text, status text, requested_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  return query
  select d.id, p.display_name, d.status, d.requested_at
  from public.account_deletion_requests d
  left join public.profiles p on p.id = d.user_id
  order by d.requested_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;
revoke all on function public.admin_list_deletion_requests(integer) from public, anon;
grant execute on function public.admin_list_deletion_requests(integer) to authenticated;

-- ---------------------------------------------------------------------
-- Dashboard actions (admin only, audited).
-- ---------------------------------------------------------------------
create or replace function public.admin_set_user_suspension(
  p_user_id uuid, p_suspend boolean, p_reason text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_status text;
begin
  perform public.require_kenza_admin();
  if p_user_id = (select auth.uid()) then
    raise exception 'cannot_suspend_self' using errcode = '23514';
  end if;
  if exists (select 1 from public.admin_accounts
             where user_id = p_user_id and is_active) then
    raise exception 'cannot_suspend_admin' using errcode = '23514';
  end if;
  select account_status into v_status
  from public.profiles where id = p_user_id for update;
  if v_status is null then
    raise exception 'user_not_found' using errcode = 'P0002';
  end if;
  if p_suspend then
    if nullif(trim(coalesce(p_reason, '')), '') is null then
      raise exception 'suspension_reason_required' using errcode = '22023';
    end if;
    if v_status not in ('active', 'frozen') then
      raise exception 'account_cannot_be_suspended' using errcode = '23514';
    end if;
    update public.profiles
       set account_status = 'suspended', suspended_at = now(),
           suspension_reason = trim(p_reason)
     where id = p_user_id;
    update public.products
       set status = 'archived', frozen_by_account = true
     where owner_id = p_user_id and status = 'published';
    update public.device_tokens
       set is_active = false, updated_at = now()
     where user_id = p_user_id;
    perform public.log_admin_action(
      'suspend_user', 'profile', p_user_id::text, p_reason);
  else
    if v_status <> 'suspended' then
      raise exception 'account_not_suspended' using errcode = '23514';
    end if;
    update public.profiles
       set account_status = 'active', suspended_at = null,
           suspension_reason = null, frozen_at = null
     where id = p_user_id;
    update public.products
       set status = 'published', frozen_by_account = false
     where owner_id = p_user_id and frozen_by_account = true
       and status = 'archived';
    perform public.log_admin_action(
      'reactivate_user', 'profile', p_user_id::text, p_reason);
  end if;
end;
$$;
revoke all on function public.admin_set_user_suspension(uuid, boolean, text)
  from public, anon;
grant execute on function public.admin_set_user_suspension(uuid, boolean, text)
  to authenticated;

create or replace function public.admin_set_product_status(
  p_product_id uuid, p_status text, p_reason text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_owner uuid; v_owner_status text;
begin
  perform public.require_kenza_admin();
  if p_status not in ('published', 'archived') then
    raise exception 'invalid_product_status' using errcode = '22023';
  end if;
  if p_status = 'archived'
     and nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'archive_reason_required' using errcode = '22023';
  end if;
  select owner_id into v_owner
  from public.products where id = p_product_id for update;
  if v_owner is null then
    raise exception 'product_not_found' using errcode = 'P0002';
  end if;
  if p_status = 'published' then
    select account_status into v_owner_status
    from public.profiles where id = v_owner;
    if v_owner_status <> 'active' then
      raise exception 'owner_not_active' using errcode = '23514';
    end if;
  end if;
  update public.products
     set status = p_status,
         frozen_by_account = case when p_status = 'published'
                                  then false else frozen_by_account end
   where id = p_product_id;
  perform public.log_admin_action(
    case when p_status = 'archived' then 'archive_product'
         else 'republish_product' end,
    'product', p_product_id::text, p_reason);
end;
$$;
revoke all on function public.admin_set_product_status(uuid, text, text)
  from public, anon;
grant execute on function public.admin_set_product_status(uuid, text, text)
  to authenticated;

create or replace function public.admin_clear_order_review(
  p_order_id uuid, p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  update public.product_orders
     set admin_review_required = false, updated_at = now()
   where id = p_order_id and admin_review_required;
  if not found then
    raise exception 'order_not_awaiting_review' using errcode = '23514';
  end if;
  perform public.log_admin_action(
    'clear_order_review', 'product_order', p_order_id::text, p_note);
end;
$$;
revoke all on function public.admin_clear_order_review(uuid, text)
  from public, anon;
grant execute on function public.admin_clear_order_review(uuid, text)
  to authenticated;

create or replace function public.admin_review_report(
  p_report_id uuid, p_status text, p_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.require_kenza_admin();
  if p_status not in ('under_review', 'resolved', 'rejected') then
    raise exception 'invalid_report_status' using errcode = '22023';
  end if;
  update public.user_reports
     set status = p_status,
         resolution_note = nullif(trim(coalesce(p_note, '')), ''),
         reviewed_by = (select auth.uid()),
         reviewed_at = now()
   where id = p_report_id and status in ('open', 'under_review');
  if not found then
    raise exception 'report_not_open' using errcode = '23514';
  end if;
  perform public.log_admin_action(
    'review_report_' || p_status, 'user_report', p_report_id::text, p_note);
end;
$$;
revoke all on function public.admin_review_report(uuid, text, text)
  from public, anon;
grant execute on function public.admin_review_report(uuid, text, text)
  to authenticated;

-- Buyer-protection claim resolution was service-role only, so an admin
-- had no way to act on a claim from the app. Allow a verified admin too
-- (same state transitions), and audit the admin path.
create or replace function public.resolve_buyer_protection_claim(
  p_claim_id uuid, p_upheld boolean,
  p_return_shipping_fee_cents bigint default 0,
  p_resolution_note text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_claim public.buyer_protection_claims%rowtype;
  v_is_admin boolean := public.is_kenza_admin();
begin
  if coalesce(auth.role(), '') <> 'service_role' and not v_is_admin then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  select * into v_claim from public.buyer_protection_claims
  where id = p_claim_id for update;
  if not found then
    raise exception 'claim_not_found' using errcode = 'P0002';
  end if;
  if v_claim.status not in ('open', 'under_review') then
    raise exception 'claim_already_resolved' using errcode = '23514';
  end if;
  if p_return_shipping_fee_cents is null or p_return_shipping_fee_cents < 0 then
    raise exception 'invalid_return_shipping_fee' using errcode = '22023';
  end if;
  update public.buyer_protection_claims set
    status = case when p_upheld then 'upheld' else 'rejected' end,
    seller_fault_confirmed = p_upheld,
    return_shipping_fee_cents = p_return_shipping_fee_cents,
    return_shipping_payer = case when p_upheld then 'seller'
                                 else 'not_applicable' end,
    resolution_note = nullif(trim(coalesce(p_resolution_note, '')), ''),
    resolved_at = now()
  where id = p_claim_id;
  if p_upheld then
    update public.product_orders set
      protection_status = 'resolved_buyer', admin_review_required = true,
      admin_review_reason =
        'Buyer protection claim upheld; provider refund must be reviewed',
      updated_at = now()
    where id = v_claim.order_id;
    update public.seller_settlements set status = 'cancelled',
      updated_at = now()
    where order_id = v_claim.order_id and status <> 'paid';
    update public.payments set status = 'refund_required',
      last_error = 'Buyer protection claim upheld; refund action required'
    where order_id = v_claim.order_id and status = 'paid';
  else
    update public.product_orders set protection_status = 'resolved_seller',
      updated_at = now()
    where id = v_claim.order_id;
    update public.seller_settlements set status = 'eligible',
      eligible_at = coalesce(eligible_at, now()), updated_at = now()
    where order_id = v_claim.order_id and status = 'on_hold';
  end if;
  if v_is_admin then
    perform public.log_admin_action(
      case when p_upheld then 'uphold_claim' else 'reject_claim' end,
      'buyer_protection_claim', p_claim_id::text, p_resolution_note);
  end if;
end;
$$;
revoke all on function public.resolve_buyer_protection_claim(
  uuid, boolean, bigint, text) from public, anon;
grant execute on function public.resolve_buyer_protection_claim(
  uuid, boolean, bigint, text) to authenticated, service_role;
