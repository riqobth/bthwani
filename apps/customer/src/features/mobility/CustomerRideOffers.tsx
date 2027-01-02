import {useEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {useDeviceActionVerification} from '@bthwani/ui/device-action';
import {formatMoney,parseMoneyInput,ServiceError,type ProductClient,type Ride,type CustomerRideOffersWithBasis,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {RideFareEstimateBreakdown} from './RideFareEstimateBreakdown';
import {startRideOfferRefresh} from './ride-offer-refresh';

export function CustomerRideOffers({ride,client,session,onUpdated,busy}:{
 ride:Ride;client:ProductClient;session:Session;onUpdated:(ride:Ride)=>void;busy:boolean;
}){
 const verify=useDeviceActionVerification();
 const [data,setData]=useState<CustomerRideOffersWithBasis>();
 const [amount,setAmount]=useState('');
 const [editing,setEditing]=useState(false);
 const [working,setWorking]=useState(false);
 const [message,setMessage]=useState('');
 const generation=useRef(0);
 const sending=useRef(false);
 useEffect(()=>{
  setData(undefined);
  let requested=0;
  const refresh=startRideOfferRefresh(async()=>{
   const current=++generation.current;
   requested=current;
   const result=await client.customerRideOffersWithBasis(session,ride.id);
   return {current,result};
  },({current,result})=>{
   if(current===generation.current&&!sending.current)setData(result);
  },()=>{
   if(requested===generation.current&&!sending.current){setData(undefined);setMessage('تعذّر تحديث عروض الأجرة. ستتم إعادة المحاولة.');}
  },AppState.currentState!=='background'&&AppState.currentState!=='inactive');
  const subscription=AppState.addEventListener('change',state=>refresh.setActive(state==='active'));
  return ()=>{subscription.remove();refresh.stop();generation.current++;};
 },[client,session,ride.id]);
 async function recover(){
  try{
   const [offers,page]=await Promise.all([client.customerRideOffersWithBasis(session,ride.id),client.customerRideHistory(session,{id:ride.id})]);
   setData(offers);
   const current=[...page.active,...page.items].find(item=>item.id===ride.id);
   if(current)onUpdated(current);
   return current;
  }catch{setData(undefined);return undefined;}
 }
 async function choose(offerId:number){
  if(!data||sending.current)return;
  sending.current=true;generation.current++;setWorking(true);setMessage('');
  try{
   if(!await verify()){setMessage('لم يكتمل تحقق الجهاز. لم يُختَر العرض.');return;}
   const updated=await client.selectRideOffer(session,ride.id,data.revision,offerId);
   onUpdated(updated);
  }catch{
   const current=await recover();
   if(!current||current.status==='requested')setMessage('تعذّر تأكيد اختيار العرض. راجع الحالة المحدّثة قبل المحاولة.');
  }finally{sending.current=false;setWorking(false);}
 }
 async function auto(ceiling:number|null){
  if(!data||sending.current)return;
  sending.current=true;generation.current++;setWorking(true);setMessage('');
  try{
   if(ceiling!==null&&!await verify()){setMessage('لم يكتمل تحقق الجهاز. لم يُفعّل القبول التلقائي.');return;}
   const confirmed=await client.setRideAutoFare(session,ride.id,data.revision,ceiling);
   setData({revision:confirmed.revision,autoCeilingMinor:confirmed.autoCeilingMinor,offers:[]});
   setEditing(false);setAmount('');
   if(!await recover()){
    setData({revision:confirmed.revision,autoCeilingMinor:confirmed.autoCeilingMinor,offers:[]});
    setMessage('حُفظ إعداد القبول التلقائي. تعذّر تحديث العروض، وستتم إعادة المحاولة.');
   }
  }catch(error){
   await recover();
   setMessage(error instanceof ServiceError&&error.status===409?'تغيّرت الرحلة. راجع الحالة المحدّثة.':'تعذّر تأكيد إعداد القبول التلقائي. راجع الحالة المحدّثة.');
  }finally{sending.current=false;setWorking(false);}
 }
 const minor=parseMoneyInput(amount,'YER');
 return <Stack gap="sm">
  <Body emphasis="strong">عروض أجرة الكباتن</Body>
  {!data?<Body color="muted">جارٍ تحميل العروض…</Body>:<>
   {!data.offers.length?<Body color="muted">لا توجد عروض سارية الآن. ستظهر العروض المؤهلة هنا.</Body>:null}
   {data.offers.map(({offer,estimate,minimumFareMinor})=><Stack key={offer.id} gap="xs" padding="sm" background="tint" radius="medium">
    <Body emphasis="strong">عرض كابتن #{offer.captainId} · {formatMoney(offer.amountMinor,offer.currency)}</Body>
    {estimate?<RideFareEstimateBreakdown estimate={estimate} forOffer/>:
     minimumFareMinor!==undefined?<Body color="muted">لا تتوفر نقاط المسار لحساب المسافة. أساس السقف هو الحد الأدنى {formatMoney(minimumFareMinor,offer.currency)}. عند الاختيار تعتمد مبلغ عرض الكابتن.</Body>:
     <Body color="warning">أساس العرض غير متاح. اطلب عرضًا جديدًا.</Body>}
    <Body color="muted">سقف العرض {formatMoney(offer.ceilingMinor,offer.currency)} · ينتهي {new Date(offer.expiresAt).toLocaleTimeString('ar')}</Body>
    <Button disabled={busy||working||(!estimate&&minimumFareMinor===undefined)||Date.parse(offer.expiresAt)<=Date.now()} onPress={()=>void choose(offer.id)}>اختيار هذا العرض</Button>
   </Stack>)}
   {data.autoCeilingMinor!==null?<Stack gap="xs">
    <Body>القبول التلقائي للعروض الجديدة حتى {formatMoney(data.autoCeilingMinor,'YER')}</Body>
    <Button variant="ghost" disabled={working||busy} onPress={()=>void auto(null)}>إيقاف القبول التلقائي</Button>
   </Stack>:editing?<Stack gap="xs">
    <Field label="سقف القبول التلقائي بالريال اليمني" value={amount} onChangeText={setAmount} keyboardType="decimal-pad" disabled={working}/>
    <Body color="muted">سيُختار أول عرض جديد مؤهل ضمن السقف تلقائيًا.</Body>
    <Button disabled={working||busy||minor===null||minor<1} onPress={()=>{if(minor!==null&&minor>0)void auto(minor);}}>تفعيل القبول التلقائي</Button>
    <Button variant="ghost" disabled={working} onPress={()=>setEditing(false)}>رجوع</Button>
   </Stack>:<Button variant="ghost" disabled={working||busy} onPress={()=>setEditing(true)}>إعداد القبول التلقائي</Button>}
  </>}
  {message?<Banner tone="warning" role="status">{message}</Banner>:null}
 </Stack>;
}
