import {useEffect,useState} from 'react';
import {Body,Button,Stack} from '@bthwani/ui/components';
import type {CustomerNotificationPreferences as Preferences,ProductClient,Session} from '@bthwani/api-client';

export function CustomerNotificationPreferences({client,session}:{client:ProductClient;session:Session}){
 const [preferences,setPreferences]=useState<Preferences|null>(null);
 const [attempt,setAttempt]=useState(0);
 const [pending,setPending]=useState(false);
 const [failed,setFailed]=useState(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry explicitly reloads the saved preferences.
 useEffect(()=>{
  let live=true;setFailed(false);setPreferences(null);
  void client.customerNotificationPreferences(session).then(v=>{if(live)setPreferences(v)},()=>{if(live)setFailed(true)});
  return ()=>{live=false};
 },[client,session,attempt]);
 async function change(){
  if(!preferences||pending)return;
  setPending(true);setFailed(false);
  try{
   setPreferences(await client.setCustomerNotificationPreferences(session,{
    ...preferences,offerAlertsEnabled:!preferences.offerAlertsEnabled}));
  }catch{
   try{setPreferences(await client.customerNotificationPreferences(session))}
   catch{setPreferences(null)}
   setFailed(true);
  }finally{setPending(false)}
 }
 return <Stack gap="xs">
  <Body color="muted">تتحكم هذه التفضيلات في تنبيهات المنتجات داخل التطبيق. تبقى اشتراكاتك محفوظة عند الإيقاف.</Body>
  {preferences?<Button variant="secondary" selected={preferences.offerAlertsEnabled} disabled={pending} onPress={()=>void change()}>
   {pending?'جارٍ الحفظ…':preferences.offerAlertsEnabled?'إيقاف تنبيهات المنتجات':'تشغيل تنبيهات المنتجات'}
  </Button>:null}
  {!preferences&&!failed?<Body role="status">جارٍ تحميل التفضيلات…</Body>:null}
  {failed?<><Body role="alert" color="warning">تعذر تأكيد التغيير. تحقق من التفضيلات المحفوظة.</Body>
   <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل التفضيلات</Button></>:null}
 </Stack>;
}
