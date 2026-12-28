import {useEffect,useState} from 'react';
import {router} from 'expo-router';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {ServiceError,type OfferAlert,type ProductClient,type Session} from '@bthwani/api-client';

export function OfferAlertControl({client,session,scope,storeId,itemId}:{client:ProductClient;session?:Session;scope?:string;storeId:number;itemId:number}){
 const [state,setState]=useState<{scope:string;itemId:number;attempt:number;alert:OfferAlert}|null>(null);
 const [attempt,setAttempt]=useState(0);
 const [pending,setPending]=useState(false);
 const [failure,setFailure]=useState<'missing'|'read'|'write'|'limit'|null>(null);
 const current=state?.scope===scope&&state?.itemId===itemId&&state.attempt===attempt?state.alert:null;
 useEffect(()=>{
  let live=true;
  setState(null);setFailure(null);setPending(false);
  if(session&&scope)void client.offerAlert(session,itemId).then(alert=>{
   if(live){if(alert.storeId!==storeId)setFailure('missing');else setState({scope,itemId,attempt,alert})}
  },error=>{if(live)setFailure(error instanceof ServiceError&&error.status===404?'missing':'read')});
  return ()=>{live=false};
 },[client,session,scope,storeId,itemId,attempt]);
 async function change(){
  if(!session||!scope||!current||pending)return;
  setPending(true);setFailure(null);
  try{
   const alert=await client.setOfferAlert(session,itemId,!current.subscribed);
   if(alert.storeId!==storeId)throw new ServiceError(503);
   setState({scope,itemId,attempt,alert});
  }catch(error){
   if(error instanceof ServiceError&&error.status===409&&!current.subscribed){
    setFailure('limit');return;
   }
   // The write may have succeeded. Read the authoritative state before allowing another action.
   try{
    const alert=await client.offerAlert(session,itemId);
    if(alert.storeId!==storeId)throw new ServiceError(503);
    setState({scope,itemId,attempt,alert});setFailure('write');
   }catch(error){
    if(error instanceof ServiceError&&error.status===404){setState(null);setFailure('missing')}
    else{setState(null);setFailure('read')}
   }
  }finally{setPending(false)}
 }
 if(!session||!scope)return <Button compact variant="secondary" onPress={()=>router.push({pathname:'/',params:{account:'1'}})}>الدخول لتفعيل تنبيه المنتج</Button>;
 if(failure==='missing')return null;
 return <Stack gap="xs">
  {current?<Button compact variant="secondary" disabled={pending} onPress={()=>void change()}>
   {pending?'جارٍ الحفظ…':current.subscribed?'إلغاء تنبيه المنتج':'نبّهني عند عودة المنتج للتوفر'}
  </Button>:null}
  {current?.subscribed?<Body size="caption" color="muted">{current.notified?'أُرسل تنبيه لهذا العرض.':'ستتلقى تنبيهًا في التطبيق عند عودة العرض للتوفر.'}</Body>:null}
  {!current&&!failure?<Body role="status" size="caption" color="muted">جارٍ تحميل التنبيه…</Body>:null}
  {failure?<><Body role="alert" color="warning">{failure==='limit'?'وصلت إلى حد تنبيهات المنتجات. أزل تنبيهًا لتفعيل تنبيه جديد.':failure==='write'?'تعذر تأكيد التغيير. عُرضت آخر حالة محفوظة.':'تعذر تحميل حالة التنبيه.'}</Body>
   {failure==='read'?<Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل التنبيه</Button>:null}
   {failure==='limit'?<Button compact variant="secondary" onPress={()=>router.push({pathname:'/',params:{account:'1',accountSection:'offerAlerts'}})}>إدارة تنبيهات المنتجات</Button>:null}</>:null}
 </Stack>;
}
