-- Add service-area polygons and private product pickup coordinates.
-- Service areas stay inactive until trusted boundaries are reviewed and approved.
-- Exact pickup coordinates are never public.

CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;

GRANT USAGE ON SCHEMA extensions TO anon, authenticated, service_role;

CREATE TABLE public.service_areas (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar text NOT NULL CHECK (char_length(btrim(name_ar)) > 0),
  name_en text,
  name_fr text,
  governorate text NOT NULL CHECK (char_length(btrim(governorate)) > 0),
  city text NOT NULL CHECK (char_length(btrim(city)) > 0),
  boundary extensions.geometry(MultiPolygon, 4326),
  is_active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT service_areas_boundary_srid_check
    CHECK (boundary IS NULL OR extensions.st_srid(boundary) = 4326),
  CONSTRAINT service_areas_boundary_valid_check
    CHECK (boundary IS NULL OR extensions.st_isvalid(boundary)),
  CONSTRAINT service_areas_active_requires_boundary
    CHECK (NOT is_active OR boundary IS NOT NULL)
);

CREATE UNIQUE INDEX service_areas_governorate_city_name_ar_uidx
  ON public.service_areas (lower(governorate), lower(city), lower(name_ar));

CREATE INDEX service_areas_boundary_gix
  ON public.service_areas USING gist (boundary);

ALTER TABLE public.products
  ADD COLUMN service_area_id uuid
  REFERENCES public.service_areas(id) ON DELETE SET NULL;

CREATE INDEX products_published_service_area_idx
  ON public.products (service_area_id)
  WHERE status = 'published' AND service_area_id IS NOT NULL;

CREATE TABLE public.product_pickup_points (
  product_id uuid PRIMARY KEY
    REFERENCES public.products(id) ON DELETE CASCADE,
  location extensions.geometry(Point, 4326) NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT product_pickup_points_location_srid_check
    CHECK (extensions.st_srid(location) = 4326)
);

CREATE INDEX product_pickup_points_location_gix
  ON public.product_pickup_points USING gist (location);

ALTER TABLE public.service_areas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_pickup_points ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.service_areas FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.service_areas TO anon, authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON TABLE public.service_areas TO authenticated, service_role;

CREATE POLICY "Public can read active service areas"
  ON public.service_areas FOR SELECT TO anon, authenticated
  USING (is_active = true);

CREATE POLICY "Kenza admins can read all service areas"
  ON public.service_areas FOR SELECT TO authenticated
  USING (public.is_kenza_admin());

CREATE POLICY "Kenza admins can insert service areas"
  ON public.service_areas FOR INSERT TO authenticated
  WITH CHECK (public.is_kenza_admin());

CREATE POLICY "Kenza admins can update service areas"
  ON public.service_areas FOR UPDATE TO authenticated
  USING (public.is_kenza_admin())
  WITH CHECK (public.is_kenza_admin());

CREATE POLICY "Kenza admins can delete service areas"
  ON public.service_areas FOR DELETE TO authenticated
  USING (public.is_kenza_admin());

REVOKE ALL ON TABLE public.product_pickup_points FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.product_pickup_points TO authenticated, service_role;

CREATE POLICY "Product owners can read pickup points"
  ON public.product_pickup_points FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_pickup_points.product_id
        AND p.owner_id = (SELECT auth.uid())
    )
  );

CREATE POLICY "Product owners can insert pickup points"
  ON public.product_pickup_points FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_pickup_points.product_id
        AND p.owner_id = (SELECT auth.uid())
    )
  );

CREATE POLICY "Product owners can update pickup points"
  ON public.product_pickup_points FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_pickup_points.product_id
        AND p.owner_id = (SELECT auth.uid())
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_pickup_points.product_id
        AND p.owner_id = (SELECT auth.uid())
    )
  );

CREATE POLICY "Product owners can delete pickup points"
  ON public.product_pickup_points FOR DELETE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_pickup_points.product_id
        AND p.owner_id = (SELECT auth.uid())
    )
  );

GRANT SELECT (service_area_id)
  ON public.products TO anon, authenticated, service_role;
GRANT INSERT (service_area_id)
  ON public.products TO authenticated, service_role;
GRANT UPDATE (service_area_id)
  ON public.products TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_location_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public
AS $function$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.set_location_updated_at() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_location_updated_at() TO authenticated, service_role;

CREATE TRIGGER trg_service_areas_updated_at
  BEFORE UPDATE ON public.service_areas
  FOR EACH ROW EXECUTE FUNCTION public.set_location_updated_at();

CREATE TRIGGER trg_product_pickup_points_updated_at
  BEFORE UPDATE ON public.product_pickup_points
  FOR EACH ROW EXECUTE FUNCTION public.set_location_updated_at();
