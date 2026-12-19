import {formatMoney,moneyInputText,parseMoneyInput,ServiceError,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useRef,useState} from 'react';
import type {reviewCart} from '../cart/cart';

type Review=ReturnType<typeof reviewCart>;
type Preview=Awaited<ReturnType<ReturnType<typeof productClient>['previewStoreBudget']>>;

// Advisory merchandise comparison. It never changes the cart or creates an order.
export function BudgetPreview({api,storeId,review,disabled}:{
 api:ReturnType<typeof productClient>;storeId:number;review:Review;disabled:boolean
}){
 const [open,setOpen]=useState(false);
 const [budget,setBudget]=useState('');
 const [result,setResult]=useState<{scope:string;value:Preview}|null>(null);
 const [failure,setFailure]=useState<{scope:string;changed:boolean}|null>(null);
 const [loading,setLoading]=useState(false);
 const sequence=useRef(0);
 const currency=review.currency;
 const amount=currency?parseMoneyInput(budget,currency):null;
 const suggested=currency&&review.total!==null?moneyInputText(review.total,currency):null;
 const scope=JSON.stringify([storeId,currency,amount,review.valid,review.items]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: changing the API client invalidates pending previews.
 useEffect(()=>{
  setLoading(false);
  return ()=>{sequence.current++};
 },[scope,api]);
 const current=result?.scope===scope?result.value:null;
 const error=failure?.scope===scope?failure:null;
 async function compare(){
  if(disabled||!review.valid||!currency||amount===null)return;
  const request=++sequence.current;
  setLoading(true);setFailure(null);setResult(null);
  try{
   const value=await api.previewStoreBudget(storeId,{currency,budgetMinor:amount,
    items:review.items.map(item=>({itemId:item.itemId,quantity:item.quantity}))});
   if(request!==sequence.current)return;
   const unchanged=value.items.every((item,index)=>{
    const expected=review.items[index]?.expected;
    return expected&&item.title===expected.title&&item.unit===expected.unit&&item.priceMinor===expected.priceMinor;
   });
   if(!unchanged){setFailure({scope,changed:true});return}
   setResult({scope,value});
  }catch(error){
   if(request===sequence.current)setFailure({scope,changed:error instanceof ServiceError&&error.status===409});
  }finally{if(request===sequence.current)setLoading(false)}
 }
 return <Stack gap="sm">
  <Button variant="ghost" expanded={open} disabled={disabled} onPress={()=>setOpen(v=>!v)}>مقارنة السلة بميزانيتي</Button>
  {open&&currency?<Stack gap="sm" padding="md" radius="control" background="tint">
   <Body color="muted">أدخل ميزانية الأصناف بعملة {currency}. لا يشمل التقدير التوصيل أو الخصومات، وتُراجع الكميات عند اختيار موقع الاستلام.</Body>
   <Field label="ميزانية الأصناف" aria-label="ميزانية الأصناف" keyboardType="decimal-pad" value={budget} disabled={disabled||loading}
    onChangeText={value=>{setBudget(value);setResult(null);setFailure(null)}}/>
   {suggested!==null?<Button variant="ghost" disabled={disabled||loading} onPress={()=>{
    setBudget(suggested);setResult(null);setFailure(null);
   }}>استخدام إجمالي السلة كميزانية</Button>:null}
   <Button variant="secondary" disabled={disabled||loading||amount===null||!review.valid} onPress={()=>void compare()}>
    {loading?'جارٍ التحقق…':'مقارنة الأسعار الحالية'}
   </Button>
   {error?<Body role="alert" color="warning">{error.changed?'تغيرت العروض أو الكميات. حدّث المتجر وراجع السلة.':'تعذرت المقارنة. أعد المحاولة.'}</Body>:null}
   {current?<Body role="status" color={current.remainingMinor<0?'warning':'success'}>
    {current.remainingMinor<0?'تتجاوز السلة الميزانية بمقدار ':'المتبقي من الميزانية '}{formatMoney(Math.abs(current.remainingMinor),currency)}
   </Body>:null}
  </Stack>:null}
 </Stack>;
}
