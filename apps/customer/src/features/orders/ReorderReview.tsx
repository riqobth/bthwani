import {useCallback,useEffect,useRef,useState} from 'react';
import {Modal,ScrollView} from 'react-native';
import {router} from 'expo-router';
import {formatMoney,type Offer,type Order,type productClient} from '@bthwani/api-client';
import {orderPackLabel} from '@bthwani/experience';
import {Banner,Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {mergeReorder,reorderRows} from '../cart/reorder';
import {draftQuantity} from '../cart/cart';

type Props={order:Order;client:ReturnType<typeof productClient>;scope:string;book:CartDraftBook;busy:boolean};

export function ReorderButton(props:Props){
 const [open,setOpen]=useState(false);
 if(['pending','accepted','ready'].includes(props.order.status))return null;
 return <>
  <Button variant="secondary" disabled={props.busy||!props.order.items.length} onPress={()=>setOpen(true)}>مراجعة إعادة الطلب</Button>
  {open?<ReorderReview {...props} onClose={()=>setOpen(false)}/>:null}
 </>;
}

function ReorderReview({order,client,scope,book,busy,onClose}:Props&{onClose:()=>void}){
 const [snapshot]=useState(order);
 const [offers,setOffers]=useState<Offer[]>([]);
 const [cursor,setCursor]=useState(0);
 const [complete,setComplete]=useState(false);
 const [loading,setLoading]=useState(false);
 const [failed,setFailed]=useState(false);
 const [excluded,setExcluded]=useState<Set<number>>(()=>new Set());
 const [entered,setEntered]=useState<Map<number,string>>(()=>new Map());
 const [message,setMessage]=useState('');
 const [applied,setApplied]=useState(false);
 const generation=useRef(0);
 const {sync}=book;
 useEffect(()=>{sync(scope,true)},[scope,sync]);
 const load=useCallback(async(after:number,previous:Offer[])=>{
  const n=++generation.current;
  setLoading(true);setFailed(false);
  let rows=previous,position=after;
  const wanted=new Set(snapshot.items.map(line=>line.itemId));
  try{
   for(let page=0;page<20;page++){
    const next=await client.cataloguePage(snapshot.storeId,position);
    if(n!==generation.current)return;
    rows=[...rows,...next.filter(item=>wanted.has(item.id))];
    position=next.at(-1)?.id??position;
    const found=new Set(rows.map(o=>o.id));
    const done=next.length<24||snapshot.items.every(line=>found.has(line.itemId));
    setOffers(rows);setCursor(position);
    if(done){setComplete(true);return}
   }
  }catch{if(n===generation.current)setFailed(true)}
  finally{if(n===generation.current)setLoading(false)}
 },[client,snapshot]);
 useEffect(()=>{
  void load(0,[]);
  return ()=>{generation.current++};
 },[load]);
 const rows=reorderRows(snapshot,offers);
 const selected=new Set(complete?rows.filter(r=>r.offer&&r.state!=='unavailable'&&!excluded.has(r.line.itemId)).map(r=>r.line.itemId):[]);
 const quantities=new Map(rows.filter(r=>r.offer).map(r=>[r.line.itemId,
  entered.get(r.line.itemId)??String(Math.min(r.line.quantity,r.offer!.stockQty,10000))]));
 const ready=book.drafts.owner===scope;
 const cart=ready?book.drafts.stores[snapshot.storeId]??{}:{};
 const merged=complete&&ready?mergeReorder(cart,rows,selected,quantities):null;
 function toggle(id:number){setExcluded(old=>{const next=new Set(old);if(next.has(id))next.delete(id);else next.add(id);return next});setMessage('')}
 function confirm(){
  if(!merged||busy)return;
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
   {!complete?<>
    <Body role="status">{loading?'جارٍ قراءة المنتجات الحالية…':failed?'تعذر تحديث منتجات المتجر.':'تابع قراءة بقية المنتجات.'}</Body>
    {!loading?<Button onPress={()=>void load(cursor,offers)}>{failed?'إعادة المحاولة':'تحميل المزيد'}</Button>:null}
   </>:rows.map(row=><Stack key={row.line.itemId} gap="xs" padding="sm" radius="card" borderWidth={1} borderColor="border">
    <Body emphasis="strong">{row.line.title} × {row.line.quantity}</Body>
    <Body color="muted">السابق · {row.line.unit} · {formatMoney(row.line.unitPriceMinor,snapshot.currency)}</Body>
    {row.line.packMeasurement?<Body color="muted">{orderPackLabel(row.line.packMeasurement,row.line.quantity)}</Body>:null}
    {row.offer?<Body>الحالي · {row.offer.title} · {row.offer.unit} · {formatMoney(row.offer.priceMinor,row.offer.currency)} · المتاح {row.offer.stockQty}</Body>:null}
    {cart[row.line.itemId]?<Body color="muted">في سلتك الحالية {cart[row.line.itemId]?.raw}</Body>:null}
    {row.state==='changed'||row.termsChanged?<Body color="warning">تغيرت تفاصيل الصنف. راجع السعر والوحدة قبل الإضافة.</Body>:null}
    {row.state==='unavailable'?<Body color="warning">الصنف غير متاح حاليًا.</Body>:
     row.state==='quantity'?<Body color="warning">الكمية السابقة تتجاوز المتاح. راجع الكمية المقترحة.</Body>:null}
    {row.offer&&row.state!=='unavailable'?<>
     <Field label={'كمية الإضافة · '+row.line.title} aria-label={'كمية الإضافة · '+row.line.title}
      keyboardType="numeric" value={quantities.get(row.line.itemId)??''} disabled={busy}
      onChangeText={value=>{setEntered(old=>new Map(old).set(row.line.itemId,value));setMessage('')}}/>
     <Button compact variant="secondary" selected={selected.has(row.line.itemId)}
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
