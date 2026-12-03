CREATE OR REPLACE FUNCTION public.validate_product_service_area()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
BEGIN
  IF TG_OP = 'UPDATE'
     AND NEW.service_area_id IS NOT DISTINCT FROM OLD.service_area_id THEN
    RETURN NEW;
  END IF;

  IF NEW.service_area_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1
       FROM public.service_areas sa
       WHERE sa.id = NEW.service_area_id
         AND sa.is_active = true
     ) THEN
    RAISE EXCEPTION 'Selected service area is not active'
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.validate_product_service_area()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_validate_product_service_area ON public.products;
CREATE TRIGGER trg_validate_product_service_area
BEFORE INSERT OR UPDATE OF service_area_id
ON public.products
FOR EACH ROW
EXECUTE FUNCTION public.validate_product_service_area();
