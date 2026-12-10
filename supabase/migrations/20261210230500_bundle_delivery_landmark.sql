drop function if exists public.create_delivery_bundle_order(uuid,uuid,jsonb,uuid,text,double precision,double precision,numeric);
CREATE OR REPLACE FUNCTION public.create_delivery_bundle_order(p_buyer_id uuid, p_seller_id uuid, p_items jsonb, p_delivery_service_area_id uuid, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_delivery_landmark text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  v_owner_id uuid;
  v_audience text;
  v_buyer_gender text;
  v_bundle_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_discount_percent numeric(5,2) := 0;
  v_discount_amount numeric(12,2) := 0;
  v_total_price numeric(12,2);
  v_pieces integer := 0;
  v_line_count integer := 0;
begin
  -- The buyer identity must come from the authenticated session, never caller input.
  if auth.role() <> 'service_role' and (auth.uid() is null or auth.uid() <> p_buyer_id) then
    raise exception 'Authenticated buyer does not match the session' using errcode = '42501';
  end if;

  -- (a) Shape validation.
  if p_buyer_id is null or p_seller_id is null then
    raise exception 'Buyer and seller are required' using errcode = '22023';
  end if;
  if p_buyer_id = p_seller_id then
    raise exception 'Buyer and seller must be different' using errcode = '23514';
  end if;

  -- Buyer gender drives the per-line audience check below. A missing
  -- gender only fails restricted (men_only/women_only) lines, matching
  -- the products SELECT policy; 'all' lines stay open.
  select pr.gender into v_buyer_gender
    from public.profiles pr
   where pr.id = p_buyer_id;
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
    select p.price, p.quantity, p.status, p.owner_id, p.audience,
           exists (select 1 from public.product_variants pv
                    where pv.product_id = p.id)
      into v_price, v_product_quantity, v_product_status, v_owner_id,
           v_audience, v_has_variants
      from public.products p
     where p.id = v_product_id
       for update;
    if not found then
      raise exception 'Product not found' using errcode = '23514';
    end if;
    if v_product_status <> 'published' then
      raise exception 'out_of_stock' using errcode = '23514';
    end if;

    -- FIX (2026-12-08): every line must belong to the named seller.
    -- Before this, a bundle could snapshot another seller's products
    -- at the named seller's tier discount and block the buyer/seller
    -- pair with an active bundle the named seller could never accept
    -- (the accept trigger already rejects foreign lines). The product
    -- row is already locked FOR UPDATE above, so owner/audience are
    -- read consistently with the price/stock snapshot.
    if v_owner_id <> p_seller_id then
      raise exception 'All bundle products must belong to the seller'
        using errcode = '23514';
    end if;

    -- FIX (2026-12-08): audience restriction applies to bundle lines,
    -- same rule as products/conversations/messages.
    if not (v_audience = 'all'
            or (v_audience = 'women_only' and v_buyer_gender = 'female')
            or (v_audience = 'men_only' and v_buyer_gender = 'male')) then
      raise exception 'Product is not available for this buyer'
        using errcode = '42501';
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
    delivery_latitude, delivery_longitude, delivery_road_distance_km, delivery_landmark
  ) values (
    p_buyer_id, p_seller_id,
    v_subtotal, v_discount_percent, v_discount_amount, v_total_price,
    v_pieces,
    p_delivery_service_area_id, p_delivery_address,
    p_delivery_latitude, p_delivery_longitude, p_delivery_road_distance_km, nullif(btrim(coalesce(p_delivery_landmark,'')),'')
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
$function$
