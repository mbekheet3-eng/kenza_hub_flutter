import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json"}});
const hex=(bytes:Uint8Array)=>Array.from(bytes).map(v=>v.toString(16).padStart(2,"0")).join("");
const encode3986=(value:string)=>encodeURIComponent(value).replace(/[!'()*]/g,c=>"%"+c.charCodeAt(0).toString(16).toUpperCase());
const safeEqual=(a:string,b:string)=>{if(a.length!==b.length)return false;let n=0;for(let i=0;i<a.length;i++)n|=a.charCodeAt(i)^b.charCodeAt(i);return n===0;};

async function verifySignature(data:Record<string,unknown>,provided:string,key:string):Promise<boolean>{
  const keys=Array.isArray(data.signatureKeys)?data.signatureKeys.filter((v):v is string=>typeof v==="string").sort():[];
  const required=["amount","currency","kashierOrderId","merchantOrderId","status","transactionId"];
  if(required.some(k=>!keys.includes(k)||data[k]===undefined||data[k]===null)||!provided)return false;
  const message=keys.map(k=>`${k}=${encode3986(String(data[k]))}`).join("&");
  const cryptoKey=await crypto.subtle.importKey("raw",new TextEncoder().encode(key),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
  const digest=hex(new Uint8Array(await crypto.subtle.sign("HMAC",cryptoKey,new TextEncoder().encode(message))));
  return safeEqual(digest.toLowerCase(),provided.toLowerCase());
}

Deno.serve(async(req:Request)=>{
  if(req.method!=="POST")return json({error:"Method not allowed"},405);
  const url=Deno.env.get("SUPABASE_URL")??"";
  const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
  const paymentApiKey=Deno.env.get("KASHIER_API_KEY")??"";
  const secret=Deno.env.get("KASHIER_SECRET_KEY")??"";
  // Same explicit server-side choice as kashier-checkout: KASHIER_ENVIRONMENT
  // "test" | "live", independent of the hosting Supabase project. Safe default
  // when unset is "test"; an invalid value fails closed. The webhook itself
  // calls no Kashier host, but validating here keeps both functions in sync
  // and makes a misconfiguration visible instead of silently accepting events.
  const kashierEnv=(Deno.env.get("KASHIER_ENVIRONMENT")??"test").trim().toLowerCase();
  if(kashierEnv!=="test"&&kashierEnv!=="live"){console.error("kashier-webhook invalid KASHIER_ENVIRONMENT");return json({error:"Kashier environment invalid"},503);}
  if(!url||!service||!paymentApiKey||!secret)return json({error:"Webhook not configured"},503);
  try{
    const body=await req.json(),data=body?.data,event=String(body?.event??"");
    if(!data||typeof data!=="object")return json({error:"Invalid event"},400);
    const signature=req.headers.get("x-kashier-signature")??"";
    if(!await verifySignature(data,signature,paymentApiKey)){console.error("kashier-webhook invalid signature",event,String(data.status??""));return json({error:"Invalid signature"},401);}

    const sessionId=String(data.kashierOrderId);
    const merchantOrderId=String(data.merchantOrderId);
    const transactionId=String(data.transactionId);
    const status=String(data.status).toUpperCase();
    const amountCents=Math.round(Number(data.amount)*100);
    const currency=String(data.currency);
    if(!sessionId||!merchantOrderId||!transactionId||!Number.isSafeInteger(amountCents)||amountCents<=0||currency!=="EGP")
      return json({error:"Invalid signed payment fields"},400);

    const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
    let {data:payment,error:paymentError}=await admin.from("payments")
      .select("id,order_id,amount_cents,status,provider_order_id,provider_payment_intent_id")
      .eq("provider","kashier").eq("provider_payment_intent_id",sessionId).maybeSingle();
    if(!payment&&/^[0-9a-f-]{36}$/i.test(merchantOrderId)){
      const fb=await admin.from("payments")
        .select("id,order_id,amount_cents,status,provider_order_id,provider_payment_intent_id")
        .eq("provider","kashier").eq("id",merchantOrderId).maybeSingle();
      payment=fb.data;paymentError=fb.error;
    }
    if(paymentError||!payment){console.error("kashier-webhook payment not found",sessionId,merchantOrderId);return json({error:"Payment not found"},404);}
    if(payment.provider_order_id!==merchantOrderId||payment.amount_cents!==amountCents)
      return json({error:"Payment reference or amount mismatch"},409);

    const eventId=`${transactionId}:${status}:${event}`;
    const raw=JSON.stringify(body);
    const hash=hex(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(raw))));
    const {error:eventError}=await admin.from("payment_webhook_events").insert({
      provider:"kashier",event_id:eventId,provider_transaction_id:transactionId,
      provider_order_id:sessionId,event_kind:event||"unknown",payload_hash:hash,payload:body,
      processing_outcome:"pending"
    });
    if(eventError){if(eventError.code==="23505")return json({success:true,duplicate:true});return json({error:"Event could not be recorded"},500);}

    const now=new Date().toISOString();
    if(status==="SUCCESS"){
      const {data:order,error:orderError}=await admin.from("product_orders")
        .select("id,status,payment_status,payment_due_at").eq("id",payment.order_id).maybeSingle();
      if(orderError||!order){await admin.from("payment_webhook_events").update({processing_outcome:"needs_review"}).eq("provider","kashier").eq("event_id",eventId);return json({error:"Order not found"},404);}
      const due=order.payment_due_at?Date.parse(order.payment_due_at):NaN;
      const timely=order.status==="accepted"&&order.payment_status==="unpaid"&&Number.isFinite(due)&&Date.now()<=due;
      const nextStatus=timely?"paid":"refund_required";
      const {data:updated,error:updateError}=await admin.from("payments").update({
        status:nextStatus,paid_at:now,provider_transaction_id:transactionId,payment_method:["card","wallet","instapay"].includes(String(data.method))?String(data.method):"card",last_error:timely?null:"Kashier payment succeeded after order payment window or order state ended"
      }).eq("id",payment.id).in("status",["pending","authorized"]).select("id").maybeSingle();
      if(updateError||!updated){await admin.from("payment_webhook_events").update({processing_outcome:"needs_review"}).eq("provider","kashier").eq("event_id",eventId);return json({error:"Payment state requires review"},409);}
      if(timely){
        const {error:orderUpdateError}=await admin.from("product_orders").update({
          payment_status:"paid",paid_at:now,delivery_sla_deadline:new Date(Date.now()+72*60*60*1000).toISOString()
        }).eq("id",payment.order_id).eq("payment_status","unpaid");
        if(orderUpdateError){await admin.from("payment_webhook_events").update({processing_outcome:"needs_review"}).eq("provider","kashier").eq("event_id",eventId);return json({error:"Order update requires review"},500);}
      }else{
        await admin.from("product_orders").update({payment_late_at:now,admin_review_required:true,admin_review_reason:"Late Kashier payment requires refund review"}).eq("id",payment.order_id);
      }
      await admin.from("payment_webhook_events").update({processing_outcome:timely?"applied":"needs_review",processed_at:now}).eq("provider","kashier").eq("event_id",eventId);
      return json({success:true,paid:timely,late_payment:!timely});
    }
    if(status==="FAILURE"){
      await admin.from("payments").update({status:"failed",provider_transaction_id:transactionId,last_error:"Kashier reported FAILURE"}).eq("id",payment.id).eq("status","pending");
    }
    await admin.from("payment_webhook_events").update({processing_outcome:"applied",processed_at:now}).eq("provider","kashier").eq("event_id",eventId);
    return json({success:true,paid:false,pending:status==="PENDING"});
  }catch(error){
    console.error("kashier-webhook error",String(error));
    return json({error:"Webhook processing failed"},500);
  }
});
