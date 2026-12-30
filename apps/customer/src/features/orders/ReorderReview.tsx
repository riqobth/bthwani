import {useCallback,useEffect,useRef,useState} from 'react';
import {AppState,Modal,ScrollView} from 'react-native';
import {router} from 'expo-router';
import {formatMoney,ServiceError,type Offer,type Order,type productClient} from '@bthwani/api-client';
import {orderPackLabel} from '@bthwani/ui/shared/order-measurement';
import {Banner,Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui/components';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {mergeReorder,reorderRows,suggestReorderQuantity} from '../cart/reorder';
import {draftQuantity} from '../cart/cart';
import {sameSharedOffers} from '../cart/shared-list-cart';
import {acceptsOrders} from '../discovery/stores/store-search';
import {canReviewPickupReplacement} from './pickup-journey';
import {MeasuredReorderReview} from './MeasuredReorderReview';

type Props={order:Order;client:ReturnType<typeof productClient>;scope:string;book:CartDraftBook;busy:boolean};

export function ReorderButton(props:Props){
 return <ScopedReorderButton key={props.scope+':'+props.order.id} {...props}/>;
}

function ScopedReorderButton(props:Props){
 const [open,setOpen]=useState<'ordinary'|'pickup'>();
 if(['pending','accepted','ready'].includes(props.order.status))return null;
 const pickup=canReviewPickupReplacement(props.order);
 const measured=props.order.items.find(item=>item.measuredQuantity);
 return <>
  <Button variant="secondary" disabled={props.busy||!props.order.items.length} onPress={()=>setOpen('ordinary')}>مراجعة إعادة الطلب</Button>
  {pickup?<Button variant="secondary" disabled={props.busy||!props.order.items.length} onPress={()=>setOpen('pickup')}>مراجعة طلب جديد للاستلام</Button>:null}
  {open?(measured?<MeasuredReorderReview order={props.order} line={measured} client={props.client} busy={props.busy} pickup={open==='pickup'} onClose={()=>setOpen(undefined)}/>:
   <ReorderReview {...props} pickup={open==='pickup'} onClose={()=>setOpen(undefined)}/>):null}
 </>;
}

function ReorderReview({order,client,scope,book,busy,pickup,onClose}:Props&{pickup:boolean;onClose:()=>void}){
 const [snapshot]=useState(order);
 const [offers,setOffers]=useState<Offer[]>([]);
 const [complete,setComplete]=useState(false);
 const [loading,setLoading]=useState(false);
 const [failed,setFailed]=useState(false);
 const [choices,setChoices]=useState<Map<number,boolean>>(()=>new Map());
 const [entered,setEntered]=useState<Map<number,string>>(()=>new Map());
 const [message,setMessage]=useState('');
 const [confirming,setConfirming]=useState(false);
 const confirmation=useRef(false);
 const generation=useRef(0);
 const active=useRef(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const verified=useRef(false);
 const {sync}=book;
 useEffect(()=>{sync(scope,true)},[scope,sync]);
 const load=useCallback(async()=>{
  if(!active.current)return;
  const n=++generation.current;
  verified.current=false;
  setLoading(true);setFailed(false);setComplete(false);setOffers([]);setChoices(new Map());
  try{
   const next=await client.catalogueLookup(snapshot.storeId,snapshot.items.map(line=>line.itemId));
   if(n!==generation.current)return;
   verified.current=true;setOffers(next);setComplete(true);
  }catch{if(n===generation.current)setFailed(true)}
  finally{if(n===generation.current)setLoading(false)}
 },[client,snapshot]);
 useEffect(()=>{
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';generation.current++;verified.current=false;
   setComplete(false);setOffers([]);setChoices(new Map());setLoading(false);setFailed(false);setConfirming(false);
   if(active.current)void load();
  });
  if(active.current)void load();
  return ()=>{generation.current++;verified.current=false;sub.remove()};
 },[load]);
 const rows=reorderRows(snapshot,offers);
 const ready=book.drafts.owner===scope;
 const cart=ready?book.drafts.stores[snapshot.storeId]??{}:{};
 const selected=new Set(complete?rows.filter(r=>suggestReorderQuantity(r,cart)>0&&(choices.get(r.line.itemId)??r.state==='available')).map(r=>r.line.itemId):[]);
 const quantities=new Map(rows.filter(r=>r.offer).map(r=>[r.line.itemId,
  entered.get(r.line.itemId)??String(suggestReorderQuantity(r,cart))]));
 const merged=complete&&ready?mergeReorder(cart,rows,selected,quantities):null;
 function toggle(id:number){setChoices(old=>new Map(old).set(id,!selected.has(id)));setMessage('')}
 async function confirm(){
  if(!merged||busy||!active.current||!verified.current||confirmation.current)return;
  confirmation.current=true;
  const n=++generation.current;
  const expected=JSON.stringify(cart);
  setConfirming(true);setMessage('');
  try{
   const fresh=await client.shop(snapshot.storeId,true,snapshot.items.map(line=>line.itemId));
   if(n!==generation.current)return;
   if(pickup&&!fresh.store.pickupEnabled){
    setMessage('الاستلام غير متاح في هذا المتجر حاليًا. بقيت سلتك كما هي.');
    return;
   }
   if(!acceptsOrders(fresh.store)){
    setMessage('المتجر لا يستقبل الطلبات حاليًا. بقيت سلتك كما هي.');
    return;
   }
   if(!sameSharedOffers(offers,fresh.offers,[...selected])||[...selected].some(id=>
    offers.find(o=>o.id===id)?.catalogIdentityVersion!==fresh.offers.find(o=>o.id===id)?.catalogIdentityVersion)){
    setOffers(fresh.offers);
    setChoices(new Map());
    setMessage('تغيرت العروض. راجع التفاصيل الحالية قبل الإضافة.');
    return;
   }
   let cartChanged=false;
   const saved=book.editMany(scope,stores=>{
    const current=stores[snapshot.storeId]??{};
    if(JSON.stringify(current)!==expected){cartChanged=true;return null}
    const next=mergeReorder(current,reorderRows(snapshot,fresh.offers),selected,quantities);
    return next?{...stores,[snapshot.storeId]:next}:null;
   });
   if(!saved){
    setMessage(cartChanged?'تغيرت السلة. راجعها قبل المتابعة.':'تعذر حفظ الإضافة. بقيت سلتك كما هي.');
    return;
   }
   onClose();
   router.replace({pathname:'/store/[id]',params:{id:String(snapshot.storeId),cart:'1',...(pickup?{pickup:'1'}:{})}});
  }catch(error){
   if(n!==generation.current)return;
   if(error instanceof ServiceError&&error.status===404)setOffers([]);
   setMessage('تعذر التحقق من توفر العروض. بقيت سلتك كما هي.');
  }finally{
   confirmation.current=false;
   if(n===generation.current)setConfirming(false);
  }
 }

 return <Modal visible onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}><Stack gap="md">
   <SectionTitle>{pickup?'مراجعة طلب جديد للاستلام':'مراجعة إعادة الطلب'} {snapshot.id}</SectionTitle>
   {pickup?<><Body color="muted">اختر الاستلام والفرع المتاح في السلة. ستراجع السعر والدفع للطلب الجديد بشكل مستقل. لطلب الأصناف من متجر آخر، تصفّح المتاجر وراجع أسعاره ومخزونه.</Body>
    <Button variant="secondary" disabled={busy||confirming} onPress={()=>{onClose();router.replace({pathname:'/',params:{browse:'1'}})}}>تصفح متجر آخر</Button></>:null}
   <Body color="muted">نقارن الطلب السابق بمنتجات المتجر الحالية. تضيف المراجعة الأصناف المحددة إلى سلتك فقط بعد التأكيد.</Body>
   <Button variant="secondary" disabled={busy||loading||confirming} onPress={()=>void load()}>تحديث توفر المنتجات</Button>
   {!complete?<>
    <Body role="status">{loading?'جارٍ قراءة المنتجات الحالية…':failed?'تعذر تحديث منتجات المتجر.':'بانتظار قراءة المنتجات الحالية.'}</Body>
    {!loading?<Button onPress={()=>void load()}>إعادة المحاولة</Button>:null}
   </>:rows.map(row=><Stack key={row.line.itemId} gap="xs" padding="sm" radius="card" borderWidth={1} borderColor="border">
    <Body emphasis="strong">{row.line.title} × {row.line.quantity}</Body>
    <Body color="muted">السابق · {row.line.unit} · {formatMoney(row.line.unitPriceMinor,snapshot.currency)}</Body>
    {row.line.packMeasurement?<Body color="muted">{orderPackLabel(row.line.packMeasurement,row.line.quantity)}</Body>:null}
    {row.offer?<Body>الحالي · {row.offer.title} · {row.offer.unit} · {formatMoney(row.offer.priceMinor,row.offer.currency)}</Body>:null}
    {cart[row.line.itemId]?<Body color="muted">في سلتك الحالية {cart[row.line.itemId]?.raw}</Body>:null}
    {row.offer&&suggestReorderQuantity(row,cart)===0?<Body color="warning">لا يمكن إضافة المزيد من هذا الصنف إلى السلة الحالية. راجع الكمية أو تفاصيل الصنف في السلة.</Body>:null}
    {row.state==='changed'?<Body color="warning">تغيرت تفاصيل الصنف. راجع السعر والوحدة قبل الإضافة.</Body>:null}
    {row.state==='unverified'?<Body color="warning">لا تتوفر هوية الصنف السابقة للتحقق. راجع العرض الحالي واختره إذا كان مناسبًا.</Body>:null}
    {row.state==='unavailable'?<Body color="warning">الصنف غير متاح حاليًا.</Body>:null}
    {row.offer&&row.state!=='unavailable'?<>
     <Field label={'كمية الإضافة · '+row.line.title} aria-label={'كمية الإضافة · '+row.line.title}
      keyboardType="numeric" value={quantities.get(row.line.itemId)??''} disabled={busy||confirming||suggestReorderQuantity(row,cart)===0}
      onChangeText={value=>{setEntered(old=>new Map(old).set(row.line.itemId,value));setMessage('')}}/>
     <Button compact variant="secondary" disabled={busy||confirming||suggestReorderQuantity(row,cart)===0} selected={selected.has(row.line.itemId)}
      onPress={()=>toggle(row.line.itemId)}>{selected.has(row.line.itemId)?'إزالة من الإضافة':'اختيار للإضافة'}</Button>
    </>:null}
   </Stack>)}
   {complete&&ready&&!merged&&selected.size>0?<Body color="warning" role="alert">تعارض مع السلة الحالية أو تجاوز للكمية أو العملة. راجع السلة أو ألغِ اختيار بعض الأصناف.</Body>:null}
   {merged?<Stack gap="xs"><Body>عدد أصناف السلة بعد الإضافة {Object.keys(merged).length}</Body>
    <Body>إجمالي السلة التقديري {formatMoney(Object.values(merged).reduce((sum,line)=>sum+BigInt(draftQuantity(line)??0)*BigInt(line.expected.priceMinor),0n),Object.values(merged)[0]?.expected.currency??snapshot.currency)}</Body>
   </Stack>:null}
   {message?<Banner tone="warning" role="alert">{message}</Banner>:null}
   <Button variant="primary" disabled={busy||confirming||!merged} onPress={()=>void confirm()}>
    {confirming?'جارٍ التحقق من العروض…':'تأكيد الإضافة إلى السلة'}
   </Button>
   <Button variant="secondary" onPress={onClose}>إغلاق المراجعة</Button>
  </Stack></ScrollView>
 </Modal>;
}
