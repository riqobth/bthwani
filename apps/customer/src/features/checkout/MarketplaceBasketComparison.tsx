import {formatMoney,ServiceError,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useRef,useState} from 'react';
import {router} from 'expo-router';
import type {reviewCart} from '../cart/cart';

type Review=ReturnType<typeof reviewCart>;
type Comparison=Awaited<ReturnType<ReturnType<typeof productClient>['compareMarketplaceBasket']>>;

export function MarketplaceBasketComparison({api,storeId,review,disabled}:{
 api:ReturnType<typeof productClient>;storeId:number;review:Review;disabled:boolean
}){
 const [open,setOpen]=useState(false);
 const [loading,setLoading]=useState(false);
 const [result,setResult]=useState<{scope:string;value:Comparison}|null>(null);
 const [failure,setFailure]=useState<{scope:string;status:number}|null>(null);
 const sequence=useRef(0);
 const scope=JSON.stringify([storeId,review.valid,review.items]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: invalidate requests when the client changes.
 useEffect(()=>{
  setLoading(false);setResult(null);setFailure(null);
  return ()=>{sequence.current++};
 },[scope,api]);
 const current=result?.scope===scope?result.value:null;
 const error=failure?.scope===scope?failure.status:null;
 async function compare(afterStoreId?:number){
  if(disabled||!review.valid||!review.currency)return;
  const request=++sequence.current;
  setLoading(true);setFailure(null);setResult(null);
  try{
   const value=await api.compareMarketplaceBasket(storeId,{
    items:review.items.map(({itemId,quantity})=>({itemId,quantity})),
    ...(afterStoreId!==undefined?{afterStoreId}:{})
   });
   if(request!==sequence.current)return;
   const source=new Map(value.source.map(offer=>[offer.id,offer]));
   if(value.sourceSubtotalMinor!==review.total||review.items.some(({itemId,expected})=>{
    const offer=source.get(itemId);
    return !offer||offer.title!==expected.title||offer.unit!==expected.unit||
     offer.priceMinor!==expected.priceMinor||offer.currency!==expected.currency;
   })){setFailure({scope,status:409});return}
   setResult({scope,value});
  }catch(error){
   if(request===sequence.current)setFailure({scope,status:error instanceof ServiceError?error.status:503});
  }finally{if(request===sequence.current)setLoading(false)}
 }
 return <Stack gap="sm">
  <Button variant="ghost" expanded={open} disabled={disabled} onPress={()=>setOpen(v=>!v)}>مقارنة السلة بمتاجر أخرى</Button>
  {open?<Stack gap="sm" padding="md" radius="control" background="tint">
   <Body color="muted">نقارن الأصناف ذات الباركود ووحدة البيع والعملة المتطابقة في المتاجر المشاركة، وبالكميات المطلوبة. لا يشمل الإجمالي التوصيل أو الخصومات.</Body>
   <Button variant="secondary" disabled={disabled||loading} onPress={()=>void compare()}>{loading?'جارٍ المقارنة…':'بدء المقارنة'}</Button>
   {error!==null?<Body role="alert" color="warning">{error===409?'تعذرت مطابقة جميع أصناف السلة أو تغيرت عروضها. راجع السلة وحاول مجددًا.':error===404?'المتجر غير متاح للمقارنة.':'تعذرت المقارنة. أعد المحاولة.'}</Body>:null}
   {current?<Stack gap="sm">
    <Body role="status">إجمالي متجرك · {formatMoney(current.sourceSubtotalMinor,current.currency)}</Body>
    {current.stores.length===0?<Body color="muted">لا توجد سلة مطابقة متاحة في هذه الصفحة.</Body>:null}
    {current.stores.map(store=><Stack key={store.storeId} gap="xs">
     <Body>{store.storeName} · {formatMoney(store.subtotalMinor,current.currency)}</Body>
     {store.items.map(item=><Body key={item.sourceItemId} color="muted">{item.offer.title} · {item.offer.unit} · {formatMoney(item.offer.priceMinor,current.currency)}</Body>)}
     <Button variant="ghost" disabled={disabled} onPress={()=>router.replace({pathname:'/store/[id]',params:{id:String(store.storeId)}})}>فتح متجر {store.storeName}</Button>
     <Body color="muted">{store.subtotalMinor===current.sourceSubtotalMinor?'الإجمالي متساوٍ':store.subtotalMinor<current.sourceSubtotalMinor?'أقل بمقدار '+formatMoney(current.sourceSubtotalMinor-store.subtotalMinor,current.currency):'أعلى بمقدار '+formatMoney(store.subtotalMinor-current.sourceSubtotalMinor,current.currency)}</Body>
    </Stack>)}
    {current.nextAfter!==null?<Button variant="secondary" disabled={disabled||loading} onPress={()=>void compare(current.nextAfter!)}>الصفحة التالية</Button>:null}
   </Stack>:null}
  </Stack>:null}
 </Stack>;
}
