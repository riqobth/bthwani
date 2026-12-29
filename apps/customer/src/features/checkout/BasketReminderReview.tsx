import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {formatMoney,type BasketReminderItem,type ProductClient,type Session} from '@bthwani/api-client';
import {Body,Button,Card,Row,Stack} from '@bthwani/ui/components';
import type {StoreCarts} from '../cart/cart';
import {reviewCart} from '../cart/cart';
import {basketDraftItems,clearBasketIntent,rememberBasketCancellation,rememberBasketIntent,rememberBasketPending,savedBasketIntent} from '../cart/basket-reminder-draft';
import {inspectBasket} from './basket-review';
import {BasketReminderControl} from './BasketReminderControl';

export function BasketReminderManage({client,session,scope,items=[],reviewed=false,busy=false}:{
 client:ProductClient;session:Session;scope:string;items?:BasketReminderItem[];reviewed?:boolean;busy?:boolean;
}){
 return <BasketReminderControl key={scope} client={client} session={session} items={items} reviewed={reviewed} busy={busy}
  initialIntent={savedBasketIntent(scope)}
  onIntent={(id,lines)=>rememberBasketIntent(scope,id,lines)}
  onCancelIntent={r=>rememberBasketCancellation(scope,r)}
  onPending={r=>rememberBasketPending(scope,r)}
  onCancelled={id=>clearBasketIntent(scope,undefined,id)}
  onRejected={id=>clearBasketIntent(scope,id)}/>;
}

export function BasketReminderReview({client,session,scope,carts,busy}:{
 client:ProductClient;session:Session;scope:string;carts:StoreCarts;busy:boolean;
}){
 const [open,setOpen]=useState(false);
 const [active,setActive]=useState(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{key:string;rows:{storeId:number;name:string;items:{id:number;title:string;quantity:number;price:number;currency:string}[];total:number;currency:string}[]}|null>();
 const items=basketDraftItems(carts);
 const key=JSON.stringify(carts);
 useEffect(()=>{
  const sub=AppState.addEventListener('change',state=>{setActive(state==='active');setRead(undefined)});
  return ()=>sub.remove();
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt explicitly requests a new price review.
 useEffect(()=>{
  const items=basketDraftItems(carts);
  if(!open||!active||busy||!items?.length)return;
  let live=true;
  const groups=new Map<number,number[]>();
  for(const item of items){const ids=groups.get(item.storeId)??[];ids.push(item.itemId);groups.set(item.storeId,ids)}
  void Promise.all([...groups].map(async([storeId,ids])=>{
   const {store,offers}=await client.shop(storeId,true,ids);
   const cart=carts[storeId]??{},review=reviewCart(cart,offers),status=inspectBasket(store,offers,cart);
   if(status.kind!=='reviewed'||!review.valid)return null;
   return {storeId,name:store.name,total:status.total,currency:status.currency,
    items:review.items.map(item=>({id:item.itemId,title:item.expected.title,quantity:item.quantity,price:item.expected.priceMinor,currency:item.expected.currency}))};
  })).then(rows=>{if(live)setRead(rows.every(row=>row!==null)?{key,rows:rows.filter(row=>row!==null)}:null)},
   ()=>{if(live)setRead(null)});
  return ()=>{live=false};
 },[client,carts,key,open,active,busy,attempt]);
 const rows=read&&read.key===key&&active?read.rows:undefined;
 if(!items?.length)return null;
 return <Card gap="sm" padding="md">
  <Button variant="secondary" expanded={open} disabled={busy} onPress={()=>{setOpen(v=>!v);setRead(undefined)}}>
   {open?'إغلاق مراجعة التذكير':'مراجعة تذكير السلة'}
  </Button>
  {open&&active?<Stack gap="sm">
   {rows===undefined?<Body role="status">جارٍ التحقق من أسعار السلة وتوفرها…</Body>:rows===null?
    <><Body role="alert">تعذّر تأكيد جميع الأصناف. حدّث السلة قبل تفعيل التذكير.</Body>
     <Button variant="ghost" onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق</Button></>:
    rows.map(row=><Stack key={row.storeId} gap="xs">
     <Body emphasis="strong">{row.name}</Body>
     {row.items.map(item=><Row key={item.id} justifyContent="space-between" gap="sm">
      <Body>{item.title} × {item.quantity}</Body><Body>{formatMoney(item.price,item.currency)}</Body>
     </Row>)}
     <Body emphasis="strong">مجموع المتجر {formatMoney(row.total,row.currency)}</Body>
    </Stack>)}
   <BasketReminderManage client={client} session={session} scope={scope} items={items} reviewed={!!rows?.length} busy={busy}/>
  </Stack>:null}
 </Card>;
}
