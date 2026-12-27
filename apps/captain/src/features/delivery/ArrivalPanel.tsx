import {useEffect,useRef,useState} from 'react';
import * as Location from 'expo-location';
import {Banner,Body,Button,Card} from '@bthwani/ui-expo/components';
import {arrivalCountdown,useDeliveryArrival} from '@bthwani/ui-expo/delivery-arrival';
import {ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {localSimulation} from '@bthwani/ui-expo/local-simulation';

type Client=ReturnType<typeof productClient>;
export function ArrivalPanel({client,session,id,destination}:{client:Client;session:Session;id:number;
 destination?:{latitude:number;longitude:number}}){
 const {arrival,failed,loading,seconds,refresh}=useDeliveryArrival(client,session,id,'captain');
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const live=useRef(true),running=useRef(false);
 useEffect(()=>{live.current=true;return ()=>{live.current=false}},[]);
 async function record(){
  if(running.current)return;
  running.current=true;setBusy(true);setMessage('');
  try{
   if(!localSimulation){
    const permission=await Location.requestForegroundPermissionsAsync();
    if(!live.current)return;
    if(permission.status!=='granted'){setMessage('يلزم السماح بالموقع لتسجيل الوصول.');return}
   }
   const challenge=await client.beginDeliveryArrival(session,id);
   if(!live.current)return;
   const point=localSimulation?destination:(await Location.getCurrentPositionAsync({accuracy:Location.Accuracy.High})).coords;
   if(!point)return;
   if(!live.current)return;
   await client.recordDeliveryArrival(session,id,challenge.challengeId,point.latitude,point.longitude);
   if(live.current)refresh();
  }catch(error){
   if(live.current){
    setMessage(error instanceof ServiceError&&error.status===409?
     'تعذّر التحقق من القرب. اقترب من نقطة التسليم وأعد المحاولة.':'تعذّر تأكيد الوصول. حدّث الحالة قبل إعادة المحاولة.');
    refresh();
   }
  }finally{running.current=false;if(live.current)setBusy(false)}
 }
 if(!destination||!Number.isFinite(destination.latitude)||!Number.isFinite(destination.longitude)||
  Math.abs(destination.latitude)>90||Math.abs(destination.longitude)>180)
  return <Body color="muted">لا يتوفر دبوس للوجهة لتسجيل الوصول المؤهل.</Body>;
 return <Card gap="sm">
  {arrival?<><Banner tone="info" role="status">تم تسجيل الوصول.</Banner>
   <Body>الانتظار المتبقي {arrivalCountdown(seconds)}</Body>
   <Body color="muted">{arrival.acknowledgedAt?'العميل قادم':arrival.resolvedAt?'سجل التشغيل نتيجة المتابعة.':
    arrival.escalationDue?'أُحيلت المتابعة إلى التشغيل.':'بانتظار رد العميل'}</Body>
  </>:<>
   <Body color="muted">{localSimulation?'يُستخدم موقع الوجهة التجريبي لمحاكاة الوصول.':'عند الوصول، نتحقق من موقعك مرة واحدة لإبلاغ العميل داخل التطبيق.'}</Body>
   <Button disabled={busy||loading||failed} onPress={()=>void record()}>{busy?'جارٍ التحقق…':'تسجيل الوصول'}</Button>
   {failed?<Button variant="ghost" onPress={refresh}>تحديث الحالة</Button>:null}
  </>}
  {message?<Banner tone="warning" role="status">{message}</Banner>:null}
 </Card>;
}
