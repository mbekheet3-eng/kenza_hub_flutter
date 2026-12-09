-- Prevent counteroffers on legacy offers without a delivery snapshot:
-- accepting such an offer can never succeed, so fail early with a clear code.
CREATE OR REPLACE FUNCTION public.counter_product_offer(p_offer_id uuid, p_counter_price numeric, p_counter_message text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_offer public.product_offers%ROWTYPE;
  v_status text;
  v_has_variants boolean;
  v_quantity integer;
  v_buyer_id uuid;
  v_product_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF p_counter_price IS NULL OR p_counter_price <= 0 THEN
    RAISE EXCEPTION 'Counteroffer price must be greater than zero' USING ERRCODE = '23514';
  END IF;

  -- Match the order-creation lock order: advisory lock first, then offer,
  -- then product. This avoids the accept-offer/direct-order deadlock cycle.
  SELECT buyer_id, product_id INTO v_buyer_id, v_product_id
  FROM public.product_offers
  WHERE id = p_offer_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending offer not found or not accessible' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(
    hashtextextended(v_product_id::text || ':' || v_buyer_id::text, 0)
  );

  SELECT * INTO v_offer FROM public.product_offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND OR v_offer.seller_id <> auth.uid() OR v_offer.status <> 'pending' THEN
    RAISE EXCEPTION 'Pending offer not found or not accessible' USING ERRCODE = '42501';
  END IF;

  -- Legacy offers created before delivery snapshots cannot be accepted
  -- (acceptance creates a delivery order), so countering one only creates
  -- a dead end for the buyer. Require a fresh offer with an address.
  IF v_offer.delivery_service_area_id IS NULL
     OR v_offer.delivery_address IS NULL
     OR v_offer.delivery_latitude IS NULL
     OR v_offer.delivery_longitude IS NULL THEN
    RAISE EXCEPTION 'offer_requires_delivery_address' USING ERRCODE = '23514';
  END IF;

  SELECT status, has_variants, quantity
    INTO v_status, v_has_variants, v_quantity
  FROM public.products
  WHERE id = v_offer.product_id AND owner_id = v_offer.seller_id
  FOR UPDATE;

  IF NOT FOUND OR v_status <> 'published' OR v_has_variants OR v_quantity < 1 THEN
    RAISE EXCEPTION 'This product is no longer available for a counteroffer' USING ERRCODE = '23514';
  END IF;

  UPDATE public.product_offers
  SET counter_price = p_counter_price,
      counter_message = NULLIF(btrim(p_counter_message), ''),
      countered_at = now(),
      updated_at = now()
  WHERE id = p_offer_id;

  PERFORM public.create_user_notification(
    v_offer.buyer_id,
    'new_offer',
    'عرض مضاد من البائع',
    'أرسل البائع عرضًا مضادًا على المنتج',
    jsonb_build_object('offer_id', p_offer_id, 'product_id', v_offer.product_id, 'counter_price', p_counter_price),
    'offer:' || p_offer_id::text || ':counter:' || extract(epoch FROM clock_timestamp())::text
  );
END;
$function$;
