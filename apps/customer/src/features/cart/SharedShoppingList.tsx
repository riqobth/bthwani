import {formatMoney,ServiceError,type Offer,type ProductClient} from '@bthwani/api-client';
import {Body,Button,ItemTitle,Stack} from '@bthwani/ui/components';
import {useEffect,useRef,useState} from 'react';
import {acceptsOrders} from '../discovery/stores/store-search';
import {decodeSharedList,type SharedListLine} from './shared-list-code';
import {sameSharedOffers,type SharedOffer} from './shared-list-cart';

type Group={storeId:number;rows:SharedOffer[]};
type Read=Awaited<ReturnType<ProductClient['shop']>>;
type StoreRead=Read|'missing'|'failed';
const lineKey=(line:SharedListLine)=>`${line.storeId}.${line.itemId}`;

export function SharedShoppingList({value,api,disabled,memoryOnly,onAdd,onBack,onCart,title='قائمة منتجات مشتركة',backLabel='العودة إلى المتاجر'}:{
 value:string;api:ProductClient;disabled:boolean;memoryOnly:boolean;onAdd:(groups:Group[])=>boolean;onBack:()=>void;onCart:()=>void;title?:string;backLabel?:string
}){
 const lines=decodeSharedList(value);
 const groups=new Map<number,SharedListLine[]>();
 for(const line of lines??[]){const group=groups.get(line.storeId)??[];group.push(line);groups.set(line.storeId,group)}
 const [readState,setReadState]=useState<{api:ProductClient;value:string;attempt:number;items:Record<number,StoreRead>}>();
 const [attempt,setAttempt]=useState(0);
 const reads=readState?.api===api&&readState.value===value&&readState.attempt===attempt?readState.items:{};
 const [selected,setSelected]=useState<Set<string>>(()=>new Set((lines??[]).map(lineKey)));
 const [working,setWorking]=useState(false);
 const [done,setDone]=useState(false);
 const [message,setMessage]=useState('');
 const generation=useRef(0),lock=useRef(false),completed=useRef(false);
 // The caller keys this screen by the link and the current account.
 useEffect(()=>{
  const current=++generation.current;
  setReadState({api,value,attempt,items:{}});setWorking(false);setDone(false);completed.current=false;lock.current=false;
  const parsed=decodeSharedList(value)??[];
  const requests=new Map<number,number[]>();
  for(const line of parsed){const ids=requests.get(line.storeId)??[];ids.push(line.itemId);requests.set(line.storeId,ids)}
  for(const [id,ids] of requests)void api.shop(id,true,ids).then(
   data=>{if(current===generation.current)setReadState(old=>old?{...old,items:{...old.items,[id]:data}}:old)},
   error=>{if(current===generation.current)setReadState(old=>old?{...old,items:{...old.items,[id]:error instanceof ServiceError&&error.status===404?'missing':'failed'}}:old)}
  );
  return ()=>{generation.current++};
 },[api,value,attempt]);
 function offerFor(line:SharedListLine):Offer|undefined{
  const read=reads[line.storeId];
  const offer=read&&typeof read==='object'&&acceptsOrders(read.store)?read.offers.find(o=>o.id===line.itemId):undefined;
  return offer&&offer.orderingHoursOpen!==false&&(offer.purchaseLimit===undefined||line.quantity<=offer.purchaseLimit)?offer:undefined;
 }
 const chosen=(lines??[]).filter(line=>selected.has(lineKey(line))&&offerFor(line));
 const loading=Array.from(groups.keys()).some(id=>reads[id]===undefined);
 async function add(){
  if(disabled||loading||lock.current||completed.current||!chosen.length)return;
  lock.current=true;setWorking(true);setMessage('');
  const current=generation.current;
  const requests=new Map<number,SharedListLine[]>();
  for(const line of chosen){const group=requests.get(line.storeId)??[];group.push(line);requests.set(line.storeId,group)}
  try{
   const fresh=await Promise.all(Array.from(requests,async ([storeId,items])=>({
    storeId,items,data:await api.shop(storeId,true,items.map(x=>x.itemId))
   })));
   if(current!==generation.current)return;
   if(fresh.some(({storeId,items,data})=>{
    const previous=reads[storeId];
    return !acceptsOrders(data.store)||!previous||typeof previous!=='object'||
     !sameSharedOffers(previous.offers,data.offers,items.map(x=>x.itemId));
   })){
    // Re-read the full selection, including offers that were not selected.
    setAttempt(n=>n+1);setMessage('تغيرت العروض. راجع البيانات الحالية قبل الإضافة.');return;
   }
   const additions:Group[]=fresh.map(({storeId,items,data})=>({storeId,rows:items.flatMap(line=>{
    const offer=data.offers.find(o=>o.id===line.itemId);
    return offer?[{offer,quantity:line.quantity}]:[];
   })}));
   if(additions.some((group,index)=>group.rows.length!==fresh[index]?.items.length)||!onAdd(additions)){
    setMessage('تعذرت الإضافة. راجع سلال المتاجر والكميات الحالية.');return;
   }
   completed.current=true;setDone(true);setMessage('أُضيفت المنتجات المحددة إلى سلالك.');
  }catch{if(current===generation.current)setMessage('تعذر تحديث العروض. لم تتغير سلالك.')}
  finally{if(current===generation.current){lock.current=false;setWorking(false)}}
 }
 return <Stack gap="lg" testID="shared-shopping-list">
  <ItemTitle>{title}</ItemTitle>
  <Body color="muted">راجع العروض الحالية واختر ما تريد إضافته. لا تحجز القائمة المخزون ولا تثبت الأسعار.</Body>
  {!lines?<Body role="alert" color="warning">رابط القائمة غير صالح.</Body>:Array.from(groups,([id,items])=>{
   const read=reads[id],data=read&&typeof read==='object'?read:undefined;
   return <Stack key={id} gap="sm" padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border">
    <ItemTitle>{data?.store.name??`المتجر رقم ${id}`}</ItemTitle>
    {!read?<Body role="status">جارٍ قراءة العروض الحالية.</Body>:null}
    {read==='missing'||read==='failed'?<>
     <Body role="alert" color="warning">{read==='missing'?'المتجر غير متاح حاليًا.':'تعذر تحميل العروض.'}</Body>
     <Button variant="secondary" disabled={working||done} onPress={()=>{setMessage('');setAttempt(n=>n+1)}}>إعادة المحاولة</Button>
    </>:null}
    {data&&!acceptsOrders(data.store)?<Body color="warning">المتجر لا يستقبل الطلبات حاليًا.</Body>:null}
    {data?items.map(line=>{
     const offer=data.offers.find(o=>o.id===line.itemId),key=lineKey(line);
     return <Stack key={key} gap="xs">
      <Body>{offer?`${offer.title} · ${line.quantity} × ${offer.unit} · سعر الوحدة ${formatMoney(offer.priceMinor,offer.currency)}`:`العرض رقم ${line.itemId} غير متاح حاليًا.`}</Body>
      {offer?.orderingHoursOpen===false?<Body color="warning">العرض خارج ساعات الطلب المحددة.</Body>:
       offer?.purchaseLimit!==undefined&&line.quantity>offer.purchaseLimit?
        <Body color="warning">الكمية تتجاوز حد الشراء لكل طلب · {offer.purchaseLimit}</Body>:null}
      {offer&&acceptsOrders(data.store)&&offer.orderingHoursOpen!==false&&
       (offer.purchaseLimit===undefined||line.quantity<=offer.purchaseLimit)?<Button compact variant={selected.has(key)?'tonal':'secondary'} selected={selected.has(key)}
       aria-label={selected.has(key)?`إلغاء تحديد ${offer.title}`:`تحديد ${offer.title} للإضافة`}
       disabled={disabled||working||done} onPress={()=>setSelected(old=>{const next=new Set(old);if(next.has(key))next.delete(key);else next.add(key);return next})}>
       {selected.has(key)?'إلغاء التحديد':'تحديد للإضافة'}
      </Button>:null}
     </Stack>;
    }):null}
   </Stack>;
  })}
  {memoryOnly?<Body role="status" color="warning">حفظ السلة غير متاح. تبقى التعديلات الحالية في هذه الجلسة فقط.</Body>:null}
  {message?<Body role="status" color={done?'success':'warning'}>{message}</Body>:null}
  {lines&&!done?<Button disabled={disabled||working||loading||!chosen.length} onPress={()=>void add()}>إضافة المحدد إلى سلالي</Button>:null}
  <Button variant="secondary" onPress={onCart}>فتح سلتي</Button>
  <Button variant="ghost" onPress={onBack}>{backLabel}</Button>
 </Stack>;
}
