-- Capture the live order-insert guard, including the audience
-- restriction check added 2026-12-08 (applied directly to TEST and
-- PROD at the time). Idempotent: safe to re-apply.
CREATE OR REPLACE FUNCTION public.validate_product_order_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v_buyer_id uuid;
  v_seller_id uuid;
  v_owner_id uuid;
  v_price numeric;
  v_currency text;
  v_product_status text;
  v_audience text;
  v_buyer_gender text;
  v_has_variants boolean;
  v_product_quantity integer;
  v_reserved_by_order_id uuid;
  v_available integer;
  v_variant_color text;
  v_variant_size text;
  v_offer public.product_offers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NEW.source_offer_id IS NOT NULL THEN
    -- Read only to learn the lock key; do not lock the offer before the
    -- advisory lock or this path can deadlock against accept_product_offer.
    SELECT * INTO v_offer
    FROM public.product_offers
    WHERE id = NEW.source_offer_id;

    IF NOT FOUND OR v_offer.status <> 'accepted'
       OR auth.uid() NOT IN (v_offer.buyer_id, v_offer.seller_id)
       OR v_offer.product_id <> NEW.product_id THEN
      RAISE EXCEPTION 'Accepted offer not found or not accessible'
        USING ERRCODE = '42501';
    END IF;
    v_buyer_id := v_offer.buyer_id;
    v_seller_id := v_offer.seller_id;
    NEW.quantity := 1;
  ELSE
    v_buyer_id := auth.uid();
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(NEW.product_id::text || ':' || v_buyer_id::text, 0)
  );

  IF NEW.source_offer_id IS NOT NULL THEN
    SELECT * INTO v_offer
    FROM public.product_offers
    WHERE id = NEW.source_offer_id
    FOR UPDATE;

    IF NOT FOUND OR v_offer.status <> 'accepted'
       OR auth.uid() NOT IN (v_offer.buyer_id, v_offer.seller_id)
       OR v_offer.product_id <> NEW.product_id THEN
      RAISE EXCEPTION 'Accepted offer not found or not accessible'
        USING ERRCODE = '42501';
    END IF;
    v_buyer_id := v_offer.buyer_id;
    v_seller_id := v_offer.seller_id;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.product_orders o
    WHERE o.product_id = NEW.product_id
      AND o.buyer_id = v_buyer_id
      AND o.status IN ('pending', 'accepted', 'delivered')
  ) THEN
    RAISE EXCEPTION 'An active purchase request already exists for this product'
      USING ERRCODE = '23505';
  END IF;

  SELECT p.owner_id, p.price, p.currency, p.status, p.has_variants,
         p.quantity, p.reserved_by_order_id, p.audience
    INTO v_owner_id, v_price, v_currency, v_product_status, v_has_variants,
         v_product_quantity, v_reserved_by_order_id, v_audience
  FROM public.products p
  WHERE p.id = NEW.product_id
  FOR UPDATE;

  IF NOT FOUND OR v_product_status <> 'published' THEN
    RAISE EXCEPTION 'Product is not available for purchase' USING ERRCODE = '23514';
  END IF;

  IF v_seller_id IS NOT NULL AND v_seller_id <> v_owner_id THEN
    RAISE EXCEPTION 'Offer seller no longer owns this product' USING ERRCODE = '23514';
  END IF;
  v_seller_id := v_owner_id;

  IF v_buyer_id = v_owner_id THEN
    RAISE EXCEPTION 'You cannot purchase your own product' USING ERRCODE = '23514';
  END IF;

  -- FIX (2026-12-08): audience restriction, checked against the
  -- BUYER (v_buyer_id), not auth.uid() — when the seller accepts an
  -- offer, auth.uid() is the seller but the restricted party is the
  -- buyer. The product row is locked FOR UPDATE above, so audience
  -- cannot change mid-check. Existing orders are untouched: this
  -- fires on INSERT only, so completing an existing order still works
  -- if the seller later changes the audience.
  SELECT pr.gender INTO v_buyer_gender
  FROM public.profiles pr WHERE pr.id = v_buyer_id;
  IF NOT (v_audience = 'all'
          OR (v_audience = 'women_only' AND v_buyer_gender = 'female')
          OR (v_audience = 'men_only' AND v_buyer_gender = 'male'))
     OR v_audience IS NULL
     OR (v_audience <> 'all' AND v_buyer_gender IS NULL) THEN
    RAISE EXCEPTION 'Product is not available for this buyer' USING ERRCODE = '42501';
  END IF;

  IF v_price <= 0 OR v_product_quantity < 1 OR v_reserved_by_order_id IS NOT NULL THEN
    RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514';
  END IF;

  IF NEW.source_offer_id IS NOT NULL THEN
    IF v_has_variants THEN
      RAISE EXCEPTION 'Offers are not available for listings with size or color options'
        USING ERRCODE = '23514';
    END IF;
    NEW.variant_id := NULL;
    NEW.variant_color := NULL;
    NEW.variant_size := NULL;
    -- The seller accepts the buyer's original offer; the buyer accepts
    -- the seller's counter-price. Never substitute the counter-price when
    -- the seller is the party accepting.
    IF auth.uid() = v_offer.seller_id THEN
      NEW.agreed_price := v_offer.offered_price;
    ELSIF auth.uid() = v_offer.buyer_id AND v_offer.counter_price IS NOT NULL THEN
      NEW.agreed_price := v_offer.counter_price;
    ELSE
      RAISE EXCEPTION 'The accepting party is not authorized for this offer price'
        USING ERRCODE = '42501';
    END IF;
    NEW.currency := v_offer.currency;
  ELSIF v_has_variants THEN
    IF NEW.variant_id IS NULL OR NEW.quantity < 1 THEN
      RAISE EXCEPTION 'Choose a product variant and quantity' USING ERRCODE = '23514';
    END IF;
    SELECT v.quantity, v.color, v.size
      INTO v_available, v_variant_color, v_variant_size
    FROM public.product_variants v
    WHERE v.id = NEW.variant_id AND v.product_id = NEW.product_id;
    IF NOT FOUND OR NEW.quantity > v_available THEN
      RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514';
    END IF;
    NEW.variant_color := v_variant_color;
    NEW.variant_size := v_variant_size;
    NEW.agreed_price := v_price * NEW.quantity;
    NEW.currency := v_currency;
  ELSE
    IF NEW.variant_id IS NOT NULL OR NEW.quantity < 1 OR NEW.quantity > v_product_quantity THEN
      RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514';
    END IF;
    NEW.variant_color := NULL;
    NEW.variant_size := NULL;
    NEW.agreed_price := v_price * NEW.quantity;
    NEW.currency := v_currency;
  END IF;

  NEW.buyer_id := v_buyer_id;
  NEW.seller_id := v_seller_id;
  NEW.status := 'pending';
  NEW.created_at := now();
  NEW.updated_at := now();
  NEW.expires_at := now() + interval '48 hours';
  NEW.reminder_sent_at := NULL;
  RETURN NEW;
END;
$function$;

drop trigger if exists trg_validate_product_order_insert on public.product_orders;
create trigger trg_validate_product_order_insert
  before insert on public.product_orders
  for each row execute function public.validate_product_order_insert();
