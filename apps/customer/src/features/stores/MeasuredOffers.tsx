import {
 formatMoney,measurementBase,measurementInput,measurementUnit,reviewedMeasurement,
 type MeasureUnit,type MeasuredQuantity,type PublishedStore,type VariableOffer,
} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui/components';
import {uuid} from 'expo';
import {useEffect,useRef,useState} from 'react';
import {appendMeasuredPage,hasNextMeasuredPage} from '../discovery/products/measured-pagination';
import {acceptsOrders} from '../discovery/stores/store-search';
import {centralMeasuredPickup,currentMeasuredPickup,defaultMeasuredPickup,measuredPickupSelection,type MeasuredPickup} from './measured-pickup';

type Reader={
 publicVariableOffers:(storeId:number,after:number,gtin?:string)=>Promise<VariableOffer[]>;
 checkoutPaymentReadiness:(storeId:number,currency:string)=>Promise<{state:'wallet'|'cash'|'mixed'|'agreement_gap'}>;
};

// Measured requests use their own reviewed pickup. They never enter a cart
// whose quantities describe discrete items.
export function MeasuredOffers({api,store,initialCode,initialItem,busy,canCheckout,signedIn,onSubmit,onRecover}:{
 api:Reader;store:PublishedStore;initialCode?:string;initialItem?:number;busy:boolean;canCheckout:boolean;signedIn:boolean;
 onSubmit:(offer:VariableOffer,measurement:MeasuredQuantity,pickup:MeasuredPickup,requestId:string)=>boolean;
 onRecover:(offer:VariableOffer,measurement:MeasuredQuantity,pickup:MeasuredPickup,requestId:string)=>void;
}){
 const [open,setOpen]=useState(!!initialCode||!!initialItem);
 const [rows,setRows]=useState<VariableOffer[]>();
 const [failed,setFailed]=useState(false);
 const [hasMore,setHasMore]=useState(false);
 const [loading,setLoading]=useState(false);
 const [retry,setRetry]=useState(0);
 const [selected,setSelected]=useState<number>();
 const [unit,setUnit]=useState<MeasureUnit>('standard');
 const [raw,setRaw]=useState('1');
 const [pickup,setPickup]=useState<MeasuredPickup>();
 const [submitted,setSubmitted]=useState<{requestId:string;offer:VariableOffer;measurement:MeasuredQuantity;pickup:MeasuredPickup}>();
 const [payment,setPayment]=useState<{key:string;state:'wallet'|'cash'|'mixed'|'agreement_gap'|'failed'}>();
 const [paymentRetry,setPaymentRetry]=useState(0);
 const reading=useRef(false);
 const generation=useRef(0);
 const currentStore=useRef(store);currentStore.current=store;
 // biome-ignore lint/correctness/useExhaustiveDependencies: Store refresh must retain the original reviewed intent.
 useEffect(()=>{
  if(!open)return;
  const n=++generation.current;
  setLoading(true);setFailed(false);setRows(undefined);setSelected(undefined);
  void api.publicVariableOffers(store.id,initialItem?initialItem-1:0,initialCode).then(result=>{
   const data=initialItem?result.filter(row=>row.itemId===initialItem):result;
   if(n===generation.current){setRows(data);setHasMore(!initialItem&&hasNextMeasuredPage(data.length));const only=data[0];if((initialCode||initialItem)&&data.length===1&&only){
    setSelected(only.itemId);
    const initialPickup=defaultMeasuredPickup(currentStore.current,only);
    const initial=measuredPickupSelection(initialPickup)?.branchId;
    const available=initial?only.pickupStock.find(stock=>stock.branchId===initial)?.availableBase:only.centralAvailableBase;
    setPickup(initialPickup);setUnit(available!==undefined&&available<1000?'base':'standard');
    setRaw(available!==undefined&&available>0&&available<1000?String(available):'1');
   }}
  },()=>{if(n===generation.current)setFailed(true)}).finally(()=>{
   if(n===generation.current)setLoading(false);
  });
  return ()=>{generation.current++};
 },[api,store.id,initialCode,initialItem,open,retry]);
 const offer=rows?.find(row=>row.itemId===selected);
 const paymentKey=offer?store.id+':'+offer.currency:null;
 // biome-ignore lint/correctness/useExhaustiveDependencies: paymentRetry explicitly repeats a failed read.
 useEffect(()=>{
  if(!paymentKey||!offer)return;
  let active=true;
  const currency=offer.currency;
  void api.checkoutPaymentReadiness(store.id,currency).then(
   result=>{if(active)setPayment({key:paymentKey,state:result.state})},
   ()=>{if(active)setPayment({key:paymentKey,state:'failed'})});
  return ()=>{active=false};
 },[api,store.id,paymentKey,paymentRetry,offer]);
 const paymentState=payment?.key===paymentKey?payment.state:undefined;
 const branches=(store.pickupLocations??[]).filter(branch=>offer?.pickupStock.some(stock=>stock.branchId===branch.branchId));
 const branchId=measuredPickupSelection(pickup)?.branchId;
 const pickupCurrent=currentMeasuredPickup(store,pickup);
 const amount=measurementBase(raw,unit);
 const measurement=offer&&amount!==null&&pickupCurrent?
  reviewedMeasurement(offer,amount,branchId):null;
 const base=offer?measurementUnit(offer.kind):'';
 const standard=offer?.kind==='mass'?'كغ':offer?.kind==='volume'?'لتر':'متر';
 const canSubmit=!!measurement&&!!offer&&store.pickupEnabled&&acceptsOrders(store)&&signedIn&&canCheckout&&!busy&&paymentState==='wallet';
 async function more(){
  const last=rows?.at(-1);
  if(reading.current||!last)return;
  reading.current=true;setLoading(true);setFailed(false);
  const n=generation.current;
  try{
   const next=await api.publicVariableOffers(store.id,last.itemId,initialCode);
   if(n===generation.current){
    setRows(old=>appendMeasuredPage(old??[],next).items);
    setHasMore(hasNextMeasuredPage(next.length));
   }
  }catch{if(n===generation.current)setFailed(true)}
  finally{reading.current=false;if(n===generation.current)setLoading(false)}
 }
 function choose(id:number){
  const row=rows?.find(value=>value.itemId===id);
  const selectedPickup=row?defaultMeasuredPickup(store,row):undefined;
  const initialBranch=measuredPickupSelection(selectedPickup)?.branchId;
  const available=initialBranch?row?.pickupStock.find(stock=>stock.branchId===initialBranch)?.availableBase:row?.centralAvailableBase;
  setSelected(id);setPickup(selectedPickup);setUnit(available!==undefined&&available<1000?'base':'standard');
  setRaw(available!==undefined&&available>0&&available<1000?String(available):'1');
 }
 function changeUnit(next:MeasureUnit){
  if(next===unit)return;
  if(amount===null)return;
  setRaw(measurementInput(amount,next));setUnit(next);
 }
 function submit(){
  if(submitted){if(!busy&&canCheckout&&acceptsOrders(store))onSubmit(submitted.offer,submitted.measurement,submitted.pickup,submitted.requestId);return}
  if(!canSubmit||!offer||!measurement||!pickup)return;
  const intent={requestId:uuid.v4(),offer,measurement,pickup};
  if(onSubmit(offer,measurement,pickup,intent.requestId))setSubmitted(intent);
 }
 return <Stack gap="sm" testID="measured-offers">
  <Button variant="secondary" expanded={open} disabled={busy||!!submitted} onPress={()=>setOpen(v=>!v)}>المنتجات بالقياس المتغير</Button>
  {open?<>
   {loading&&!rows?<Body role="status">جارٍ تحميل العروض بالقياس…</Body>:null}
   {failed?<Banner tone="warning" role="alert">تعذر تحميل عروض القياس.
    <Button variant="secondary" disabled={busy} onPress={()=>rows?.length?void more():setRetry(v=>v+1)}>إعادة تحميل العروض</Button>
   </Banner>:null}
   {rows?.length===0?<Body color="muted">لا توجد عروض بالقياس المتغير حاليًا.</Body>:null}
   {rows?.map(row=><Button key={row.itemId} selected={selected===row.itemId}
    variant={selected===row.itemId?'tonal':'ghost'} disabled={busy||!!submitted}
    onPress={()=>choose(row.itemId)}>{row.title} · {formatMoney(row.rateMinor,row.currency)} لكل 1 {row.kind==='mass'?'كغ':row.kind==='volume'?'لتر':'متر'}</Button>)}
   {!initialItem&&rows&&hasMore?<Button variant="secondary" disabled={loading||busy||!!submitted} onPress={()=>void more()}>تحميل المزيد</Button>:null}
   {offer?<Stack gap="sm">
    <Body emphasis="strong">{offer.title}</Body>
    <Body color="muted">اختر موقع الاستلام والمقدار المطلوب. يُحسب السعر دون تقريب.</Body>
    <Row gap="sm" flexWrap="wrap">
     <Button selected={pickup?.type==='central'&&pickupCurrent} variant={pickup?.type==='central'&&pickupCurrent?'tonal':'secondary'} disabled={busy||!!submitted||offer.centralAvailableBase===0}
      onPress={()=>setPickup(centralMeasuredPickup(store))}>الموقع المركزي · {offer.centralAvailableBase} {base}</Button>
     {branches.map(location=><Button key={location.branchId} selected={branchId===location.branchId&&pickupCurrent}
      variant={branchId===location.branchId&&pickupCurrent?'tonal':'secondary'} disabled={busy||!!submitted}
      onPress={()=>setPickup({type:'branch',location})}>{location.name} · {offer.pickupStock.find(s=>s.branchId===location.branchId)?.availableBase} {base}</Button>)}
    </Row>
    {pickup?<Body>{pickup.type==='central'?pickup.name+' · '+pickup.city+' — '+pickup.address:
     pickup.location.name+' · '+pickup.location.cityName+' — '+pickup.location.serviceAreaName+' · '+pickup.location.address}</Body>:null}
    {pickup&&!pickupCurrent&&!submitted?<Body role="alert" color="warning">تغيّر موقع الاستلام. اختر موقعًا متاحًا لمراجعة عنوانه قبل التأكيد.</Body>:null}
    <Row gap="sm">
     <Button selected={unit==='base'} variant={unit==='base'?'tonal':'secondary'} disabled={busy||!!submitted||amount===null} onPress={()=>changeUnit('base')}>{base}</Button>
     <Button selected={unit==='standard'} variant={unit==='standard'?'tonal':'secondary'} disabled={busy||!!submitted||amount===null} onPress={()=>changeUnit('standard')}>{standard}</Button>
    </Row>
    <Field label={'المقدار المطلوب ('+(unit==='base'?base:standard)+')'} value={raw} onChangeText={setRaw}
     keyboardType={unit==='base'?'numeric':'decimal-pad'} disabled={busy||!!submitted}/>
    {measurement?<Stack gap="xs">
     <Body>{measurement.requestedBase} {measurement.baseUnit}</Body>
     <Body emphasis="strong">إجمالي الطلب {formatMoney(measurement.amountMinor,measurement.currency)}</Body>
    </Stack>:pickupCurrent?<Body role="alert" color="warning">أدخل مقدارًا متاحًا بسعر دقيق قابل للدفع بالوحدة النقدية الصغرى.</Body>:
     !pickup?<Body role="status" color="warning">اختر موقع استلام متاحًا.</Body>:null}
    {!signedIn?<Body color="muted">سجّل الدخول لتأكيد طلب القياس.</Body>:null}
    {!paymentState?<Body role="status" color="muted">جارٍ التحقق من أهلية الدفع.</Body>:
     paymentState!=='wallet'?<Stack gap="xs">
      <Body role="alert" color="warning">{paymentState==='failed'?'تعذر التحقق من أهلية الدفع.':'الدفع بالمحفظة غير متاح لهذا العرض حاليًا.'}</Body>
      <Button variant="secondary" disabled={busy} onPress={()=>{setPayment(undefined);setPaymentRetry(n=>n+1)}}>إعادة التحقق من الدفع</Button>
     </Stack>:<Body color="muted">طريقة الدفع المتاحة لهذا الطلب هي المحفظة.</Body>}
    {!store.pickupEnabled?<Body role="alert" color="warning">الاستلام من المتجر غير متاح حاليًا.</Body>:null}
    {!acceptsOrders(store)?<Body role="alert" color="warning">المتجر لا يستقبل الطلبات حاليًا.</Body>:null}
    <Button variant="primary" disabled={submitted?busy||!canCheckout||!acceptsOrders(store):!canSubmit} onPress={submit}>
     {submitted?'متابعة المحاولة نفسها':'تأكيد طلب القياس والاستلام'}
    </Button>
    {submitted?<Button variant="secondary" disabled={busy} onPress={()=>onRecover(submitted.offer,submitted.measurement,submitted.pickup,submitted.requestId)}>عرض محاولات الشراء المحفوظة</Button>:null}
    {!submitted?<Button variant="ghost" disabled={busy} onPress={()=>setSelected(undefined)}>إغلاق المراجعة</Button>:null}
   </Stack>:null}
  </>:null}
 </Stack>;
}
