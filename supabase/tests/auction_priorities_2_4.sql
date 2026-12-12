-- Auction priorities 2-4 backend checks. Run AFTER
-- 20261212235000_auction_priorities_2_4_backend.sql on TEST.
-- Everything runs in one transaction and rolls back: no test data,
-- notifications or audit rows survive. Needs at least two profiles
-- and one published single-item product without a live auction.
begin;
do $$
declare
  v_seller uuid;
  v_bidder uuid;
  v_admin uuid;
  v_product uuid;
  v_auction uuid;
  v_auction2 uuid;
  v_json jsonb;
  v_count integer;
  v_count2 integer;
begin
  select p.id, p.owner_id into v_product, v_seller
    from public.products p
   where p.status = 'published' and p.quantity = 1
     and not p.has_variants
     and not exists (select 1 from public.product_auctions a
                      where a.product_id = p.id
                        and a.status in ('pending_review','active'))
     and not exists (select 1 from public.product_orders o
                      where o.product_id = p.id
                        and o.status in ('pending','accepted','delivered'))
     and not exists (select 1 from public.product_offers o
                      where o.product_id = p.id
                        and o.status in ('pending','accepted'))
   limit 1;
  select id into v_bidder from public.profiles
   where id <> v_seller limit 1;
  select id into v_admin from public.profiles
   where id not in (v_seller, v_bidder) limit 1;
  if v_product is null or v_bidder is null or v_admin is null then
    raise exception 'TEST fixtures missing (product/profiles)';
  end if;
  update public.auction_settings set admin_review_required = true where id;
  insert into public.admin_accounts (user_id) values (v_admin)
  on conflict (user_id) do update set is_active = true;

  -- Permissions: reminders/audit table closed to clients.
  if has_function_privilege('authenticated',
       'public.process_auction_reminders()', 'EXECUTE')
     or has_table_privilege('authenticated',
       'public.auction_audit_log', 'SELECT') then
    raise exception 'client roles must not reach reminders/audit log';
  end if;
  if not has_function_privilege('authenticated',
       'public.get_my_auctions(text,integer)', 'EXECUTE')
     or has_function_privilege('anon',
       'public.get_my_auctions(text,integer)', 'EXECUTE') then
    raise exception 'get_my_auctions grant shape wrong';
  end if;

  -- Submit (as seller) -> pending_review + audit 'submitted'.
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_seller, 'role', 'authenticated')::text,
    true);
  v_json := public.create_product_auction(
    v_product, 100, 500, null, 1, null);
  v_auction := (v_json ->> 'id')::uuid;
  if v_json ->> 'status' <> 'pending_review'
     or (v_json ->> 'reserve_met')::boolean
     or v_json ? 'reserve_price' then
    raise exception 'submit/reserve projection wrong: %', v_json;
  end if;

  -- Admin approves -> auction_approved notification + audit row.
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text,
    true);
  v_json := public.admin_review_auction(v_auction, true, null);
  if v_json ->> 'status' <> 'active' then
    raise exception 'approve failed: %', v_json;
  end if;
  if not exists (select 1 from public.notifications
                  where user_id = v_seller and type = 'auction_approved'
                    and data ->> 'auction_id' = v_auction::text) then
    raise exception 'auction_approved notification missing';
  end if;
  v_json := public.admin_list_auction_audit(v_auction, 10);
  if jsonb_array_length(v_json) < 2
     or v_json::text like '%reserve_price%'
     or v_json::text not like '%approved%' then
    raise exception 'audit log wrong: %', v_json;
  end if;
  v_json := public.admin_auction_stats();
  if (v_json ->> 'active')::integer < 1 then
    raise exception 'admin stats wrong: %', v_json;
  end if;

  -- Bidder watches + bids above reserve: reserve_met boolean only.
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_bidder, 'role', 'authenticated')::text,
    true);
  perform public.set_auction_watch(v_auction, true);
  v_json := public.place_auction_bid(v_auction, 600);
  if not (v_json ->> 'reserve_met')::boolean
     or (v_json ->> 'min_next_bid')::numeric <> 110
     or (v_json ->> 'watchers_count')::integer <> 1
     or (v_json ->> 'unique_bidders_count')::integer <> 1
     or v_json ? 'reserve_price' or v_json ? 'current_max_bid' then
    raise exception 'bid projection wrong: %', v_json;
  end if;

  -- My auctions: bidding + watching sections see it; seller stats.
  v_json := public.get_my_auctions('bidding', 10);
  if jsonb_array_length(v_json) < 1
     or v_json::text not like '%' || v_auction::text || '%' then
    raise exception 'get_my_auctions(bidding) wrong: %', v_json;
  end if;
  v_json := public.get_my_auctions('watching', 10);
  if v_json::text not like '%' || v_auction::text || '%' then
    raise exception 'get_my_auctions(watching) wrong: %', v_json;
  end if;
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_seller, 'role', 'authenticated')::text,
    true);
  v_json := public.get_seller_auction_stats();
  if (v_json ->> 'active')::integer < 1
     or (v_json ->> 'total_bids')::integer < 1 then
    raise exception 'seller stats wrong: %', v_json;
  end if;
  v_json := public.get_my_auctions('selling', 10);
  if v_json::text not like '%' || v_auction::text || '%' then
    raise exception 'get_my_auctions(selling) wrong: %', v_json;
  end if;

  -- Ending-soon reminders: shrink the window, run twice, second
  -- run must insert nothing for this auction (idempotent).
  update public.product_auctions
     set ends_at = now() + interval '30 minutes' where id = v_auction;
  v_count := public.process_auction_reminders();
  if v_count < 2 then
    raise exception 'ending-soon reminders not sent (%)', v_count;
  end if;
  select count(*) into v_count from public.notifications
   where type = 'auction_ending_soon'
     and data ->> 'auction_id' = v_auction::text;
  perform public.process_auction_reminders();
  select count(*) into v_count2 from public.notifications
   where type = 'auction_ending_soon'
     and data ->> 'auction_id' = v_auction::text;
  if v_count < 2 or v_count <> v_count2 then
    raise exception 'ending-soon not idempotent (% -> %)',
      v_count, v_count2;
  end if;

  -- Finalize as system -> winner + order; payment-deadline
  -- reminder fires inside 6h and is idempotent.
  update public.product_auctions
     set starts_at = now() - interval '2 days',
         ends_at = now() - interval '1 minute' where id = v_auction;
  perform set_config('request.jwt.claims', '', true);
  perform public.finalize_auction(v_auction);
  if not exists (select 1 from public.product_auctions
                  where id = v_auction and status = 'ended_won'
                    and winner_id = v_bidder and order_id is not null) then
    raise exception 'finalize/winner order wrong';
  end if;
  update public.product_orders
     set payment_due_at = now() + interval '3 hours',
         hold_expires_at = now() + interval '3 hours'
   where source_auction_id = v_auction;
  v_count := public.process_auction_reminders();
  if not exists (select 1 from public.notifications
                  where user_id = v_bidder
                    and type = 'auction_payment_deadline'
                    and data ->> 'auction_id' = v_auction::text) then
    raise exception 'payment-deadline reminder missing';
  end if;
  perform public.process_auction_reminders();
  select count(*) into v_count from public.notifications
   where type = 'auction_payment_deadline'
     and data ->> 'auction_id' = v_auction::text;
  if v_count <> 1 then
    raise exception 'payment-deadline not idempotent (%)', v_count;
  end if;

  -- Won/history sections for the bidder.
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_bidder, 'role', 'authenticated')::text,
    true);
  v_json := public.get_my_auctions('won', 10);
  if v_json::text not like '%' || v_auction::text || '%'
     or (v_json -> 0 ->> 'payment_due_at') is null then
    raise exception 'get_my_auctions(won) wrong: %', v_json;
  end if;
  v_json := public.get_my_auctions('history', 10);
  if v_json::text not like '%' || v_auction::text || '%' then
    raise exception 'get_my_auctions(history) wrong: %', v_json;
  end if;

  -- Reject path: second submission on another product, admin
  -- rejects with reason -> auction_rejected + audit + review_note
  -- visible to seller only.
  select p.id into v_product
    from public.products p
   where p.owner_id = v_seller and p.status = 'published'
     and p.quantity = 1 and not p.has_variants
     and not exists (select 1 from public.product_auctions a
                      where a.product_id = p.id
                        and a.status in ('pending_review','active'))
     and not exists (select 1 from public.product_orders o
                      where o.product_id = p.id
                        and o.status in ('pending','accepted','delivered'))
     and not exists (select 1 from public.product_offers o
                      where o.product_id = p.id
                        and o.status in ('pending','accepted'))
   limit 1;
  if v_product is not null then
    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', v_seller, 'role', 'authenticated')::text,
      true);
    v_json := public.create_product_auction(v_product, 50, null, null, 3, null);
    v_auction2 := (v_json ->> 'id')::uuid;
    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text,
      true);
    perform public.admin_review_auction(
      v_auction2, false, 'مش مناسب للمزاد دلوقتي');
    if not exists (select 1 from public.notifications
                    where user_id = v_seller and type = 'auction_rejected'
                      and data ->> 'auction_id' = v_auction2::text)
       or not exists (select 1 from public.auction_audit_log
                       where auction_id = v_auction2
                         and action = 'rejected'
                         and note is not null) then
      raise exception 'reject notification/audit missing';
    end if;
    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', v_seller, 'role', 'authenticated')::text,
      true);
    v_json := public.get_product_auction(v_product);
    if (v_json ->> 'review_note') is null then
      raise exception 'seller must see rejection reason: %', v_json;
    end if;
  end if;

  raise notice 'PASS: auction priorities 2-4 backend';
end;
$$;
rollback;
