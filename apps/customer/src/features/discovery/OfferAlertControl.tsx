import {useEffect,useState} from 'react';
import {router} from 'expo-router';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {formatMoney,ServiceError,type OfferAlert,type OfferPriceAlert,type ProductClient,type Session} from '@bthwani/api-client';

type Props={client:ProductClient;session?:Session;scope?:string;storeId:number;itemId:number};
export function OfferAlertControl(props:Props){
 if(!props.session||!props.scope)return <Button compact variant="secondary" onPress={()=>router.push({pathname:'/',params:{account:'1'}})}>الدخول لتفعيل تنبيه المنتج</Button>;
 return <Stack gap="xs">
  <OfferAlertOption {...props} kind="availability"/>
  <OfferAlertOption {...props} kind="price"/>
 </Stack>;
}

function isPriceAlert(alert:OfferAlert):alert is OfferPriceAlert{return 'referencePriceMinor' in alert}

function OfferAlertOption({client,session,scope,storeId,itemId,kind}:Props&{kind:'availability'|'price'}){
 const [state,setState]=useState<{scope:string;itemId:number;attempt:number;alert:OfferAlert|OfferPriceAlert}|null>(null);
 const [attempt,setAttempt]=useState(0);
 const [pending,setPending]=useState(false);
 const [failure,setFailure]=useState<'missing'|'read'|'write'|'limit'|null>(null);
 const current=state?.scope===scope&&state?.itemId===itemId&&state.attempt===attempt?state.alert:null;
 useEffect(()=>{
  let live=true;
  setState(null);setFailure(null);setPending(false);
  if(session&&scope){
   const request=kind==='price'?client.offerPriceAlert(session,itemId):client.offerAlert(session,itemId);
   void request.then(alert=>{
    if(live){if(alert.storeId!==storeId)setFailure('missing');else setState({scope,itemId,attempt,alert})}
   },error=>{if(live)setFailure(error instanceof ServiceError&&error.status===404?'missing':'read')});
  }
  return ()=>{live=false};
 },[client,session,scope,storeId,itemId,attempt,kind]);
 async function change(){
  if(!session||!scope||!current||pending)return;
  setPending(true);setFailure(null);
  try{
   const alert=kind==='price'?await client.setOfferPriceAlert(session,itemId,!current.subscribed):
    await client.setOfferAlert(session,itemId,!current.subscribed);
   if(alert.storeId!==storeId)throw new ServiceError(503);
   setState({scope,itemId,attempt,alert});
  }catch(error){
   // A failed response can follow a successful write. Always read the saved state.
   try{
    const alert=kind==='price'?await client.offerPriceAlert(session,itemId):await client.offerAlert(session,itemId);
    if(alert.storeId!==storeId)throw new ServiceError(503);
    setState({scope,itemId,attempt,alert});
    setFailure(error instanceof ServiceError&&error.status===409&&!current.subscribed?'limit':'write');
   }catch(error){
    if(error instanceof ServiceError&&error.status===404){setState(null);setFailure('missing')}
    else{setState(null);setFailure('read')}
   }
  }finally{setPending(false)}
 }
 if(failure==='missing')return null;
 const price=kind==='price'&&current&&isPriceAlert(current)?current:null;
 const free=price!==null&&!price.subscribed&&price.referencePriceMinor===0;
 return <Stack gap="xs" testID={`offer-alert-${kind}-${itemId}`}>
  {current&&!free?<Button compact variant="secondary" disabled={pending} onPress={()=>void change()}>
   {pending?'جارٍ الحفظ…':current.subscribed?(kind==='price'?'إلغاء تنبيه السعر':'إلغاء تنبيه المنتج'):
    (kind==='price'?'نبّهني عند انخفاض السعر':'نبّهني عند عودة المنتج للتوفر')}
  </Button>:null}
  {current?.subscribed?<Body size="caption" color="muted">
   {current.withdrawn?'العرض لم يعد منشورًا. يمكنك إلغاء التنبيه.':price?(price.notified?'أُرسل تنبيه انخفاض السعر.':
    !price.comparisonValid?'تغيّرت وحدة البيع أو العملة. ألغِ التنبيه وفعّله من جديد.':'ستتلقى تنبيهًا إذا انخفض السعر عن '+formatMoney(price.referencePriceMinor,price.referenceCurrency)+
     (price.measured?` لكل ١٠٠٠ ${price.referenceUnit}`:` لكل ${price.referenceUnit}`)+'.'):
    current.notified?'أُرسل تنبيه لهذا العرض.':'ستتلقى تنبيهًا داخل التطبيق عند عودة العرض للتوفر.'}
  </Body>:null}
  {!current&&!failure?<Body role="status" size="caption" color="muted">جارٍ تحميل التنبيه…</Body>:null}
  {failure?<><Body role="alert" color="warning">{failure==='limit'?'تعذر تفعيل التنبيه. تحقق من حد التنبيهات والسعر الحالي.':
   failure==='write'?'تعذر تأكيد التغيير. عُرضت آخر حالة محفوظة.':'تعذر تحميل حالة التنبيه.'}</Body>
   {failure==='read'?<Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل التنبيه</Button>:null}
   {failure==='limit'?<Button compact variant="secondary" onPress={()=>router.push({pathname:'/',params:{account:'1',accountSection:'offerAlerts'}})}>إدارة تنبيهات المنتجات</Button>:null}</>:null}
 </Stack>;
}
