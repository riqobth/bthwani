import {useEffect,useState} from 'react';
import {router} from 'expo-router';
import {AppState} from 'react-native';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';
import type {OfferAlert,ProductClient,Session} from '@bthwani/api-client';

export function CustomerOfferAlerts({client,session,scope}:{client:ProductClient;session:Session;scope:string}){
 const [snapshot,setSnapshot]=useState<{scope:string;attempt:number;items:OfferAlert[]}|null>(null);
 const [attempt,setAttempt]=useState(0);
 const [failed,setFailed]=useState(false);
 const [writeFailed,setWriteFailed]=useState(false);
 const [pending,setPending]=useState<number|null>(null);
 const items=snapshot?.scope===scope?snapshot.items:null;
 useEffect(()=>{
  if(pending!==null)return;
  let live=true;setFailed(false);
  void client.offerAlerts(session).then(v=>{if(live)setSnapshot({scope,attempt,items:v})},()=>{if(live)setFailed(true)});
  const timer=setInterval(()=>{if(AppState.currentState!=='background'&&AppState.currentState!=='inactive')setAttempt(n=>n+1)},15000);
  const subscription=AppState.addEventListener('change',state=>{if(state==='active')setAttempt(n=>n+1)});
  return ()=>{live=false;clearInterval(timer);subscription.remove()};
 },[client,session,scope,attempt,pending]);
 async function cancel(id:number){
  if(pending!==null)return;
  setPending(id);setWriteFailed(false);
  try{
   await client.setOfferAlert(session,id,false);
   setSnapshot(v=>v?.scope===scope?{...v,items:v.items.filter(x=>x.itemId!==id)}:v);
  }catch{setWriteFailed(true)}
  finally{setPending(null)}
 }
 async function open(item:OfferAlert){
  if(pending!==null)return;
  setPending(item.itemId);setWriteFailed(false);
  try{
   const current=item.notified&&!item.read?await client.readOfferAlert(session,item.itemId):await client.offerAlert(session,item.itemId);
   if(current.withdrawn){setAttempt(n=>n+1);return}
   router.push({pathname:'/store/[id]',params:{id:String(current.storeId),
    ...(current.measured?{measuredItem:String(current.itemId)}:{item:String(current.itemId)}),from:'offer-alerts'}});
  }catch{setWriteFailed(true)}
  finally{setPending(null)}
 }
 function refresh(){setWriteFailed(false);setAttempt(n=>n+1)}
 return <Stack gap="md" width="100%" maxWidth={620} alignSelf="center">
  <SectionTitle>تنبيهات المنتجات</SectionTitle>
  <Body color="muted">تظهر هنا تنبيهات العروض التي طلبت متابعتها عند عودتها للتوفر.</Body>
  {failed||writeFailed?<><Body role="alert" color="warning">تعذر تأكيد التحديث. أعد تحميل التنبيهات للتحقق.</Body>
   <Button variant="secondary" onPress={refresh}>إعادة تحميل التنبيهات</Button></>:null}
  {!items&&!failed?<Body role="status">جارٍ تحميل التنبيهات…</Body>:null}
  {items?.length===0?<Body role="status" color="muted">لا توجد تنبيهات منتجات بعد. يمكنك تفعيل التنبيه من تفاصيل المنتج.</Body>:null}
  {items?.map(item=><Stack key={item.itemId} background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="sm">
   <Body emphasis="strong">{item.title}</Body>
   <Body color="muted">{item.withdrawn?'العرض لم يعد منشورًا':item.notified?(item.read?'تمت قراءة التنبيه':'عاد العرض للتوفر'):'التنبيه مفعّل'}</Body>
   <Button variant="secondary" disabled={pending!==null||item.withdrawn} onPress={()=>void open(item)}>فتح العرض</Button>
   <Button variant="ghost" disabled={pending!==null} onPress={()=>void cancel(item.itemId)}>إزالة التنبيه</Button>
  </Stack>)}
  <Button variant="secondary" disabled={pending!==null} onPress={refresh}>تحديث التنبيهات</Button>
  <Button variant="ghost" onPress={()=>router.push({pathname:'/',params:{orders:'1'}})}>إشعارات الطلبات</Button>
 </Stack>;
}
