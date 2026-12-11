-- SECURITY DEFINER / anon-execute hardening.
--
-- Audit 2026-12-11 (TEST zmsqdmctgmquxfnyzzvl + PROD, read-only):
-- 108 public functions, 80 SECURITY DEFINER, and every definer
-- function already pins a search_path (none mutable/unset). The
-- remaining exposure was EXECUTE grants:
--
-- * get_delivery_route_input (SECURITY DEFINER) returns a seller's
--   exact pickup latitude/longitude for any published product and
--   was executable by anon + PUBLIC on TEST (PROD already revoked).
--   Only the delivery Edge Functions call it, with the service role.
--   get_service_area_route_input is the same shape (area centre).
-- * create_delivery_bundle_order / freeze_my_account /
--   unfreeze_my_account were anon-executable. Their bodies reject a
--   null auth.uid(), so this was defence-in-depth, not a live hole,
--   but anon has no business holding EXECUTE on them.
-- * clear/get/set_product_pickup_point were anon + PUBLIC on TEST
--   (owner-guarded in-body; app calls them authenticated).
-- * Trigger functions and search_products still carried PUBLIC
--   execute on TEST. search_products stays anon-executable on
--   purpose (guest browsing); the PUBLIC grant is redundant.
--
-- Deliberately kept anon-executable (guest browsing / RLS helpers,
-- all SECURITY DEFINER with search_path pinned, read-only or
-- count-only): get_favorite_count, get_seller_follower_count,
-- get_seller_sold_count, increment_product_view (published only,
-- excludes the owner), nearest_product_ids (ids only, no location
-- returned), is_active_member_profile, is_kenza_admin (both used by
-- RLS policies evaluated for anon), search_products and
-- normalize_search_text (pure text function).
--
-- search_path notes: functions left at 'public, pg_temp' are safe as
-- pinned -- pg_temp is searched last, and neither anon nor
-- authenticated has CREATE on schema public (verified on TEST and
-- PROD), so there is no shadowing vector. nearest_product_ids and
-- is_kenza_admin have fully qualified bodies, so they move to ''.
-- claim/finish_push_notification_delivery and the two
-- *_updated_at trigger functions get pg_temp pinned last instead of
-- implicitly first.
--
-- Applied to TEST 2026-12-11. PROD: prepared only, apply after the
-- owner's explicit approval (PROD already has some of these
-- revokes; every statement below is idempotent).

begin;

-- Route inputs: service role only (Edge Functions use admin client).
grant execute on function public.get_delivery_route_input(uuid)
  to service_role;
revoke execute on function public.get_delivery_route_input(uuid)
  from public, anon, authenticated;

grant execute on function public.get_service_area_route_input(uuid)
  to service_role;
revoke execute on function public.get_service_area_route_input(uuid)
  from public, anon, authenticated;

-- Bundle order creation goes through the create-delivery-bundle-order
-- Edge Function (service role); a signed-in buyer may also call it
-- directly (body enforces auth.uid() = p_buyer_id). Never anon.
grant execute on function public.create_delivery_bundle_order(
  uuid, uuid, jsonb, uuid, text,
  double precision, double precision, numeric, text)
  to authenticated, service_role;
revoke execute on function public.create_delivery_bundle_order(
  uuid, uuid, jsonb, uuid, text,
  double precision, double precision, numeric, text)
  from public, anon;

-- Account freeze/unfreeze: signed-in owner only (app RPC).
grant execute on function public.freeze_my_account() to authenticated;
revoke execute on function public.freeze_my_account() from public, anon;
grant execute on function public.unfreeze_my_account() to authenticated;
revoke execute on function public.unfreeze_my_account() from public, anon;

-- Owner pickup point: authenticated owner only (app RPC).
grant execute on function public.get_product_pickup_point(uuid)
  to authenticated;
revoke execute on function public.get_product_pickup_point(uuid)
  from public, anon;
grant execute on function public.set_product_pickup_point(
  uuid, double precision, double precision) to authenticated;
revoke execute on function public.set_product_pickup_point(
  uuid, double precision, double precision) from public, anon;
grant execute on function public.clear_product_pickup_point(uuid)
  to authenticated;
revoke execute on function public.clear_product_pickup_point(uuid)
  from public, anon;

-- Guest search stays, redundant PUBLIC grant goes.
grant execute on function public.search_products(
  text, uuid, numeric, numeric, text, integer, integer)
  to anon, authenticated;
revoke execute on function public.search_products(
  text, uuid, numeric, numeric, text, integer, integer) from public;

-- Trigger functions: never callable by anon/PUBLIC. Trigger firing
-- does not need EXECUTE for the invoking role; authenticated is left
-- untouched to avoid any behaviour change for signed-in writes.
revoke execute on function public.guard_bundle_reserved_variant_quantity()
  from public, anon;
revoke execute on function public.guard_product_variant_mode()
  from public, anon;
revoke execute on function public.guard_profile_gender_change()
  from public, anon;
revoke execute on function public.guard_reserved_product_metadata()
  from public, anon;
revoke execute on function public.require_verified_delivery_snapshot()
  from public, anon;
revoke execute on function public.set_ai_usage_admin_audit()
  from public, anon;
revoke execute on function public.set_location_updated_at()
  from public, anon;
revoke execute on function public.set_product_order_expiry()
  from public, anon;
revoke execute on function public.set_seller_public_location_updated_at()
  from public, anon;
revoke execute on function public.validate_product_offer_insert()
  from public, anon;
revoke execute on function public.validate_product_offer_status_transition()
  from public, anon;
revoke execute on function public.validate_product_order_insert()
  from public, anon;
revoke execute on function public.validate_product_service_area()
  from public, anon;

-- search_path tightening (bodies fully qualified / temp pinned last).
alter function public.nearest_product_ids(
  double precision, double precision, integer, integer)
  set search_path = '';
alter function public.is_kenza_admin() set search_path = '';
alter function public.claim_push_notification_delivery(uuid, uuid)
  set search_path = pg_catalog, public, pg_temp;
alter function public.finish_push_notification_delivery(
  uuid, uuid, boolean, text)
  set search_path = pg_catalog, public, pg_temp;
alter function public.set_location_updated_at()
  set search_path = pg_catalog, public, pg_temp;
alter function public.set_seller_public_location_updated_at()
  set search_path = public, pg_temp;

commit;
