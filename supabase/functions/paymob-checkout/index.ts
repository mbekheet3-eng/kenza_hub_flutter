import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers:{...cors,"Content-Type":"application/json"}});
// Safe key diagnostics for failure records: standard prefix category and
// length only — never any other characters of the value. Helps tell a
// wrong-type paste (public key / HMAC / truncated) from a Paymob-side
// integration problem without exposing secrets.
const classifyKey = (value: string): string => {
  const prefixes = ["egy_pk_test","egy_sk_test","egy_pk_live","egy_sk_live"];
  const category = prefixes.find((p) => value.startsWith(p)) ?? "other";
  const whitespace = value !== value.trim() ? ",ws" : "";
  return `${category}(len=${value.length}${whitespace})`;
};
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", {headers:cors});
  if (req.method !== "POST") return json({error:"Method not allowed"},405);
  const authz = req.headers.get("Authorization") ?? "";
  if (!authz.startsWith("Bearer ")) return json({error_code:"unauthorized"},401);
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const secret = Deno.env.get("PAYMOB_SECRET_KEY") ?? "";
  const publicKey = Deno.env.get("PAYMOB_PUBLIC_KEY") ?? "";
  const configuredIntegration = (Deno.env.get("PAYMOB_CARD_INTEGRATION_ID") ?? "").trim();
  // Environment is an explicit server-side choice (trial phase: PROD may
  // talk to Paymob test). Paymob uses one API host; the keys decide test vs
  // live, so guard against mixing them. Default: test. Invalid: fail closed.
  const environment = (Deno.env.get("PAYMOB_ENVIRONMENT") ?? "test").trim().toLowerCase();
  // Paymob returned 404 "Integration ID does not exist" for the UIG test
  // integration 6084713 on 2026-12-15. Docs allow method names ("card")
  // and require ID status to match the secret key, so in test try the
  // method name first, then the account's VPC integration, then UIG.
  const integrationCandidates: Array<string | number> = environment === "test"
    ? ["card", 6084711, 6084713]
    : [Number(configuredIntegration)];
  const integrationRaw = String(integrationCandidates[integrationCandidates.length - 1]);
  if (environment !== "test" && environment !== "live") return json({error_code:"paymob_environment_invalid"},503);
  const keyMismatch = environment === "test"
    ? (secret.includes("_live_") || publicKey.includes("_live_"))
    : (secret.includes("_test_") || publicKey.includes("_test_"));
  if (keyMismatch) return json({error_code:"paymob_environment_key_mismatch"},503);
  if (!url || !anon || !service || !secret || !publicKey || !/^\d+$/.test(integrationRaw)) return json({error_code:"paymob_not_configured"},503);
  const userClient = createClient(url, anon, {global:{headers:{Authorization:authz}},auth:{persistSession:false,autoRefreshToken:false}});
  const {data:auth,error:authError} = await userClient.auth.getUser(authz.slice(7));
  if (authError || !auth.user) return json({error_code:"invalid_session"},401);
  try {
    const body = await req.json();
    const orderId = typeof body?.order_id === "string" ? body.order_id : "";
    if (!/^[0-9a-f-]{36}$/i.test(orderId)) return json({error_code:"invalid_order_id"},400);
    const admin = createClient(url, service, {auth:{persistSession:false,autoRefreshToken:false}});
    // protection_fee_percent is the order's snapshot of the settings
    // percent; retry without it on a pre-migration database (legacy
    // orders then fall back to 8 below).
    let {data:order,error:orderError} = await admin.from("product_orders")
      .select("id,buyer_id,seller_id,agreed_price,status,payment_status,currency,fulfillment_method,checkout_payment_method,buyer_protection_selected,protection_fee_cents,protection_fee_percent,shipping_fee_cents,payment_due_at,source_auction_id")
      .eq("id",orderId).maybeSingle();
    if (orderError) {
      ({data:order,error:orderError} = await admin.from("product_orders")
        .select("id,buyer_id,seller_id,agreed_price,status,payment_status,currency,fulfillment_method,checkout_payment_method,buyer_protection_selected,protection_fee_cents,shipping_fee_cents,payment_due_at,source_auction_id")
        .eq("id",orderId).maybeSingle());
    }
    if (orderError || !order) return json({error_code:"order_not_found"},404);
    if (order.buyer_id !== auth.user.id) return json({error_code:"not_order_buyer"},403);
    if (order.status !== "accepted" || order.payment_status !== "unpaid") return json({error_code:"order_not_payable"},409);
    if (order.currency !== "EGP") return json({error_code:"unsupported_currency"},422);
    // Auction winner orders are personal_pickup + card: the winner
    // pays exactly the winning price, no shipping/protection added.
    const isAuctionOrder = typeof order.source_auction_id === "string" && order.source_auction_id.length > 0;
    if ((!isAuctionOrder && order.fulfillment_method !== "kenza_shipping") || order.checkout_payment_method === "cash_on_delivery") return json({error_code:"online_payment_not_available_for_fulfillment"},409);
    const paymentDueAt = order.payment_due_at ? Date.parse(order.payment_due_at) : NaN;
    if (!Number.isFinite(paymentDueAt) || Date.now() > paymentDueAt) return json({error_code:"payment_window_expired"},409);
    const price = Math.round(Number(order.agreed_price) * 100);
    if (!Number.isSafeInteger(price) || price <= 0) return json({error_code:"invalid_order_amount"},422);
    const protectionSelected = !isAuctionOrder && order.buyer_protection_selected === true;
    const fee = protectionSelected ? Number(order.protection_fee_cents ?? 0) : 0; // stored by SQL, the one calculation
    const shipping = isAuctionOrder ? 0 : Number(order.shipping_fee_cents ?? 0);
    if (!Number.isSafeInteger(shipping) || shipping < 0) return json({error_code:"invalid_shipping_amount"},422);
    const total = price + fee + shipping;
    const paymentId = crypto.randomUUID();
    const {data:existing} = await admin.from("payments").select("id,status,creation_state")
      .eq("order_id",orderId).in("status",["pending","authorized"]).maybeSingle();
    if (existing) return json({error_code:"payment_attempt_already_active",payment_id:existing.id},409);
    const {error:insertError} = await admin.from("payments").insert({
      id:paymentId, order_id:orderId, provider:"paymob", merchant_order_id:paymentId,
      product_price_cents:price, fee_percent:protectionSelected ? (Number.isSafeInteger(order.protection_fee_percent) && order.protection_fee_percent >= 0 ? order.protection_fee_percent : 8) : 0, fee_cents:fee,
      delivery_fee_cents:shipping, amount_cents:total, currency:"EGP",
      payment_method:"card", buyer_protection_selected:protectionSelected,
      status:"pending", creation_state:"not_attempted"
    });
    if (insertError) return json({error_code:"payment_reservation_failed",details:insertError.code},409);
    const meta = auth.user.user_metadata ?? {};
    const phone = auth.user.phone ?? meta.phone ?? meta.phone_number ?? "01000000000";
    const fullName = String(meta.full_name ?? meta.name ?? "Kenza Buyer").trim().split(/\s+/);
    const billing = {
      first_name:fullName[0] || "Kenza", last_name:fullName.slice(1).join(" ") || "Buyer",
      email:auth.user.email ?? "sandbox-buyer@kenza.app",
      phone_number:String(phone), apartment:"NA", floor:"NA", street:"NA",
      building:"NA", shipping_method:"NA", postal_code:"NA", city:"Cairo",
      state:"Cairo", country:"EG", extra_description:`Kenza ${environment} checkout`
    };
    let response: Response | null = null;
    let result: any = {};
    let usedIntegration: string | number = integrationCandidates[0];
    for (const candidate of integrationCandidates) {
      usedIntegration = candidate;
      try {
        response = await fetch("https://accept.paymob.com/v1/intention/", {
          method:"POST",
          headers:{"Authorization":`Token ${secret}`,"Content-Type":"application/json"},
          body:JSON.stringify({
            amount:total, currency:"EGP", payment_methods:[candidate],
            billing_data:billing, special_reference:paymentId,
            extras:{kenza_order_id:orderId, kenza_payment_id:paymentId},
            notification_url:`${url}/functions/v1/paymob-webhook`,
            redirection_url:"https://kenza.app/payment-result"
          }),
          signal:AbortSignal.timeout(20000)
        });
      } catch (_) {
        await admin.from("payments").update({creation_state:"unknown",last_error:"Paymob intention request outcome unknown"}).eq("id",paymentId);
        return json({error_code:"paymob_creation_unknown",payment_id:paymentId},502);
      }
      result = await response.json().catch(()=>({}));
      if (response.ok && result?.client_secret) break;
      // Only an unknown-integration 404 is worth trying the next candidate.
      if (response.status !== 404) break;
      console.warn("Paymob integration candidate rejected, trying next", {candidate});
    }
    if (!response) return json({error_code:"paymob_creation_unknown",payment_id:paymentId},502);
    if (!response.ok || !result?.client_secret || !result?.id || !result?.intention_order_id) {
      const providerMessage = String(result?.detail ?? result?.message ?? "").slice(0,300);
      await admin.from("payments").update({status:"failed",creation_state:"failed",last_error:`Paymob HTTP ${response.status}${providerMessage ? ": " + providerMessage : ""} [keydiag secret=${classifyKey(secret)} public=${classifyKey(publicKey)} env=${environment} tried=${integrationCandidates.join("/")}]`}).eq("id",paymentId);
      return json({error_code:"paymob_intention_failed",provider_status:response.status},502);
    }
    const {error:updateError} = await admin.from("payments").update({
      creation_state:"confirmed", paymob_intention_id:String(result.id),
      paymob_order_id:Number(result.intention_order_id), integration_id:typeof usedIntegration === "number" ? usedIntegration : 0,
      provider_order_id:String(result.intention_order_id),
      provider_payment_intent_id:String(result.id),
      provider_integration_id:String(usedIntegration)
    }).eq("id",paymentId);
    if (updateError) {
      await admin.from("payments").update({creation_state:"unknown",last_error:"Intention created; database confirmation failed"}).eq("id",paymentId);
      return json({error_code:"payment_confirmation_pending",payment_id:paymentId},502);
    }
    const checkoutUrl = `https://accept.paymob.com/unifiedcheckout/?publicKey=${encodeURIComponent(publicKey)}&clientSecret=${encodeURIComponent(result.client_secret)}`;
    return json({success:true,payment_id:paymentId,checkout_url:checkoutUrl,amount_cents:total,breakdown:{product_price_cents:price,protection_fee_cents:fee,shipping_fee_cents:shipping}});
  } catch (e) {
    console.error("paymob-checkout error",String(e));
    return json({error_code:"checkout_internal_error"},500);
  }
});