import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function validCoordinate(lat: unknown, lon: unknown): lat is number {
  return typeof lat === "number" && Number.isFinite(lat) &&
    typeof lon === "number" && Number.isFinite(lon) &&
    lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authorization = req.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) return json({ error: "Authentication required" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const orsApiKey = Deno.env.get("ORS_API_KEY") ?? "";
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: "Backend is not configured" }, 503);
  }
  if (!orsApiKey) {
    return json({
      error_code: "routing_provider_not_configured",
      message: "Road-distance checking is not available yet.",
    }, 503);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const token = authorization.slice("Bearer ".length).trim();
  const { data: authData, error: authError } = await userClient.auth.getUser(token);
  if (authError || !authData.user) return json({ error: "Invalid session" }, 401);

  try {
    const body = await req.json();
    const productId = body?.product_id;
    const lat = body?.delivery_latitude;
    const lon = body?.delivery_longitude;
    if (typeof productId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(productId) ||
        !validCoordinate(lat, lon)) {
      return json({ error: "A product ID and valid delivery coordinates are required." }, 400);
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: routeInput, error: inputError } = await admin.rpc(
      "get_delivery_route_input",
      { p_product_id: productId },
    );
    if (inputError) {
      console.error("Could not load private route input", inputError.message);
      return json({ error: "Could not verify delivery coverage." }, 500);
    }
    if (!Array.isArray(routeInput) || routeInput.length === 0) {
      return json({
        error_code: "delivery_area_not_configured",
        eligible: false,
        message: "This product does not have an active delivery area and distance limit yet.",
      }, 200);
    }

    const source = routeInput[0];
    const maxKm = Number(source.max_road_distance_km);
    const pickupLat = Number(source.pickup_latitude);
    const pickupLon = Number(source.pickup_longitude);
    if (![maxKm, pickupLat, pickupLon].every(Number.isFinite) || maxKm <= 0) {
      return json({ error: "Delivery settings are incomplete." }, 503);
    }

    const routeUrl = "https://api.heigit.org/openrouteservice/v2/directions/driving-car";
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 9000);
    let routeResponse: Response;
    try {
      routeResponse = await fetch(routeUrl, {
        method: "POST",
        headers: {
          "Authorization": orsApiKey,
          "Content-Type": "application/json",
          "Accept": "application/json",
        },
        body: JSON.stringify({
          coordinates: [
            [pickupLon, pickupLat],
            [lon, lat],
          ],
          instructions: false,
          preference: "recommended",
        }),
        signal: controller.signal,
      });
    } finally {
      clearTimeout(timeout);
    }
    if (routeResponse.status === 429) {
      console.error("OpenRouteService quota limit reached");
      return json({ error_code: "routing_quota_exceeded" }, 503);
    }
    if (!routeResponse.ok) {
      console.error("OpenRouteService returned", routeResponse.status);
      return json({ error_code: "routing_temporarily_unavailable" }, 502);
    }
    const route = await routeResponse.json();
    const meters = route?.routes?.[0]?.summary?.distance;
    if (typeof meters !== "number" || !Number.isFinite(meters)) {
      console.error("OpenRouteService response did not contain a route distance");
      return json({ error_code: "no_driving_route_found", eligible: false }, 200);
    }

    const distanceKm = Math.round((meters / 1000) * 100) / 100;
    return json({
      eligible: distanceKm <= maxKm,
      road_distance_km: distanceKm,
      max_road_distance_km: maxKm,
      distance_unit: "km",
    });
  } catch (error) {
    console.error("check-delivery-distance failed", String(error));
    return json({ error: "Could not calculate road distance." }, 500);
  }
});
