import {useEffect,useRef,useState} from 'react';
import {Body,Button,Stack} from '@bthwani/ui/components';
import type {CustomerNotificationPreferences as Preferences,ProductClient,Session} from '@bthwani/api-client';

export function CustomerNotificationPreferences({client,session}:{client:ProductClient;session:Session}){
 const [preferences,setPreferences]=useState<Preferences|null>(null);
 const [attempt,setAttempt]=useState(0);
 const [pending,setPending]=useState(false);
 const [failed,setFailed]=useState(false);
 const writing=useRef(false),mounted=useRef(true);
 useEffect(()=>{mounted.current=true;return ()=>{mounted.current=false}},[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry explicitly reloads the saved preferences.
 useEffect(()=>{
  let live=true;setFailed(false);setPreferences(null);
  void client.customerNotificationPreferences(session).then(v=>{if(live)setPreferences(v)},()=>{if(live)setFailed(true)});
  return ()=>{live=false};
 },[client,session,attempt]);
 async function change(kind:'products'|'marketing'){
  if(!preferences||writing.current)return;
  writing.current=true;
  setPending(true);setFailed(false);
  try{
   const result=await client.setCustomerNotificationPreferences(session,kind==='products'?
    {...preferences,offerAlertsEnabled:!preferences.offerAlertsEnabled}:
    {...preferences,storeMarketingEnabled:!preferences.storeMarketingEnabled});
   if(mounted.current)setPreferences(result);
  }catch{
   try{const result=await client.customerNotificationPreferences(session);if(mounted.current)setPreferences(result)}
   catch{if(mounted.current)setPreferences(null)}
   if(mounted.current)setFailed(true);
  }finally{writing.current=false;if(mounted.current)setPending(false)}
 }
 return <Stack gap="xs">
  <Body color="muted">تتحكم هذه التفضيلات في التنبيهات داخل التطبيق. تبقى اشتراكاتك محفوظة عند الإيقاف، ولا تُرسل تنبيهات تسويقية دون متابعة متجر محدد.</Body>
  {preferences?<Button variant="secondary" selected={preferences.offerAlertsEnabled} disabled={pending} onPress={()=>void change('products')}>
   {pending?'جارٍ الحفظ…':preferences.offerAlertsEnabled?'إيقاف تنبيهات المنتجات':'تشغيل تنبيهات المنتجات'}
  </Button>:null}
  {preferences?<Button variant="secondary" selected={preferences.storeMarketingEnabled} disabled={pending} onPress={()=>void change('marketing')}>
   {pending?'جارٍ الحفظ…':preferences.storeMarketingEnabled?'إيقاف تنبيهات المتاجر التسويقية':'تشغيل تنبيهات المتاجر التسويقية'}
  </Button>:null}
  {!preferences&&!failed?<Body role="status">جارٍ تحميل التفضيلات…</Body>:null}
  {failed?<><Body role="alert" color="warning">تعذر تأكيد التغيير. تحقق من التفضيلات المحفوظة.</Body>
   <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل التفضيلات</Button></>:null}
 </Stack>;
}
