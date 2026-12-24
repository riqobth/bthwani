import {useCallback,useEffect,useRef,useState} from 'react';
import {AppState,Modal,ScrollView} from 'react-native';
import {router} from 'expo-router';
import {formatMoney,type Offer,type Order,type productClient} from '@bthwani/api-client';
import {orderPackLabel} from '@bthwani/experience';
import {Banner,Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {mergeReorder,reorderRows,suggestReorderQuantity} from '../cart/reorder';
import {draftQuantity} from '../cart/cart';

type Props={order:Order;client:ReturnType<typeof productClient>;scope:string;book:CartDraftBook;busy:boolean};

export function ReorderButton(props:Props){
 return <ScopedReorderButton key={props.scope+':'+props.order.id} {...props}/>;
}

function ScopedReorderButton(props:Props){
 const [open,setOpen]=useState(false);
 if(['pending','accepted','ready'].includes(props.order.status))return null;
 const measured=props.order.items.find(item=>item.measuredQuantity);
 if(measured)return <Button variant="secondary" disabled={props.busy} onPress={()=>router.replace({
  pathname:'/store/[id]',params:{id:String(props.order.storeId),measuredItem:String(measured.itemId)}
 })}>تحديد مقدار جديد في المتجر</Button>;
 return <>
  <Button variant="secondary" disabled={props.busy||!props.order.items.length} onPress={()=>setOpen(true)}>مراجعة إعادة الطلب</Button>
  {open?<ReorderReview {...props} onClose={()=>setOpen(false)}/>:null}
 </>;
}

function ReorderReview({order,client,scope,book,busy,onClose}:Props&{onClose:()=>void}){
 const [snapshot]=useState(order);
 const [offers,setOffers]=useState<Offer[]>([]);
 const [complete,setComplete]=useState(false);
 const [loading,setLoading]=useState(false);
 const [failed,setFailed]=useState(false);
 const [excluded,setExcluded]=useState<Set<number>>(()=>new Set());
 const [entered,setEntered]=useState<Map<number,string>>(()=>new Map());
 const [message,setMessage]=useState('');
 const [applied,setApplied]=useState(false);
 const generation=useRef(0);
 const active=useRef(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const verified=useRef(false);
 const {sync}=book;
 useEffect(()=>{sync(scope,true)},[scope,sync]);
 const load=useCallback(async()=>{
  if(!active.current)return;
  const n=++generation.current;
  verified.current=false;
  setLoading(true);setFailed(false);setComplete(false);setOffers([]);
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
   setComplete(false);setOffers([]);setLoading(false);setFailed(false);
   if(active.current)void load();
  });
  if(active.current)void load();
  return ()=>{generation.current++;verified.current=false;sub.remove()};
 },[load]);
 const rows=reorderRows(snapshot,offers);
 const ready=book.drafts.owner===scope;
 const cart=ready?book.drafts.stores[snapshot.storeId]??{}:{};
 const selected=new Set(complete?rows.filter(r=>suggestReorderQuantity(r,cart)>0&&!excluded.has(r.line.itemId)).map(r=>r.line.itemId):[]);
 const quantities=new Map(rows.filter(r=>r.offer).map(r=>[r.line.itemId,
  entered.get(r.line.itemId)??String(suggestReorderQuantity(r,cart))]));
 const merged=complete&&ready?mergeReorder(cart,rows,selected,quantities):null;
 function toggle(id:number){setExcluded(old=>{const next=new Set(old);if(next.has(id))next.delete(id);else next.add(id);return next});setMessage('')}
 function confirm(){
  if(!merged||busy||!active.current||!verified.current)return;
  const expected=JSON.stringify(cart);
  let applied=false;
  const saved=book.edit(scope,snapshot.storeId,current=>{
   if(JSON.stringify(current)!==expected)return current;
   const next=mergeReorder(current,rows,selected,quantities);
   if(!next)return current;
   applied=true;return next;
  });
  if(!applied){setMessage('تغيرت السلة. راجعها قبل المتابعة.');return}
  setApplied(true);
  if(!saved){setMessage('تعذر حفظ السلة محليًا. راجع السلة الحالية.');return}
  onClose();
  router.replace({pathname:'/store/[id]',params:{id:String(snapshot.storeId),cart:'1'}});
 }
 return <Modal visible onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}><Stack gap="md">
   <SectionTitle>مراجعة إعادة الطلب {snapshot.id}</SectionTitle>
   <Body color="muted">نقارن الطلب السابق بمنتجات المتجر الحالية. تضيف المراجعة الأصناف المحددة إلى سلتك فقط بعد التأكيد.</Body>
   <Button variant="secondary" disabled={busy||loading} onPress={()=>void load()}>تحديث توفر المنتجات</Button>
   {!complete?<>
    <Body role="status">{loading?'جارٍ قراءة المنتجات الحالية…':failed?'تعذر تحديث منتجات المتجر.':'بانتظار قراءة المنتجات الحالية.'}</Body>
    {!loading?<Button onPress={()=>void load()}>إعادة المحاولة</Button>:null}
   </>:rows.map(row=><Stack key={row.line.itemId} gap="xs" padding="sm" radius="card" borderWidth={1} borderColor="border">
    <Body emphasis="strong">{row.line.title} × {row.line.quantity}</Body>
    <Body color="muted">السابق · {row.line.unit} · {formatMoney(row.line.unitPriceMinor,snapshot.currency)}</Body>
    {row.line.packMeasurement?<Body color="muted">{orderPackLabel(row.line.packMeasurement,row.line.quantity)}</Body>:null}
    {row.offer?<Body>الحالي · {row.offer.title} · {row.offer.unit} · {formatMoney(row.offer.priceMinor,row.offer.currency)} · المتاح {row.offer.stockQty}</Body>:null}
    {cart[row.line.itemId]?<Body color="muted">في سلتك الحالية {cart[row.line.itemId]?.raw}</Body>:null}
    {row.offer&&suggestReorderQuantity(row,cart)===0?<Body color="warning">لا يمكن إضافة المزيد من هذا الصنف إلى السلة الحالية. راجع الكمية أو تفاصيل الصنف في السلة.</Body>:null}
    {row.state==='changed'||row.termsChanged?<Body color="warning">تغيرت تفاصيل الصنف. راجع السعر والوحدة قبل الإضافة.</Body>:null}
    {row.state==='unavailable'?<Body color="warning">الصنف غير متاح حاليًا.</Body>:
     row.state==='quantity'?<Body color="warning">الكمية السابقة تتجاوز المتاح. راجع الكمية المقترحة.</Body>:null}
    {row.offer&&row.state!=='unavailable'?<>
     <Field label={'كمية الإضافة · '+row.line.title} aria-label={'كمية الإضافة · '+row.line.title}
      keyboardType="numeric" value={quantities.get(row.line.itemId)??''} disabled={busy||suggestReorderQuantity(row,cart)===0}
      onChangeText={value=>{setEntered(old=>new Map(old).set(row.line.itemId,value));setMessage('')}}/>
     <Button compact variant="secondary" disabled={busy||suggestReorderQuantity(row,cart)===0} selected={selected.has(row.line.itemId)}
      onPress={()=>toggle(row.line.itemId)}>{selected.has(row.line.itemId)?'إزالة من الإضافة':'اختيار للإضافة'}</Button>
    </>:null}
   </Stack>)}
   {complete&&ready&&!merged&&selected.size>0?<Body color="warning" role="alert">تعارض مع السلة الحالية أو تجاوز للكمية أو العملة. راجع السلة أو ألغِ اختيار بعض الأصناف.</Body>:null}
   {merged?<Stack gap="xs"><Body>عدد أصناف السلة بعد الإضافة {Object.keys(merged).length}</Body>
    <Body>إجمالي السلة التقديري {formatMoney(Object.values(merged).reduce((sum,line)=>sum+BigInt(draftQuantity(line)??0)*BigInt(line.expected.priceMinor),0n),Object.values(merged)[0]?.expected.currency??snapshot.currency)}</Body>
   </Stack>:null}
   {message?<Banner tone="warning" role="alert">{message}</Banner>:null}
   {applied?<Button variant="primary" onPress={()=>{onClose();router.replace({pathname:'/store/[id]',params:{id:String(snapshot.storeId),cart:'1'}})}}>فتح السلة الحالية</Button>:
    <Button variant="primary" disabled={busy||!merged} onPress={confirm}>تأكيد الإضافة إلى السلة</Button>}
   <Button variant="secondary" onPress={onClose}>إغلاق المراجعة</Button>
  </Stack></ScrollView>
 </Modal>;
}
