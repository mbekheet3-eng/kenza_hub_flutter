import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const authz=req.headers.get("Authorization")??"";
 if(!authz.startsWith("Bearer "))return json({error:"Authentication required"},401);
 const url=Deno.env.get("SUPABASE_URL")??"",anon=Deno.env.get("SUPABASE_ANON_KEY")??"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"",ors=Deno.env.get("ORS_API_KEY")??"";
 if(!url||!anon||!service||!ors)return json({error_code:"delivery_not_configured"},503);
 const userClient=createClient(url,anon,{global:{headers:{Authorization:authz}},auth:{persistSession:false,autoRefreshToken:false}});
 const {data:auth,error:authError}=await userClient.auth.getUser(authz.slice(7).trim());
 if(authError||!auth.user)return json({error:"Invalid session"},401);
 try{
  const body=await req.json(),offerId=body?.offer_id;
  if(typeof offerId!=="string")return json({error:"offer_id is required"},400);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:offer,error:offerError}=await admin.from("product_offers").select("id,buyer_id,seller_id,status,counter_price,delivery_service_area_id,delivery_address,delivery_landmark,delivery_latitude,delivery_longitude").eq("id",offerId).maybeSingle();
  if(offerError||!offer)return json({error_code:"offer_not_found"},404);
  if(offer.status!=="pending")return json({error_code:"offer_not_pending"},409);
  const actor=auth.user.id;
  if(actor!==offer.seller_id && !(actor===offer.buyer_id&&offer.counter_price!==null))return json({error:"Not authorized to accept this offer"},403);
  if(!offer.delivery_service_area_id||!offer.delivery_address||typeof offer.delivery_latitude!=="number"||typeof offer.delivery_longitude!=="number")
    return json({error_code:"offer_requires_delivery_address"},422);
  const {data:areas,error:areaError}=await admin.rpc("get_service_area_route_input",{p_service_area_id:offer.delivery_service_area_id});
  if(areaError||!Array.isArray(areas)||!areas.length)return json({error_code:"delivery_area_not_configured"},422);
  const area=areas[0],clat=Number(area.center_latitude),clon=Number(area.center_longitude),limit=Number(area.max_road_distance_km);
  const routeResponse=await fetch("https://api.heigit.org/openrouteservice/v2/directions/driving-car",{
   method:"POST",headers:{"Authorization":ors,"Content-Type":"application/json","Accept":"application/json"},
   body:JSON.stringify({coordinates:[[clon,clat],[offer.delivery_longitude,offer.delivery_latitude]],instructions:false,preference:"recommended"}),
   signal:AbortSignal.timeout(10000)
  });
  if(routeResponse.status===429)return json({error_code:"routing_quota_exceeded"},503);
  if(!routeResponse.ok)return json({error_code:"routing_temporarily_unavailable"},502);
  const route=await routeResponse.json(),meters=route?.routes?.[0]?.summary?.distance;
  if(typeof meters!=="number"||!Number.isFinite(meters))return json({error_code:"no_driving_route_found"},422);
  const km=Math.round(meters/10)/100;
  if(km>limit)return json({error_code:"outside_delivery_coverage",road_distance_km:km,max_road_distance_km:limit},422);
  const {data:orderId,error:rpcError}=await admin.rpc("accept_product_offer_with_delivery",{
   p_offer_id:offerId,p_actor_id:actor,p_verified_road_distance_km:km
  });
  if(rpcError){console.error("Offer acceptance failed",rpcError.message);return json({error:rpcError.message,code:rpcError.code},400);}
  return json({success:true,order_id:orderId,road_distance_km:km,max_road_distance_km:limit});
 }catch(e){console.error("accept-delivery-offer failed",String(e));return json({error:"Could not verify offer delivery coverage"},500);}
});