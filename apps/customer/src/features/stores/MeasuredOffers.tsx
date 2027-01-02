import {usePublicDiscount,PublicDiscountNotice,discountReview,type AutomaticDiscountReview} from '../checkout/usePublicDiscount';
import {OfferComplements} from './OfferComplements';
import {OfferHoursNotice} from '@bthwani/ui/offer-card';
import {AllergenDisclosure,AllergenReadStatus,useOfferAllergens} from './OfferAllergens';
import {ProductReportButton} from '../support/ProductReportButton';
import {
 formatMoney,measurementBase,measurementInput,measurementUnit,reviewedMeasurement,
 type Session,type PublicDiscountQuote,type PublicComplement,type StorePolicyRevisions,type MeasureUnit,type MeasuredQuantity,type PublishedStore,type VariableOffer,type productClient,
} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui/components';
import {uuid} from 'expo';
import {useEffect,useRef,useState,type ReactNode} from 'react';
import {validPreparationNote} from '../checkout/preparation-notes';
import {appendMeasuredPage,hasNextMeasuredPage} from '../discovery/products/measured-pagination';
import {PaymentMethodChoice} from '../checkout/PaymentMethodChoice';
import {StorePolicyReview,type useStorePolicyReview} from '../checkout/StorePolicyReview';
import {acceptsOrders} from '../discovery/stores/store-search';
import {centralMeasuredPickup,currentMeasuredPickup,defaultMeasuredPickup,measuredPickupSelection,type MeasuredPickup} from './measured-pickup';

type Reader=ReturnType<typeof productClient>;

