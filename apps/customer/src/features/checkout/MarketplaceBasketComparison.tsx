import {formatMoney,ServiceError,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useRef,useState} from 'react';
import {router} from 'expo-router';
import type {reviewCart} from '../cart/cart';

type Review=ReturnType<typeof reviewCart>;
type Comparison=Awaited<ReturnType<ReturnType<typeof productClient>['reviewMarketplaceBasket']>>;
const reasons={
 matched:'مطابق',missing:'لا يوجد عرض عام مطابق',ambiguous:'توجد عروض متعددة غير محسومة',
 unidentified:'لا يوجد معرّف موثوق للمطابقة',incompatible:'وحدة البيع أو العملة مختلفة',
 insufficient:'الكمية المتاحة أقل من المطلوبة'
} as const;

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
   const value=await api.reviewMarketplaceBasket(storeId,{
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
  <Button compact variant="ghost" expanded={open} disabled={disabled} onPress={()=>setOpen(v=>!v)}>مقارنة الأسعار</Button>
  {open?<Stack gap="sm" padding="md" radius="control" background="tint">
   <Body color="muted">نقارن العروض العامة ذات الباركود ووحدة البيع والعملة المتطابقة في المتاجر المشاركة، وبالكميات المطلوبة. التوصيل والخصومات غير محسوبين هنا، وتُراجع تكلفتهما عند الشراء.</Body>
   <Button variant="secondary" disabled={disabled||loading} onPress={()=>void compare()}>{loading?'جارٍ المقارنة…':'بدء المقارنة'}</Button>
   {error!==null?<Body role="alert" color="warning">{error===409?'تغيرت عروض سلتك أو كمياتها. حدّث المتجر وراجع السلة.':error===404?'المتجر غير متاح للمقارنة.':'تعذرت المقارنة. أعد المحاولة.'}</Body>:null}
   {current?<Stack gap="sm">
    <Body role="status">إجمالي أصناف متجرك · {formatMoney(current.sourceSubtotalMinor,current.currency)}</Body>
    {current.unidentifiedSourceIds.length>0?<Body color="warning">تعذرت مطابقة بعض أصناف سلتك بمعرّف موثوق · {current.source.filter(item=>current.unidentifiedSourceIds.includes(item.id)).map(item=>item.title).join('، ')}</Body>:null}
    {current.stores.length===0?<Body color="muted">لا توجد عروض عامة مطابقة ضمن هذه الصفحة.</Body>:null}
    {current.stores.map(store=><Stack key={store.storeId} gap="xs">
     <Body emphasis="strong">{store.storeName}</Body>
     {store.items.map(item=><Body key={item.sourceItemId} color="muted">
      {current.source.find(source=>source.id===item.sourceItemId)?.title} · {reasons[item.status]}
      {item.offer?` · ${item.status==='incompatible'?item.offer.unit+' · ':''}سعر الوحدة ${formatMoney(item.offer.priceMinor,item.offer.currency)}`:''}
      {item.status==='insufficient'&&item.offer?` · المتاح ${item.offer.stockQty}`:''}
     </Body>)}
     {store.subtotalMinor!==null?
      <Body>إجمالي الأصناف المطابقة · {formatMoney(store.subtotalMinor,current.currency)}</Body>:
      <Body color="warning">المقارنة غير مكتملة · {store.matchedSubtotalMinor!==null?
       'قيمة الأصناف المطابقة فقط '+formatMoney(store.matchedSubtotalMinor,current.currency):'لا توجد قيمة قابلة للجمع'}</Body>}
     <Button variant="ghost" disabled={disabled} onPress={()=>router.replace({pathname:'/store/[id]',params:{id:String(store.storeId)}})}>فتح متجر {store.storeName}</Button>
     {store.subtotalMinor!==null?<Body color="muted">{store.subtotalMinor===current.sourceSubtotalMinor?'إجمالي الأصناف متساوٍ':store.subtotalMinor<current.sourceSubtotalMinor?'أقل بمقدار '+formatMoney(current.sourceSubtotalMinor-store.subtotalMinor,current.currency):'أعلى بمقدار '+formatMoney(store.subtotalMinor-current.sourceSubtotalMinor,current.currency)}</Body>:null}
    </Stack>)}
    {current.nextAfter!==null?<Button variant="secondary" disabled={disabled||loading} onPress={()=>{const next=current.nextAfter;if(next!==null)void compare(next);}}>الصفحة التالية</Button>:null}
   </Stack>:null}
  </Stack>:null}
 </Stack>;
}
