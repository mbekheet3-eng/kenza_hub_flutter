-- Owner-only RPCs for managing private product pickup coordinates.
-- Coordinates are stored in PostGIS and never exposed through public product queries.

CREATE OR REPLACE FUNCTION public.set_product_pickup_point(
  p_product_id uuid,
  p_latitude double precision,
  p_longitude double precision
)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude < -90 OR p_latitude > 90
     OR p_longitude < -180 OR p_longitude > 180 THEN
    RAISE EXCEPTION 'Invalid coordinates' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = p_product_id AND p.owner_id = (SELECT auth.uid())
  ) THEN
    RAISE EXCEPTION 'Product not found or not owned by current user'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.product_pickup_points(product_id, location, updated_at)
  VALUES (
    p_product_id,
    extensions.st_setsrid(
      extensions.st_makepoint(p_longitude, p_latitude), 4326
    ),
    pg_catalog.now()
  )
  ON CONFLICT (product_id) DO UPDATE
    SET location = EXCLUDED.location,
        updated_at = pg_catalog.now();
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_product_pickup_point(p_product_id uuid)
RETURNS TABLE(latitude double precision, longitude double precision)
LANGUAGE sql
SECURITY INVOKER
SET search_path TO ''
AS $function$
  SELECT
    extensions.st_y(pp.location)::double precision,
    extensions.st_x(pp.location)::double precision
  FROM public.product_pickup_points pp
  WHERE pp.product_id = p_product_id
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = pp.product_id AND p.owner_id = (SELECT auth.uid())
    );
$function$;

CREATE OR REPLACE FUNCTION public.clear_product_pickup_point(p_product_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  DELETE FROM public.product_pickup_points pp
  WHERE pp.product_id = p_product_id
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = pp.product_id AND p.owner_id = (SELECT auth.uid())
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.set_product_pickup_point(uuid, double precision, double precision)
  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_product_pickup_point(uuid)
  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.clear_product_pickup_point(uuid)
  FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.set_product_pickup_point(uuid, double precision, double precision)
  TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_product_pickup_point(uuid)
  TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.clear_product_pickup_point(uuid)
  TO authenticated, service_role;
