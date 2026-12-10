import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const validCoordinates = (lat: unknown, lon: unknown) =>
  typeof lat === "number" && Number.isFinite(lat) && lat >= -90 && lat <= 90 &&
  typeof lon === "number" && Number.isFinite(lon) && lon >= -180 && lon <= 180;

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authorization = req.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) {
    return json({ error: "Authentication required" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const orsApiKey = Deno.env.get("ORS_API_KEY") ?? "";
  if (!supabaseUrl || !anonKey || !serviceRoleKey || !orsApiKey) {
    return json({ error_code: "delivery_not_configured" }, 503);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const accessToken = authorization.slice(7).trim();
  const { data: auth, error: authError } = await userClient.auth.getUser(accessToken);
  if (authError || !auth.user) return json({ error: "Invalid session" }, 401);

  try {
    const body = await req.json();
    const sellerId = body?.seller_id;
    const serviceAreaId = body?.service_area_id;
    const address = body?.delivery_address;
    const latitude = body?.delivery_latitude;
    const longitude = body?.delivery_longitude;
    const landmark = typeof body?.delivery_landmark === "string" ? body.delivery_landmark.trim() : null;
    const rawItems = body?.items;

    if (
      typeof sellerId !== "string" || !UUID_RE.test(sellerId) ||
      sellerId === auth.user.id ||
      typeof serviceAreaId !== "string" || !UUID_RE.test(serviceAreaId) ||
      typeof address !== "string" || address.trim().length < 5 || address.length > 500 ||
      !validCoordinates(latitude, longitude) ||
      !Array.isArray(rawItems) || rawItems.length < 2 || rawItems.length > 20
    ) {
      return json({ error: "Invalid bundle or delivery details" }, 400);
    }

    const items: { product_id: string; variant_id: string | null; quantity: number }[] = [];
    for (const item of rawItems) {
      if (
        !item || typeof item.product_id !== "string" || !UUID_RE.test(item.product_id) ||
        (item.variant_id !== undefined && item.variant_id !== null &&
          (typeof item.variant_id !== "string" || !UUID_RE.test(item.variant_id))) ||
        (item.quantity !== undefined &&
          (!Number.isInteger(item.quantity) || item.quantity < 1 || item.quantity > 99))
      ) {
        return json({ error: "Invalid bundle line" }, 400);
      }
      items.push({
        product_id: item.product_id,
        variant_id: item.variant_id ?? null,
        quantity: item.quantity ?? 1,
      });
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // Validate that every line belongs to the same seller before invoking
    // the privileged RPC. The RPC rechecks stock and prices transactionally.
    const productIds = [...new Set(items.map((item) => item.product_id))];
    const { data: products, error: productsError } = await admin
      .from("products")
      .select("id, owner_id, status")
      .in("id", productIds);
    if (productsError) {
      console.error("Bundle product lookup failed", productsError.message);
      return json({ error_code: "bundle_products_unavailable" }, 503);
    }
    if (!products || products.length !== productIds.length) {
      return json({ error_code: "bundle_product_not_found" }, 422);
    }
    if (products.some((product) => product.owner_id !== sellerId)) {
      return json({ error_code: "bundle_products_must_share_one_seller" }, 422);
    }
    if (products.some((product) => product.status !== "published")) {
      return json({ error_code: "bundle_product_unavailable" }, 409);
    }

    // A bundle is opt-in: the seller must have at least one active tier.
    // Enforce this server-side as well as hiding the buyer CTA in the app.
    const { data: activeTiers, error: tiersError } = await admin
      .from("seller_bundle_tiers")
      .select("id")
      .eq("seller_id", sellerId)
      .eq("is_active", true)
      .limit(1);
    if (tiersError) {
      console.error("Bundle tier lookup failed", tiersError.message);
      return json({ error_code: "bundle_settings_unavailable" }, 503);
    }
    if (!activeTiers || activeTiers.length === 0) {
      return json({ error_code: "bundle_not_enabled_by_seller" }, 409);
    }

    const { data: areaRows, error: areaError } = await admin.rpc(
      "get_service_area_route_input",
      { p_service_area_id: serviceAreaId },
    );
    if (areaError || !Array.isArray(areaRows) || !areaRows.length) {
      return json({ error_code: "delivery_area_not_configured" }, 422);
    }

    const area = areaRows[0];
    const centerLatitude = Number(area.center_latitude);
    const centerLongitude = Number(area.center_longitude);
    const maxRoadDistanceKm = Number(area.max_road_distance_km);
    if (
      !Number.isFinite(centerLatitude) || !Number.isFinite(centerLongitude) ||
      !Number.isFinite(maxRoadDistanceKm) || maxRoadDistanceKm <= 0
    ) {
      return json({ error_code: "delivery_area_not_configured" }, 422);
    }

    const routeResponse = await fetch(
      "https://api.heigit.org/openrouteservice/v2/directions/driving-car",
      {
        method: "POST",
        headers: {
          "Authorization": orsApiKey,
          "Content-Type": "application/json",
          "Accept": "application/json",
        },
        body: JSON.stringify({
          coordinates: [
            [centerLongitude, centerLatitude],
            [longitude, latitude],
          ],
          instructions: false,
          preference: "recommended",
        }),
        signal: AbortSignal.timeout(10000),
      },
    );

    if (routeResponse.status === 429) {
      return json({ error_code: "routing_quota_exceeded" }, 503);
    }
    if (!routeResponse.ok) {
      return json({ error_code: "routing_temporarily_unavailable" }, 502);
    }

    const route = await routeResponse.json();
    const meters = route?.routes?.[0]?.summary?.distance;
    if (typeof meters !== "number" || !Number.isFinite(meters)) {
      return json({ error_code: "no_driving_route_found" }, 422);
    }

    const roadDistanceKm = Math.round(meters / 10) / 100;
    if (roadDistanceKm > maxRoadDistanceKm) {
      return json({
        eligible: false,
        error_code: "outside_delivery_coverage",
        road_distance_km: roadDistanceKm,
        max_road_distance_km: maxRoadDistanceKm,
      }, 422);
    }

    const { data: bundleOrderId, error: orderError } = await admin.rpc(
      "create_delivery_bundle_order",
      {
        p_buyer_id: auth.user.id,
        p_seller_id: sellerId,
        p_items: items,
        p_delivery_service_area_id: serviceAreaId,
        p_delivery_address: address.trim(),
        p_delivery_latitude: latitude,
        p_delivery_longitude: longitude,
        p_delivery_road_distance_km: roadDistanceKm,
        p_delivery_landmark: landmark || null,
      },
    );

    if (orderError) {
      console.error("Bundle order creation failed", orderError.message);
      return json({ error: orderError.message, code: orderError.code }, 400);
    }

    // Notify the seller after the order is safely created. Notification
    // failure must not turn a successful order into a failed request.
    const { error: notificationError } = await admin.rpc("create_user_notification", {
      p_user_id: sellerId,
      p_type: "new_order",
      p_title: "طلب مجموعة جديد",
      p_body: "وصلك طلب شراء جماعي جديد.",
      p_data: { bundle_order_id: bundleOrderId },
      p_event_key: `bundle_new_order:${bundleOrderId}`,
    });
    if (notificationError) {
      console.error("Bundle seller notification failed", notificationError.message);
    }

    return json({
      success: true,
      bundle_order_id: bundleOrderId,
      road_distance_km: roadDistanceKm,
      max_road_distance_km: maxRoadDistanceKm,
    });
  } catch (error) {
    console.error("create-delivery-bundle-order failed", String(error));
    return json({ error: "Could not verify coverage or create the bundle order" }, 500);
  }
});
