-- Configure initial operational delivery areas around approved public landmarks.
ALTER TABLE public.service_areas ADD COLUMN center extensions.geometry(Point, 4326);
ALTER TABLE public.service_areas DROP CONSTRAINT service_areas_active_requires_boundary;
ALTER TABLE public.service_areas ADD CONSTRAINT service_areas_active_has_coverage_check
  CHECK (NOT is_active OR boundary IS NOT NULL OR (center IS NOT NULL AND max_road_distance_km IS NOT NULL));
ALTER TABLE public.service_areas ADD CONSTRAINT service_areas_center_valid_check
  CHECK (center IS NULL OR (extensions.ST_SRID(center)=4326 AND extensions.GeometryType(center)='POINT' AND extensions.ST_IsValid(center)));
COMMENT ON COLUMN public.service_areas.center IS 'Approximate public operational center used as the ORS routing origin; not a seller or buyer location.';
COMMENT ON COLUMN public.service_areas.max_road_distance_km IS 'Maximum driving-route distance from this operational area center to the buyer delivery point, in kilometers. NULL means not configured.';

CREATE OR REPLACE FUNCTION public.get_service_area_route_input(p_service_area_id uuid)
RETURNS TABLE(center_latitude double precision, center_longitude double precision, max_road_distance_km numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
 SELECT extensions.ST_Y(sa.center)::double precision, extensions.ST_X(sa.center)::double precision, sa.max_road_distance_km
 FROM public.service_areas sa
 WHERE sa.id=p_service_area_id AND sa.is_active=true AND sa.center IS NOT NULL AND sa.max_road_distance_km IS NOT NULL;
$function$;
REVOKE ALL ON FUNCTION public.get_service_area_route_input(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_service_area_route_input(uuid) TO service_role;

UPDATE public.service_areas
SET center=extensions.ST_SetSRID(extensions.ST_MakePoint(31.25807,29.95984),4326), max_road_distance_km=5, is_active=true, updated_at=now()
WHERE lower(name_en)='maadi' AND lower(governorate)='cairo' AND lower(city)='cairo';

INSERT INTO public.service_areas(name_ar,name_en,name_fr,governorate,city,boundary,center,max_road_distance_km,is_active)
VALUES ('زهراء المعادي','Zahraa Al Maadi','Zahraa Al Maadi','Cairo','Cairo',NULL,
 extensions.ST_SetSRID(extensions.ST_MakePoint(31.31444,29.96157),4326),5,true)
ON CONFLICT (lower(governorate),lower(city),lower(name_ar))
DO UPDATE SET center=EXCLUDED.center,max_road_distance_km=EXCLUDED.max_road_distance_km,is_active=true,updated_at=now();
