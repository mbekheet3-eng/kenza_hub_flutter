-- Run after 20261203040000_restrict_private_delivery_route_rpcs.sql.
-- These helpers are internal to trusted server-side delivery routing.
DO $$
DECLARE
  v_delivery regprocedure := to_regprocedure('public.get_delivery_route_input(uuid)');
  v_area regprocedure := to_regprocedure('public.get_service_area_route_input(uuid)');
BEGIN
  IF v_delivery IS NULL OR v_area IS NULL THEN
    RAISE EXCEPTION 'Expected route-input helper functions are missing';
  END IF;

  IF has_function_privilege('anon', v_delivery, 'EXECUTE')
     OR has_function_privilege('authenticated', v_delivery, 'EXECUTE') THEN
    RAISE EXCEPTION 'get_delivery_route_input must not be executable by anon/authenticated';
  END IF;
  IF NOT has_function_privilege('service_role', v_delivery, 'EXECUTE') THEN
    RAISE EXCEPTION 'service_role must retain get_delivery_route_input';
  END IF;

  IF has_function_privilege('anon', v_area, 'EXECUTE')
     OR has_function_privilege('authenticated', v_area, 'EXECUTE') THEN
    RAISE EXCEPTION 'get_service_area_route_input must not be executable by anon/authenticated';
  END IF;
  IF NOT has_function_privilege('service_role', v_area, 'EXECUTE') THEN
    RAISE EXCEPTION 'service_role must retain get_service_area_route_input';
  END IF;

  RAISE NOTICE 'PASS: route-input RPCs are service_role-only';
END;
$$;
