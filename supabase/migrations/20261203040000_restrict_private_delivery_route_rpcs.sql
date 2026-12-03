-- Route-input helpers contain operational coordinates and are backend-only.
-- In particular, get_delivery_route_input returns a seller's exact pickup
-- coordinates. Do not expose either helper through the public PostgREST API.
REVOKE ALL ON FUNCTION public.get_delivery_route_input(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_delivery_route_input(uuid)
  TO service_role;

REVOKE ALL ON FUNCTION public.get_service_area_route_input(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_service_area_route_input(uuid)
  TO service_role;
