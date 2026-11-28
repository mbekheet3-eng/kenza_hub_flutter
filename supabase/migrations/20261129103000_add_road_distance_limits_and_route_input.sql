-- Per-area road-distance limits and a private route-input RPC.
-- Routing is delegated to an OSM-compatible router (no Google dependency).
-- Service areas remain inactive until their operational coverage is approved.

ALTER TABLE public.service_areas
  ADD COLUMN max_road_distance_km numeric(6,2);

ALTER TABLE public.service_areas
  ADD CONSTRAINT service_areas_max_road_distance_km_check
  CHECK (
    max_road_distance_km IS NULL
    OR (max_road_distance_km > 0 AND max_road_distance_km <= 100)
  );

COMMENT ON COLUMN public.service_areas.max_road_distance_km IS
  'Maximum driving-route distance from seller pickup point to buyer delivery point, in kilometers. NULL means not configured.';

CREATE OR REPLACE FUNCTION public.get_delivery_route_input(p_product_id uuid)
RETURNS TABLE (
  pickup_latitude double precision,
  pickup_longitude double precision,
  max_road_distance_km numeric
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT
    extensions.st_y(pp.location)::double precision,
    extensions.st_x(pp.location)::double precision,
    sa.max_road_distance_km
  FROM public.products AS p
  JOIN public.product_pickup_points AS pp ON pp.product_id = p.id
  JOIN public.service_areas AS sa ON sa.id = p.service_area_id
  WHERE p.id = p_product_id
    AND p.status = 'published'
    AND sa.is_active = true
    AND sa.max_road_distance_km IS NOT NULL;
$function$;

REVOKE ALL ON FUNCTION public.get_delivery_route_input(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_delivery_route_input(uuid)
  TO service_role;
