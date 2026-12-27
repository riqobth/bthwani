import type {Session} from '../domains/identity/contracts';

export type DeliveryStudyPlan={id:string;name:string;price:number;deliveries:number;days:number;minimum:number;published:boolean;revision:number};
export type DeliveryStudySubscription={plan:DeliveryStudyPlan;started:string;ends:string;cancelled:boolean};
export function deliveryStudyRequest(session:Session,nativeOrigin?:string){
 const origin=session.mode==='browser'?'':nativeOrigin;
 async function request(path:string,method='GET',body?:unknown):Promise<unknown>{
  if(origin===undefined)throw new Error('عنوان الخدمة المحلية غير متاح.');
  const controller=new AbortController();
  const timeout=setTimeout(()=>controller.abort(),10000);
  try{
   const response=await fetch(origin+'/development/delivery-study'+path,{
    method,signal:controller.signal,credentials:session.mode==='browser'?'same-origin':'omit',
    headers:{...(session.mode==='native'?{'X-Session-Token':session.token}:{}),...(body!==undefined?{'Content-Type':'application/json'}:{})},
    ...(body!==undefined?{body:JSON.stringify(body)}:{}),
   });
   if(!response.ok)throw new Error(response.status===409?'تغيرت الشروط أو يوجد اشتراك نشط. حدّث البيانات قبل المحاولة.':'تعذر إكمال التجربة. حدّث البيانات وحاول مجددًا.');
   return await response.json() as unknown;
  }finally{clearTimeout(timeout)}
 }
 function plan(value:unknown):DeliveryStudyPlan{
  if(!value||typeof value!=='object')throw new Error('بيانات الباقة غير صالحة.');
  const p=value as Record<string,unknown>;
  if(typeof p.id!=='string'||typeof p.name!=='string'||typeof p.published!=='boolean'||
    !['price','deliveries','days','minimum','revision'].every(k=>typeof p[k]==='number'&&Number.isSafeInteger(p[k])&&(p[k] as number)>=0))
   throw new Error('بيانات الباقة غير صالحة.');
  return p as DeliveryStudyPlan;
 }
 function subscription(value:unknown):DeliveryStudySubscription|null{
  if(value===null)return null;
  if(!value||typeof value!=='object')throw new Error('بيانات الاشتراك غير صالحة.');
  const s=value as Record<string,unknown>;
  if(typeof s.started!=='string'||typeof s.ends!=='string'||!Number.isFinite(Date.parse(s.started))||
    !Number.isFinite(Date.parse(s.ends))||typeof s.cancelled!=='boolean')throw new Error('بيانات الاشتراك غير صالحة.');
  return {...s,plan:plan(s.plan)} as DeliveryStudySubscription;
 }
 async function plans(operator=false){
  const data=await request(operator?'/operator':'');
  if(!Array.isArray(data))throw new Error('بيانات الباقات غير صالحة.');
  return data.map(plan);
 }
 return {plans,subscription:async()=>subscription(await request('/subscription')),
  subscribe:async(p:DeliveryStudyPlan)=>subscription(await request('/subscription','POST',{planId:p.id,revision:p.revision,consent:true})),
  cancel:async()=>subscription(await request('/cancel','POST')),
  update:async(p:DeliveryStudyPlan)=>plan(await request('/operator/'+encodeURIComponent(p.id),'PUT',{
   price:p.price,deliveries:p.deliveries,days:p.days,minimum:p.minimum,published:p.published,revision:p.revision,
  })),
 };
}
