import {useCallback,useEffect,useRef,useState} from 'react';
import {AppState,Modal,ScrollView} from 'react-native';
import {router} from 'expo-router';
import {formatMoney,type Order,type VariableOffer,type productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';

export function MeasuredReorderReview({order,line,client,busy,onClose}:{
 order:Order;line:Order['items'][number];client:ReturnType<typeof productClient>;busy:boolean;onClose:()=>void;
}){
 const [snapshot]=useState(()=>({storeId:order.storeId,orderId:order.id,line,quantity:line.measuredQuantity}));
 const [read,setRead]=useState<{state:'loading'|'failed'|'ready';offer?:VariableOffer}>({state:'loading'});
 const generation=useRef(0);
 const verified=useRef(false);
 const active=useRef(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const load=useCallback(async()=>{
  if(!active.current)return;
  const current=++generation.current;
  verified.current=false;
  setRead({state:'loading'});
  try{
   const rows=await client.publicVariableOffers(snapshot.storeId,snapshot.line.itemId-1);
   if(current!==generation.current)return;
   const offer=rows.find(row=>row.itemId===snapshot.line.itemId&&row.kind===snapshot.quantity?.kind);
   verified.current=!!offer&&offer.availableBase>0;
   setRead({state:'ready',offer});
  }catch{if(current===generation.current)setRead({state:'failed'})}
 },[client,snapshot]);
 useEffect(()=>{
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';generation.current++;verified.current=false;setRead({state:'loading'});
   if(active.current)void load();
  });
  if(active.current)void load();
  return ()=>{generation.current++;verified.current=false;sub.remove()};
 },[load]);
 const quantity=snapshot.quantity;
 if(!quantity)return null;
 const offer=read.offer;
 const changed=offer&&(offer.rateMinor!==quantity.rateMinor||offer.currency!==quantity.currency);
 return <Modal visible onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}><Stack gap="md">
   <SectionTitle>مراجعة إعادة الطلب {snapshot.orderId}</SectionTitle>
   <Body emphasis="strong">{snapshot.line.title}</Body>
   <Body color="muted">السابق · {quantity.requestedBase} {quantity.baseUnit} · {formatMoney(quantity.amountMinor,quantity.currency)}</Body>
   <Body color="muted">السعر السابق لكل 1000 {quantity.baseUnit} · {formatMoney(quantity.rateMinor,quantity.currency)}</Body>
   {read.state==='loading'?<Body role="status">جارٍ قراءة عرض القياس الحالي…</Body>:
    read.state==='failed'?<Body role="alert" color="warning">تعذّر تحديث عرض القياس.</Body>:
    !offer||offer.availableBase<1?<Body role="status" color="muted">عرض القياس غير متاح حاليًا.</Body>:<>
     <Body>الحالي · {offer.title}</Body>
     {offer.title!==snapshot.line.title?<Body color="warning">تغيّر اسم عرض القياس منذ الطلب السابق.</Body>:null}
     <Body>السعر الحالي لكل 1000 {offer.baseUnit} · {formatMoney(offer.rateMinor,offer.currency)}</Body>
     <Body color="muted">أكبر رصيد متاح في مواقع الاستلام · {offer.availableBase} {offer.baseUnit}</Body>
     {changed?<Body color="warning">تغيّر سعر القياس أو العملة. راجع السعر الحالي قبل تحديد مقدار جديد.</Body>:null}
     <Body color="muted">اختر مقدارًا وموقع استلام جديدين في المتجر قبل تأكيد الطلب.</Body>
     <Button variant="primary" disabled={busy} onPress={()=>{
      if(!active.current||!verified.current)return;
      onClose();router.replace({pathname:'/store/[id]',params:{id:String(snapshot.storeId),measuredItem:String(snapshot.line.itemId)}});
     }}>تحديد مقدار جديد في المتجر</Button>
    </>}
   <Button variant="secondary" disabled={busy||read.state==='loading'} onPress={()=>void load()}>تحديث توفر المنتجات</Button>
   <Button variant="secondary" onPress={onClose}>إغلاق المراجعة</Button>
  </Stack></ScrollView>
 </Modal>;
}
