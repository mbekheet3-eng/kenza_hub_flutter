import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json = (body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
const asInt=(v:unknown)=>typeof v==="number"&&Number.isSafeInteger(v)?v:NaN;

Deno.serve(async(req:Request)=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
  if(req.method!=="POST")return json({error_code:"method_not_allowed"},405);
  const authz=req.headers.get("Authorization")??"";
  if(!authz.startsWith("Bearer "))return json({error_code:"unauthorized"},401);

  const url=Deno.env.get("SUPABASE_URL")??"";
  const anon=Deno.env.get("SUPABASE_ANON_KEY")??"";
  const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
  const mid=(Deno.env.get("KASHIER_MID")??"").trim();
  const apiKey=(Deno.env.get("KASHIER_API_KEY")??"").trim();
  const secret=(Deno.env.get("KASHIER_SECRET_KEY")??"").trim();
  // Kashier environment is an explicit server-side choice (KASHIER_ENVIRONMENT:
  // "test" | "live"), independent of which Supabase project hosts this function.
  // During trials PROD may point at Kashier test with default/test keys.
  // Safe default when unset is "test" (no real money); an invalid value fails
  // closed. Launch requires "live" together with live Kashier keys.
  const kashierEnv=(Deno.env.get("KASHIER_ENVIRONMENT")??"test").trim().toLowerCase();
  if(kashierEnv!=="test"&&kashierEnv!=="live")return json({error_code:"kashier_environment_invalid"},503);
  const kashierHost=kashierEnv==="live"?"https://api.kashier.io":"https://test-api.kashier.io";
  if(!url||!anon||!service||!mid||!apiKey||!secret)return json({error_code:"kashier_not_configured"},503);

  const userClient=createClient(url,anon,{global:{headers:{Authorization:authz}},auth:{persistSession:false,autoRefreshToken:false}});
  const {data:auth,error:authError}=await userClient.auth.getUser(authz.slice(7));
  if(authError||!auth.user)return json({error_code:"invalid_session"},401);

  try{
    const body=await req.json();
    const orderId=typeof body?.order_id==="string"?body.order_id:"";
    const method="card";
    if(!/^[0-9a-f-]{36}$/i.test(orderId))return json({error_code:"invalid_order_id"},400);

    const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
    // protection_fee_percent is the order's snapshot of the settings
    // percent; retry without it on a pre-migration database (legacy
    // orders then fall back to 8 below).
    let {data:order,error:orderError}=await admin.from("product_orders")
      .select("id,buyer_id,seller_id,agreed_price,status,payment_status,currency,fulfillment_method,checkout_payment_method,buyer_protection_selected,protection_fee_cents,protection_fee_percent,shipping_fee_cents,payment_due_at,source_auction_id")
      .eq("id",orderId).maybeSingle();
    if(orderError){
      ({data:order,error:orderError}=await admin.from("product_orders")
        .select("id,buyer_id,seller_id,agreed_price,status,payment_status,currency,fulfillment_method,checkout_payment_method,buyer_protection_selected,protection_fee_cents,shipping_fee_cents,payment_due_at,source_auction_id")
        .eq("id",orderId).maybeSingle());
    }
    if(orderError||!order)return json({error_code:"order_not_found"},404);
    if(order.buyer_id!==auth.user.id)return json({error_code:"not_order_buyer"},403);
    if(order.status!=="accepted"||order.payment_status!=="unpaid")return json({error_code:"order_not_payable"},409);
    // Auction winner orders are personal_pickup + card: the winner
    // pays exactly the winning price, no shipping/protection added.
    const isAuctionOrder=typeof order.source_auction_id==="string"&&order.source_auction_id.length>0;
    if(!isAuctionOrder&&(order.fulfillment_method!=="kenza_shipping"||order.checkout_payment_method==="cash_on_delivery"))return json({error_code:"online_payment_not_available_for_fulfillment"},409);
    if(isAuctionOrder&&order.checkout_payment_method==="cash_on_delivery")return json({error_code:"online_payment_not_available_for_fulfillment"},409);
    if(order.currency!=="EGP")return json({error_code:"unsupported_currency"},422);
    const dueAt=order.payment_due_at?Date.parse(order.payment_due_at):NaN;
    if(!Number.isFinite(dueAt)||Date.now()>dueAt)return json({error_code:"payment_window_expired"},409);

    const price= Math.round(Number(order.agreed_price)*100);
    const fee=isAuctionOrder?0:asInt(order.protection_fee_cents); // stored by SQL, the one calculation
    const shipping=isAuctionOrder?0:asInt(order.shipping_fee_cents);
    if(!Number.isSafeInteger(price)||price<=0||!Number.isSafeInteger(shipping)||shipping<0)
      return json({error_code:"invalid_order_amount"},422);
    const total=price+fee+shipping;
    if(!Number.isSafeInteger(total)||total<=0)return json({error_code:"invalid_order_amount"},422);

    const {data:existing}=await admin.from("payments").select("id,status,creation_state,provider")
      .eq("order_id",orderId).in("status",["pending","authorized"]).maybeSingle();
    if(existing)return json({error_code:"payment_attempt_already_active",payment_id:existing.id},409);

    const paymentId=crypto.randomUUID();
    const {error:insertError}=await admin.from("payments").insert({
      id:paymentId,order_id:orderId,provider:"kashier",merchant_order_id:paymentId,
      product_price_cents:price,fee_percent:!isAuctionOrder&&order.buyer_protection_selected?(asInt(order.protection_fee_percent)>=0?asInt(order.protection_fee_percent):8):0,
      fee_cents:fee,delivery_fee_cents:shipping,amount_cents:total,currency:"EGP",
      payment_method:method,buyer_protection_selected:!isAuctionOrder&&!!order.buyer_protection_selected,
      status:"pending",creation_state:"not_attempted"
    });
    if(insertError){console.error("Kashier payment reservation failed",insertError.code);return json({error_code:"payment_reservation_failed"},409);}

    const meta=auth.user.user_metadata??{};
    const email=auth.user.email??"sandbox-buyer@kenza.app";
    const reference=auth.user.id;
    const fullName=String(meta.full_name??meta.name??"Kenza Buyer").trim();
    const expireAt=new Date(dueAt).toISOString();
    const redirect="https://kenzahub.com/payment-result";
    const payload={
      expireAt,maxFailureAttempts:3,paymentType:"credit",
      amount:(total/100).toFixed(2),currency:"EGP",order:paymentId,
      merchantId:mid,merchantRedirect:redirect,type:"one-time",display:"ar",
      allowedMethods:"card,wallet",
      defaultMethod:"card",
      description:"Kenza order payment",failureRedirect:false,manualCapture:false,
      customer:{email,reference},
      serverWebhook:`${url}/functions/v1/kashier-webhook`,
      metaData:{kenzaOrderId:orderId,kenzaPaymentId:paymentId,customerName:fullName,kashierEnvironment:kashierEnv}
    };
    let response:Response;
    try{
      response=await fetch(`${kashierHost}/v3/payment/sessions`,{
        method:"POST",
        headers:{"Authorization":secret,"api-key":apiKey,"Content-Type":"application/json"},
        body:JSON.stringify(payload),
        signal:AbortSignal.timeout(20000)
      });
    }catch(_){
      await admin.from("payments").update({creation_state:"unknown",last_error:"Kashier session request outcome unknown"}).eq("id",paymentId);
      return json({error_code:"kashier_creation_unknown",payment_id:paymentId},502);
    }
    const result=await response.json().catch(()=>({}));
    const sessionId=typeof result?._id==="string"?result._id:"";
    const sessionUrl=typeof result?.sessionUrl==="string"?result.sessionUrl:"";
    if(!response.ok||!sessionId||!sessionUrl){
      await admin.from("payments").update({status:"failed",creation_state:"failed",last_error:`Kashier HTTP ${response.status}: ${String(result?.message??result?.messages?.en??result?.error?.cause??"").slice(0,300)}`}).eq("id",paymentId);
      return json({error_code:"kashier_session_failed",provider_status:response.status},502);
    }
    const {error:updateError}=await admin.from("payments").update({
      creation_state:"confirmed",provider_order_id:paymentId,
      provider_payment_intent_id:sessionId,provider_integration_id:mid
    }).eq("id",paymentId);
    if(updateError){
      await admin.from("payments").update({creation_state:"unknown",last_error:"Kashier session created; database confirmation failed"}).eq("id",paymentId);
      return json({error_code:"payment_confirmation_pending",payment_id:paymentId},502);
    }
    return json({success:true,payment_id:paymentId,checkout_url:sessionUrl,amount_cents:total,
      breakdown:{product_price_cents:price,protection_fee_cents:fee,shipping_fee_cents:shipping}});
  }catch(error){
    console.error("kashier-checkout error",String(error));
    return json({error_code:"checkout_internal_error"},500);
  }
});
