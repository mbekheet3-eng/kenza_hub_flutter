const cors = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {status, headers:{...cors,"Content-Type":"application/json"}});

// Payment gateway is an explicit server-side choice (PAYMENT_GATEWAY:
// "kashier" | "paymob"), so trials can switch gateways without rebuilding
// the app. Safe default when unset is "kashier"; invalid values fail closed.
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", {headers:cors});
  if (req.method !== "POST") return json({error_code:"method_not_allowed"},405);
  const authz = req.headers.get("Authorization") ?? "";
  if (!authz.startsWith("Bearer ")) return json({error_code:"unauthorized"},401);
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  if (!url || !anon) return json({error_code:"payment_not_configured"},503);
  const gateway = (Deno.env.get("PAYMENT_GATEWAY") ?? "kashier").trim().toLowerCase();
  if (gateway !== "kashier" && gateway !== "paymob") {
    return json({error_code:"payment_gateway_invalid"},503);
  }
  const body = await req.text();
  try {
    const response = await fetch(`${url}/functions/v1/${gateway}-checkout`, {
      method:"POST",
      headers:{"Authorization":authz,"apikey":anon,"Content-Type":"application/json"},
      body,
      signal:AbortSignal.timeout(30000),
    });
    const text = await response.text();
    return new Response(text, {status:response.status, headers:{...cors,"Content-Type":"application/json"}});
  } catch (error) {
    console.error("payment-checkout delegation failed", String(error));
    return json({error_code:"checkout_unavailable"},502);
  }
});
