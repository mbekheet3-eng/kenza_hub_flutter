import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json"}});
const hex=(b:Uint8Array)=>Array.from(b).map(x=>x.toString(16).padStart(2,"0")).join("");
const hash=async(s:string)=>hex(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s))));
const equal=(a:string,b:string)=>{if(a.length!==b.length)return false;let x=0;for(let i=0;i<a.length;i++)x|=a.charCodeAt(i)^b.charCodeAt(i);return x===0;};
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const hmacSecret=Deno.env.get("PAYMOB_HMAC_SECRET")??"",url=Deno.env.get("SUPABASE_URL")??"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
 if(!hmacSecret||!url||!service)return json({error:"Webhook not configured"},503);
 try{
  const body=await req.json(),obj=body?.obj;if(!obj||typeof obj!=="object")return json({error:"Invalid callback"},400);
  const provided=new URL(req.url).searchParams.get("hmac")??"";
  const fields=[obj.amount_cents,obj.created_at,obj.currency,obj.error_occured,obj.has_parent_transaction,obj.id,obj.integration_id,obj.is_3d_secure,obj.is_auth,obj.is_capture,obj.is_refunded,obj.is_standalone_payment,obj.is_voided,obj.order?.id,obj.owner,obj.pending,obj.source_data?.pan,obj.source_data?.sub_type,obj.source_data?.type,obj.success];
  if(fields.some(v=>v===undefined||v===null))return json({error:"Incomplete callback fields"},400);
  const message=fields.map(v=>String(v)).join(""),key=await crypto.subtle.importKey("raw",new TextEncoder().encode(hmacSecret),{name:"HMAC",hash:"SHA-512"},false,["sign"]);
  const expected=hex(new Uint8Array(await crypto.subtle.sign("HMAC",key,new TextEncoder().encode(message))));
  if(!equal(expected,provided.toLowerCase()))return json({error:"Invalid HMAC"},401);
  const txn=Number(obj.id),paymobOrder=Number(obj.order?.id),amount=Number(obj.amount_cents),integration=Number(obj.integration_id);
  if(!Number.isSafeInteger(txn)||!Number.isSafeInteger(paymobOrder)||!Number.isSafeInteger(amount))return json({error:"Invalid callback ids"},400);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:p,error:lookupError}=await admin.from("payments").select("id,order_id,amount_cents,integration_id,status").eq("paymob_order_id",paymobOrder).maybeSingle();
  if(lookupError||!p)return json({error:"Payment not found"},404);
  if(p.amount_cents!==amount||p.integration_id!==integration||obj.currency!=="EGP")return json({error:"Payment amount or integration mismatch"},409);
  const success=obj.success===true&&!obj.pending&&!obj.error_occured&&obj.is_auth!==true&&(obj.is_capture===true||obj.is_standalone_payment===true);
  const now=new Date().toISOString(),eventId=String(txn),eventHash=await hash(JSON.stringify(body));
  const {error:eventError}=await admin.from("paymob_webhook_events").insert({event_id:eventId,paymob_transaction_id:txn,paymob_order_id:paymobOrder,event_kind:success?"payment_success":"payment_failed",payload_hash:eventHash,payload:body,processing_outcome:"pending"});
  if(eventError){if(eventError.code==="23505")return json({success:true,duplicate:true});console.error("Webhook event log failed",eventError.code);return json({error:"Event could not be recorded"},500);}
  if(success){
   const {data:updated,error:updateError}=await admin.from("payments").update({status:"paid",paid_at:now,paymob_transaction_id:txn,last_error:null}).eq("id",p.id).in("status",["pending","authorized"]).select("id").maybeSingle();
   if(updateError||!updated){await admin.from("paymob_webhook_events").update({processing_outcome:"needs_review"}).eq("event_id",eventId);return json({error:"Payment state requires review"},409);}
   const {error:orderError}=await admin.from("product_orders").update({payment_status:"paid",paid_at:now,delivery_sla_deadline:new Date(Date.now()+72*60*60*1000).toISOString()}).eq("id",p.order_id).eq("payment_status","unpaid");
   if(orderError){await admin.from("paymob_webhook_events").update({processing_outcome:"needs_review"}).eq("event_id",eventId);return json({error:"Order update requires review"},500);}
   await admin.from("paymob_webhook_events").update({processing_outcome:"applied",processed_at:now}).eq("event_id",eventId);
   return json({success:true,paid:true});
  }
  await admin.from("payments").update({status:"failed",paymob_transaction_id:txn,last_error:"Paymob reported an unsuccessful transaction"}).eq("id",p.id).eq("status","pending");
  await admin.from("paymob_webhook_events").update({processing_outcome:"applied",processed_at:now}).eq("event_id",eventId);
  return json({success:true,paid:false});
 }catch(e){console.error("paymob-webhook error",String(e));return json({error:"Webhook processing failed"},500);}
});