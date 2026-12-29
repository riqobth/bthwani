import {useCallback,useEffect,useLayoutEffect,useRef,useState} from 'react';
import {AppState,Modal,ScrollView} from 'react-native';
import {router} from 'expo-router';
import {formatMoney,ServiceError,type BasketReminderItem,type ProductClient} from '@bthwani/api-client';
import {Banner,Body,Button,ItemTitle,SectionTitle,Stack} from '@bthwani/ui/components';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {draftQuantity,sameOffer,type StoreCarts} from '../cart/cart';
import {addSharedList,addSharedOffers,sameSharedOffers,type SharedOffer} from '../cart/shared-list-cart';
import {acceptsOrders} from '../discovery/stores/store-search';

type Props={
 client:ProductClient;scope:string;book:CartDraftBook;items:BasketReminderItem[];onClose:()=>void;busy:boolean;
};
type StoreRead=Awaited<ReturnType<ProductClient['shop']>>;
type Reads=Record<number,StoreRead|'missing'|'failed'>;
type Group={storeId:number;items:BasketReminderItem[]};

export function BasketReminderRestore(props:Props){
 // A different account or receipt must never reuse a prior review.
 const key=JSON.stringify([props.scope,props.items]);
 return <Restore key={key} {...props}/>;
}
function Restore({client,scope,book,items,onClose,busy}:Props){
 const [snapshot]=useState(()=>items.map(item=>({...item})));
 const [groups]=useState<Group[]>(()=>{
  const grouped=new Map<number,BasketReminderItem[]>();
  for(const item of snapshot){const lines=grouped.get(item.storeId)??[];lines.push(item);grouped.set(item.storeId,lines)}
  return [...grouped].map(([storeId,items])=>({storeId,items}));
 });
 const [reads,setReads]=useState<Reads>();
 const [message,setMessage]=useState('');
 const [working,setWorking]=useState(false);
 const generation=useRef(0),active=useRef(true),locked=useRef(false),busyRef=useRef(busy);
 useLayoutEffect(()=>{busyRef.current=busy},[busy]);
 const fetchGroups=useCallback(async(selected:Group[]=groups):Promise<Reads>=>{
  const entries=await Promise.all(selected.map(async({storeId,items})=>{
   try{return [storeId,await client.shop(storeId,true,items.map(item=>item.itemId))] as const}
   catch(error){return [storeId,error instanceof ServiceError&&error.status===404?'missing':'failed'] as const}
  }));
  return Object.fromEntries(entries);
 },[client,groups]);
 const load=useCallback(async()=>{
  if(!active.current)return;
  const n=++generation.current;setReads(undefined);
  const next=await fetchGroups();
  if(n===generation.current&&active.current)setReads(next);
 },[fetchGroups]);
 useEffect(()=>{
  active.current=AppState.currentState!=='background'&&AppState.currentState!=='inactive';
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';generation.current++;locked.current=false;
   setReads(undefined);setWorking(false);setMessage('');
   if(active.current)void load();
  });
  if(active.current)void load();
  return ()=>{active.current=false;generation.current++;locked.current=false;sub.remove()};
 },[load]);

 const ready=book.drafts.owner===scope&&!book.memoryOnly;
 const stores:StoreCarts=ready?book.drafts.stores:{};
 const valid=!!reads&&snapshot.length>0&&ready;
 let count=0;
 const additions:{storeId:number;rows:SharedOffer[]}[]=[];
 const decisions=new Map<string,{quantity:number;reason?:string}>();
 for(const group of groups){
  const read=reads?.[group.storeId];
  const rows:SharedOffer[]=[];
  let mergedCart=stores[group.storeId]??{};
  for(const item of group.items){
   const key=`${group.storeId}:${item.itemId}`;
   const line=stores[group.storeId]?.[item.itemId];
   const current=line?draftQuantity(line):0;
   if(current===null){decisions.set(key,{quantity:0,reason:'راجع كمية الصنف في سلتك الحالية.'});continue}
   const missing=Math.max(0,item.quantity-current);
   if(!missing)continue;
   const offer=read&&typeof read==='object'?read.offers.find(o=>o.id===item.itemId):undefined;
   let reason:string|undefined;
   if(!read||typeof read!=='object')reason='تعذّر التحقق من المتجر.';
   else if(!acceptsOrders(read.store)||!offer||offer.orderingHoursOpen===false)reason='العرض غير متاح للطلب حاليًا.';
   else if(line&&!sameOffer(line,offer))reason='تختلف تفاصيل الصنف في سلتك الحالية.';
   if(reason||!offer){decisions.set(key,{quantity:0,reason});continue}
   const quantity=Math.min(missing,Math.max(0,Math.min(10000,offer.purchaseLimit??10000)-current));
   if(!quantity){decisions.set(key,{quantity:0,reason:'تتجاوز الكمية حد الشراء الحالي.'});continue}
   const next=addSharedOffers(mergedCart,[{offer,quantity}],group.storeId);
   if(!next){decisions.set(key,{quantity:0,reason:'تتعارض الإضافة مع سلتك أو حدودها الحالية.'});continue}
   mergedCart=next;
   decisions.set(key,{quantity,reason:quantity<missing?'لن تُضاف بقية الكمية بسبب حد الشراء الحالي.':undefined});
   rows.push({offer,quantity});count+=quantity;
  }
  if(rows.length)additions.push({storeId:group.storeId,rows});
 }
 const merged=valid&&count>0?addSharedList(stores,additions):null;
 const canOpen=valid&&count===0;
 const skipped=[...decisions.values()].some(d=>!!d.reason);
 async function confirm(){
  if(busyRef.current||locked.current||!active.current||!valid||(!merged&&!canOpen))return;
  if(canOpen){onClose();router.replace({pathname:'/',params:{cart:'1'}});return}
  locked.current=true;setWorking(true);setMessage('');
  const n=++generation.current;
  const expected=JSON.stringify(groups.map(g=>[g.storeId,stores[g.storeId]??{}]));
  async function refreshReview(text:string){
   const next=await fetchGroups();
   if(n===generation.current&&active.current){setReads(next);setMessage(text)}
  }
  try{
   // Only selected additions need fresh offers. Skipped lines remain untouched.
   const selected=additions.map(({storeId,rows})=>({storeId,items:rows.map(row=>({
    storeId,itemId:row.offer.id,quantity:row.quantity
   }))}));
   const fresh=await fetchGroups(selected);
   if(n!==generation.current||!active.current||busyRef.current)return;
   if(additions.some(({storeId})=>!fresh[storeId]||typeof fresh[storeId]!=='object')){
    await refreshReview('تعذّر التحقق من بعض المتاجر. بقيت سلتك كما هي.');return;
   }
   const changed=additions.some(({storeId,rows})=>{
    const before=reads?.[storeId],after=fresh[storeId];
    return !before||typeof before!=='object'||!after||typeof after!=='object'||
     !acceptsOrders(after.store)||!sameSharedOffers(before.offers,after.offers,rows.map(row=>row.offer.id));
   });
   if(changed){
    await refreshReview('تغيرت العروض أو حالة المتاجر. راجع التفاصيل الحالية قبل التأكيد.');return;
   }
   let cartChanged=false;
   const saved=book.editMany(scope,current=>{
    if(JSON.stringify(groups.map(g=>[g.storeId,current[g.storeId]??{}]))!==expected){cartChanged=true;return null}
    const next:{storeId:number;rows:SharedOffer[]}[]=[];
    for(const {storeId,rows} of additions){
     const read=fresh[storeId];if(!read||typeof read!=='object')return null;
     const checked:SharedOffer[]=[];
     for(const row of rows){
      const offer=read.offers.find(o=>o.id===row.offer.id);
      if(!offer)return null;
      checked.push({offer,quantity:row.quantity});
     }
     next.push({storeId,rows:checked});
    }
    return addSharedList(current,next);
   });
   if(!saved){setMessage(cartChanged?'تغيرت سلتك. راجع الكميات الحالية قبل الإضافة.':'تعذر حفظ الإضافة. بقيت سلتك كما هي.');return}
   onClose();router.replace({pathname:'/',params:{cart:'1'}});
  }catch{
   if(n===generation.current)setMessage('تعذر التحقق من العروض. بقيت سلتك كما هي.');
  }finally{
   if(n===generation.current){locked.current=false;setWorking(false)}
  }
 }

 return <Modal visible onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}><Stack gap="md" testID="basket-reminder-restore">
   <SectionTitle>مراجعة السلة المربوطة بالتذكير</SectionTitle>
   <Body color="muted">راجع الأسعار والتوفر الحاليين. تُضاف الكميات الناقصة فقط بعد تأكيدك، وتبقى كمياتك الحالية كما هي.</Body>
   {!reads?<Body role="status">جارٍ التحقق من عروض المتاجر…</Body>:groups.map(group=>{
    const read=reads[group.storeId],data=read&&typeof read==='object'?read:undefined;
    return <Stack key={group.storeId} gap="sm" padding="md" radius="card" borderWidth={1} borderColor="border">
     <ItemTitle>{data?.store.name??`المتجر رقم ${group.storeId}`}</ItemTitle>
     {!data?<Body role="alert" color="warning">{read==='missing'?'المتجر غير متاح حاليًا.':'تعذر قراءة عروض المتجر.'}</Body>:null}
     {data&&!acceptsOrders(data.store)?<Body role="alert" color="warning">المتجر لا يستقبل الطلبات حاليًا.</Body>:null}
     {group.items.map(item=>{
      const offer=data?.offers.find(o=>o.id===item.itemId),line=stores[group.storeId]?.[item.itemId];
      const quantity=line?draftQuantity(line):0;
      const decision=decisions.get(`${group.storeId}:${item.itemId}`);
      return <Stack key={item.itemId} gap="xs">
       <Body emphasis="strong">{offer?.title??`العرض رقم ${item.itemId}`} · الكمية المطلوبة {item.quantity}</Body>
       {offer?<Body>سعر الوحدة الحالي · {formatMoney(offer.priceMinor,offer.currency)} · {offer.unit}</Body>:
        <Body color="warning">العرض غير متاح حاليًا.</Body>}
       {quantity!==null?<Body color="muted">في سلتك الآن {quantity} · الناقص {Math.max(0,item.quantity-quantity)}</Body>:
        <Body color="warning">راجع كمية هذا الصنف في سلتك.</Body>}
       {offer&&line&&!sameOffer(line,offer)?<Body color="warning">تختلف تفاصيل الصنف في سلتك. راجع السلة الحالية.</Body>:null}
       {offer?.orderingHoursOpen===false?<Body color="warning">العرض خارج ساعات الطلب.</Body>:null}
       {offer?.purchaseLimit!==undefined&&quantity!==null&&Math.max(quantity,item.quantity)>offer.purchaseLimit?
        <Body color="warning">تتجاوز الكمية حد الشراء الحالي.</Body>:null}
       {decision&&valid?<Body color={decision.reason?'warning':'muted'}>
        {decision.quantity? `ستُضاف كمية ${decision.quantity}.`:'لن يُضاف هذا الصنف.'} {decision.reason}
       </Body>:null}
      </Stack>;
     })}
    </Stack>;
   })}
   {reads&&!ready?<Banner tone="warning" role="alert">تعذر التحقق من سلتك المحفوظة لهذا الحساب.</Banner>:null}
   {valid&&skipped?<Banner tone="warning" role="alert">بعض الكميات غير متاحة للإضافة. راجع الكميات التي ستُضاف والتي ستُتجاوز قبل التأكيد.</Banner>:null}
   {valid&&count>0&&!merged?<Banner tone="warning" role="alert">تتعارض الإضافة مع سلتك الحالية أو حدود الكمية أو العملة.</Banner>:null}
   {message?<Banner tone="warning" role="alert">{message}</Banner>:null}
   <Button disabled={busy||working} variant="secondary" onPress={()=>void load()}>تحديث العروض الحالية</Button>
   <Button disabled={busy||working||!valid||(!merged&&!canOpen)} onPress={()=>void confirm()}>
    {working?'جارٍ التحقق…':canOpen?'فتح السلة الحالية دون إضافة':skipped?'تأكيد إضافة الكميات المتاحة فقط':'تأكيد إضافة الكميات الناقصة'}
   </Button>
   <Button variant="ghost" onPress={onClose}>إغلاق المراجعة</Button>
  </Stack></ScrollView>
 </Modal>;
}
