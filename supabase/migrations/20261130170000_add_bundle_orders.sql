-- ============================================================================
-- DRAFT v5 — مسودة للمراجعة فقط. لم تُطبَّق على أي قاعدة بيانات.
-- DRAFT v5 — FOR REVIEW ONLY. DO NOT APPLY AS-IS.
--
-- v5 vs v4: COMMENT-ONLY corrections (no SQL logic changed).
-- محمد's v4 review (2026-11-30) confirmed both v4 fixes correct and
-- asked for two wording corrections in the in-file checklist only:
--   (1) item 20 said "exactly one reminder per cron run" — wrong:
--       a pending bundle gets ONE reminder for the whole life of the
--       order (reminder_sent_at stays set after a successful send;
--       later cron runs send nothing new).
--   (2) item 19 (updated_at) now notes that each step must run in its
--       own transaction, because now() is constant within one
--       transaction. No other line changed vs v4.
-- v4 -> v5 changelog: ~/workspace/your_files/kanza-bundles-review-v5-changes.md
--
-- Feature: bundles (باندل) — one order, multiple products, one seller.
-- Suggested migration filename (timestamp convention):
--   20261130170000_add_bundle_orders.sql
--
-- Design doc: ~/workspace/your_files/kanza-bundles-design.md
-- Review findings: ~/workspace/your_files/kanza-bundles-review-v2-findings.md
-- v3 -> v4 changelog: ~/workspace/your_files/kanza-bundles-review-v4-changes.md
-- v2 -> v3 changelog: ~/workspace/your_files/kanza-bundles-review-v3-changes.md
--
-- *** DECISION POINT FOR محمد — NOT SETTLED ***
-- Expiry notifications now use the EXISTING type 'order_expired'
-- (already in notifications_type_check; the app already renders it
-- with the delivery icon + expiry title), and 'bundle_order_reminder'
-- is kept for the 6-hour reminder ONLY. If you prefer a separate
-- bundle-expiry type instead, say so in the review and v3 will be
-- adjusted — nothing here is final until you confirm it.
--
-- What changed vs v3 (محمد's static review of the full 1261-line PDF,
-- 2026-11-30 — all 4 v3 fixes confirmed correct, 2 new issues fixed here):
--   1. updated_at incomplete (medium): the status-transition trigger
--      only fired on UPDATE OF status, so it never bumped updated_at
--      for postponement requests/responses or for reminder_sent_at.
--      The trigger now fires on EVERY update of bundle_orders and
--      sets new.updated_at := now() unconditionally at the top;
--      the status-transition logic stays conditional on the status
--      actually changing. No second trigger was added.
--   2. Reminder race (medium): the cron read reminder-due orders
--      first, then sent the notification — an order accepted or
--      cancelled in between could receive a stale reminder.
--      Claim-then-notify now: each candidate is first claimed with
--      a guarded UPDATE ... SET reminder_sent_at = now() WHERE
--      status='pending' AND expires_at in the 6h window AND
--      reminder_sent_at IS NULL ... RETURNING id; the notification
--      is sent ONLY if the claim returned the row. On send failure
--      the claim is reset to NULL so the next cron run retries.
--
-- What changed vs v2 (kept from v3 — 14 fixes confirmed correct in
-- محمد's review, 4 issues fixed in v3, see the v3 changelog):
--   1. Expiry race (TOP): process_pending_bundle_orders() no longer
--      reads rows then UPDATEs by id. Each expiry path is now ONE
--      guarded UPDATE ... RETURNING (status + deadline inside the
--      statement), so a seller who accepts — or marks delivered —
--      between the read and the UPDATE can no longer be flipped to
--      'expired'. Notifications go ONLY to the rows RETURNING yields.
--      Reminder sends are failure-tolerant (per-row exception block):
--      a reminder failure can never abort the expiry work, and
--      reminder_sent_at is set only when the insert succeeded.
--      ALSO FIXED while rewriting: v2 called create_user_notification
--      with the arguments in the WRONG ORDER (title in the type
--      position, type in the body position) — the Arabic title would
--      have violated notifications_type_check and aborted the whole
--      run on the first reminder. All three calls now follow the
--      live signature (user_id, type, title, body, data, event_key).
--   2. Lock order (TOP): the accept trigger ordered lines by
--      created_at — but every line of one bundle is inserted in a
--      single transaction and now() is the transaction start, so all
--      lines share one created_at value and the order was effectively
--      arbitrary. Accept AND restore now order lines explicitly by
--      (product_id, variant_id NULLS LAST) — the same canonical order
--      the creation RPC already sorts lines into (made explicit there
--      too). One lock order on all three paths.
--   3. Duplicate product in bundle lines (TOP): three layers —
--      (a) the creation RPC rejects duplicate (product_id,
--      variant_id) pairs, NULL variant counting as a value;
--      (b) quantities are aggregated per (product_id, variant_id)
--      BEFORE the stock check and the 99-piece total;
--      (c) the plain UNIQUE(bundle_order_id, product_id, variant_id)
--      is replaced by an expression unique index with
--      COALESCE(variant_id, zero-UUID), so NULLs compare equal at
--      the DB level (version-safe; does NOT rely on NULLS NOT
--      DISTINCT, PG15+ only).
--   4. Expiry notification type: pending expiry and accepted-hold
--      expiry now notify with 'order_expired' (see DECISION POINT
--      above); 'bundle_order_reminder' is reminder-only. The
--      accepted-hold expiry now notifies the buyer (v2 sent nothing
--      there); the seller-side notice for it still awaits the
--      bundle-activity notification trigger (out of scope).
--
-- What this file does NOT do (unchanged from v1/v2):
--   - Does NOT touch product_orders, product_offers, or any live trigger.
--   - No payment columns, no shipping-fee columns (future decisions).
--   - No edge-function code (create-delivery-bundle-order is separate work).
--   - No bundle-activity notification trigger (follow-up on the
--     notify_order_activity pattern). Note: the BUYER is notified on
--     accepted-hold expiry (order_expired, see fix 4 in v3); only
--     the SELLER-side notice for hold expiry still awaits that
--     trigger — record it in the launch plan, do not assume both
--     parties are covered.
--
-- Idempotency: tables/indexes use IF NOT EXISTS; policies/triggers are
-- dropped-then-created; functions use CREATE OR REPLACE. Constraints live
-- inside CREATE TABLE (first apply). Test on the test project FIRST.
-- ============================================================================

-- ============================================================================
-- 1. seller_bundle_tiers — شرائح خصم البائع حسب عدد القطع
-- ============================================================================
create table if not exists public.seller_bundle_tiers (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references auth.users(id) on delete cascade,
  -- Upper bound 99: every tier must be reachable within the 99-piece cap.
  min_items integer not null check (min_items >= 2 and min_items <= 99),
  discount_percent numeric(5,2) not null
    check (discount_percent > 0 and discount_percent <= 50),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint seller_bundle_tiers_unique_threshold unique (seller_id, min_items)
);

create index if not exists seller_bundle_tiers_seller_active_idx
  on public.seller_bundle_tiers (seller_id, min_items) where is_active;

alter table public.seller_bundle_tiers enable row level security;

-- Buyers must see a seller's active tiers (product page / seller profile).
drop policy if exists "Anyone can read active bundle tiers"
  on public.seller_bundle_tiers;
create policy "Anyone can read active bundle tiers"
  on public.seller_bundle_tiers for select to authenticated
  using (is_active = true or seller_id = (select auth.uid()));

-- A seller manages only their own tiers.
drop policy if exists "Seller manages own bundle tiers"
  on public.seller_bundle_tiers;
create policy "Seller manages own bundle tiers"
  on public.seller_bundle_tiers for all to authenticated
  using (seller_id = (select auth.uid()))
  with check (seller_id = (select auth.uid()));

revoke all on public.seller_bundle_tiers from public, anon, authenticated;
grant select, insert, update, delete on public.seller_bundle_tiers to authenticated;

-- Max 5 ACTIVE tiers per seller, enforced in the database (not app-only).
-- The advisory lock serializes tier changes per seller so two concurrent
-- inserts cannot both pass the count check.
create or replace function public.enforce_seller_bundle_tier_limit()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_active integer;
begin
  if new.is_active then
    perform pg_advisory_xact_lock(
      hashtextextended('bundle-tier:' || new.seller_id::text, 0)
    );
    select count(*) into v_active
    from public.seller_bundle_tiers
    where seller_id = new.seller_id
      and is_active
      and id is distinct from new.id;
    if v_active >= 5 then
      raise exception 'A seller can have at most 5 active bundle tiers'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_enforce_seller_bundle_tier_limit
  on public.seller_bundle_tiers;
create trigger trg_enforce_seller_bundle_tier_limit
before insert or update of is_active on public.seller_bundle_tiers
for each row execute function public.enforce_seller_bundle_tier_limit();

revoke all on function public.enforce_seller_bundle_tier_limit()
  from public, anon, authenticated;

-- ============================================================================
-- 2. bundle_orders — رأس طلب الباندل (مرآة product_orders)
-- ============================================================================
create table if not exists public.bundle_orders (
  id uuid primary key default gen_random_uuid(),
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  status text not null default 'pending'
    check (status in ('pending','accepted','rejected','cancelled','completed','expired','delivered')),
  -- Money snapshot, all server-derived (never trusted from the client).
  subtotal numeric(12,2) not null check (subtotal > 0),
  discount_percent numeric(5,2) not null default 0
    check (discount_percent >= 0 and discount_percent <= 50),
  discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  total_price numeric(12,2) not null check (total_price > 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  -- Piece count drives the tier: sum of quantities across lines.
  total_pieces integer not null check (total_pieces >= 2 and total_pieces <= 99),
  -- Delivery snapshot (mirrors product_orders, CURRENT form).
  delivery_service_area_id uuid references public.service_areas(id),
  delivery_address text,
  delivery_landmark text,
  delivery_latitude double precision,
  delivery_longitude double precision,
  delivery_road_distance_km numeric(7,2),
  -- Lifecycle columns (mirrors product_orders).
  expires_at timestamptz,
  reminder_sent_at timestamptz,
  hold_expires_at timestamptz,
  postponement_requested_at timestamptz,
  postponement_requested_until timestamptz,
  postponement_extension_count integer not null default 0,
  stock_restored_at timestamptz,
  cancellation_reason text,
  cancellation_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint bundle_orders_distinct_parties check (buyer_id <> seller_id),
  constraint bundle_orders_totals_check
    check (total_price = subtotal - discount_amount
           and discount_amount >= 0 and discount_amount <= subtotal),
  -- NOTE: explicit IS NOT NULL is required. A CHECK passes on NULL, so
  -- the old form (without IS NOT NULL) allowed a set area id with a
  -- NULL address. This is the CURRENT product_orders form
  -- (20261129003231), not the 20261129003018 form v1 copied.
  constraint bundle_orders_delivery_snapshot_check check (
    (delivery_service_area_id is null and delivery_address is null
     and delivery_latitude is null and delivery_longitude is null
     and delivery_road_distance_km is null)
    or (delivery_service_area_id is not null
     and delivery_address is not null
     and char_length(btrim(delivery_address)) between 5 and 500
     and delivery_latitude is not null
     and delivery_latitude between -90 and 90
     and delivery_longitude is not null
     and delivery_longitude between -180 and 180
     and delivery_road_distance_km is not null
     and delivery_road_distance_km > 0)
  )
);

create index if not exists bundle_orders_buyer_created_idx
  on public.bundle_orders (buyer_id, created_at desc);
create index if not exists bundle_orders_seller_created_idx
  on public.bundle_orders (seller_id, created_at desc);
create index if not exists bundle_orders_accepted_hold_expiry_idx
  on public.bundle_orders (hold_expires_at) where status = 'accepted';

alter table public.bundle_orders enable row level security;

drop policy if exists "Bundle order participants can read their bundle orders"
  on public.bundle_orders;
create policy "Bundle order participants can read their bundle orders"
  on public.bundle_orders for select to authenticated
  using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

-- NOTE: no INSERT policy/grant for clients. Bundle creation is RPC-only:
-- the edge function calls create_delivery_bundle_order as service_role.
--
-- Status changes: per-transition actor policies mirroring the CURRENT
-- single-order policies (20261109220353 + 20261126163651). The v1
-- policy ("participants can update status", any transition) was copied
-- from the 2026-11-09 base migration that was superseded the same day.
--   pending -> cancelled : buyer only (direct update)
--   delivered -> completed : buyer only (direct update)
--   pending -> accepted/rejected, accepted -> delivered : seller only
--   accepted -> cancelled : NO direct-update policy for either party;
--     it must go through cancel_accepted_bundle_order (reason rules).
--   expired : NO policy allows it; system only (cron SECURITY DEFINER).
drop policy if exists "Buyer can cancel pending bundle order"
  on public.bundle_orders;
create policy "Buyer can cancel pending bundle order"
  on public.bundle_orders for update to authenticated
  using ((select auth.uid()) = buyer_id and status = 'pending')
  with check ((select auth.uid()) = buyer_id and status = 'cancelled');

drop policy if exists "Buyer can complete delivered bundle order"
  on public.bundle_orders;
create policy "Buyer can complete delivered bundle order"
  on public.bundle_orders for update to authenticated
  using ((select auth.uid()) = buyer_id and status = 'delivered')
  with check ((select auth.uid()) = buyer_id and status = 'completed');

drop policy if exists "Seller can respond to pending or accepted bundle order"
  on public.bundle_orders;
create policy "Seller can respond to pending or accepted bundle order"
  on public.bundle_orders for update to authenticated
  using ((select auth.uid()) = seller_id and status in ('pending', 'accepted'))
  with check ((select auth.uid()) = seller_id
              and status in ('accepted', 'rejected', 'delivered'));

revoke all on public.bundle_orders from public, anon, authenticated;
revoke delete, truncate on public.bundle_orders from authenticated;
grant select on public.bundle_orders to authenticated;
-- status only (as in the single-order system since 20261126162843):
-- clients cannot write totals, parties, or cancellation columns.
grant update (status) on public.bundle_orders to authenticated;

-- Delivery must be verified (ORS route) before a bundle order exists.
-- Mirrors require_verified_delivery_snapshot (20261129003231); the
-- creation RPC sets the flag, exactly like create_delivery_product_order.
create or replace function public.require_verified_bundle_delivery_snapshot()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if current_setting('kenza.delivery_verified', true) is distinct from 'true' then
    raise exception 'Delivery coverage must be verified by Kenza before creating a bundle order'
      using errcode = '42501';
  end if;
  if new.delivery_service_area_id is null or new.delivery_address is null
     or new.delivery_latitude is null or new.delivery_longitude is null
     or new.delivery_road_distance_km is null then
    raise exception 'Delivery address and verified route are required'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

drop trigger if exists a_require_verified_bundle_delivery_snapshot
  on public.bundle_orders;
create trigger a_require_verified_bundle_delivery_snapshot
before insert on public.bundle_orders
for each row execute function public.require_verified_bundle_delivery_snapshot();

revoke all on function public.require_verified_bundle_delivery_snapshot()
  from public, anon, authenticated;

-- ============================================================================
-- 3. bundle_order_items — سطور الباندل (لقطة السعر لكل سطر)
-- ============================================================================
create table if not exists public.bundle_order_items (
  id uuid primary key default gen_random_uuid(),
  bundle_order_id uuid not null
    references public.bundle_orders(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete restrict,
  variant_id uuid references public.product_variants(id) on delete restrict,
  quantity integer not null default 1 check (quantity >= 1 and quantity <= 99),
  unit_price numeric(12,2) not null check (unit_price > 0),
  line_total numeric(12,2) generated always as
    (quantity::numeric(12,2) * unit_price) stored,
  created_at timestamptz not null default now()
  -- NOTE: no plain UNIQUE here on purpose (v3). A traditional UNIQUE
  -- treats NULL variant_id values as distinct, so two non-variant
  -- lines for the same product would pass. The enforcing index is
  -- bundle_order_items_unique_line_idx below (COALESCE to the zero
  -- UUID), which treats NULLs as equal. See fix 3 in the header.
);

-- One (product, variant) per bundle, NULL variant counting as a value.
-- COALESCE maps NULL variant_id to the zero UUID so duplicate
-- non-variant lines violate the index. (Postgres 15+ NULLS NOT
-- DISTINCT would also work, but this form is version-safe.)
-- Guard: if v2 was ever applied on this database, drop its plain
-- UNIQUE constraint first (it is superseded by this index).
alter table public.bundle_order_items
  drop constraint if exists bundle_order_items_unique_line;
create unique index if not exists bundle_order_items_unique_line_idx
  on public.bundle_order_items (
    bundle_order_id, product_id,
    coalesce(variant_id, '00000000-0000-0000-0000-000000000000'::uuid)
  );

create index if not exists bundle_order_items_order_idx
  on public.bundle_order_items (bundle_order_id, created_at);
create index if not exists bundle_order_items_product_idx
  on public.bundle_order_items (product_id);

alter table public.bundle_order_items enable row level security;

-- Readable by either party of the parent order (no join needed in the
-- app; the policy mirrors the parent order's participant check).
drop policy if exists "Bundle order participants can read bundle lines"
  on public.bundle_order_items;
create policy "Bundle order participants can read bundle lines"
  on public.bundle_order_items for select to authenticated
  using (exists (select 1 from public.bundle_orders b
                 where b.id = bundle_order_id
                   and ((select auth.uid()) = b.buyer_id
                        or (select auth.uid()) = b.seller_id)));

revoke all on public.bundle_order_items from public, anon, authenticated;
grant select on public.bundle_order_items to authenticated;
-- No INSERT/UPDATE/DELETE grant for clients: lines are written only by
-- create_delivery_bundle_order (service_role) at creation time.

-- Bundle lines are immutable after creation: no UPDATE/DELETE policy
-- and no grant above, PLUS a guard trigger so even a privileged caller
-- cannot rewrite a line after the order exists.
create or replace function public.prevent_bundle_item_changes()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  raise exception 'Bundle order lines are immutable after creation'
    using errcode = '42501';
  return null;
end;
$function$;

drop trigger if exists trg_prevent_bundle_item_changes
  on public.bundle_order_items;
create trigger trg_prevent_bundle_item_changes
before update or delete on public.bundle_order_items
for each row execute function public.prevent_bundle_item_changes();

revoke all on function public.prevent_bundle_item_changes()
  from public, anon, authenticated;

-- ============================================================================
-- 4. bundle_orders expiry (48h pending) — محو سطر منتهي
-- ============================================================================
create or replace function public.set_bundle_order_expiry()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.status = 'pending' and new.expires_at is null then
    new.expires_at := now() + interval '48 hours';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_set_bundle_order_expiry
  on public.bundle_orders;
create trigger trg_set_bundle_order_expiry
before insert or update on public.bundle_orders
for each row execute function public.set_bundle_order_expiry();

revoke all on function public.set_bundle_order_expiry()
  from public, anon, authenticated;

-- ============================================================================
-- 5. bundle_orders status transitions — التريجر الرئيسي
-- ============================================================================
create or replace function public.validate_bundle_order_status_transition()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_line record;
  v_rows integer;
  v_subtotal numeric(12,2);
  v_pieces integer;
begin
  -- updated_at is maintained on EVERY update of bundle_orders, not
  -- only on status changes: postponement requests/responses and the
  -- reminder_sent_at claim change order data without touching status.
  -- The status-transition logic below stays conditional on the status
  -- actually changing. (v4: the trigger used to fire on UPDATE OF
  -- status only, so those updates left updated_at stale.)
  new.updated_at := now();

  if new.status is distinct from old.status then
    -- (a) Allowed transitions (same 7-state machine as product_orders).
    if not ((old.status = 'pending' and new.status in ('accepted','rejected','cancelled','expired'))
      or (old.status = 'accepted' and new.status in ('cancelled','expired','delivered'))
      or (old.status = 'delivered' and new.status = 'completed')) then
      raise exception 'Invalid bundle-order status transition: % -> %',
        old.status, new.status using errcode = '23514';
    end if;

    -- (b) Actor checks (server-side, second layer under the
    -- per-transition RLS policies). Only the party that may perform a
    -- transition can perform it, even through a SECURITY DEFINER
    -- caller. 'expired' has no actor check on purpose: the cron caller
    -- has no auth.uid(), and no client policy can reach 'expired'.
    if new.status in ('accepted', 'rejected') then
      if (select auth.uid()) is distinct from old.seller_id then
        raise exception 'Only the seller can accept or reject a bundle order'
          using errcode = '42501';
      end if;
    elsif old.status = 'pending' and new.status = 'cancelled' then
      if (select auth.uid()) is distinct from old.buyer_id then
        raise exception 'Only the buyer can cancel a pending bundle order'
          using errcode = '42501';
      end if;
    elsif old.status = 'accepted' and new.status = 'delivered' then
      if (select auth.uid()) is distinct from old.seller_id then
        raise exception 'Only the seller can mark a bundle order as delivered'
          using errcode = '42501';
      end if;
    elsif old.status = 'delivered' and new.status = 'completed' then
      if (select auth.uid()) is distinct from old.buyer_id then
        raise exception 'Only the buyer can confirm receipt of a bundle order'
          using errcode = '42501';
      end if;
    elsif old.status = 'accepted' and new.status = 'cancelled' then
      if (select auth.uid()) is distinct from old.buyer_id
         and (select auth.uid()) is distinct from old.seller_id then
        raise exception 'Only a bundle order participant can cancel it'
          using errcode = '42501';
      end if;
      if (select auth.uid()) = old.seller_id then
        -- A direct client update cannot set these columns (the UPDATE
        -- grant is status-only), so a seller cancel is only possible
        -- through cancel_accepted_bundle_order, which sets both.
        if new.cancellation_reason is null
           or new.cancellation_reason not in ('item_damaged','item_missing','stock_error')
           or new.cancellation_note is null
           or length(btrim(new.cancellation_note)) < 8 then
          raise exception 'Seller cancellation requires a valid reason and an explanation'
            using errcode = '23514';
        end if;
      end if;
    end if;

    -- (c) ACCEPT: whole bundle only; reserve stock line by line.
    if new.status = 'accepted' then
      -- Totals must match the line snapshots (price cannot be edited).
      select coalesce(sum(line_total), 0)::numeric(12,2),
             coalesce(sum(quantity), 0)::int
        into v_subtotal, v_pieces
      from public.bundle_order_items
      where bundle_order_id = old.id;
      if v_subtotal <> old.subtotal or v_pieces <> old.total_pieces then
        raise exception 'Bundle totals do not match its lines' using errcode = '23514';
      end if;

      -- FOR UPDATE on the product row (the same lock the single-order
      -- creation trigger takes) so two competing accepts serialize
      -- and the loser fails out_of_stock instead of over-reserving.
      for v_line in
        select i.product_id, i.variant_id, i.quantity, i.unit_price,
               p.owner_id, p.price as product_price, p.status as product_status
          from public.bundle_order_items i
          join public.products p on p.id = i.product_id
         where i.bundle_order_id = old.id
         -- Canonical lock order (product_id, variant_id) — the SAME
         -- order the creation RPC sorts lines into. created_at
         -- cannot order locks: every line of one bundle is inserted
         -- in a single transaction, and now() is the transaction
         -- start, so all lines share one created_at value and the
         -- order was effectively arbitrary — a deadlock vector when
         -- two bundles sharing products accept concurrently.
         order by i.product_id, i.variant_id nulls last
           for update of p
      loop
        if v_line.owner_id <> new.seller_id then
          raise exception 'All bundle products must belong to the seller'
            using errcode = '23514';
        end if;
        if v_line.unit_price <> v_line.product_price then
          raise exception 'Bundle line price does not match the product price'
            using errcode = '23514';
        end if;
        if v_line.product_status <> 'published' then
          raise exception 'out_of_stock' using errcode = '23514';
        end if;

        if v_line.variant_id is not null then
          update public.product_variants
             set quantity = quantity - v_line.quantity
           where id = v_line.variant_id
             and product_id = v_line.product_id
             and quantity >= v_line.quantity;
          get diagnostics v_rows = row_count;
          if v_rows = 0 then
            raise exception 'out_of_stock' using errcode = '23514';
          end if;
        else
          -- Non-variant listings can hold several identical units
          -- (products.quantity, 20261128214715): decrement and archive
          -- only when the last unit is taken. The conditional UPDATE
          -- is the authoritative reservation — it fails out_of_stock
          -- if the stock moved since creation.
          update public.products
             set quantity = quantity - v_line.quantity,
                 status = case when quantity - v_line.quantity = 0
                               then 'archived' else 'published' end,
                 reserved_by_order_id = case when quantity - v_line.quantity = 0
                                             then new.id else null end
           where id = v_line.product_id
             and owner_id = new.seller_id
             and status = 'published'
             and reserved_by_order_id is null
             and quantity >= v_line.quantity;
          get diagnostics v_rows = row_count;
          if v_rows = 0 then
            raise exception 'out_of_stock' using errcode = '23514';
          end if;
        end if;
      end loop;

      -- Single hold reset for the whole bundle (covers any pending
      -- postponement request; the seller must ask again after accept).
      new.hold_expires_at := now() + interval '24 hours';
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
      new.postponement_extension_count := 0;
    elsif old.status = 'accepted' and new.status in ('cancelled', 'expired') then
      -- Stock restore, once only (stock_restored_at guard). Terminal
      -- states (cancelled/expired) cannot transition again, so a
      -- double-restore is impossible. Mirrors the current single-order
      -- restore: a line is restored only if it was reserved by THIS
      -- bundle; a non-variant product that was archived returns to
      -- 'published', one that was not reserved keeps its status.
      if old.stock_restored_at is null then
        for v_line in
          select product_id, variant_id, quantity
            from public.bundle_order_items
           where bundle_order_id = old.id
           -- Same canonical order as the accept path: the restore
           -- UPDATEs below take row locks, so two concurrent
           -- restores sharing products must lock in the same order.
           order by product_id, variant_id nulls last
        loop
          if v_line.variant_id is not null then
            update public.product_variants
               set quantity = quantity + v_line.quantity
             where id = v_line.variant_id;
          else
            update public.products
               set quantity = quantity + v_line.quantity,
                   status = case when reserved_by_order_id = old.id
                                 then 'published' else status end,
                   reserved_by_order_id = case when reserved_by_order_id = old.id
                                               then null else reserved_by_order_id end
             where id = v_line.product_id
               and (reserved_by_order_id = old.id
                    or (status = 'published' and reserved_by_order_id is null));
          end if;
        end loop;
        new.stock_restored_at := now();
      end if;
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
    elsif old.status = 'accepted' and new.status = 'delivered' then
      -- The bundle is shipped: release the reservation pointer so a
      -- later restore (should it ever run) cannot touch it.
      update public.products
         set reserved_by_order_id = null
       where reserved_by_order_id = old.id
         and id in (select product_id from public.bundle_order_items
                     where bundle_order_id = old.id and variant_id is null);
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_validate_bundle_order_status_transition
  on public.bundle_orders;
-- BEFORE UPDATE (all columns, NOT "UPDATE OF status"): the trigger
-- now maintains updated_at on every update — postponement and
-- reminder updates do not change status, and the old OF-status
-- restriction left updated_at stale for them. The status-transition
-- logic inside stays conditional on the status actually changing.
create trigger trg_validate_bundle_order_status_transition
before update on public.bundle_orders
for each row execute function public.validate_bundle_order_status_transition();

revoke all on function public.validate_bundle_order_status_transition()
  from public, anon, authenticated;

-- ============================================================================
-- 6. process_pending_bundle_orders() — كرون انتهاء الصلاحية
-- ============================================================================
-- The reminder type 'bundle_order_reminder' must exist BEFORE this
-- function runs: the notifications CHECK allows only the 12 live types,
-- so a reminder insert would otherwise abort the whole run (the v1
-- draft never added its type). The extension is additive — every live
-- type is preserved verbatim. Expiry notifications do NOT need a new
-- type: they use the existing 'order_expired' (see fix 4 in the
-- header); only the 6-hour reminder uses 'bundle_order_reminder'.
alter table public.notifications drop constraint if exists notifications_type_check;
alter table public.notifications add constraint notifications_type_check check (type = any (array[
  'new_message','new_offer','offer_accepted','offer_rejected',
  'new_order','order_accepted','order_rejected','order_updated',
  'order_reminder','order_expired','order_delivered','order_completed',
  'bundle_order_reminder'
]::text[]));

create or replace function public.process_pending_bundle_orders()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_rows integer := 0;
  v_row record;
  v_claimed_id uuid;
begin
  -- (a) Reminder 6h before a pending bundle expires.
  -- Claim-then-notify (v4): the SELECT below only finds candidates.
  -- Each candidate is FIRST claimed with a guarded UPDATE that sets
  -- reminder_sent_at ONLY if the order is STILL pending and STILL
  -- inside the reminder window. A seller who accepts (or a cancel)
  -- between the SELECT and the claim makes the row miss the WHERE
  -- clause, so no stale reminder is ever sent. The claim also
  -- serializes overlapping cron runs: a second run finds
  -- reminder_sent_at already set and skips the row.
  -- Failure-tolerant by design: each reminder send runs in its own
  -- subtransaction, so a notification failure (bad type, missing
  -- function, transient error) can never abort the expiry work
  -- below. On failure the claim is reset to NULL, so the reminder
  -- is retried on the next cron run instead of being silently lost.
  for v_row in
    select id, buyer_id, seller_id, expires_at
      from public.bundle_orders
     where status = 'pending'
       and expires_at <= now() + interval '6 hours'
       and expires_at > now()
       and reminder_sent_at is null
  loop
    -- Claim the reminder: succeeds only while the order is still
    -- pending and still inside the 6h window. (RETURNING INTO sets
    -- v_claimed_id to NULL when no row matches; it is also reset
    -- explicitly first, so a stale value can never leak across
    -- loop iterations.)
    v_claimed_id := null;
    update public.bundle_orders
       set reminder_sent_at = now()
     where id = v_row.id
       and status = 'pending'
       and expires_at > now()
       and expires_at <= now() + interval '6 hours'
       and reminder_sent_at is null
    returning id into v_claimed_id;
    if v_claimed_id is null then
      -- Order left pending (accepted / cancelled / expired) after
      -- the candidate SELECT — no reminder for it.
      continue;
    end if;

    begin
      perform public.create_user_notification(
        v_row.buyer_id,
        'bundle_order_reminder',
        'تذكير بطلب الباندل',
        'تنتهي صلاحية طلب الباندل خلال 6 ساعات',
        jsonb_build_object('bundle_order_id', v_row.id),
        'bundle_order_reminder:' || v_row.id::text
      );
      v_rows := v_rows + 1;
    exception when others then
      -- Reset the claim so the next cron run retries the reminder.
      -- (The claim UPDATE is outside the subtransaction above, so
      -- the exception does NOT roll it back — the reset is explicit.)
      update public.bundle_orders
         set reminder_sent_at = null
       where id = v_row.id;
      raise warning 'bundle reminder failed for %: %', v_row.id, sqlerrm;
    end;
  end loop;

  -- (b) Expire pending bundles past their 48h deadline.
  -- Guarded UPDATE: the status + deadline conditions live INSIDE the
  -- statement, and UPDATE ... RETURNING yields only the rows the
  -- statement actually changed. A seller who accepts between the
  -- cron's read and this statement can no longer be flipped to
  -- 'expired' — the row no longer matches status='pending'.
  -- Expiry notifications go ONLY to the returned rows.
  for v_row in
    update public.bundle_orders
       set status = 'expired'
     where status = 'pending'
       and expires_at is not null
       and expires_at <= now()
    returning id, buyer_id, seller_id
  loop
    begin
      perform public.create_user_notification(
        v_row.seller_id,
        'order_expired',
        'انتهت صلاحية طلب الباندل',
        'انتهت صلاحية طلب باندل دون رد من البائع',
        jsonb_build_object('bundle_order_id', v_row.id),
        'bundle_order_expired:' || v_row.id::text
      );
    exception when others then
      raise warning 'bundle expiry notification failed for %: %', v_row.id, sqlerrm;
    end;
    v_rows := v_rows + 1;
  end loop;

  -- (c) Expire ACCEPTED bundles whose 24h hold has passed.
  -- Same guarded UPDATE ... RETURNING pattern as (b): an order the
  -- seller marks 'delivered' between the read and this statement is
  -- no longer status='accepted', so it cannot be flipped to expired.
  -- v2 sent no notification here (the bundle-activity trigger is
  -- still follow-up work); v3 notifies the buyer with the existing
  -- 'order_expired' type, so the hold lapse is visible to them.
  for v_row in
    update public.bundle_orders
       set status = 'expired'
     where status = 'accepted'
       and hold_expires_at is not null
       and hold_expires_at <= now()
    returning id, buyer_id, seller_id
  loop
    begin
      perform public.create_user_notification(
        v_row.buyer_id,
        'order_expired',
        'انتهت مهلة حجز الباندل',
        'انتهت مهلة حجز طلب الباندل المقبول وعاد المخزون متاحًا',
        jsonb_build_object('bundle_order_id', v_row.id),
        'bundle_accepted_hold_expired:' || v_row.id::text
      );
    exception when others then
      raise warning 'bundle hold-expiry notification failed for %: %', v_row.id, sqlerrm;
    end;
    v_rows := v_rows + 1;
  end loop;

  return v_rows;
end;
$function$;

-- SECURITY: revoked from PUBLIC/anon/authenticated, service_role only.
-- The live single-order expiry function has NO grants at all in the
-- repo (same flaw); v2 is stricter on purpose — a cron caller must be
-- able to run this and no client role must.
revoke all on function public.process_pending_bundle_orders()
  from public, anon, authenticated;
grant execute on function public.process_pending_bundle_orders()
  to service_role;

-- Cron job (needs pg_cron; enable it in the dashboard before creating
-- this). Mirrors kenza-process-pending-product-orders (every 15 min).
-- NOTE: the job itself is a dashboard setting — run this manually or
-- from the Supabase dashboard SQL editor, and verify the schedule on
-- the test project:
-- select cron.schedule(
--   'kenza-process-pending-bundle-orders',
--   '*/15 * * * *',
--   $$select public.process_pending_bundle_orders()$$
-- );

-- ============================================================================
-- 7. create_delivery_bundle_order() — إنشاء الباندل (RPC)
--    Called ONLY by the create-delivery-bundle-order edge function as
--    service_role, AFTER the ORS route check. Mirrors
--    create_delivery_product_order (20261129003018) and its grants.
-- ============================================================================
create or replace function public.create_delivery_bundle_order(
  p_buyer_id uuid,
  p_seller_id uuid,
  p_items jsonb,
  p_delivery_service_area_id uuid,
  p_delivery_address text,
  p_delivery_latitude double precision,
  p_delivery_longitude double precision,
  p_delivery_road_distance_km numeric(7,2)
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_items jsonb;
  v_item jsonb;
  v_product_id uuid;
  v_variant_id uuid;
  v_qty integer;
  v_price numeric(12,2);
  v_product_quantity integer;
  v_has_variants boolean;
  v_product_status text;
  v_bundle_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_discount_percent numeric(5,2) := 0;
  v_discount_amount numeric(12,2) := 0;
  v_total_price numeric(12,2);
  v_pieces integer := 0;
  v_line_count integer := 0;
begin
  -- (a) Shape validation.
  if p_buyer_id is null or p_seller_id is null then
    raise exception 'Buyer and seller are required' using errcode = '22023';
  end if;
  if p_buyer_id = p_seller_id then
    raise exception 'Buyer and seller must be different' using errcode = '23514';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'Items must be a JSON array' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) < 2 or jsonb_array_length(p_items) > 20 then
    raise exception 'A bundle needs 2 to 20 lines' using errcode = '22023';
  end if;

  -- Deterministic (product, variant) order, so concurrent bundle
  -- creations take product-row locks in the same order (no deadlock).
  -- This is the canonical lock order: the accept trigger and the
  -- restore path lock product rows in this exact order. NULL variant
  -- sorts last (Postgres ASC default, stated explicitly so the three
  -- paths can never drift apart silently).
  select jsonb_agg(elem order by elem ->> 'product_id', elem ->> 'variant_id' nulls last)
    into v_items
    from jsonb_array_elements(p_items) elem;

  -- (a2) Reject duplicate (product_id, variant_id) pairs. NULL
  -- variant_id COUNTS: two lines for the same product without a
  -- variant are the same line, and a plain UNIQUE would not catch
  -- them (Postgres treats NULLs as distinct). The expression unique
  -- index on bundle_order_items is the third layer; this is the
  -- user-facing error. (Lines with a missing product_id are excluded
  -- here — step (d) below rejects them with its own error.)
  if exists (
    select 1
      from jsonb_array_elements(v_items) elem
     where elem ->> 'product_id' is not null
     group by elem ->> 'product_id',
              coalesce(elem ->> 'variant_id', '')
    having count(*) > 1
  ) then
    raise exception 'A product (and variant) can appear only once in a bundle'
      using errcode = '23514';
  end if;

  -- (a3) Aggregate quantities per (product_id, variant_id) BEFORE any
  -- stock check and before the 99-piece total, so the checks always
  -- run on the quantity actually asked for per product. With the
  -- duplicate rejection above this is normally the identity
  -- transform; it is the second layer if a duplicate ever slips
  -- past. The rebuilt array keeps only the keys the rest of the
  -- function reads (product_id, variant_id, quantity); a missing or
  -- empty variant_id normalizes to JSON null.
  select jsonb_agg(
           jsonb_build_object(
             'product_id', product_id,
             'variant_id', variant_id,
             'quantity', total_qty
           )
           order by product_id, variant_id nulls last
         )
    into v_items
    from (
      select elem ->> 'product_id' as product_id,
             nullif(coalesce(elem ->> 'variant_id', ''), '') as variant_id,
             sum(coalesce((elem ->> 'quantity')::integer, 1)) as total_qty
        from jsonb_array_elements(v_items) elem
       group by elem ->> 'product_id',
                nullif(coalesce(elem ->> 'variant_id', ''), '')
    ) agg;

  -- (b) One advisory lock per (buyer, seller): bundles from the same
  -- buyer to the same seller serialize, as the single-order creation
  -- trigger does (its lock key is product:buyer instead).
  perform pg_advisory_xact_lock(
    hashtextextended('bundle:' || p_buyer_id::text || ':' || p_seller_id::text, 0)
  );

  -- (c) No active bundle may exist between these two parties.
  -- 'delivered' counts as active (the single-order duplicate check
  -- uses the same three states); v1 omitted it.
  if exists (select 1 from public.bundle_orders b
              where b.buyer_id = p_buyer_id
                and b.seller_id = p_seller_id
                and b.status in ('pending', 'accepted', 'delivered')) then
    raise exception 'An active bundle order already exists' using errcode = '23514';
  end if;

  -- (d) An active SINGLE order or a pending offer on any line blocks
  -- the bundle (same 409 the single-order flow returns).
  for v_item in select * from jsonb_array_elements(v_items) loop
    if v_item ->> 'product_id' is null
       or (v_item ->> 'product_id')::uuid is null then
      raise exception 'Every bundle line needs a product_id' using errcode = '22023';
    end if;
    if exists (select 1 from public.product_orders o
                where o.product_id = (v_item ->> 'product_id')::uuid
                  and o.buyer_id = p_buyer_id
                  and o.status in ('pending', 'accepted', 'delivered')) then
      raise exception 'A single order is already active for one of the products'
        using errcode = '23514';
    end if;
    if exists (select 1 from public.product_offers o
                where o.product_id = (v_item ->> 'product_id')::uuid
                  and o.buyer_id = p_buyer_id
                  and o.status = 'pending') then
      raise exception 'A pending offer already exists for one of the products'
        using errcode = '23514';
    end if;
  end loop;

  -- (e) Per-line validation + price/quantity snapshot. Prices are
  -- server-derived from products.price only: product_variants has NO
  -- price column (20261127120748), so using the product price is
  -- correct — a variant cannot have its own price.
  for v_item in select * from jsonb_array_elements(v_items) loop
    v_product_id := (v_item ->> 'product_id')::uuid;
    v_variant_id := null;
    if v_item ? 'variant_id' and v_item ->> 'variant_id' is not null
       and v_item ->> 'variant_id' <> '' then
      v_variant_id := (v_item ->> 'variant_id')::uuid;
    end if;
    v_qty := coalesce((v_item ->> 'quantity')::integer, 1);
    if v_qty < 1 or v_qty > 99 then
      raise exception 'Line quantity must be between 1 and 99' using errcode = '22023';
    end if;

    -- The product row lock is taken here (as validate_product_order_
    -- insert does); two accepts racing on the same product serialize.
    select p.price, p.quantity, p.status,
           exists (select 1 from public.product_variants pv
                    where pv.product_id = p.id)
      into v_price, v_product_quantity, v_product_status, v_has_variants
      from public.products p
     where p.id = v_product_id
       for update;
    if not found then
      raise exception 'Product not found' using errcode = '23514';
    end if;
    if v_product_status <> 'published' then
      raise exception 'out_of_stock' using errcode = '23514';
    end if;

    if v_variant_id is not null then
      -- Variant-quantity check has no row lock here — by design, as
      -- in the single-order insert trigger: the ACCEPT-time conditional
      -- UPDATE (quantity >= qty) is the authoritative reservation.
      if not exists (select 1 from public.product_variants pv
                      where pv.id = v_variant_id
                        and pv.product_id = v_product_id
                        and pv.quantity >= v_qty) then
        raise exception 'out_of_stock' using errcode = '23514';
      end if;
    else
      if v_has_variants then
        raise exception 'A variant must be selected for this product'
          using errcode = '23514';
      end if;
      -- Non-variant listings can hold several identical units:
      -- the bundle may take up to products.quantity.
      if v_qty > v_product_quantity then
        raise exception 'Requested quantity exceeds available stock'
          using errcode = '23514';
      end if;
    end if;

    v_subtotal := v_subtotal + (v_price * v_qty);
    v_pieces := v_pieces + v_qty;
    v_line_count := v_line_count + 1;
  end loop;

  -- (f) The 99-piece cap is on the SUM, not per line (v1 checked the
  -- per-line quantity only — a 20-line bundle of 99 each would have
  -- passed). Both the table CHECK and this check enforce it.
  if v_pieces > 99 then
    raise exception 'A bundle cannot exceed 99 pieces' using errcode = '22023';
  end if;

  -- (g) Tier: the highest ACTIVE tier whose min_items <= total pieces.
  -- Tier changes affect new bundles only (the values are snapshotted).
  select coalesce(max(discount_percent), 0)
    into v_discount_percent
    from public.seller_bundle_tiers
   where seller_id = p_seller_id
     and is_active
     and min_items <= v_pieces;
  v_discount_amount := round(v_subtotal * v_discount_percent / 100.0, 2);
  v_total_price := v_subtotal - v_discount_amount;

  -- (h) Insert (the delivery-verified insert trigger requires this flag;
  -- the edge function verified the ORS route before calling us).
  perform pg_catalog.set_config('kenza.delivery_verified', 'true', true);

  insert into public.bundle_orders (
    buyer_id, seller_id,
    subtotal, discount_percent, discount_amount, total_price,
    total_pieces,
    delivery_service_area_id, delivery_address,
    delivery_latitude, delivery_longitude, delivery_road_distance_km
  ) values (
    p_buyer_id, p_seller_id,
    v_subtotal, v_discount_percent, v_discount_amount, v_total_price,
    v_pieces,
    p_delivery_service_area_id, p_delivery_address,
    p_delivery_latitude, p_delivery_longitude, p_delivery_road_distance_km
  ) returning id into v_bundle_id;

  for v_item in select * from jsonb_array_elements(v_items) loop
    v_product_id := (v_item ->> 'product_id')::uuid;
    v_variant_id := null;
    if v_item ? 'variant_id' and v_item ->> 'variant_id' is not null
       and v_item ->> 'variant_id' <> '' then
      v_variant_id := (v_item ->> 'variant_id')::uuid;
    end if;
    v_qty := coalesce((v_item ->> 'quantity')::integer, 1);
    select price into v_price from public.products where id = v_product_id;
    insert into public.bundle_order_items
      (bundle_order_id, product_id, variant_id, quantity, unit_price)
    values (v_bundle_id, v_product_id, v_variant_id, v_qty, v_price);
  end loop;

  return v_bundle_id;
end;
$function$;

revoke all on function public.create_delivery_bundle_order(uuid, uuid, jsonb, uuid, text, double precision, double precision, numeric)
  from public, anon, authenticated;
grant execute on function public.create_delivery_bundle_order(uuid, uuid, jsonb, uuid, text, double precision, double precision, numeric)
  to service_role;

-- ============================================================================
-- 8. Postponement / cancel RPCs (buyer + seller)
--    Mirror the single-order RPCs (20261127184638), with their NULL bugs
--    FIXED instead of copied, and the postponement limit tied to the
--    current hold expiry (design doc §5), not to now().
-- ============================================================================
create or replace function public.request_bundle_order_postponement(
  p_bundle_order_id uuid,
  p_requested_until timestamptz
)
returns public.bundle_orders
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.bundle_orders;
begin
  -- NULL is rejected explicitly (the single-order RPC accepts a NULL
  -- deadline and then writes hold_expires_at = NULL on approval).
  if p_requested_until is null then
    raise exception 'A postponement deadline is required' using errcode = '22023';
  end if;

  select * into v_order
    from public.bundle_orders
   where id = p_bundle_order_id
     and buyer_id = (select auth.uid())
     and status = 'accepted'
     for update;
  if not found then
    raise exception 'Accepted bundle order not found' using errcode = '23514';
  end if;

  if v_order.hold_expires_at is null then
    raise exception 'The bundle order has no active hold' using errcode = '23514';
  end if;
  if v_order.postponement_extension_count >= 1 then
    raise exception 'The postponement was already used for this bundle order'
      using errcode = '23514';
  end if;
  -- The limit is hold_expires_at + 7 days (design doc §5), and the new
  -- deadline must extend the current hold. The single-order RPC checks
  -- against now() + 7 days, which gives 6 days when the hold expires
  -- in 24h — v2 follows the design doc instead.
  if p_requested_until <= v_order.hold_expires_at
     or p_requested_until > v_order.hold_expires_at + interval '7 days' then
    raise exception 'Requested deadline must extend the current hold by no more than 7 days after the hold expires'
      using errcode = '23514';
  end if;

  update public.bundle_orders
     set postponement_requested_at = now(),
         postponement_requested_until = p_requested_until
   where id = p_bundle_order_id
  returning * into v_order;
  return v_order;
end;
$function$;

create or replace function public.respond_bundle_order_postponement(
  p_bundle_order_id uuid,
  p_approve boolean
)
returns public.bundle_orders
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.bundle_orders;
begin
  -- NULL is rejected explicitly (the single-order RPC treats NULL as
  -- an implicit rejection — an ambiguous caller input).
  if p_approve is null then
    raise exception 'An explicit approve/reject decision is required'
      using errcode = '22023';
  end if;

  select * into v_order
    from public.bundle_orders
   where id = p_bundle_order_id
     and seller_id = (select auth.uid())
     and status = 'accepted'
     for update;
  if not found then
    raise exception 'Accepted bundle order not found' using errcode = '23514';
  end if;
  if v_order.postponement_requested_until is null then
    raise exception 'No postponement request is pending' using errcode = '23514';
  end if;

  if p_approve then
    update public.bundle_orders
       set hold_expires_at = postponement_requested_until,
           postponement_requested_at = null,
           postponement_requested_until = null,
           postponement_extension_count = postponement_extension_count + 1
     where id = p_bundle_order_id
    returning * into v_order;
  else
    update public.bundle_orders
       set postponement_requested_at = null,
           postponement_requested_until = null
     where id = p_bundle_order_id
    returning * into v_order;
  end if;
  return v_order;
end;
$function$;

create or replace function public.cancel_accepted_bundle_order(
  p_bundle_order_id uuid,
  p_reason text,
  p_note text default null
)
returns public.bundle_orders
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.bundle_orders;
begin
  -- NULL reason is rejected explicitly (the single-order RPC accepts a
  -- NULL reason from the buyer, and from a seller with a valid note).
  if p_reason is null then
    raise exception 'A cancellation reason is required' using errcode = '22023';
  end if;

  select * into v_order
    from public.bundle_orders
   where id = p_bundle_order_id
     and status = 'accepted'
     and ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id)
     for update;
  if not found then
    raise exception 'Accepted bundle order not found' using errcode = '23514';
  end if;

  if (select auth.uid()) = v_order.seller_id then
    if p_reason not in ('item_damaged', 'item_missing', 'stock_error') then
      raise exception 'Invalid seller cancellation reason' using errcode = '23514';
    end if;
    if p_note is null or length(btrim(p_note)) < 8 then
      raise exception 'Seller cancellation requires an explanation of at least 8 characters'
        using errcode = '23514';
    end if;
  end if;

  update public.bundle_orders
     set status = 'cancelled',
         cancellation_reason = p_reason,
         cancellation_note = p_note
   where id = p_bundle_order_id
  returning * into v_order;
  return v_order;
end;
$function$;

-- SECURITY: revoke PUBLIC first (new functions are PUBLIC-executable by
-- default), then grant to authenticated. v1 granted without revoking.
revoke all on function public.request_bundle_order_postponement(uuid, timestamptz)
  from public, anon;
revoke all on function public.respond_bundle_order_postponement(uuid, boolean)
  from public, anon;
revoke all on function public.cancel_accepted_bundle_order(uuid, text, text)
  from public, anon;
grant execute on function public.request_bundle_order_postponement(uuid, timestamptz)
  to authenticated;
grant execute on function public.respond_bundle_order_postponement(uuid, boolean)
  to authenticated;
grant execute on function public.cancel_accepted_bundle_order(uuid, text, text)
  to authenticated;

-- ============================================================================
-- Verification checklist (run on the TEST project first; never production)
-- ============================================================================
-- 1. Apply this file on kenza-hub-test (Supabase dashboard SQL editor).
-- 2. Insert two tiers for a seller (discounts 5% at 3 pieces, 10% at 5);
--    a 6th ACTIVE tier must be rejected with 'at most 5 active bundle
--    tiers'; a tier with min_items = 100 must be rejected by the CHECK.
-- 3. Create a bundle via the edge function (service_role): 2 lines,
--    qty 2 + qty 1 -> total_pieces = 3 -> 5% tier applies.
--    Direct INSERT into bundle_orders as an authenticated user must
--    FAIL (no INSERT grant / policy).
-- 4. As the BUYER, try a direct UPDATE status -> 'accepted' on the
--    pending bundle: it must FAIL (no policy + trigger actor check).
-- 5. As the SELLER, accept it: non-variant stock decrements; a product
--    with quantity 1 archives; a multi-unit product stays published
--    with the reduced quantity; hold_expires_at = now() + 24h.
-- 6. Create a second bundle from the same buyer to the same seller
--    while the first is 'delivered': it must FAIL (active check).
-- 7. Cancel the accepted bundle: stock returns to the original
--    quantities; cancelling it a second time must FAIL (terminal state).
-- 8. Try a bundle with total pieces 100 (e.g. 20 lines of qty 5):
--    it must FAIL with 'cannot exceed 99 pieces'.
-- 9. request_bundle_order_postponement with a NULL deadline must FAIL;
--    respond with a NULL decision must FAIL; cancel with a NULL reason
--    must FAIL.
-- 10. Update/delete a bundle_order_items row as any client: must FAIL.
-- 11. Wait for a pending bundle's expires_at (or test with a 1-minute
--     expiry on a throwaway row): status becomes 'expired' after the
--     cron run; an accepted bundle past hold_expires_at expires too.
-- 12. Confirm pg_cron is enabled and the
--     'kenza-process-pending-bundle-orders' job exists (dashboard).
-- 13. Confirm the notifications CHECK now includes
--     'bundle_order_reminder' and the 12 original types are unchanged.
-- 14. Race (v3): a pending bundle accepted just before the cron run
--     must NOT flip to 'expired'; an accepted bundle marked
--     'delivered' just before the cron run must NOT flip to
--     'expired'. Only rows the guarded UPDATE actually changed may
--     receive an expiry notification.
-- 15. Duplicates (v3): a bundle with the same product twice and no
--     variant must FAIL at creation; the same product with two
--     different variants must pass; a direct duplicate INSERT into
--     bundle_order_items must FAIL at the unique index.
-- 16. Notification types (v3): a pending expiry sends 'order_expired'
--     to the seller (not 'bundle_order_reminder'); the 6-hour
--     reminder still sends 'bundle_order_reminder' to the buyer.
-- 17. Reminder failure (v3): a reminder-send failure must not block
--     expiry — pending bundles past their deadline still expire on
--     the next cron run, and the failed reminder is retried (its
--     reminder_sent_at stays NULL).
-- 19. updated_at (v4): after request_bundle_order_postponement,
--     respond_bundle_order_postponement (approve AND reject) and
--     after a reminder is sent, updated_at must be strictly greater
--     than before the call — the trigger maintains it on every
--     update, not only on status changes. NOTE: run each step in its
--     own transaction when comparing — now() is the transaction start
--     time, so values compared inside one transaction look identical.
-- 20. Reminder race (v4): a pending bundle inside the 6h reminder
--     window that is accepted (or cancelled) just before the cron
--     run must receive NO reminder and its reminder_sent_at must
--     stay NULL; a still-pending bundle must receive exactly ONE
--     reminder for the WHOLE LIFE of the order — not one per cron
--     run (reminder_sent_at stays set after a successful send, so
--     later cron runs send nothing new).
-- 21. Do NOT apply on production (kenza-hub-marketplace) until the
--     design is approved and this file passes all checks above.