// Measured requests use their own reviewed pickup. They never enter a cart
// whose quantities describe discrete items.
export function MeasuredOffers({session,discountRevision=0,policies,api,store,scope,initialCode,initialItem,busy,canCheckout,signedIn,onSubmit,onRecover,renderOfferAlert,renderInquiry,onComplement}:{
 session?:Session;scope?:string;discountRevision?:number;
 renderInquiry?:(id:number,title:string)=>ReactNode;onComplement?:(value:PublicComplement)=>void;policies:ReturnType<typeof useStorePolicyReview>;api:Reader;store:PublishedStore;initialCode?:string;initialItem?:number;renderOfferAlert?:(itemId:number)=>ReactNode;busy:boolean;canCheckout:boolean;signedIn:boolean;
 onSubmit:(offer:VariableOffer,measurement:MeasuredQuantity,pickup:MeasuredPickup,requestId:string,policies:StorePolicyRevisions,preparationNote?:{text:string;identityVersion:string},discount?:AutomaticDiscountReview,finalSubtotalMinor?:number)=>boolean;
 onRecover:(offer:VariableOffer,measurement:MeasuredQuantity,pickup:MeasuredPickup,requestId:string,policies:StorePolicyRevisions,preparationNote?:{text:string;identityVersion:string},discount?:AutomaticDiscountReview,finalSubtotalMinor?:number)=>void;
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
 const [submitted,setSubmitted]=useState<{requestId:string;offer:VariableOffer;measurement:MeasuredQuantity;pickup:MeasuredPickup;policies:StorePolicyRevisions;note?:{text:string;identityVersion:string};discount?:AutomaticDiscountReview;finalSubtotalMinor?:number;quote?:PublicDiscountQuote}> ();
 const [noteDraft,setNoteDraft]=useState<{owner:string;values:Record<number,{text:string;identityVersion:string}>}>();
 const noteOwner=scope?`${scope}:${store.id}`:undefined;
 useEffect(()=>{setNoteDraft(current=>current?.owner===noteOwner?current:undefined);setSubmitted(undefined)},[noteOwner]);
 const [payment,setPayment]=useState<{key:string;state:'wallet'|'cash'|'pickup_cash'|'pickup_choice'|'mixed'|'choice'|'agreement_gap'|'failed'}>();
 const [paymentRetry,setPaymentRetry]=useState(0);
 const [walletChoice,setWalletChoice]=useState<string>();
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
    setPickup(initialPickup);setUnit('standard');setRaw('1');
   }}
  },()=>{if(n===generation.current)setFailed(true)}).finally(()=>{
   if(n===generation.current)setLoading(false);
  });
  return ()=>{generation.current++};
 },[api,store.id,initialCode,initialItem,open,retry]);
 const listedOffer=rows?.find(row=>row.itemId===selected);
 const allergenRead=useOfferAllergens(api,store.id,open&&listedOffer?listedOffer.itemId:null);
 const offer=allergenRead.detail?.kind==='measured'?allergenRead.detail.offer:listedOffer;
 const note=noteDraft&&noteDraft.owner===noteOwner&&offer?noteDraft.values[offer.itemId]:undefined;
 const noteStale=!!note&&note.identityVersion!==offer?.preparationNoteIdentityVersion;
 const noteBlocked=!!note?.text.trim()&&(!offer?.preparationNoteAllowed||noteStale||!validPreparationNote(note.text));
 function changeNote(text:string,confirmIdentity=false){
  if(!noteOwner||!offer)return;
  const itemId=offer.itemId,identityVersion=offer.preparationNoteIdentityVersion??'';
  setNoteDraft(current=>{
   const values={...(current&&current.owner===noteOwner?current.values:{})};
   if(!text.trim())delete values[itemId];
   else values[itemId]={text,identityVersion:confirmIdentity?identityVersion:values[itemId]?.identityVersion??identityVersion};
   return {owner:noteOwner,values};
  });
 }
 const paymentKey=offer?`${store.id}:${offer.currency}`:null;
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
 const choiceKey=offer?JSON.stringify([noteOwner,store.id,offer.itemId,offer.currency]):undefined;
 const walletSelected=!!choiceKey&&walletChoice===choiceKey;
 const branches=(store.pickupLocations??[]).filter(branch=>offer?.pickupBranchIds.includes(branch.branchId));
 const branchId=measuredPickupSelection(pickup)?.branchId;
 const pickupCurrent=currentMeasuredPickup(store,pickup);
 const amount=measurementBase(raw,unit);
 const measurement=offer&&amount!==null&&pickupCurrent?
  reviewedMeasurement(offer,amount,branchId):null;
 const autoDiscount=usePublicDiscount(api,store.id,measurement?.amountMinor??null,measurement?.currency,!!measurement,scope,discountRevision,session);
 const base=offer?measurementUnit(offer.kind):'';
 const standard=offer?.kind==='mass'?'كغ':offer?.kind==='volume'?'لتر':'متر';
 const canSubmit=!!measurement&&!!offer&&offer.orderingHoursOpen!==false&&store.pickupEnabled&&acceptsOrders(store)&&signedIn&&!!scope&&canCheckout&&!busy&&(paymentState==='wallet'||(paymentState==='choice'||paymentState==='pickup_choice')&&walletSelected)&&policies.ready&&!noteBlocked&&autoDiscount.ready;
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
  setSelected(id);setPickup(selectedPickup);setUnit('standard');setRaw('1');
 }
 function changeUnit(next:MeasureUnit){
  if(next===unit)return;
  if(amount===null)return;
  setRaw(measurementInput(amount,next));setUnit(next);
 }
 function submit(){
  if(submitted){if(!busy&&canCheckout&&acceptsOrders(store))onSubmit(submitted.offer,submitted.measurement,submitted.pickup,submitted.requestId,submitted.policies,submitted.note,submitted.discount,submitted.finalSubtotalMinor);return}
  if(!canSubmit||!offer||!measurement||!pickup||!policies.revisions)return;
  const intent={requestId:uuid.v4(),offer,measurement,pickup,policies:policies.revisions,note:note?.text.trim()?{...note,text:note.text.trim()}:undefined,discount:autoDiscount.quote?discountReview(autoDiscount.quote):undefined,finalSubtotalMinor:autoDiscount.quote?.finalSubtotalMinor,quote:autoDiscount.quote};
  if(onSubmit(offer,measurement,pickup,intent.requestId,intent.policies,intent.note,intent.discount,intent.finalSubtotalMinor))setSubmitted(intent);
 }
 return <Stack gap="sm" testID="measured-offers">
  <Button variant="secondary" expanded={open} disabled={busy||!!submitted} onPress={()=>setOpen(v=>!v)}>المنتجات بالقياس المتغير</Button>
  {open?<>
   {loading&&!rows?<Body role="status">جارٍ تحميل العروض بالقياس…</Body>:null}
   {failed?<Banner tone="warning" role="alert">تعذر تحميل عروض القياس.
    <Button variant="secondary" disabled={busy} onPress={()=>rows?.length?void more():setRetry(v=>v+1)}>إعادة تحميل العروض</Button>
   </Banner>:null}
   {rows?.length===0?<Body color="muted">لا توجد عروض بالقياس المتغير حاليًا.</Body>:null}
   {initialItem&&rows?.length===0&&!failed?renderOfferAlert?.(initialItem):null}
   {rows?.map(row=><Button key={row.itemId} selected={selected===row.itemId}
    variant={selected===row.itemId?'tonal':'ghost'} disabled={busy||!!submitted}
    onPress={()=>choose(row.itemId)}>{row.title} · {formatMoney(row.rateMinor,row.currency)} لكل 1 {row.kind==='mass'?'كغ':row.kind==='volume'?'لتر':'متر'}</Button>)}
   {!initialItem&&rows&&hasMore?<Button variant="secondary" disabled={loading||busy||!!submitted} onPress={()=>void more()}>تحميل المزيد</Button>:null}
   {offer?<Stack gap="sm">
    <Body emphasis="strong">{offer.title}</Body>
    {allergenRead.detail?.kind==='measured'?<AllergenDisclosure declaration={allergenRead.detail.declaration}/>:
     allergenRead.detail?<Body role="alert" color="warning">تغيّر نوع العرض. أعد تحميل العروض.</Body>:
     <AllergenReadStatus failed={allergenRead.failed} retry={allergenRead.retry}/>}
    {renderInquiry?.(offer.itemId,offer.title)}
    {renderOfferAlert?.(offer.itemId)}
    <ProductReportButton storeId={store.id} offerId={offer.itemId}/>
    {onComplement?<OfferComplements api={api} storeId={store.id} itemId={offer.itemId} onSelect={onComplement}/>:null}
    <Body color="muted">اختر موقع الاستلام والمقدار المطلوب. يُحسب السعر دون تقريب.</Body>
    <Row gap="sm" flexWrap="wrap">
     <Button selected={pickup?.type==='central'&&pickupCurrent} variant={pickup?.type==='central'&&pickupCurrent?'tonal':'secondary'} disabled={busy||!!submitted||!offer.centralPickup}
      onPress={()=>setPickup(centralMeasuredPickup(store))}>الموقع المركزي</Button>
     {branches.map(location=><Button key={location.branchId} selected={branchId===location.branchId&&pickupCurrent}
      variant={branchId===location.branchId&&pickupCurrent?'tonal':'secondary'} disabled={busy||!!submitted}
      onPress={()=>setPickup({type:'branch',location})}>{location.name}</Button>)}
    </Row>
    {pickup?<Body>{pickup.type==='central'?`${pickup.name} · ${pickup.city} — ${pickup.address}`:
     `${pickup.location.name} · ${pickup.location.cityName} — ${pickup.location.serviceAreaName} · ${pickup.location.address}`}</Body>:null}
    {pickup&&!pickupCurrent&&!submitted?<Body role="alert" color="warning">تغيّر موقع الاستلام. اختر موقعًا متاحًا لمراجعة عنوانه قبل التأكيد.</Body>:null}
    <Row gap="sm">
     <Button selected={unit==='base'} variant={unit==='base'?'tonal':'secondary'} disabled={busy||!!submitted||amount===null} onPress={()=>changeUnit('base')}>{base}</Button>
     <Button selected={unit==='standard'} variant={unit==='standard'?'tonal':'secondary'} disabled={busy||!!submitted||amount===null} onPress={()=>changeUnit('standard')}>{standard}</Button>
    </Row>
    {offer.orderingHoursOpen===false?<Stack gap="xs">
     <Body role="alert" color="warning">هذا العرض خارج ساعات الطلب المحددة.</Body>
     <Button variant="secondary" disabled={busy||!!submitted} onPress={allergenRead.retry}>تحديث أوقات العرض</Button>
    </Stack>:null}
    {offer.orderingHours?<OfferHoursNotice hours={offer.orderingHours}/>:null}
    {offer.purchaseLimit!==undefined?<Body color="muted">حد الشراء لكل طلب · {offer.purchaseLimit} {offer.baseUnit}</Body>:null}
    <Field label={`المقدار المطلوب (${unit==='base'?base:standard})`} value={raw} onChangeText={setRaw}
     keyboardType={unit==='base'?'numeric':'decimal-pad'} disabled={busy||!!submitted}/>
    {signedIn&&noteOwner&&offer.preparationNoteAllowed?<Field label="ملاحظة تحضير اختيارية لهذا الصنف" value={note?.text??''}
     maxLength={600} disabled={busy||!!submitted} onChangeText={changeNote}/>:null}
    {noteBlocked?<Stack gap="xs">
     <Body role="alert" color="warning">{!offer.preparationNoteAllowed?'لم يعد المتجر يسمح بملاحظة هذا الصنف.':noteStale?'تغيّرت هوية الصنف. راجع الملاحظة وأكّدها للصنف الحالي.':'اكتب ملاحظة صالحة لا تتجاوز 300 حرف.'}</Body>
     {offer.preparationNoteAllowed&&noteStale?<Button compact disabled={busy||!!submitted} onPress={()=>changeNote(note?.text??'',true)}>تأكيد الملاحظة للصنف الحالي</Button>:null}
     <Button compact disabled={busy||!!submitted} onPress={()=>changeNote('')}>إزالة ملاحظة الصنف</Button>
    </Stack>:null}
    {amount!==null&&offer.purchaseLimit!==undefined&&amount>offer.purchaseLimit?<Body role="alert" color="warning">المقدار يتجاوز حد الشراء لكل طلب.</Body>:null}
    {measurement?<Stack gap="xs">
     <Body>{measurement.requestedBase} {measurement.baseUnit}</Body>
     <Body emphasis="strong">إجمالي الطلب {formatMoney(submitted?.finalSubtotalMinor??autoDiscount.quote?.finalSubtotalMinor??measurement.amountMinor,measurement.currency)}</Body>
     <PublicDiscountNotice review={submitted?{...autoDiscount,quote:submitted.quote,ready:true,failed:false}:autoDiscount} currency={measurement.currency}/>
    </Stack>:pickupCurrent?<Body role="alert" color="warning">أدخل مقدارًا متاحًا بسعر دقيق قابل للدفع بالوحدة النقدية الصغرى.</Body>:
     !pickup?<Body role="status" color="warning">اختر موقع استلام متاحًا.</Body>:null}
    {!signedIn?<Body color="muted">سجّل الدخول لتأكيد طلب القياس.</Body>:null}
    {!paymentState?<Body role="status" color="muted">جارٍ التحقق من أهلية الدفع.</Body>:
     paymentState!=='wallet'&&paymentState!=='choice'&&paymentState!=='pickup_choice'?<Stack gap="xs">
      <Body role="alert" color="warning">{paymentState==='failed'?'تعذر التحقق من أهلية الدفع.':'الدفع بالمحفظة غير متاح لهذا العرض حاليًا.'}</Body>
      <Button variant="secondary" disabled={busy} onPress={()=>{setPayment(undefined);setPaymentRetry(n=>n+1)}}>إعادة التحقق من الدفع</Button>
     </Stack>:(paymentState==='choice'||paymentState==='pickup_choice')?<Stack gap="xs">
      <PaymentMethodChoice label="المحفظة" shortLabel="المحفظة" compact={false} selected={walletSelected}
       disabled={busy||!!submitted} onPress={()=>setWalletChoice(choiceKey)}/>
      <Body size="caption" color="muted">النقد والدفع المختلط متاحان مع التوصيل بكابتن بثواني. هذا الطلب للاستلام.</Body>
     </Stack>:<Body color="muted">طريقة الدفع المتاحة لهذا الطلب هي المحفظة.</Body>}
    {!store.pickupEnabled?<Body role="alert" color="warning">الاستلام من المتجر غير متاح حاليًا.</Body>:null}
    {!acceptsOrders(store)?<Body role="alert" color="warning">المتجر لا يستقبل الطلبات حاليًا.</Body>:null}
    {signedIn&&!submitted?<StorePolicyReview review={policies}/>:null}
    <Button variant="primary" disabled={submitted?busy||!canCheckout||!acceptsOrders(store):!canSubmit} onPress={submit}>
     {submitted?'متابعة المحاولة نفسها':policies.revisions&&Object.values(policies.revisions).some(Boolean)?'تأكيد طلب القياس وفق الشروط المعروضة':'تأكيد طلب القياس والاستلام'}
    </Button>
    {submitted?<Button variant="secondary" disabled={busy} onPress={()=>onRecover(submitted.offer,submitted.measurement,submitted.pickup,submitted.requestId,submitted.policies,submitted.note,submitted.discount,submitted.finalSubtotalMinor)}>عرض محاولات الشراء المحفوظة</Button>:null}
    {!submitted?<Button variant="ghost" disabled={busy} onPress={()=>setSelected(undefined)}>إغلاق المراجعة</Button>:null}
   </Stack>:null}
  </>:null}
 </Stack>;
}
