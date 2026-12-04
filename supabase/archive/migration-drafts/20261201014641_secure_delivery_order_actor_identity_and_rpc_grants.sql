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
  WHERE n.nspname='public' AND p.proname='accept_product_offer_with_delivery'
    AND pg_get_function_identity_arguments(p.oid)='p_offer_id uuid, p_actor_id uuid, p_verified_road_distance_km numeric';
  v_old := E'begin\n  if p_actor_id is null';
  v_new := E'begin\n  if auth.uid() is null or auth.uid() <> p_actor_id then\n    raise exception ''Authenticated actor does not match the session'' using errcode=''42501'';\n  end if;\n\n  if p_actor_id is null';
  IF v_def IS NULL THEN RAISE EXCEPTION 'accept_product_offer_with_delivery not found'; END IF;
  IF position(v_old in v_def)>0 THEN EXECUTE replace(v_def,v_old,v_new);
  ELSIF position('auth.uid() <> p_actor_id' in v_def)=0 THEN RAISE EXCEPTION 'Unexpected accept_product_offer_with_delivery definition'; END IF;

  SELECT pg_get_functiondef(p.oid) INTO v_def
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.proname='create_delivery_product_order'
    AND pg_get_function_identity_arguments(p.oid)='p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric';
  v_old := E'begin\n if p_buyer_id is null';
  v_new := E'begin\n if auth.uid() is null or auth.uid() <> p_buyer_id then\n   raise exception ''Authenticated buyer does not match the session'' using errcode=''42501'';\n end if;\n if p_buyer_id is null';
  IF v_def IS NULL THEN RAISE EXCEPTION 'create_delivery_product_order not found'; END IF;
  IF position(v_old in v_def)>0 THEN EXECUTE replace(v_def,v_old,v_new);
  ELSIF position('auth.uid() <> p_buyer_id' in v_def)=0 THEN RAISE EXCEPTION 'Unexpected create_delivery_product_order definition'; END IF;

  SELECT pg_get_functiondef(p.oid) INTO v_def
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.proname='create_delivery_bundle_order'
    AND pg_get_function_identity_arguments(p.oid)='p_buyer_id uuid, p_seller_id uuid, p_items jsonb, p_delivery_service_area_id uuid, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric';
  v_old := E'begin\n  -- (a) Shape validation.';
  v_new := E'begin\n  -- The buyer identity must come from the authenticated session, never caller input.\n  if auth.uid() is null or auth.uid() <> p_buyer_id then\n    raise exception ''Authenticated buyer does not match the session'' using errcode = ''42501'';\n  end if;\n\n  -- (a) Shape validation.';
  IF v_def IS NULL THEN RAISE EXCEPTION 'create_delivery_bundle_order not found'; END IF;
  IF position(v_old in v_def)>0 THEN EXECUTE replace(v_def,v_old,v_new);
  ELSIF position('auth.uid() <> p_buyer_id' in v_def)=0 THEN RAISE EXCEPTION 'Unexpected create_delivery_bundle_order definition'; END IF;
END $$;

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname,
           EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgfoid=p.oid AND NOT t.tgisinternal) AS is_trigger
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.prosecdef
  LOOP
    IF r.proname NOT IN ('get_favorite_count','get_seller_sold_count','get_delivery_route_input','get_service_area_route_input') THEN
      EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', r.oid::regprocedure);
      IF r.is_trigger OR r.proname IN
        ('create_user_notification','claim_push_notification_delivery','finish_push_notification_delivery',
         'process_pending_product_orders','process_pending_bundle_orders') THEN
        EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM authenticated', r.oid::regprocedure);
      ELSE
        EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.oid::regprocedure);
      END IF;
    END IF;
  END LOOP;
END $$;

GRANT EXECUTE ON FUNCTION public.accept_product_offer_with_delivery(uuid,uuid,numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_delivery_bundle_order(uuid,uuid,jsonb,uuid,text,double precision,double precision,numeric) TO authenticated;

GRANT EXECUTE ON FUNCTION public.create_user_notification(uuid,text,text,text,jsonb,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.claim_push_notification_delivery(uuid,uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.finish_push_notification_delivery(uuid,uuid,boolean,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.process_pending_product_orders() TO service_role;
GRANT EXECUTE ON FUNCTION public.process_pending_bundle_orders() TO service_role;
