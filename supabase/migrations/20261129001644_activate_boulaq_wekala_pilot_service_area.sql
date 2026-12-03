UPDATE public.service_areas
SET
  name_ar = 'وسط البلد – بولاق أبو العلا (الوكالة)',
  name_en = 'Downtown – Wekalet El Balah',
  governorate = 'Cairo',
  city = 'Cairo',
  center = ST_SetSRID(ST_MakePoint(31.22794, 30.05994), 4326),
  max_road_distance_km = 5.00,
  is_active = true,
  updated_at = now()
WHERE id = '1bf74631-ab09-4dc2-a33e-ccbece8ead0a'
  AND name_en = 'Downtown';
