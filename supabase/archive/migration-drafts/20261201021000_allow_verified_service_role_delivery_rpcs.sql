-- ARCHIVED DRAFT — NOT AN EXECUTABLE MIGRATION.
-- Superseded by the targeted MAIN-compatible delivery RPC guard migration.
-- The original draft depended on create_delivery_bundle_order and performed
-- broad SECURITY DEFINER grants; bundle tables/RPCs are not present in MAIN.
-- Keep only for historical review. Never move this file back to supabase/migrations.

DO $$
DECLARE v_def text; v_old text; v_new text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.proname='create_delivery_bundle_order'
    AND pg_get_function_identity_arguments(p.oid)='p_buyer_id uuid, p_seller_id uuid, p_items jsonb, p_delivery_service_area_id uuid, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric';
  v_old := 'if auth.uid() is null or auth.uid() <> p_buyer_id then';
  v_new := 'if auth.role() <> ''service_role'' and (auth.uid() is null or auth.uid() <> p_buyer_id) then';
  IF v_def IS NULL THEN RAISE EXCEPTION 'create_delivery_bundle_order not found'; END IF;
  IF position(v_old in v_def)>0 THEN EXECUTE replace(v_def,v_old,v_new);
  ELSIF position('auth.role() <> ''service_role''' in v_def)=0 THEN RAISE EXCEPTION 'Unexpected bundle RPC guard'; END IF;

  SELECT pg_get_functiondef(p.oid) INTO v_def
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.proname='create_delivery_product_order'
    AND pg_get_function_identity_arguments(p.oid)='p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric';
  v_old := 'if auth.uid() is null or auth.uid() <> p_buyer_id then';
  v_new := 'if auth.role() <> ''service_role'' and (auth.uid() is null or auth.uid() <> p_buyer_id) then';
  IF v_def IS NULL THEN RAISE EXCEPTION 'create_delivery_product_order not found'; END IF;
  IF position(v_old in v_def)>0 THEN EXECUTE replace(v_def,v_old,v_new);
  ELSIF position('auth.role() <> ''service_role''' in v_def)=0 THEN RAISE EXCEPTION 'Unexpected product order RPC guard'; END IF;

  SELECT pg_get_functiondef(p.oid) INTO v_def
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.proname='accept_product_offer_with_delivery'
    AND pg_get_function_identity_arguments(p.oid)='p_offer_id uuid, p_actor_id uuid, p_verified_road_distance_km numeric';
  v_old := 'if auth.uid() is null or auth.uid() <> p_actor_id then';
  v_new := 'if auth.role() <> ''service_role'' and (auth.uid() is null or auth.uid() <> p_actor_id) then';
  IF v_def IS NULL THEN RAISE EXCEPTION 'accept_product_offer_with_delivery not found'; END IF;
  IF position(v_old in v_def)>0 THEN EXECUTE replace(v_def,v_old,v_new);
  ELSIF position('auth.role() <> ''service_role''' in v_def)=0 THEN RAISE EXCEPTION 'Unexpected offer acceptance RPC guard'; END IF;
END $$;

GRANT EXECUTE ON FUNCTION public.create_delivery_bundle_order(uuid,uuid,jsonb,uuid,text,double precision,double precision,numeric) TO service_role;
GRANT EXECUTE ON FUNCTION public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric) TO service_role;
GRANT EXECUTE ON FUNCTION public.accept_product_offer_with_delivery(uuid,uuid,numeric) TO service_role;
