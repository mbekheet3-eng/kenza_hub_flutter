import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders={ "Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods":"POST, OPTIONS" };
function json(data:unknown,status=200){return new Response(JSON.stringify(data),{status,headers:{...corsHeaders,"Content-Type":"application/json"}});}
function validCoordinate(lat:unknown,lon:unknown):lat is number{return typeof lat==="number"&&Number.isFinite(lat)&&typeof lon==="number"&&Number.isFinite(lon)&&lat>=-90&&lat<=90&&lon>=-180&&lon<=180;}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:corsHeaders});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const authorization=req.headers.get("Authorization")??"";
 if(!authorization.startsWith("Bearer "))return json({error:"Authentication required"},401);
 const supabaseUrl=Deno.env.get("SUPABASE_URL")??"",anonKey=Deno.env.get("SUPABASE_ANON_KEY")??"",serviceRoleKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"",orsApiKey=Deno.env.get("ORS_API_KEY")??"";
 if(!supabaseUrl||!anonKey||!serviceRoleKey)return json({error:"Backend is not configured"},503);
 if(!orsApiKey)return json({error_code:"routing_provider_not_configured",message:"Road-distance checking is not available yet."},503);
 const userClient=createClient(supabaseUrl,anonKey,{global:{headers:{Authorization:authorization}},auth:{persistSession:false,autoRefreshToken:false}});
 const token=authorization.slice("Bearer ".length).trim(),{data:authData,error:authError}=await userClient.auth.getUser(token);
 if(authError||!authData.user)return json({error:"Invalid session"},401);
 try{
  const body=await req.json(),areaId=body?.service_area_id,lat=body?.delivery_latitude,lon=body?.delivery_longitude;
  if(typeof areaId!=="string"||!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(areaId)||!validCoordinate(lat,lon))
   return json({error:"A service-area ID and valid delivery coordinates are required."},400);
  const admin=createClient(supabaseUrl,serviceRoleKey,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:input,error}=await admin.rpc("get_service_area_route_input",{p_service_area_id:areaId});
  if(error){console.error("Could not load route input",error.message);return json({error:"Could not verify delivery coverage."},500);}
  if(!Array.isArray(input)||input.length===0)return json({error_code:"delivery_area_not_configured",eligible:false,message:"This delivery area is not active or has no center and distance limit configured."},200);
  const source=input[0],maxKm=Number(source.max_road_distance_km),centerLat=Number(source.center_latitude),centerLon=Number(source.center_longitude);
  if(![maxKm,centerLat,centerLon].every(Number.isFinite)||maxKm<=0)return json({error:"Delivery settings are incomplete."},503);
  const controller=new AbortController(),timeout=setTimeout(()=>controller.abort(),9000);let routeResponse:Response;
  try{routeResponse=await fetch("https://api.heigit.org/openrouteservice/v2/directions/driving-car",{method:"POST",headers:{"Authorization":orsApiKey,"Content-Type":"application/json","Accept":"application/json"},body:JSON.stringify({coordinates:[[centerLon,centerLat],[lon,lat]],instructions:false,preference:"recommended"}),signal:controller.signal});}
  finally{clearTimeout(timeout);}
  if(routeResponse.status===429)return json({error_code:"routing_quota_exceeded"},503);
  if(!routeResponse.ok){console.error("OpenRouteService returned",routeResponse.status);return json({error_code:"routing_temporarily_unavailable"},502);}
  const route=await routeResponse.json(),meters=route?.routes?.[0]?.summary?.distance;
  if(typeof meters!=="number"||!Number.isFinite(meters))return json({error_code:"no_driving_route_found",eligible:false},200);
  const distanceKm=Math.round(meters/1000*100)/100;
  return json({eligible:distanceKm<=maxKm,road_distance_km:distanceKm,max_road_distance_km:maxKm,distance_unit:"km"});
 }catch(error){console.error("check-delivery-distance failed",String(error));return json({error:"Could not calculate road distance."},500);}
});
