import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
const valid=(a:unknown,b:unknown)=>typeof a==="number"&&Number.isFinite(a)&&typeof b==="number"&&Number.isFinite(b)&&a>=-90&&a<=90&&b>=-180&&b<=180;
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const authz=req.headers.get("Authorization")??"";
 if(!authz.startsWith("Bearer "))return json({error:"Authentication required"},401);
 const url=Deno.env.get("SUPABASE_URL")??"",anon=Deno.env.get("SUPABASE_ANON_KEY")??"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"",ors=Deno.env.get("ORS_API_KEY")??"";
 if(!url||!anon||!service||!ors)return json({error_code:"delivery_not_configured"},503);
 const userClient=createClient(url,anon,{global:{headers:{Authorization:authz}},auth:{persistSession:false,autoRefreshToken:false}});
 const token=authz.slice(7).trim(),{data:auth,error:authError}=await userClient.auth.getUser(token);
 if(authError||!auth.user)return json({error:"Invalid session"},401);
 try{
  const b=await req.json(),area=b?.service_area_id,lat=b?.delivery_latitude,lon=b?.delivery_longitude,address=b?.delivery_address,product=b?.product_id,variant=b?.variant_id??null,quantity=b?.quantity??1;
  const protectionSelected=b?.buyer_protection_selected===true;
  const paymentMethod=b?.checkout_payment_method??"card";
  if(paymentMethod==="cash_on_delivery"&&protectionSelected)return json({error_code:"cod_protection_policy_pending"},409);
  if(!["card","wallet","instapay","cash_on_delivery"].includes(paymentMethod))return json({error:"Invalid checkout payment method"},400);
  if(typeof area!=="string"||typeof product!=="string"||typeof address!=="string"||address.trim().length<5||address.length>500||!valid(lat,lon)||!Number.isInteger(quantity)||quantity<1||quantity>99)return json({error:"Invalid order or delivery details"},400);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:inputs,error:areaError}=await admin.rpc("get_service_area_route_input",{p_service_area_id:area});
  if(areaError||!Array.isArray(inputs)||!inputs.length)return json({error_code:"delivery_area_not_configured"},422);
  const input=inputs[0],max=Number(input.max_road_distance_km),clat=Number(input.center_latitude),clon=Number(input.center_longitude);
  const response=await fetch("https://api.heigit.org/openrouteservice/v2/directions/driving-car",{method:"POST",headers:{"Authorization":ors,"Content-Type":"application/json","Accept":"application/json"},body:JSON.stringify({coordinates:[[clon,clat],[lon,lat]],instructions:false,preference:"recommended"}),signal:AbortSignal.timeout(10000)});
  if(response.status===429)return json({error_code:"routing_quota_exceeded"},503);
  if(!response.ok)return json({error_code:"routing_temporarily_unavailable"},502);
  const route=await response.json(),meters=route?.routes?.[0]?.summary?.distance;
  if(typeof meters!=="number"||!Number.isFinite(meters))return json({error_code:"no_driving_route_found"},422);
  const km=Math.round(meters/10)/100;
  if(km>max)return json({eligible:false,error_code:"outside_delivery_coverage",road_distance_km:km,max_road_distance_km:max},422);
  const {data:offer}=await admin.from("product_offers").select("id").eq("product_id",product).eq("buyer_id",auth.user.id).eq("status","pending").maybeSingle();
  if(offer)return json({error_code:"pending_offer_exists"},409);
  const {data:orderId,error:orderError}=await admin.rpc("create_delivery_product_order_checkout",{p_buyer_id:auth.user.id,p_product_id:product,p_variant_id:variant,p_quantity:quantity,p_service_area_id:area,p_delivery_address:address.trim(),p_delivery_landmark:typeof b?.delivery_landmark==="string"?b.delivery_landmark.trim().slice(0,200):null,p_delivery_latitude:lat,p_delivery_longitude:lon,p_delivery_road_distance_km:km,p_buyer_protection_selected:protectionSelected,p_checkout_payment_method:paymentMethod});
  if(orderError){console.error("Order creation failed",orderError.message);return json({error:orderError.message,code:orderError.code},400);}
  return json({success:true,order_id:orderId,road_distance_km:km,max_road_distance_km:max});
 }catch(e){console.error("create-delivery-order failed",String(e));return json({error:"Could not verify coverage or create the order"},500);}
});